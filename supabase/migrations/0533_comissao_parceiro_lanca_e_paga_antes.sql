-- NIOGEN | supabase/migrations/0533_comissao_parceiro_lanca_e_paga_antes.sql | 13/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 13/12: "já tem pagamentos para realizar e não está aparecendo" · "Devo ter a opção de pagar antes, caso queira, mas as
-- previsões seguem as que estão definidas, como data limite".
-- Causa: o lançamento da comissão exigia nio_venda_valida = true. Esse campo só vem no OSAB do e-mail; o OSAB do painel (o único que
-- roda hoje) não o traz (0168 já tratou isso no aplicar_osab, mas não no programa de parceiros). Nenhuma instalada tinha o campo:
-- nenhuma comissão nascia e o Pocket não mostrava a venda como confirmada.
-- O que muda:
--   1. "Instalação confirmada" do parceiro = status 3/4/5 + Nio "Concluído" + instalado_em, e a Nio NÃO marcou como inválida.
--      Inválida (false) continua sem pagar; vazio (painel) paga. A marcação manual de "Instalado" continua sem pagar (falta o
--      "Concluído" da Nio). Vale em: gatilho, lançamento, Pocket, resumo do canal, lista de parceiros e indicadores.
--   2. parceiro_pagar(ids, comprovante): a porta única para marcar pago. Só admin. Aceita pagar ANTES da data limite e também o que
--      ainda não tem data (ciclo fora do calendário: a data limite vira o dia do pagamento). As datas previstas não mudam.
--   3. Dois itens na conferência diária: venda de parceiro instalada sem comissão lançada; pagamento que pede atenção (data limite
--      vencida, sem data limite, ou venda que a Nio cancelou/invalidou depois de lançada).
--   4. Carga: lança as instaladas confirmadas que ficaram para trás (idempotente).
-- Regra 20: (1) etapa, vez e prazo do lead não mudam; (2) pagamento tem data limite e, vencida ou ausente, vira alerta; (3) pago só pela
-- função, com autor (pago_por) e comprovante; (4) instalação = a Nio; (5) os dois itens acima. Ouro 10: nenhum evento na porta.
-- Regra 15: regras em config/calendário, nada fixo. Regra 19: nenhuma view de tela da Live tocada; v_parceiro_indicadores só troca a condição.
-- Medir em 7 dias: instaladas de parceiro × comissões lançadas (tem de bater todo dia).
-- Cenário: X254.
begin;
set local lock_timeout = '8s';

-- ───────────────────────── 1. instalação confirmada sem exigir o campo que o painel não traz ─────────────────────────
do $do$
declare
  f   text;
  d   text;
  de  constant text := 'nio_venda_valida is true';
  pra constant text := 'nio_venda_valida is distinct from false';
begin
  foreach f in array array['vendas_lanca_parceiro()', 'parceiro_lancar_instalacao(uuid)', 'parceiro_minhas_vendas()',
                           'parceiro_canal_resumo()', 'parceiro_lista_admin()'] loop
    d := pg_get_functiondef(('public.' || f)::regprocedure);
    if (length(d) - length(replace(d, de, ''))) / length(de) <> 1 then
      raise exception '0533: % mudou — a condição da venda válida não foi achada uma vez só', f;
    end if;
    execute replace(d, de, pra);
  end loop;

  d := pg_get_viewdef('public.v_parceiro_indicadores'::regclass);
  if (length(d) - length(replace(d, 'v.nio_venda_valida IS TRUE', ''))) / length('v.nio_venda_valida IS TRUE') <> 2 then
    raise exception '0533: v_parceiro_indicadores mudou — a condição não foi achada duas vezes';
  end if;
  execute 'create or replace view public.v_parceiro_indicadores with (security_invoker = true) as '
       || replace(d, 'v.nio_venda_valida IS TRUE', 'v.nio_venda_valida IS DISTINCT FROM false');
