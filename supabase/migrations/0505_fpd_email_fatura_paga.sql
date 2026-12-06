-- NIOGEN | supabase/migrations/0505_fpd_email_fatura_paga.sql | 06/12/2026 — Claude Code
-- NÃO APLICADA em 06/12/2026: escrita no ramo madrugada-061226 para o Ricardo aprovar (docs/Prompt_madrugada_frentes_estabilidade_051226_2347.md,
-- bloco 4) [P013]. Se outra sessão já usou o número 0505 quando for subir, renumerar antes do portão.
-- Resumo: o FPD que a Nio manda por e-mail ("FATURAS_ABERTAS_PRE-FIBRA-FPD-…xlsx", aba BASE_PRE_FPD_ABERTO) é o ÚNICO arquivo que
-- traz FATURA PAGA. Hoje nada o importa: o faturas_importar (0407) lê o layout do painel e o nio_faturas_abertas só guarda fatura em
-- aberto (retrato que é trocado a cada leitura). Aqui fica a metade que falta do M-10 e do FPD/SPD/TPD:
--   1. nio_fpd_situacao(status)  — paga · em_aberto · sem_cobranca · outra (a mesma regra de docs/assets/fpd.js).
--   2. nio_fpd_faturas           — 1 linha por fatura (parceiro_id + NR_FATURA), paga OU em aberto. A fatura não some quando é paga:
--                                  a linha é atualizada pelo arquivo mais novo (a Nio é a fonte — regra 20.4).
--   3. fpd_importar()            — recebe as linhas já lidas pelo fpd.js (aba fixa pelo nome, datas e números convertidos) e o
--                                  resumo da Planilha1; grava, liga à venda (contrato, depois pedido) e confere resumo × linhas.
--   4. conferencia_itens         — item "FPD do e-mail" (regra 20.5): fatura sem venda, resumo que não bate, em aberto há mais de 15 dias.
-- Regras: inadimplência NÃO estorna comissão (contrato) — nada aqui mexe em venda, comissão, estorno, lead, Live ou régua de
-- pagamento; nenhum estado de lead muda e nada vai ao cliente. Tabela nova nasce com parceiro_id (regra 15). Nenhuma tela lê a
-- tabela ainda (regra 19: sem impacto). O arquivo não traz valor em R$, CPF nem nome.
-- Cada dúvida que só o Rogério ou o 2º arquivo real resolve está marcada com  -- CONFERIR  (lista no relatório da madrugada).
-- Cenário: tests/fluxos/cenarios/X227_fpd_email_fatura_paga.sql · leitor: docs/assets/fpd.js · teste do leitor: tests/fpd_formatos.js
begin;

-- 1. situação da fatura pelo status da Nio --------------------------------------------------------------------------------
-- CONFERIR (1): "Paga_aguardando_repasse" conta como PAGA. No 1º arquivo real (30/11) as 2 faturas vieram com esse status, com
--   DT_PAGAMENTO, FLG_FPD = 0 e o resumo dizendo "FATURA PAGA 2". No exemplo de 28/09 o mesmo status vinha com FLG_FPD = 1 (462 linhas).
-- CONFERIR (2): Zerada, Cancelada, Ajustada, Erro_nao_recobravel e Baixa_por_acordo ficam como "sem_cobranca" (nem paga nem em aberto):
--   não entram como inadimplência no M-10. A Nio conta alguma delas como FPD (no exemplo quase todas têm FLG_FPD = 1)?
create or replace function public.nio_fpd_situacao(p_status text)
returns text language sql immutable set search_path = '' as $$
  select case
           when s in ('PAGA', 'PAGA_AGUARDANDO_REPASSE') then 'paga'
           when s in ('AGUARDANDO_ARRECADACAO', 'EMITIDA') then 'em_aberto'
           when s in ('ZERADA', 'CANCELADA', 'AJUSTADA', 'ERRO_NAO_RECOBRAVEL', 'BAIXA_POR_ACORDO') then 'sem_cobranca'
           else 'outra'
         end
    from (select translate(upper(regexp_replace(btrim(coalesce(p_status, '')), '\s+', '_', 'g')), 'ÁÀÂÃÉÊÍÓÔÕÚÇ', 'AAAAEEIOOOUC') as s) x;
