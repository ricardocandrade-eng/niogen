-- NIOGEN | supabase/migrations/0538_pocket_status_da_instalacao.sql | 14/12/2026 — Claude Code
-- Ricardo, 14/12: "Dentro do Pocket, o parceiro precisa ver o status do agendamento também" (data · OS · status · pendência) · "A
-- pendência precisa aparecer inline" · "Ele precisa ver os mesmos status que vejo no Niogen, na tela Instalações".
-- Achado (produção, 14/12): de 17 vendas de parceiro com OS, 10 estavam em Pendência na Nio e o Pocket dizia "Instalação 14/12".
--
--   1. _pocket_os(venda, situação): para venda COM OS, o que a tela Instalações mostra — situação (os mesmos 7 nomes), dia e janela,
--      texto da Nio e pendência. É a regra de docs/assets/vendasos.js (statusDe, diaInstalacao, turno, textoNio, pendenciaTxt e a
--      escolha do pedido em carregar): MUDOU LÁ, MUDAR AQUI. Duas diferenças, de propósito: da pendência aberta pelo nosso time sai
--      só o nome do motivo (a descrição é nota interna), e "Rogério" vira "Nio".
--   2. parceiro_minhas_vendas ganha a coluna os (jsonb) no fim; nada do que já vinha muda. os.pilula = o status de Instalações
--      quando ele manda no selo da lista; nulo quando o Pocket já diz algo mais preciso (Precisa de você, Negado, Sem viabilidade,
--      Não aprovada, Instalada · recebe …, Paga).
-- O parceiro só vê as vendas dele (parceiro_atual), como antes.
-- Regra 20: (1)–(3) só leitura, nenhum estado; (4) fonte: a Nio (os_andamento, vendas.nio_*), a mesma da tela; (5) sem número no
-- banco; X258 prova cada situação. Regra 15: sem tabela nova. Regra 19: uma leitura indexada de os_andamento por venda com OS.
begin;
set local lock_timeout = '8s';

create function public._pocket_os(p_venda uuid, p_sit text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v     public.vendas%rowtype;
  o     public.os_andamento%rowtype;
  hoje  date := (now() at time zone 'America/Sao_Paulo')::date;
  ag    timestamp;
  dia   date;
  esp   text;
  sit   text;
  pend  text;
begin
  select * into v from public.vendas where id = p_venda;
  if coalesce(btrim(v.nio_os), '') = '' then return null; end if;
  -- mais de um pedido lido para a venda: vale o que é a OS dela; senão, o que mudou por último
  select * into o from public.os_andamento a where a.venda_id = v.id
   order by (regexp_replace(a.pedido, '\D', '', 'g') = regexp_replace(v.nio_os, '\D', '', 'g')) desc, a.mudou_em desc limit 1;
  ag  := v.instalacao_agendada_para at time zone 'America/Sao_Paulo';
  dia := coalesce(o.agendamento_data, ag::date);
  if v.status <> 'saida' then
    select 'em espera: ' || coalesce(m.nome, 'pendência') || ' ('
           || case p.quem_destrava when 'cliente' then 'cliente' when 'interno' then 'nosso time' else 'Nio' end || ')'
      into esp
      from public.venda_pendencias p left join public.config_motivos_pendencia m on m.codigo = p.motivo
     where p.venda_id = v.id and p.encerrada_em is null limit 1;
  end if;

  sit := case
    when v.status = 'saida' or v.cancelada_apos_instalar_em is not null or o.estado in ('cancelando', 'cancelada', 'reprovada') then 'cancelada'
    when v.instalado_em is not null or v.status in ('3_instalado', '4_ativo_provisorio', '5_comissao_firme') then 'instalada'
    when o.estado like 'pendencia%' or coalesce(v.nio_pendencia_cod, '') <> '' or coalesce(v.nio_pendencia_desc, '') <> ''
         or esp is not null or dia < hoje then 'pendencia'
    when o.estado = 'em_campo' or o.status_agendamento ~* 'deslocamento|execu' then 'campo'
    when o.estado = 'aguardando_pagamento' or o.status_ordem ~* 'aguardando pagamento' then 'pagamento'
    when dia is not null then 'agendada'
    else 'semdata' end;

  if sit = 'pendencia' then
    pend := coalesce(nullif(o.pendencia, ''), nullif(concat_ws(' - ', nullif(v.nio_pendencia_cod, ''), nullif(v.nio_pendencia_desc, '')), ''), esp,
                     case when dia < hoje then 'a data (' || to_char(dia, 'DD/MM') || ') passou sem baixa da Nio' end,
                     'a Nio não informou o código');
  end if;

  return jsonb_build_object(
    'os', v.nio_os,
    'situacao', sit,
    'nome', case sit when 'cancelada' then 'Cancelada' when 'instalada' then 'Instalada' when 'pendencia' then 'Pendência' when 'campo' then 'Em campo'
                     when 'pagamento' then 'Aguardando pagamento' when 'agendada' then 'Agendada' else 'Sem data' end,
    'pilula', p_sit not in ('precisa', 'nao_aprovada', 'negado', 'sem_viabilidade', 'cancelada', 'paga')
              and not (p_sit = 'instalada' and sit = 'instalada'),
    'data', dia,
    'janela', case when coalesce(o.janela, '') <> '' then regexp_replace(replace(o.janela, ':00', 'h'), '\s*-\s*', '–')
                   when ag is not null then case when extract(hour from ag) < 12 then '8–12h' else '13–17h' end end,
    'status_nio', nullif(concat_ws(' · ', nullif(o.status_ordem, ''), nullif(o.status_agendamento, '')), ''),
    'pendencia', pend);
end $$;
revoke execute on function public._pocket_os(uuid, text) from public, anon, authenticated;
comment on function public._pocket_os(uuid, text) is
  '0538 — o status da OS como na tela Instalações (regra de docs/assets/vendasos.js), para Minhas vendas do Pocket. Interna: só parceiro_minhas_vendas chama.';

do $p$
declare
  d  text := replace(pg_get_functiondef('public.parceiro_minhas_vendas()'::regprocedure), E'\r\n', E'\n');
  t1 text := 'agendada_para date)';
  t2 text := E'::date end\n    from st s';
begin
  if (length(d) - length(replace(d, t1, ''))) / length(t1) <> 1 or (length(d) - length(replace(d, t2, ''))) / length(t2) <> 1 then
    raise exception '0538: parceiro_minhas_vendas mudou — um dos trechos não aparece exatamente 1 vez';
  end if;
  d := replace(replace(d, t1, 'agendada_para date, os jsonb)'), t2, E'::date end,\n         public._pocket_os(s.id, s.sit)   -- 0538\n    from st s');
  drop function public.parceiro_minhas_vendas();   -- o tipo de retorno muda
  execute d;
end $p$;
revoke execute on function public.parceiro_minhas_vendas() from public, anon;
grant execute on function public.parceiro_minhas_vendas() to authenticated, service_role;

commit;
