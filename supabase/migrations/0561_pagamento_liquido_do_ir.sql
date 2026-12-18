-- NIOGEN | supabase/migrations/0561_pagamento_liquido_do_ir.sql | 18/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 18/12: "o imposto de renda precisa ser deduzido" · "Nosso regime é lucro presumido" · "Publicar e reemitir".
-- A Nio retém 1,5 % de IR da comissão (código 8045; até R$ 10 é dispensado) e deposita o LÍQUIDO. Até aqui só o valor cheio batia.
--   1. config_regras.nfse.irrf_pct = 1.5 — o mesmo número da config do serviço niogen-nfse (servico.irrf_pct): mudou um, muda o outro.
--   2. _nfse_irrf(valor) e _ciclo_pago_bate(pago, valor): bate com o líquido ou com o cheio (a NF nº 2 foi registrada pelo cheio).
--   3. ciclo_pagamento_registrar, v_conciliacao_ciclos (irrf e liquido em cada pedido) e o item ciclo_nf_pagamento usam a regra.
-- A razão da comissão (comissao_lancamentos) segue pelo valor cheio: o IR retido é imposto da Dharma, não comissão a menos.
-- Regra 20: (1) e (2) sem estado novo · (3) só pela porta que já existe · (4) o valor segue do extrato · (5) item ciclo_nf_pagamento.
-- Regra 19: conta simples por pedido do extrato, sem impacto. Cenário: X280.
begin;

update public.config_regras set valor = valor || '{"irrf_pct": 1.5}'::jsonb where chave = 'nfse';

create or replace function public._nfse_irrf(p_valor numeric)
returns numeric language sql stable security definer set search_path = public as $$
  select case when x.ir > 10 then x.ir else 0::numeric end
    from (select round(coalesce(p_valor, 0) * coalesce((select (valor ->> 'irrf_pct')::numeric from public.config_regras where chave = 'nfse'), 0) / 100, 2) as ir) x;
$$;
revoke all on function public._nfse_irrf(numeric) from public, anon;
grant execute on function public._nfse_irrf(numeric) to authenticated, service_role;

create or replace function public._ciclo_pago_bate(p_pago numeric, p_valor numeric)
returns boolean language sql stable security definer set search_path = public as $$
  select round(coalesce(p_pago, 0), 2) in (round(coalesce(p_valor, 0), 2), round(coalesce(p_valor, 0) - public._nfse_irrf(p_valor), 2));
$$;
revoke all on function public._ciclo_pago_bate(numeric, numeric) from public, anon;
grant execute on function public._ciclo_pago_bate(numeric, numeric) to authenticated, service_role;

create or replace function public.ciclo_pagamento_registrar(p_documento text, p_item text, p_pago_em date, p_valor numeric)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  r   public.nio_ciclo_nf;
  ped numeric;
  n   int := 0;
begin
  if auth.role() is distinct from 'service_role' and coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice registram o pagamento.' using errcode = '42501';
  end if;
  select * into r from public.nio_ciclo_nf where documento_compras = btrim(p_documento) and item = coalesce(nullif(btrim(p_item), ''), '10') for update;
  if r.id is null or r.nf_numero is null then raise exception 'Registre a NF deste pedido antes do pagamento.'; end if;
  if p_pago_em is null or p_pago_em < r.nf_emitida_em or p_pago_em > (now() at time zone 'America/Sao_Paulo')::date then
    raise exception 'Data do pagamento tem de ser entre a emissão da NF e hoje.';
  end if;
  if coalesce(p_valor, 0) <= 0 then raise exception 'Informe o valor que caiu na conta.'; end if;
  update public.nio_ciclo_nf set pago_em = p_pago_em, pago_valor = round(p_valor, 2), pago_registrado_por = auth.uid(), pago_registrado_em = now()
   where id = r.id;
  -- pedido inteiro do ciclo pago → cada linha da Nio com venda vira 'pagamento' na razão (a trilha da venda chega a 'paga')
  if not exists (select 1 from public.nio_extrato_pedidos p
                  where p.ciclo = r.ciclo
                    and not exists (select 1 from public.nio_ciclo_nf x where x.documento_compras = p.documento_compras
                                       and x.item = coalesce(p.item, '10') and x.pago_em is not null)) then
    delete from public.comissao_lancamentos where origem = 'manual' and tipo = 'pagamento' and ciclo = r.ciclo;
    insert into public.comissao_lancamentos (venda_id, tipo, sub, valor, ciclo, data_ref, origem, chave_nio, criado_por)
    select l.venda_id, 'pagamento', l.tipo, l.valor, l.ciclo, p_pago_em, 'manual',
           jsonb_build_object('documento_compras', r.documento_compras, 'nf', r.nf_numero, 'linha', l.chave_nio ->> 'linha'), auth.uid()
      from public.comissao_lancamentos l
     where l.origem = 'extrato' and l.ciclo = r.ciclo and l.venda_id is not null;
    get diagnostics n = row_count;
  end if;
  select sum(valor) into ped from public.nio_extrato_pedidos where documento_compras = r.documento_compras and coalesce(item, '10') = r.item;
  return jsonb_build_object('ciclo', r.ciclo, 'valor_pedido', ped, 'pago', round(p_valor, 2), 'bate', public._ciclo_pago_bate(p_valor, ped),
                            'irrf', public._nfse_irrf(ped), 'liquido', round(coalesce(ped, 0) - public._nfse_irrf(ped), 2),
                            'lancamentos', n);