$$;

-- 2. faturas do FPD (pagas e em aberto) -----------------------------------------------------------------------------------
create table if not exists public.nio_fpd_faturas (
  id                  bigserial primary key,
  parceiro_id         text not null default 'dharma',
  nr_fatura           text not null,                 -- FPD.NR_FATURA: o NÚMERO da fatura (11 dígitos), não "1ª/2ª/3ª" — isso é o INDICADOR
  id_contrato         text,                          -- FPD.ID_CONTRATO = vendas.nio_contrato                              -- CONFERIR (3)
  nr_ordem            text,                          -- FPD.nr_ordem    = vendas.nio_pedido (= OSAB.PEDIDO)                -- CONFERIR (3)
  venda_id            uuid references public.vendas(id) on delete set null,
  venda_por           text check (venda_por in ('contrato', 'pedido')),   -- por qual chave a fatura achou a venda
  nr_info_faturamento text,
  indicador           text,                          -- FPD | SPD | TPD (1ª, 2ª ou 3ª fatura)
  tp_cliente          text,
  mes_emissao         text check (mes_emissao ~ '^20\d{4}$'),   -- AAAAMM
  dt_geracao          date,
  ref_vencto          text check (ref_vencto ~ '^20\d{4}$'),    -- AAAAMM (no exemplo de 28/09 a coluna chamava MES_VENC)
  dt_vencimento       date,                          -- DT_VENC_ORIG
  mes_pgto            text check (mes_pgto ~ '^20\d{4}$'),
  dt_pagamento        date,
  dias_atraso         int,
  status_fatura       text,                          -- DS_STATUS_FATURA, como a Nio escreve
  situacao            text not null default 'outra' check (situacao in ('paga', 'em_aberto', 'sem_cobranca', 'outra')),
  situacao_mensal     text,                          -- SITUACAO_FATURA_MENSAL (ABERTA | FECHADA)
  flg_fpd             smallint,                      -- o FPD como a NIO conta (1 = entrou no indicador). Fonte do indicador: este campo.
  faixa               text,
  dt_ativacao         date,
  forma_pgto          text,
  segmento            text,
  flg_mei             text,
  localidade          text,
  uf                  text,
  matricula_vendedor  text,
  bruto               jsonb not null default '{}'::jsonb,   -- a linha como veio
  importacao_id       uuid references public.importacoes(id) on delete set null,          -- o arquivo mais novo que trouxe a fatura
  primeira_importacao_id uuid references public.importacoes(id) on delete set null,
  paga_vista_em       timestamptz,                   -- quando o NIOGEN viu a fatura paga pela 1ª vez
  criado_em           timestamptz not null default now(),
  lido_em             timestamptz not null default now(),
  constraint nio_fpd_faturas_fatura unique (parceiro_id, nr_fatura),
  constraint nio_fpd_faturas_chave check (id_contrato is not null or nr_ordem is not null)
);
create index if not exists nio_fpd_faturas_venda on public.nio_fpd_faturas (venda_id);
create index if not exists nio_fpd_faturas_ordem on public.nio_fpd_faturas (parceiro_id, nr_ordem);
create index if not exists nio_fpd_faturas_contrato on public.nio_fpd_faturas (parceiro_id, id_contrato);
comment on table public.nio_fpd_faturas is
  '0505: faturas do FPD do e-mail da Nio (pagas e em aberto), 1 linha por fatura. Fonte única: o arquivo da Nio. Só fpd_importar() grava.';

alter table public.nio_fpd_faturas enable row level security;
drop policy if exists nio_fpd_faturas_le on public.nio_fpd_faturas;
create policy nio_fpd_faturas_le on public.nio_fpd_faturas for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
revoke all on table public.nio_fpd_faturas from anon;
revoke insert, update, delete, truncate on table public.nio_fpd_faturas from authenticated;

