-- NIOGEN | supabase/migrations/0455_cliente_nio_vira_pedido_nio.sql | 01/12/2026 — Claude Code (Fable 5.2)
-- Relatório ao Rogério (01/12) dos leads em que o portal acusou "já existe pedido Nio em andamento" no CPF ou no endereço: os motivos
-- de Saída "Já tem pedido Nio no CPF / no endereço" só existem desde 24/11 (0383). Antes disso esses leads saíram como "Já é cliente
-- Nio" — que é outra coisa (Nio instalada) e deixa o cliente em silêncio — e um como "Sem resposta". Ricardo, 01/12: "É possível
-- corrigir esses fechamentos para ficar tudo no padrão?" → "Sim, prepara".
-- O que muda:
--  (1) Porta: quem está como "cliente Nio" pode ter a Saída trocada para "Já tem pedido Nio no CPF" ou "no endereço". Só o admin, com
--      motivo (como o Reabrir do cliente Nio). Antes a única saída era Reabrir, que devolvia o lead ao andamento.
--  (2) Correção dos 8 fechamentos antigos, pela mesma função da ficha (lead_sair), em nome do admin, com o motivo gravado:
--      L-63, L-175, L-222, L-229, L-259, L-268 → pedido Nio no CPF · L-4 → pedido Nio no endereço · L-135 (Sem resposta) → pedido Nio
--      no CPF. A data da Saída original é mantida. Ficam de fora, por decisão: L-132 (Crédito negado, Saída definitiva) e os dois em
--      andamento (L-155, L-637).
-- Regra 20: (1) nenhuma situação nova: os leads caem em "Saída — pode voltar", com a vez e o prazo da Saída; (2) quem escrever depois
-- não fica mais em silêncio: fala fixa e a conversa abre para o time (0383); (3) a troca passa pela porta (evento saida:<motivo>,
-- regra nova em config_transicao), com motivo e autor; (4) fonte: o portal (operador e ficha) para o pedido de lá; (5) sem número novo
-- — a conferência da Saída é a de sempre. Cenário X174. Desempenho: sem impacto (2 linhas de regra, 8 leads). Guia do backoffice: sem
-- impacto (ação só do admin). A troca não manda mensagem ao cliente (conferido no fim, e no X174).
-- Medir em 7 dias: Saídas "Já tem pedido Nio" por CPF e por endereço × as que voltaram quando o pedido de lá caiu.
begin;

-- ── 1. a regra: cliente Nio → Saída "Já tem pedido Nio" (só o admin, com motivo)
insert into public.config_transicao (evento, de, para, aceito, frase, nota, exige)
select 'saida:' || m, 'cliente_nio', array['saida_pode_voltar'], true,
       'Só o admin troca a Saída de quem está como cliente Nio (quando o que existe é um pedido Nio em andamento, não Nio instalada).',
       '0455: troca o motivo da Saída — era "Já é cliente Nio" e o portal acusa pedido em andamento', 'admin'
  from unnest(array['pedido_nio_cpf', 'pedido_nio_endereco']) m
on conflict (evento, de) do update set para = excluded.para, aceito = excluded.aceito, frase = excluded.frase, nota = excluded.nota,
  exige = excluded.exige;

-- ── 2. os 8 fechamentos antigos, pela porta, em nome do admin
do $$
declare
  v_admin uuid;
  v_jwt   text := current_setting('request.jwt.claims', true);
  x       record;
  c       public.mari_conversas;
  r       jsonb;
  v_obs   text;
  v_t0    timestamptz := clock_timestamp();
  v_n     int := 0;