end;
$$;

create or replace view public.v_conciliacao_ciclos with (security_invoker = true) as
with p as (
  select p.*, coalesce(p.item, '10') as it, f.nf_numero, f.nf_emitida_em, f.nf_enviada_em, f.pago_em, f.pago_valor
    from public.nio_extrato_pedidos p
    left join public.nio_ciclo_nf f on f.documento_compras = p.documento_compras and f.item = coalesce(p.item, '10') and f.parceiro_id = p.parceiro_id
)
select p.ciclo, max(p.ciclo_nio) as ciclo_nio,
       string_agg(distinct p.documento_compras, ', ')                      as documento_compras,
       sum(p.valor)                                                         as valor_pedido,
       max(coalesce(p.status_ajustado, p.status))                           as status_pedido,
       coalesce(max(p.previsao_pg), public._dias_uteis_somar(max(p.nf_enviada_em), 10)) as previsao_pg,
       case when bool_and(p.pago_em is not null) then max(p.pago_em) else max(p.dt_compensacao) end as dt_compensacao,
       coalesce(string_agg(distinct p.nf_numero, ', '), string_agg(distinct p.numero_nf, ', ')) as numero_nf,
       (select sum(l.valor) from public.comissao_lancamentos l where l.origem = 'extrato' and l.ciclo = p.ciclo) as soma_linhas,
       max(i.criado_em)                                                     as importado_em,
       max(i.arquivo_nome)                                                  as arquivo,
       max(p.nf_emitida_em)                                                 as nf_emitida_em,
       max(p.nf_enviada_em)                                                 as nf_enviada_em,
       sum(p.pago_valor)                                                    as pago_valor,
       jsonb_agg(jsonb_build_object('documento_compras', p.documento_compras, 'item', p.it, 'valor', p.valor, 'irrf', public._nfse_irrf(p.valor),
                                    'liquido', round(p.valor - public._nfse_irrf(p.valor), 2), 'nf_numero', p.nf_numero,
                                    'nf_emitida_em', p.nf_emitida_em, 'nf_enviada_em', p.nf_enviada_em, 'pago_em', p.pago_em,
                                    'pago_valor', p.pago_valor, 'previsao_pg', public._dias_uteis_somar(p.nf_enviada_em, 10))
                 order by p.documento_compras, p.it)                        as pedidos
  from p
  left join public.importacoes i on i.id = p.importacao_id
 group by p.ciclo;

do $m$
declare
  d text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  pad text := 'round\(f\.pago_valor, 2\) <> round\((\(select sum\(p\.valor\).*?= f\.item\)), 2\)';
begin
  if regexp_count(d, pad) <> 1 then raise exception '0561: trecho do pagamento não achado em conferencia_itens'; end if;
  execute regexp_replace(d, pad, 'not public._ciclo_pago_bate(f.pago_valor, \1)');
end $m$;

commit;