-- 3. importação -----------------------------------------------------------------------------------------------------------
-- p_linhas = o que docs/assets/fpd.js devolve em .linhas · p_resumo = .resumo (a Planilha1: mes, total, pagas, pct_aberto, faixas).
-- Tudo ou nada: uma data ou número inválido derruba a importação inteira (nada fica pela metade).
-- A fatura que não veio no arquivo novo CONTINUA na tabela.                                                              -- CONFERIR (4)
--   (o arquivo traz todas as faturas 1–3 da carteira ou só as do mês? com 1 arquivo de 2 linhas não dá para saber)
create or replace function public.fpd_importar(p_arquivo text, p_linhas jsonb, p_resumo jsonb default null, p_parceiro text default 'dharma')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_imp     uuid;
  n_linhas  int;
  n_novas   int;
  n_atual   int;
  n_pagas   int;
  n_abertas int;
  n_casaram int;
  n_reabriu int;
  v_sem     jsonb;
  v_conf    jsonb := jsonb_build_object('tem_resumo', false, 'ok', null);
  v_mes     text;
  v_campo   text := 'ref_vencto';
  c_total   int;
  c_pagas   int;
  c_pct     numeric;
  v_itens   jsonb := '[]'::jsonb;
  f         record;
begin
  if not public._os_pode_gravar() then
    raise exception 'Sem permissão para importar o FPD.' using errcode = '42501';
  end if;
  if jsonb_typeof(p_linhas) is distinct from 'array' then raise exception 'FPD: p_linhas precisa ser uma lista.' using errcode = 'P0001'; end if;
  n_linhas := jsonb_array_length(p_linhas);
  if n_linhas = 0 then raise exception 'FPD: o arquivo veio sem nenhuma fatura — nada foi gravado.' using errcode = 'P0001'; end if;
  if exists (select 1 from jsonb_array_elements(p_linhas) x
              where nullif(btrim(x ->> 'nr_fatura'), '') is null
                 or (nullif(btrim(x ->> 'id_contrato'), '') is null and nullif(btrim(x ->> 'nr_ordem'), '') is null)) then
    raise exception 'FPD: há linha sem NR_FATURA ou sem contrato/ordem — nada foi gravado.' using errcode = 'P0001';
  end if;
  if (select count(*) <> count(distinct btrim(x ->> 'nr_fatura')) from jsonb_array_elements(p_linhas) x) then
    raise exception 'FPD: a mesma fatura veio duas vezes na lista — nada foi gravado.' using errcode = 'P0001';
  end if;

  create temp table _fpd_l on commit drop as
  select btrim(x ->> 'nr_fatura') as nr_fatura,
         nullif(btrim(x ->> 'id_contrato'), '') as id_contrato, nullif(btrim(x ->> 'nr_ordem'), '') as nr_ordem,
         nullif(btrim(x ->> 'nr_info_faturamento'), '') as nr_info_faturamento,
         upper(nullif(btrim(x ->> 'indicador'), '')) as indicador, nullif(btrim(x ->> 'tp_cliente'), '') as tp_cliente,
         nullif(btrim(x ->> 'mes_emissao'), '') as mes_emissao, nullif(x ->> 'dt_geracao', '')::date as dt_geracao,
         nullif(btrim(x ->> 'ref_vencto'), '') as ref_vencto, nullif(x ->> 'dt_vencimento', '')::date as dt_vencimento,
         nullif(btrim(x ->> 'mes_pgto'), '') as mes_pgto, nullif(x ->> 'dt_pagamento', '')::date as dt_pagamento,
         nullif(x ->> 'dias_atraso', '')::numeric::int as dias_atraso,
         nullif(btrim(x ->> 'status_fatura'), '') as status_fatura,
         public.nio_fpd_situacao(x ->> 'status_fatura') as situacao,      -- o banco decide; o que o navegador mandou em "situacao" não vale
         nullif(btrim(x ->> 'situacao_mensal'), '') as situacao_mensal, nullif(x ->> 'flg_fpd', '')::numeric::smallint as flg_fpd,
         nullif(btrim(x ->> 'faixa'), '') as faixa, nullif(x ->> 'dt_ativacao', '')::date as dt_ativacao,
         nullif(btrim(x ->> 'forma_pgto'), '') as forma_pgto, nullif(btrim(x ->> 'segmento'), '') as segmento,
         nullif(btrim(x ->> 'flg_mei'), '') as flg_mei, nullif(btrim(x ->> 'localidade'), '') as localidade,
         nullif(btrim(x ->> 'uf'), '') as uf, nullif(btrim(x ->> 'matricula_vendedor'), '') as matricula_vendedor,
         coalesce(x -> 'bruto', '{}'::jsonb) as bruto
    from jsonb_array_elements(p_linhas) x;

  -- conferência: o resumo do arquivo (Planilha1) × o que as linhas dizem. Não barra: fica no resumo da importação.
  if jsonb_typeof(p_resumo) = 'object' and (p_resumo ? 'total' or p_resumo ? 'pagas') then
    v_mes := nullif(btrim(p_resumo ->> 'mes'), '');
    -- o mês do resumo é o do VENCIMENTO (REF_VENCTO); se nenhuma linha casar, tenta o da emissão                           -- CONFERIR (5)
    if v_mes is not null and not exists (select 1 from _fpd_l where ref_vencto = v_mes) then v_campo := 'mes_emissao'; end if;
    select count(*)::int, count(*) filter (where situacao = 'paga')::int into c_total, c_pagas
      from _fpd_l where v_mes is null or (case v_campo when 'ref_vencto' then ref_vencto else mes_emissao end) = v_mes;
    c_pct := case when c_total > 0 then round((c_total - c_pagas) * 100.0 / c_total, 2) else 0 end;
    v_itens := jsonb_build_array(
      jsonb_build_object('nome', 'total de faturas', 'arquivo', p_resumo -> 'total', 'calculado', c_total,
                         'ok', case when nullif(p_resumo ->> 'total', '') is null then null else (p_resumo ->> 'total')::numeric = c_total end),
      jsonb_build_object('nome', 'faturas pagas', 'arquivo', p_resumo -> 'pagas', 'calculado', c_pagas,
                         'ok', case when nullif(p_resumo ->> 'pagas', '') is null then null else (p_resumo ->> 'pagas')::numeric = c_pagas end),
      jsonb_build_object('nome', '% em aberto', 'arquivo', p_resumo -> 'pct_aberto', 'calculado', c_pct,
                         'ok', case when nullif(p_resumo ->> 'pct_aberto', '') is null then null else abs((p_resumo ->> 'pct_aberto')::numeric - c_pct) < 0.01 end));
    -- faixas: fatura EM ABERTO pelos dias de atraso. Limites lidos do rótulo do resumo ('10 a 15 Dias', '>= a 61 Dias').      -- CONFERIR (6)
    for f in select * from (values ('10 a 15', 10, 14), ('15 a 30', 15, 29), ('30 a 45', 30, 44), ('45 a 55', 45, 54), ('55 a 60', 55, 60), ('>= 61', 61, 100000))
                             as t(rot, de, ate) loop
      if (p_resumo -> 'faixas') ? f.rot then
        select count(*)::int into c_total from _fpd_l
         where situacao = 'em_aberto' and dias_atraso between f.de and f.ate
           and (v_mes is null or (case v_campo when 'ref_vencto' then ref_vencto else mes_emissao end) = v_mes);
        v_itens := v_itens || jsonb_build_object('nome', format('em aberto %s dias', f.rot), 'arquivo', p_resumo -> 'faixas' -> f.rot, 'calculado', c_total,
                     'ok', case when nullif(p_resumo -> 'faixas' ->> f.rot, '') is null then null else (p_resumo -> 'faixas' ->> f.rot)::numeric = c_total end);
      end if;
    end loop;
    v_conf := jsonb_build_object('tem_resumo', true, 'mes', v_mes, 'campo_mes', v_campo, 'itens', v_itens,
                'ok', not exists (select 1 from jsonb_array_elements(v_itens) i where (i ->> 'ok') = 'false'));
  end if;

  insert into public.importacoes (tipo, arquivo_nome, dt_ref, linhas, aplicadas, ignoradas, resumo, aplicado_em)
  values ('fpd', left(coalesce(nullif(btrim(p_arquivo), ''), 'FPD do e-mail'), 200), (now() at time zone 'America/Sao_Paulo')::date,
          n_linhas, n_linhas, 0, jsonb_build_object('formato', 'fpd_email', 'normalizado', true, 'parceiro_id', p_parceiro,
                                                    'resumo_arquivo', p_resumo, 'conferencia', v_conf), now())
  returning id into v_imp;

  select count(*) filter (where a.id is null)::int, count(*) filter (where a.id is not null)::int,
         count(*) filter (where a.situacao = 'paga' and l.situacao <> 'paga')::int
    into n_novas, n_atual, n_reabriu
    from _fpd_l l left join public.nio_fpd_faturas a on a.parceiro_id = p_parceiro and a.nr_fatura = l.nr_fatura;

  insert into public.nio_fpd_faturas as t (parceiro_id, nr_fatura, id_contrato, nr_ordem, venda_id, venda_por, nr_info_faturamento, indicador,
         tp_cliente, mes_emissao, dt_geracao, ref_vencto, dt_vencimento, mes_pgto, dt_pagamento, dias_atraso, status_fatura, situacao,
         situacao_mensal, flg_fpd, faixa, dt_ativacao, forma_pgto, segmento, flg_mei, localidade, uf, matricula_vendedor, bruto,
         importacao_id, primeira_importacao_id, paga_vista_em)
  select p_parceiro, l.nr_fatura, l.id_contrato, l.nr_ordem,
         -- liga à venda: primeiro pelo contrato, depois pelo pedido; mais de uma venda com a mesma chave → a mais nova           -- CONFERIR (3)
         coalesce(vc.id, vp.id), case when vc.id is not null then 'contrato' when vp.id is not null then 'pedido' end,
         l.nr_info_faturamento, l.indicador, l.tp_cliente, l.mes_emissao, l.dt_geracao, l.ref_vencto, l.dt_vencimento, l.mes_pgto,
         l.dt_pagamento, l.dias_atraso, l.status_fatura, l.situacao, l.situacao_mensal, l.flg_fpd, l.faixa, l.dt_ativacao, l.forma_pgto,
         l.segmento, l.flg_mei, l.localidade, l.uf, l.matricula_vendedor, l.bruto, v_imp, v_imp,
         case when l.situacao = 'paga' then now() end
    from _fpd_l l
    left join lateral (select v.id from public.vendas v where l.id_contrato is not null and btrim(v.nio_contrato) = l.id_contrato
                        order by v.criado_em desc limit 1) vc on true
    left join lateral (select v.id from public.vendas v where l.nr_ordem is not null and btrim(v.nio_pedido) = l.nr_ordem
                        order by v.criado_em desc limit 1) vp on true
  on conflict on constraint nio_fpd_faturas_fatura do update set
    id_contrato = excluded.id_contrato, nr_ordem = excluded.nr_ordem, venda_id = excluded.venda_id, venda_por = excluded.venda_por,
    nr_info_faturamento = excluded.nr_info_faturamento, indicador = excluded.indicador, tp_cliente = excluded.tp_cliente,
    mes_emissao = excluded.mes_emissao, dt_geracao = excluded.dt_geracao, ref_vencto = excluded.ref_vencto,
    dt_vencimento = excluded.dt_vencimento, mes_pgto = excluded.mes_pgto, dt_pagamento = excluded.dt_pagamento,
    dias_atraso = excluded.dias_atraso, status_fatura = excluded.status_fatura, situacao = excluded.situacao,
    situacao_mensal = excluded.situacao_mensal, flg_fpd = excluded.flg_fpd, faixa = excluded.faixa, dt_ativacao = excluded.dt_ativacao,
    forma_pgto = excluded.forma_pgto, segmento = excluded.segmento, flg_mei = excluded.flg_mei, localidade = excluded.localidade,
    uf = excluded.uf, matricula_vendedor = excluded.matricula_vendedor, bruto = excluded.bruto, importacao_id = excluded.importacao_id,
    paga_vista_em = coalesce(t.paga_vista_em, excluded.paga_vista_em), lido_em = now();

  select count(*) filter (where situacao = 'paga')::int, count(*) filter (where situacao = 'em_aberto')::int,
         count(*) filter (where venda_id is not null)::int,
         coalesce(jsonb_agg(distinct coalesce(nr_ordem, id_contrato)) filter (where venda_id is null), '[]'::jsonb)
    into n_pagas, n_abertas, n_casaram, v_sem
    from public.nio_fpd_faturas where importacao_id = v_imp;

  update public.importacoes
     set resumo = resumo || jsonb_build_object('novas', n_novas, 'atualizadas', n_atual, 'pagas', n_pagas, 'em_aberto', n_abertas,
                                               'casaram', n_casaram, 'sem_venda', v_sem, 'voltaram_a_abrir', n_reabriu)
   where id = v_imp;
  return jsonb_build_object('importacao_id', v_imp, 'linhas', n_linhas, 'novas', n_novas, 'atualizadas', n_atual, 'pagas', n_pagas,
                            'em_aberto', n_abertas, 'casaram', n_casaram, 'sem_venda', v_sem, 'voltaram_a_abrir', n_reabriu,
                            'conferencia', v_conf);