begin
  select id into v_admin from public.usuarios where perfil = 'admin' and ativo order by criado_em limit 1;
  if v_admin is null then raise exception '0455: não achei o usuário admin.'; end if;
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', v_admin)::text, true);

  for x in select * from (values
      (63,  'ja_cliente_nio', 'pedido_nio_cpf'),
      (175, 'ja_cliente_nio', 'pedido_nio_cpf'),
      (222, 'ja_cliente_nio', 'pedido_nio_cpf'),
      (229, 'ja_cliente_nio', 'pedido_nio_cpf'),
      (259, 'ja_cliente_nio', 'pedido_nio_cpf'),
      (268, 'ja_cliente_nio', 'pedido_nio_cpf'),
      (4,   'ja_cliente_nio', 'pedido_nio_endereco'),
      (135, 'sem_resposta',   'pedido_nio_cpf')) as t(lead, era, vira)
  loop
    select * into c from public.mari_conversas where lead_numero = x.lead;
    if not found then raise exception '0455: lead L-% não encontrado.', x.lead; end if;
    if c.funil_destino is distinct from x.era then
      raise exception '0455: L-% não está mais como "%" (está "%"): alguém mexeu depois do levantamento. Nada foi alterado.',
        x.lead, x.era, coalesce(c.funil_destino, 'sem destino');
    end if;
    -- a venda guarda a observação; o que estava escrito nela continua
    select 'correção de motivo em 01/12/2026 (era "' || case x.era when 'ja_cliente_nio' then 'Já é cliente Nio' else 'Sem resposta' end || '")'
           || coalesce(' · antes: ' || nullif(btrim(v.motivo_saida), ''), '')
      into v_obs from (select 1) u left join public.vendas v on v.id = c.venda_id;
    -- o motivo do admin só é pedido (e gasto) na troca a partir de cliente Nio; preparar sem gastar deixaria um motivo solto
    if x.era = 'ja_cliente_nio' then
      perform public.porta_motivo_preparar('Correção de motivo (Ricardo, 01/12/2026): o portal acusou pedido Nio em andamento, não Nio instalada.');
    end if;
    r := public.lead_sair(c.id, c.venda_id, x.vira, null, null, left(v_obs, 400), null);
    if not coalesce((r ->> 'ok')::boolean, false) then raise exception '0455: L-% recusado: %', x.lead, r::text; end if;
    -- a Saída é a de antes: a data original fica (a correção está no turno de sistema, na nota e na porta em sombra)
    perform set_config('porta.aplicando', '1', true);
    update public.mari_conversas
       set saida_em = coalesce(c.saida_em, c.funil_destino_em, saida_em),
           funil_destino_em = coalesce(c.funil_destino_em, funil_destino_em),
           quadro_encerrada_em = case when c.venda_id is null then coalesce(c.quadro_encerrada_em, c.saida_em, quadro_encerrada_em) else quadro_encerrada_em end,
           quadro_encerrada_por = case when c.venda_id is null then coalesce(c.quadro_encerrada_por, quadro_encerrada_por) else quadro_encerrada_por end
     where id = c.id;
    perform set_config('porta.aplicando', '', true);
    v_n := v_n + 1;
  end loop;

  perform set_config('request.jwt.claims', coalesce(v_jwt, ''), true);

  -- conferência: os 8 no motivo novo, em "Saída — pode voltar", e nenhuma mensagem ao cliente nasceu da troca
  if v_n <> 8 or (select count(*) from public.mari_conversas m
                   where m.lead_numero in (63, 175, 222, 229, 259, 268, 135) and m.saida_motivo = 'pedido_nio_cpf' and m.funil_destino = 'pedido_nio') <> 7
     or (select count(*) from public.mari_conversas m
          where m.lead_numero = 4 and m.saida_motivo = 'pedido_nio_endereco' and m.funil_destino = 'pedido_nio') <> 1 then
    raise exception '0455: a correção não fechou nos 8 leads.';
  end if;
  if exists (select 1 from public.mari_conversas m
              where m.lead_numero in (63, 175, 222, 229, 259, 268, 135, 4) and public._porta_situacao(m.id, null::uuid) <> 'saida_pode_voltar') then
    raise exception '0455: algum dos 8 leads não ficou em "Saída — pode voltar".';
  end if;
  if exists (select 1 from public.porta_motivos pm where pm.por = v_admin and pm.usado_em is null and pm.criado_em >= v_t0) then
    raise exception '0455: sobrou motivo de admin sem uso.';
  end if;
  if exists (select 1 from public.chatwoot_acoes a join public.mari_conversas m on m.id = a.conversa_id
              where m.lead_numero in (63, 175, 222, 229, 259, 268, 135, 4) and a.tipo = 'mensagem' and a.criada_em >= v_t0) then
    raise exception '0455: a troca gerou mensagem ao cliente — não era para gerar.';
  end if;
end $$;

-- ── 3. conferência da regra
do $$
begin
  if (select count(*) from public.config_transicao where de = 'cliente_nio' and evento in ('saida:pedido_nio_cpf', 'saida:pedido_nio_endereco')
        and aceito and exige = 'admin') <> 2 then
    raise exception '0455: a regra da troca não ficou gravada.';
  end if;
end $$;

commit;
