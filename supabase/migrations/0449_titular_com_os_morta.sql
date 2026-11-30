-- NIOGEN | supabase/migrations/0449_titular_com_os_morta.sql | 30/11/2026 — Claude Code (Opus 5.5)
-- Caso L-82 (Ricardo, 30/11): o pedido saiu no CPF da Michele, crédito só no cartão, a OS 12356811 virou Draft (cartão não cadastrado)
-- e o cliente pediu o pedido no nome e CPF do Victor. A ficha não mostrava "Trocar o titular": a D16 (0256, Ricardo 17/11) recusa a troca
-- depois de qualquer OS ("é Saída desta venda e venda nova", porque a OS é do CPF antigo). O time trocou nome e CPF pelo "Editar" do
-- Cliente e contato — gravação direta, sem titular anterior, sem evento, sem soltar a biometria do CPF antigo.
-- Ricardo, 30/11 ("Exceção p/ OS morta"): a D16 continua para a OS VIVA. Quando a última leitura da OS é Draft, Aguardando Pagamento
-- ou Cancelada (o pedido não foi pra frente — Rogério/Nio, 23/11, 0364), o ADMIN troca o titular na mesma venda e depois grava a OS
-- nova pelo "Reemitir pedido (OS nova)" (0277). A venda, a conversa e o histórico continuam.
--  1) _os_morta(venda): a última leitura da OS (os_andamento, pela venda ou pelo nº) ou, sem leitura, vendas.nio_situacao.
--  2) config_transicao: trocar_titular em instalacao_agendar / instalacao_aguardando / instalacao_pendencia passa a ser aceito com
--     exige = 'os_morta' (admin + OS morta); porta_botoes mostra o botão só nesse caso e, fora dele, a frase de por que não vale.
--  3) venda_trocar_titular__nucleo: a recusa da D16 abre a exceção; o evento titular_trocado guarda a OS morta.
-- A ficha (ficha.js) leva o botão para o bloco Cliente e contato e trava nome e CPF no "Editar" depois da OS.
-- Regra 20: (1) nenhuma situação nova — a venda fica onde está; (2) a OS nova entra pelo Reemitir, que já existe, e o Draft já vai
-- para a Live (0364); (3) muda pela função do banco, com autor e evento; (4) a fonte do estado da OS segue a Nio (os_andamento);
-- (5) nenhum número novo: a troca é um evento de venda que já existe. Cenário X170 (e D16 continua valendo para a OS viva).
-- Desempenho: _os_morta só roda no porta_botoes de venda em instalação, uma leitura indexada de os_andamento.

begin;
set local lock_timeout = '8s';

create or replace function public._os_morta(p_venda uuid)
returns boolean language sql stable security definer set search_path = public as $$
  with v as (select id, btrim(coalesce(nio_os, '')) as os, btrim(coalesce(nio_situacao, '')) as sit from public.vendas where id = p_venda),
  ult as (
    select o.estado, btrim(coalesce(o.status_ordem, '')) as st
      from public.os_andamento o, v
     where o.venda_id = v.id or (v.os <> '' and o.pedido = v.os)
     order by o.mudou_em desc nulls last
     limit 1)
  select case
           when exists (select 1 from ult) then
             (select u.estado in ('aguardando_pagamento', 'rascunho', 'cancelada') or u.st ~* '^(draft|aguardando pagamento|cancelad)' from ult u)
           else coalesce((select v.sit ~* '^(draft|aguardando pagamento|cancelad)' from v), false)
         end
$$;
revoke all on function public._os_morta(uuid) from public, anon;
grant execute on function public._os_morta(uuid) to authenticated;

alter table public.config_transicao drop constraint if exists config_transicao_exige_check;
alter table public.config_transicao add constraint config_transicao_exige_check
  check (exige is null or exige in ('admin', 'cliente_escreveu_depois', 'ged_sem_leitura', 'os_morta'));

update public.config_transicao
   set aceito = true, exige = 'os_morta', para = '{=}',
       frase = 'Depois da OS, trocar o titular é Saída e venda nova (0256). Exceção: OS em Draft, Aguardando Pagamento ou Cancelada — só o admin.',
       nota = '0449 (L-82): OS morta'
 where evento = 'trocar_titular' and de in ('instalacao_agendar', 'instalacao_aguardando', 'instalacao_pendencia');

do $$
declare d text; n text; k int;
begin
  -- porta_botoes: o botão só vale para o admin com a OS morta
  select pg_get_functiondef('public.porta_botoes(uuid, uuid)'::regprocedure) into d;
  k := regexp_count(d, E'\\r?\\n    elsif r\\.aceito and r\\.exige = ''cliente_escreveu_depois'' then');
  if k <> 1 then raise exception '0449: ponto de inserção em porta_botoes achado % vezes', k; end if;
  n := regexp_replace(d, E'(\\r?\\n)(    elsif r\\.aceito and r\\.exige = ''cliente_escreveu_depois'' then)',
         E'\\1    elsif r.aceito and r.exige = ''os_morta'' then   -- 0449 (L-82): troca de titular depois da OS, só admin e só com a OS morta\\1      ok := admin and public._os_morta(vend);\\1\\2');
  execute n;

  -- venda_trocar_titular__nucleo: a D16 abre a exceção da OS morta (admin)
  select pg_get_functiondef('public.venda_trocar_titular__nucleo(uuid, text, text, text, text, text)'::regprocedure) into d;
  k := regexp_count(d, 'if v\.status <> ''0_qualificado'' or nullif\(btrim\(coalesce\(v\.nio_os, ''''\)\), ''''\) is not null then');
  if k <> 1 then raise exception '0449: recusa da D16 achada % vezes no núcleo', k; end if;
  n := regexp_replace(d, 'if v\.status <> ''0_qualificado'' or nullif\(btrim\(coalesce\(v\.nio_os, ''''\)\), ''''\) is not null then',
         'if (v.status <> ''0_qualificado'' or nullif(btrim(coalesce(v.nio_os, '''')), '''') is not null)'
         || E'\n     and not (coalesce(public.meu_perfil(), '''') = ''admin'' and v.instalado_em is null and public._os_morta(v.id)) then   -- 0449: OS morta, admin');
  n := replace(n, 'e abra uma venda nova com o novo titular.''',
                  'e abra uma venda nova com o novo titular. Exceção: OS em Draft, Aguardando Pagamento ou Cancelada — o admin troca e grava a OS nova pelo Reemitir.''');
  k := regexp_count(n, '''biometrias_soltas'', soltas\)');
  if k <> 1 then raise exception '0449: detalhe do evento titular_trocado achado % vezes', k; end if;
  n := regexp_replace(n, '''biometrias_soltas'', soltas\)',
         '''biometrias_soltas'', soltas, ''os_morta'', case when nullif(btrim(coalesce(v.nio_os, '''')), '''') is not null then v.nio_os end)');
  execute n;
end $$;

do $$
begin
  if (select count(*) from public.config_transicao where evento = 'trocar_titular' and exige = 'os_morta') <> 3 then
    raise exception '0449: as 3 transições de instalação não ficaram com exige = os_morta';
  end if;
  if pg_get_functiondef('public.porta_botoes(uuid, uuid)'::regprocedure) not like '%_os_morta(vend)%' then
    raise exception '0449: porta_botoes sem a exceção';
  end if;
  if pg_get_functiondef('public.venda_trocar_titular__nucleo(uuid, text, text, text, text, text)'::regprocedure) not like '%_os_morta(v.id)%' then
    raise exception '0449: núcleo sem a exceção';
  end if;
end $$;

commit;