end $$;
-- Quem chama: admin/backoffice pela tela (Configurações › Importações, ainda não ligada) ou a chave de serviço (n8n).         -- CONFERIR (7)
revoke all on function public.fpd_importar(text, jsonb, jsonb, text) from public, anon;
grant execute on function public.fpd_importar(text, jsonb, jsonb, text) to authenticated, service_role;

-- 4. conferência diária: item "FPD do e-mail" (regra 20.5) ----------------------------------------------------------------
do $$
declare d text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  marca text := $m$'codigo', 'fpd_email'$m$;
  bloco text := $b$
  -- 0505 — FPD do e-mail (fatura paga e em aberto): fatura sem venda · resumo do arquivo que não bate · em aberto há mais de 15 dias
  -- (15 dias do vencimento = inadimplente para o M-10, pelo contrato; não estorna comissão — só pesa no indicador)
  select count(*)::int, string_agg(coalesce(nr_ordem, id_contrato), ', ' order by lido_em desc) filter (where rn <= 5) into n, ex
    from (select f.*, row_number() over (order by f.lido_em desc) rn from public.nio_fpd_faturas f
           where f.parceiro_id = p_parceiro and f.venda_id is null) x;
  select count(distinct venda_id)::int into v_tot from public.nio_fpd_faturas f
   where f.parceiro_id = p_parceiro and f.situacao = 'em_aberto' and coalesce(f.dias_atraso, 0) > 15 and f.venda_id is not null;
  select case when (i.resumo -> 'conferencia' ->> 'ok') = 'false' then 1 else 0 end into n2
    from public.importacoes i where i.tipo = 'fpd' and (i.resumo ->> 'normalizado') = 'true'
     and coalesce(i.resumo ->> 'parceiro_id', 'dharma') = p_parceiro order by i.criado_em desc limit 1;
  it := it || jsonb_build_object('codigo', 'fpd_email', 'nome', 'FPD do e-mail (fatura paga e em aberto)',
    'nivel', case when coalesce(n2, 0) > 0 or n > 0 or v_tot > 0 then 'atencao' else 'ok' end,
    'n', coalesce(n2, 0) + n + v_tot,
    'texto', coalesce(nullif(concat_ws(' · ',
               case when n2 is null then 'nenhum FPD do e-mail importado ainda' end,
               case when n2 = 1 then 'o resumo do último arquivo não bate com as faturas lidas' end,
               case when n > 0 then format('%s fatura(s) sem venda no NIOGEN: %s', n, left(ex, 120)) end,
               case when v_tot > 0 then format('%s venda(s) com fatura em aberto há mais de 15 dias (pesa no M-10)', v_tot) end), ''),
             'último FPD do e-mail confere: toda fatura tem venda e nenhuma em aberto passa de 15 dias'),
    'fazer', case when n2 = 1 then 'Avisar o Claude Code: o arquivo do FPD veio diferente do resumo (aba Planilha1).'
                  when n > 0 then 'Conferir o nº do pedido e do contrato na venda: a fatura é da Nio e não achou a venda.'
                  when v_tot > 0 then 'Ficha da venda: falar com o cliente sobre a fatura em aberto.' end);

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0505: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', bloco);
  execute d;
end $$;

commit;
