-- NIOGEN | supabase/migrations/0550_parceiro_liberar_pelo_extrato.sql | 16/12/2026 — Claude Code (Opus 5.5)
-- Pedido de 16/12: liberar o pagamento dos parceiros PAP das vendas que vieram no extrato da Nio.
-- O que muda:
--   1. parceiro_pagamentos ganha liberado_em, liberado_por e liberado_ciclo (a quinzena do extrato em que a venda veio).
--   2. v_parceiro_extrato: cada lançamento de parceiro ligado a uma venda × o extrato, com a situação. É a regra única, lida pela
--      Conciliação, por Pagamentos a parceiros, pelas funções abaixo e pela conferência.
--   3. parceiro_liberar(vendas) e parceiro_liberar_desfazer(vendas): só admin. Libera a venda inteira (comissão, boas-vindas e
--      abatimento da largada andam juntos, como no pagamento).
--   4. Conferência diária: venda de parceiro que veio no extrato e não foi liberada; liberada que saiu do extrato.
-- O que NÃO muda: liberar não paga (o pagamento continua em parceiro_pagar, com comprovante); a data limite segue a do calendário;
-- pagar antes do extrato continua possível (0533).
-- Regra 20: (1) etapa, vez e prazo do lead não mudam; (2) o que veio e não foi liberado vira alerta, e o liberado segue com a data
-- limite de antes; (3) só por função, com autor, dia e evento na venda; (4) "veio no extrato" = os lançamentos do extrato;
-- (5) item parceiro_liberar. Regra 15: nada fixo. Regra 19: view lida só nas duas telas de dinheiro.
-- Cenário: X269.
begin;
set local lock_timeout = '8s';

alter table public.parceiro_pagamentos
  add column if not exists liberado_em timestamptz,
  add column if not exists liberado_por uuid references public.usuarios(id),
  add column if not exists liberado_ciclo text;
comment on column public.parceiro_pagamentos.liberado_em is '0550: o admin liberou o pagamento (a venda veio no extrato da Nio). Não é o pagamento: ver status/pago_em.';

-- ───────────────────────── 1. lançamento × extrato ─────────────────────────
create or replace view public.v_parceiro_extrato with (security_invoker = true) as
with ext as (
  select c.venda_id,
         min(c.ciclo) filter (where c.tipo = 'extrato_comissao') as ciclo,   -- a quinzena em que a comissão veio
         sum(c.valor) as liquido                                             -- tudo o que a Nio pagou e tirou desta venda
    from public.comissao_lancamentos c
   where c.origem = 'extrato' and c.venda_id is not null
   group by c.venda_id
)
select g.id as pagamento_id, g.parceiro_id, p.nome as parceiro_nome, g.venda_id, v.lead_numero, v.cliente_nome, v.instalado_em,
       g.tipo, g.valor, g.vence_em, g.status, g.pago_em, g.liberado_em, g.liberado_ciclo,
       e.ciclo as extrato_ciclo, e.liquido as nio_pagou,
       case
         when g.status = 'pago' then 'pago'
         when v.nio_venda_valida is false or public.osab_cancelada(v.nio_situacao) then 'cancelada_na_nio'
         when e.ciclo is null then case when g.liberado_em is null then 'nao_veio' else 'saiu_do_extrato' end
         when e.liquido <= 0 then 'estornada'
         when g.liberado_em is not null then 'liberado'
         else 'a_liberar'
       end as situacao
  from public.parceiro_pagamentos g
  join public.parceiros p on p.id = g.parceiro_id
  join public.vendas v on v.id = g.venda_id
  left join ext e on e.venda_id = g.venda_id
 where g.status <> 'cancelado';
comment on view public.v_parceiro_extrato is
  '0550: lançamento de parceiro × extrato da Nio. situacao: a_liberar · liberado · pago · nao_veio · estornada · cancelada_na_nio · saiu_do_extrato.';
revoke all on public.v_parceiro_extrato from public, anon;
grant select on public.v_parceiro_extrato to authenticated;