end;
$do$;

-- ───────────────────────── 2. marcar pago: uma porta, antes ou na data limite ─────────────────────────
create or replace function public.parceiro_pagar(p_ids bigint[], p_comprovante text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  hoje   date := (now() at time zone 'America/Sao_Paulo')::date;
  ids    bigint[];
  n      int;
  n_prev int;
  n_parc int;
  quem   uuid;
  total  numeric;
  antes  int;
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'Só o admin marca pagamento de parceiro.' using errcode = '42501';
  end if;
  select array_agg(distinct x) into ids from unnest(p_ids) x where x is not null;
  if coalesce(cardinality(ids), 0) = 0 then
    raise exception 'Escolha ao menos um lançamento para pagar.' using errcode = 'P0001';
  end if;
  perform 1 from public.parceiro_pagamentos where id = any(ids) order by id for update;
  select count(*), count(*) filter (where status = 'previsto'), count(distinct parceiro_id), (array_agg(parceiro_id))[1], sum(valor),
         count(*) filter (where vence_em is null or vence_em > hoje)
    into n, n_prev, n_parc, quem, total, antes
    from public.parceiro_pagamentos where id = any(ids);
  if n <> cardinality(ids) or n_prev <> n then
    raise exception 'Algum lançamento já foi pago ou cancelado. Atualize a tela.' using errcode = 'P0001';
  end if;
  if n_parc <> 1 then
    raise exception 'Pague um parceiro de cada vez (um Pix, um comprovante).' using errcode = 'P0001';
  end if;
  -- o abatimento da largada anda junto com a comissão da mesma venda: pagar só a comissão pagaria a mais
  if exists (select 1 from public.parceiro_pagamentos c
               join public.parceiro_pagamentos a on a.venda_id = c.venda_id and a.tipo = 'largada_abatimento' and a.status = 'previsto'
              where c.id = any(ids) and c.tipo = 'comissao' and a.id <> all(ids)) then
    raise exception 'Inclua o abatimento da largada da mesma venda.' using errcode = 'P0001';
  end if;
  if total > 0 and coalesce(btrim(p_comprovante), '') = '' then
    raise exception 'Anexe o comprovante do Pix antes de marcar como pago.' using errcode = 'P0001';
  end if;
  if coalesce(btrim(p_comprovante), '') <> '' and p_comprovante not like quem::text || '/%' then
    raise exception 'O comprovante não é deste parceiro.' using errcode = 'P0001';
  end if;

  -- o gatilho parceiro_pagamentos_antes confere o titular do Pix e carimba quem e quando
  update public.parceiro_pagamentos
     set status = 'pago',
         comprovante_path = nullif(btrim(p_comprovante), ''),
         competencia = case when vence_em is null and tipo <> 'premio_degrau' then date_trunc('month', hoje)::date else competencia end,
         vence_em = coalesce(vence_em, hoje)
   where id = any(ids);

  return jsonb_build_object('pagos', n, 'total', total, 'antes_da_data', antes, 'parceiro_id', quem);
end;
$$;
comment on function public.parceiro_pagar(bigint[], text) is
  '0533: marca pago (um parceiro, um comprovante). Pode ser antes da data limite (vence_em) ou sem data. Só admin.';
revoke execute on function public.parceiro_pagar(bigint[], text) from public, anon;
grant execute on function public.parceiro_pagar(bigint[], text) to authenticated;

comment on column public.parceiro_pagamentos.vence_em is
  'Data LIMITE para pagar o parceiro (parceiro_calendario). O admin pode pagar antes (0533). NULL = ciclo ainda não cadastrado.';

-- ───────────────────────── 3. conferência diária ─────────────────────────
do $do$
declare
  d     text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  fim   constant text := E'return it;\\s*end;\\s*\\$function\\$\\s*$';
  novo  constant text := $novo$-- 0533 — parceiro PAP: instalada pela Nio sem comissão lançada
  select count(*), string_agg(coalesce('L-' || v.lead_numero::text, 'venda sem número'), ', ' order by v.instalado_em) into n, ex
    from public.vendas v
   where v.parceiro_id is not null and not v.parceiro_indevida
     and v.status in ('3_instalado', '4_ativo_provisorio', '5_comissao_firme')
     and v.nio_situacao = 'Concluído' and v.nio_venda_valida is distinct from false and v.instalado_em is not null
     and not exists (select 1 from public.parceiro_pagamentos g where g.venda_id = v.id and g.tipo = 'comissao');
  it := it || jsonb_build_object('codigo', 'parceiro_sem_comissao', 'nome', 'Parceiro PAP: instalada sem comissão lançada',
    'nivel', case when n = 0 then 'ok' else 'atencao' end, 'n', n,
    'texto', case when n = 0 then 'toda venda de parceiro instalada tem a comissão lançada'
                  else format('%s venda(s) de parceiro instalada(s) sem comissão lançada: %s', n, left(ex, 160)) end,
    'fazer', case when n = 0 then null else 'Conferir o valor do plano em Parceiros PAP › Comissão e, na ficha da venda, Gerar lançamentos.' end);

  -- 0533 — pagamento de parceiro: data limite vencida, sem data limite, ou venda que a Nio cancelou/invalidou depois de lançada
  select count(*), concat_ws(' · ',
           nullif(count(*) filter (where g.vence_em < (now() at time zone 'America/Sao_Paulo')::date), 0)::text || ' com a data limite vencida',
           nullif(count(*) filter (where g.vence_em is null), 0)::text || ' sem data limite (ciclo fora do calendário)',
           nullif(count(*) filter (where v.nio_venda_valida is false or public.osab_cancelada(v.nio_situacao)), 0)::text || ' de venda que a Nio cancelou ou invalidou') into n, ex
    from public.parceiro_pagamentos g
    left join public.vendas v on v.id = g.venda_id
   where g.status = 'previsto'
     and (g.vence_em is null or g.vence_em < (now() at time zone 'America/Sao_Paulo')::date
          or v.nio_venda_valida is false or public.osab_cancelada(v.nio_situacao));
  it := it || jsonb_build_object('codigo', 'parceiro_pagamento', 'nome', 'Parceiro PAP: pagamentos que pedem atenção',
    'nivel', case when n = 0 then 'ok' else 'atencao' end, 'n', n,
    'texto', case when n = 0 then 'nenhum pagamento de parceiro vencido ou sem data limite' else ex end,
    'fazer', case when n = 0 then null else 'Pagamentos a parceiros: pagar o vencido. Sem data: cadastrar o ciclo em Configurações › Programa Parceiro. Cancelada: o Ricardo decide antes de pagar.' end);

  return it;
end;
$function$
$novo$;
begin
  if d !~ fim then
    raise exception '0533: conferencia_itens mudou — o "return it;" final não foi achado';
  end if;
  -- posição do último "return it;" (sem regexp_replace: o texto novo tem barras e cifrões)
  execute left(d, length(d) - length(substring(d from fim))) || novo;
  if position('parceiro_pagamento''' in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0533: os itens do parceiro não entraram na conferencia_itens';
  end if;
end;
$do$;

-- ───────────────────────── 4. o que ficou para trás ─────────────────────────
do $do$
declare
  r record;
  j jsonb;
begin
  for r in select id from public.vendas
            where parceiro_id is not null and not parceiro_indevida and instalado_em is not null
              and status in ('3_instalado', '4_ativo_provisorio', '5_comissao_firme')
              and nio_situacao = 'Concluído' and nio_venda_valida is distinct from false
            order by instalado_em loop
    j := public.parceiro_lancar_instalacao(r.id);
    raise notice '0533: % → %', r.id, j;
  end loop;
end;
$do$;

commit;