-- ───────────────────────── 2. liberar e desfazer ─────────────────────────
create or replace function public.parceiro_liberar(p_vendas uuid[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  ids   uuid[];
  ruim  text;
  n     int;
  total numeric;
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'Só o admin libera pagamento de parceiro.' using errcode = '42501';
  end if;
  select array_agg(distinct x) into ids from unnest(p_vendas) x where x is not null;
  if coalesce(cardinality(ids), 0) = 0 then
    raise exception 'Escolha ao menos uma venda para liberar.' using errcode = 'P0001';
  end if;
  perform 1 from public.parceiro_pagamentos where venda_id = any(ids) order by id for update;

  -- toda venda pedida precisa ter o que liberar e nada fora do lugar
  select string_agg(coalesce('L-' || v.lead_numero::text, 'venda sem número'), ', ') into ruim
    from unnest(ids) x left join public.vendas v on v.id = x
   where not exists (select 1 from public.v_parceiro_extrato e where e.venda_id = x and e.situacao = 'a_liberar')
      or exists (select 1 from public.v_parceiro_extrato e where e.venda_id = x and e.situacao not in ('a_liberar', 'liberado', 'pago'));
  if ruim is not null then
    raise exception 'Não dá para liberar (não veio no extrato, já foi liberada ou a Nio cancelou): %. Atualize a tela.', ruim using errcode = 'P0001';
  end if;

  with lib as (
    update public.parceiro_pagamentos g
       set liberado_em = now(), liberado_por = auth.uid(), liberado_ciclo = e.extrato_ciclo
      from public.v_parceiro_extrato e
     where e.pagamento_id = g.id and e.situacao = 'a_liberar' and g.venda_id = any(ids)
    returning g.venda_id, g.parceiro_id, g.valor, g.liberado_ciclo
  ), ev as (
    insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
    select venda_id, 'parceiro_liberado', jsonb_build_object('liberado', true, 'parceiro_id', parceiro_id, 'valor', sum(valor), 'ciclo', liberado_ciclo), auth.uid()
      from lib group by venda_id, parceiro_id, liberado_ciclo
  )
  select count(*), coalesce(sum(valor), 0) into n, total from lib;
  return jsonb_build_object('vendas', cardinality(ids), 'lancamentos', n, 'total', total);
end;
$$;
comment on function public.parceiro_liberar(uuid[]) is '0550: libera o pagamento do parceiro nas vendas que vieram no extrato da Nio. Só admin. Não paga.';
revoke execute on function public.parceiro_liberar(uuid[]) from public, anon;
grant execute on function public.parceiro_liberar(uuid[]) to authenticated;

create or replace function public.parceiro_liberar_desfazer(p_vendas uuid[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  n int;
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'Só o admin desfaz a liberação.' using errcode = '42501';
  end if;
  with des as (
    update public.parceiro_pagamentos g
       set liberado_em = null, liberado_por = null, liberado_ciclo = null
     where g.venda_id = any(p_vendas) and g.status = 'previsto' and g.liberado_em is not null
    returning g.venda_id, g.parceiro_id, g.valor
  ), ev as (
    insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
    select venda_id, 'parceiro_liberado', jsonb_build_object('liberado', false, 'parceiro_id', parceiro_id, 'valor', sum(valor)), auth.uid()
      from des group by venda_id, parceiro_id
  )
  select count(*) into n from des;
  if n = 0 then
    raise exception 'Nada a desfazer: o pagamento não está liberado ou já foi feito.' using errcode = 'P0001';
  end if;
  return jsonb_build_object('lancamentos', n);
end;
$$;
comment on function public.parceiro_liberar_desfazer(uuid[]) is '0550: desfaz a liberação do que ainda não foi pago. Só admin.';
revoke execute on function public.parceiro_liberar_desfazer(uuid[]) from public, anon;
grant execute on function public.parceiro_liberar_desfazer(uuid[]) to authenticated;

-- ───────────────────────── 3. conferência diária ─────────────────────────
do $do$
declare
  d     text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  fim   constant text := E'return it;\\s*end;\\s*\\$function\\$\\s*$';
  novo  constant text := $novo$-- 0550 — parceiro PAP × extrato: veio e não foi liberado; liberado que o extrato não sustenta mais
  select count(distinct e.venda_id), concat_ws(' · ',
           nullif(count(distinct e.venda_id) filter (where e.situacao = 'a_liberar'), 0)::text || ' venda(s) no extrato sem liberar',
           nullif(count(distinct e.venda_id) filter (where e.situacao <> 'a_liberar'), 0)::text || ' liberada(s) que a Nio cancelou, estornou ou tirou do extrato') into n, ex
    from public.v_parceiro_extrato e
   where e.situacao = 'a_liberar' or (e.liberado_em is not null and e.situacao in ('saiu_do_extrato', 'estornada', 'cancelada_na_nio'));
  it := it || jsonb_build_object('codigo', 'parceiro_liberar', 'nome', 'Parceiro PAP: extrato × liberação do pagamento',
    'nivel', case when n = 0 then 'ok' else 'atencao' end, 'n', n,
    'texto', case when n = 0 then 'toda venda de parceiro que veio no extrato está liberada ou paga' else ex end,
    'fazer', case when n = 0 then null else 'Conciliação › Parceiros PAP: liberar o que veio. Liberada e cancelada: desfazer a liberação antes de pagar.' end);

  return it;
end;
$function$
$novo$;
begin
  if position('''parceiro_liberar''' in d) > 0 then return; end if;
  if d !~ fim then
    raise exception '0550: conferencia_itens mudou — o "return it;" final não foi achado';
  end if;
  execute left(d, length(d) - length(substring(d from fim))) || novo;
  if position('''parceiro_liberar''' in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0550: o item não entrou na conferencia_itens';
  end if;
end;
$do$;

commit;
