-- NIOGEN | supabase/migrations/0549_conciliacao_fecha.sql | 16/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 15/12 (extrato 1QDEZ26): "Quero debater com você todos os casos e ajustar o melhor processo para a conciliação bater."
-- Casos reais e decisões: registro da semana S51 (fora do repositório).
--
-- O que muda:
--   1. OSAB corrige sozinho MEI ↔ NMEI da venda de empresa (evento osab_corrigiu, campo segmento): vale bônus de R$ 150.
--   2. OSAB com plano diferente do da venda vira divergência "plano" (osab_conciliacao); não troca sozinho. venda_plano_da_nio() é o
--      botão que aceita: plano e segmento da Nio, com evento.
--   3. venda_adicional_definir(): inclui ou tira um adicional (telefone fixo) da venda, com evento. A OSAB não mostra o fixo; o extrato sim.
--   4. v_conciliacao: o previsto vai para a quinzena em que a Nio pagou. Instalada no dia do arquivo da Nio ou depois (arquivo saiu
--      antes de a quinzena acabar) é esperada na quinzena seguinte. Se o extrato dela vier sem a venda, vira "Falta" de novo.
--      Com o arquivo saindo depois do fim da quinzena, como é o correto, a exceção nunca dispara.
--      Colunas novas no fim: ciclo_ativacao, plano_nio (nome, só se difere), adicionais_nio (só os que faltam na venda).
-- Regra 20: (1) sem situação de lead nova; (2) divergência some quando bate, com o aceite ou com o Ciente; a venda empurrada cai na
-- quinzena seguinte, que cobra; (3) só por função, com autor e evento; (4) plano e perfil → OSAB, dinheiro → extrato; (5) itens
-- osab_conciliacao e conciliacao_extrato da conferência já leem essas tabelas e a view. Cenário X268.
begin;

-- ── 1. a oferta da Nio → o plano do NIOGEN ──
-- BL_800MB_VAR_AQ_OUT26_70_10GB_PL30 → varejo, 800, R$ 70. Oferta desconhecida → null (não vira divergência).
create or replace function public._plano_da_oferta(p_oferta text) returns bigint
language sql stable security definer set search_path to 'public' as $f$
  select p.id
    from regexp_match(coalesce(p_oferta, ''), '^BL_(\d+)(MB|GB)_(VAR|PME)_AQ_[A-Z]{3}\d{2}_(?:MESH_)?(\d+)_') m
    join public.config_planos p
      on p.portfolio = case m[3] when 'VAR' then 'varejo' else 'empresas' end
     and p.velocidade_mb = m[1]::int * case m[2] when 'GB' then 1000 else 1 end
     and p.preco = m[4]::numeric
   where p.ativo
   order by p.taxa_a_vista, p.vigencia_inicio desc, p.id
   limit 1
$f$;
comment on function public._plano_da_oferta(text) is '0549: oferta/campanha da Nio (OSAB, extrato) → config_planos.id por portfólio, velocidade e preço';

-- o plano da Nio, se for outro (sem fidelidade × com fidelidade têm a mesma oferta: não é diferença)
create or replace function public._plano_nio_difere(p_plano bigint, p_oferta text) returns bigint
language sql stable security definer set search_path to 'public' as $f$
  select n.id
    from public.config_planos n
    left join public.config_planos v on v.id = p_plano
   where n.id = public._plano_da_oferta(p_oferta)
     and (v.id is null or (v.portfolio, v.velocidade_mb, v.preco) is distinct from (n.portfolio, n.velocidade_mb, n.preco))
$f$;
create or replace function public._plano_nome(p_plano bigint) returns text
language sql stable security definer set search_path to 'public' as $f$
  select coalesce(p.nome_curto, p.nome) from public.config_planos p where p.id = p_plano
$f$;
revoke all on function public._plano_da_oferta(text) from public, anon;
revoke all on function public._plano_nio_difere(bigint, text) from public, anon;
revoke all on function public._plano_nome(bigint) from public, anon;
grant execute on function public._plano_da_oferta(text) to authenticated, service_role;
grant execute on function public._plano_nio_difere(bigint, text) to authenticated, service_role;
grant execute on function public._plano_nome(bigint) to authenticated, service_role;

-- ── 2. MEI ↔ NMEI: a Nio vence ──
create or replace function public._osab_segmento(p_venda uuid, p_flg text, p_pedido text, p_importacao uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare de text;
begin
  if coalesce(p_flg, '') not in ('MEI', 'NMEI') then return null; end if;
  select v.segmento into de from public.vendas v join public.config_planos p on p.id = v.plano_id
   where v.id = p_venda and p.portfolio = 'empresas' and v.segmento is distinct from p_flg
     and v.status in ('1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio');
  if not found then return null; end if;
  update public.vendas set segmento = p_flg where id = p_venda;
  insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
  values (p_venda, 'osab_corrigiu', jsonb_build_object('campo', 'segmento', 'de', de, 'para', p_flg, 'pedido', p_pedido,
          'importacao_id', p_importacao), auth.uid());
  return jsonb_build_object('pedido', p_pedido, 'venda_id', p_venda, 'campo', 'segmento', 'de', de, 'para', p_flg);
end $f$;
comment on function public._osab_segmento(uuid, text, text, uuid) is '0549: MEI/NMEI do OSAB corrige a venda de empresa (o bônus depende disso), com evento';
revoke all on function public._osab_segmento(uuid, text, text, uuid) from public, anon, authenticated;
grant execute on function public._osab_segmento(uuid, text, text, uuid) to service_role;

alter table public.osab_conciliacao drop constraint if exists osab_conciliacao_tipo_check;
alter table public.osab_conciliacao add constraint osab_conciliacao_tipo_check
  check (tipo in ('sem_venda', 'fora_da_osab', 'data_venda', 'pagamento', 'plano'));

create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> 1 then
    raise exception '0549: % mudou — o trecho "%" não foi achado uma vez só', p_fn, left(p_velho, 80);
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0549: o remendo não entrou em %', p_fn; end if;
end $r$;

select pg_temp._remendar('public.aplicar_osab(uuid)'::regprocedure, '_osab_segmento(',
$v$    -- Status: só avança. Concluído/válida leva 2 → 3 → 4; cancelamento leva 1–2 → saída.$v$,
$v$    -- 0549: MEI/NMEI da Nio vence o da venda de empresa
    v_conc := public._osab_segmento(r.venda_id, r.flg_mei, r.pedido, p_importacao_id);
    if v_conc is not null then n_forma := n_forma + 1; l_forma := l_forma || v_conc; end if;

    -- Status: só avança. Concluído/válida leva 2 → 3 → 4; cancelamento leva 1–2 → saída.$v$);

select pg_temp._remendar('public._osab_conciliar(uuid)'::regprocedure, '_plano_nio_difere(',
$v$     and v.status in ('1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio');$v$,
$v$     and v.status in ('1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio')
  union all
  -- 0549: o plano do pedido na Nio é outro (muda a comissão e a fatura do cliente)
  select 'plano', o.pedido, v.id,
         format('L-%s está como %s e o pedido %s na Nio é %s — se a Nio está certa, "Usar o plano da Nio"; se não, conferir no portal',
                v.lead_numero, coalesce(public._plano_nome(v.plano_id), 'sem plano'), o.pedido, public._plano_nome(public._plano_nio_difere(v.plano_id, o.campanha))),
         jsonb_build_object('campanha', o.campanha, 'plano_id', public._plano_nio_difere(v.plano_id, o.campanha)),
         jsonb_build_object('plano_id', v.plano_id, 'segmento', v.segmento)
    from public.nio_osab o
    join public.vendas v on v.nio_pedido = o.pedido
   where o.importacao_id = p_importacao_id and not public.osab_cancelada(o.situacao)
     and v.status in ('1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio', '5_comissao_firme')
     and public._plano_nio_difere(v.plano_id, o.campanha) is not null;$v$);

-- ── 3. aceitar o plano da Nio ──
create or replace function public.venda_plano_da_nio(p_venda uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare
  v      public.vendas;
  oferta text;
  flg    text;
  novo   bigint;
  port   text;
  seg    text;
begin
  if auth.role() is distinct from 'service_role' and coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice troca o plano pelo da Nio.' using errcode = '42501';
  end if;
  select * into v from public.vendas where id = p_venda for update;
  if not found then raise exception 'Venda não encontrada.' using errcode = 'P0001'; end if;
  select o.campanha, o.flg_mei into oferta, flg from public.nio_osab o where o.pedido = v.nio_pedido limit 1;
  if public._plano_da_oferta(oferta) is null then   -- fora do OSAB de agora: a oferta do extrato
    select l.chave_nio ->> 'oferta' into oferta from public.comissao_lancamentos l
     where l.venda_id = v.id and l.origem = 'extrato' and public._plano_da_oferta(l.chave_nio ->> 'oferta') is not null
     order by l.ciclo desc limit 1;
  end if;
  if public._plano_da_oferta(oferta) is null then
    raise exception 'A Nio ainda não mostra o plano deste pedido.' using errcode = 'P0001';
  end if;
  novo := public._plano_nio_difere(v.plano_id, oferta);
  if novo is null then return jsonb_build_object('ok', true, 'mudou', false, 'resumo', 'O plano já é o da Nio'); end if;
  select p.portfolio into port from public.config_planos p where p.id = novo;
  seg := case when port = 'varejo' then 'PF'
              when flg in ('MEI', 'NMEI') then flg
              when v.segmento in ('MEI', 'NMEI') then v.segmento
              else 'NMEI' end;
  update public.vendas set plano_id = novo, segmento = seg where id = v.id;
  insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
  values (v.id, 'plano_trocado', jsonb_build_object('antes', coalesce(public._plano_nome(v.plano_id), '—'), 'depois', public._plano_nome(novo),
          'motivo', 'plano do pedido na Nio', 'oferta', oferta, 'segmento_antes', v.segmento, 'segmento', seg), auth.uid());
  update public.osab_conciliacao set resolvida_em = now() where tipo = 'plano' and venda_id = v.id and resolvida_em is null;
  return jsonb_build_object('ok', true, 'mudou', true, 'resumo', format('Plano: %s → %s', coalesce(public._plano_nome(v.plano_id), '—'), public._plano_nome(novo)));
end $f$;
comment on function public.venda_plano_da_nio(uuid) is '0549: botão "Usar o plano da Nio" — plano e segmento do pedido (OSAB ou extrato), com evento';
revoke all on function public.venda_plano_da_nio(uuid) from public, anon;
grant execute on function public.venda_plano_da_nio(uuid) to authenticated, service_role;

-- ── 4. adicional da venda (telefone fixo) ──
alter table public.config_adicionais add column if not exists nio_produto text;
comment on column public.config_adicionais.nio_produto is '0549: PRODUTO do extrato da Nio (família SVA) deste adicional; vazio = ainda não visto num extrato';
update public.config_adicionais set nio_produto = 'Fixo Nova Fibra' where codigo = 'FIXO' and nio_produto is null;

create or replace function public.venda_adicional_definir(p_venda uuid, p_codigo text, p_qtd int default 1)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare
  a    public.config_adicionais;
  tem  int;
begin
  if auth.role() is distinct from 'service_role' and coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice muda os adicionais da venda.' using errcode = '42501';
  end if;
  select * into a from public.config_adicionais where codigo = p_codigo;
  if not found then raise exception 'Adicional "%" não existe.', p_codigo using errcode = 'P0001'; end if;
  perform 1 from public.vendas where id = p_venda for update;
  if not found then raise exception 'Venda não encontrada.' using errcode = 'P0001'; end if;
  select x.qtd into tem from public.venda_adicionais x where x.venda_id = p_venda and x.adicional_id = a.id;
  if coalesce(tem, 0) = greatest(coalesce(p_qtd, 0), 0) then
    return jsonb_build_object('ok', true, 'mudou', false, 'resumo', 'Nada a mudar');
  end if;
  if coalesce(p_qtd, 0) <= 0 then
    delete from public.venda_adicionais where venda_id = p_venda and adicional_id = a.id;
  else
    insert into public.venda_adicionais (venda_id, adicional_id, qtd) values (p_venda, a.id, p_qtd)
    on conflict (venda_id, adicional_id) do update set qtd = excluded.qtd;
  end if;
  insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
  values (p_venda, 'adicional_mudou', jsonb_build_object('adicional', a.nome, 'codigo', a.codigo, 'de', coalesce(tem, 0), 'para', greatest(coalesce(p_qtd, 0), 0)), auth.uid());
  return jsonb_build_object('ok', true, 'mudou', true, 'resumo', case when coalesce(p_qtd, 0) <= 0 then a.nome || ' retirado' else a.nome || ' incluído' end);
end $f$;
comment on function public.venda_adicional_definir(uuid, text, int) is '0549: inclui (qtd) ou tira (0) um adicional da venda, com evento; a comissão recalcula sozinha';
revoke all on function public.venda_adicional_definir(uuid, text, int) from public, anon;
grant execute on function public.venda_adicional_definir(uuid, text, int) to authenticated, service_role;

-- ── 5. a quinzena certa ──
create or replace function public._ciclo_seguinte(p_ciclo text) returns text language sql immutable as $f$
  select case when right(p_ciclo, 2) = '1Q' then left(p_ciclo, 8) || '2Q'
              else to_char((left(p_ciclo, 7) || '-01')::date + interval '1 month', 'YYYY-MM-') || '1Q' end
$f$;
-- o dia do arquivo da Nio está no nome (…_15122026_V0…); sem ele, o dia em que foi importado
create or replace function public._extrato_dia(p_arquivo text, p_importado timestamptz) returns date language plpgsql stable as $f$
declare m text := substring(coalesce(p_arquivo, '') from '_(\d{8})(?:_|\.)');
begin
  return coalesce(make_date(right(m, 4)::int, substr(m, 3, 2)::int, left(m, 2)::int), (p_importado at time zone 'America/Sao_Paulo')::date);
exception when others then
  return (p_importado at time zone 'America/Sao_Paulo')::date;
end $f$;
grant execute on function public._ciclo_seguinte(text) to authenticated, service_role;
grant execute on function public._extrato_dia(text, timestamptz) to authenticated, service_role;

create or replace view public.v_conciliacao with (security_invoker = true) as
with bruto as (
  select venda_id, ciclo, sum(valor) as prevista, min(data_ref) as dia
    from public.comissao_lancamentos
   where origem = 'sistema' and tipo in ('prevista', 'bonus_previsto') and venda_id is not null
   group by 1, 2
), ext as (
  select coalesce(venda_id::text, 'c:' || coalesce(chave_nio ->> 'contrato', chave_nio ->> 'os', id::text)) as k,
         venda_id, ciclo, sum(valor) as paga,
         max(chave_nio ->> 'contrato') as contrato, max(chave_nio ->> 'os') as os, min(data_ref) as data_atv,
         bool_or(tipo = 'extrato_comissao') as tem_comissao,
         jsonb_agg(jsonb_build_object('evento', chave_nio ->> 'evento', 'sub_evento', chave_nio ->> 'sub_evento', 'comissao', valor,
                     'produto', chave_nio ->> 'produto', 'oferta', chave_nio ->> 'oferta', 'familia', chave_nio ->> 'familia',
                     'recompra', tipo = 'multa', 'data_atv', data_ref, 'tipo', tipo) order by (chave_nio ->> 'linha')::int) as linhas
    from public.comissao_lancamentos
   where origem = 'extrato'
   group by 1, 2, 3
), arq as (
  select distinct on (i.resumo ->> 'ciclo') i.resumo ->> 'ciclo' as ciclo, public._extrato_dia(i.arquivo_nome, i.criado_em) as dia
    from public.importacoes i
   where i.tipo = 'extrato' and i.aplicado_em is not null
   order by i.resumo ->> 'ciclo', i.criado_em desc
), prev as (
  -- 0549: a quinzena em que a Nio pagou; ainda não paga e instalada no dia do arquivo ou depois → a seguinte; senão, a da ativação
  select b.venda_id, b.prevista, b.ciclo as ciclo_ativacao,
         case when exists (select 1 from ext e where e.venda_id = b.venda_id and e.ciclo = b.ciclo) then b.ciclo
              else coalesce((select min(e.ciclo) from ext e where e.venda_id = b.venda_id and e.tem_comissao and e.ciclo > b.ciclo),
                            (select public._ciclo_seguinte(b.ciclo) from arq a where a.ciclo = b.ciclo and b.dia >= a.dia),
                            b.ciclo) end as ciclo
    from bruto b
), j as (
  select coalesce(p.ciclo, e.ciclo) as ciclo, coalesce(p.venda_id, e.venda_id) as venda_id, e.k,
         p.prevista, e.paga, e.linhas, e.contrato, e.os, e.data_atv, p.ciclo_ativacao
    from prev p full join ext e on e.venda_id = p.venda_id and e.ciclo = p.ciclo
)
select j.ciclo || '|' || coalesce(j.venda_id::text, j.k)                    as chave,
       j.ciclo, j.venda_id, v.cliente_nome,
       coalesce(v.nio_os, v.nio_pedido, j.os)                                as nio_pedido,
       coalesce(v.nio_contrato, j.contrato)                                  as nio_contrato,
       u.nome                                                                as vendedor_nome,
       coalesce(v.ativado_em, v.instalado_em)                                as ativado_em,
       j.prevista,
       case when j.prevista is not null then v.comissao_nominal end          as comissao_nominal,
       case when j.prevista is not null then v.comissao_adicionais end       as comissao_adicionais,
       case when j.prevista is not null then v.bonus_transicao_previsto end  as bonus_transicao_previsto,
       case when j.prevista is not null then v.bonus_nmei_previsto end       as bonus_nmei_previsto,
       coalesce(j.linhas, '[]'::jsonb)                                       as linhas,
       j.paga,
       coalesce((coalesce(v.ativado_em, v.instalado_em) at time zone 'America/Sao_Paulo')::date, j.data_atv) as fato_gerador,
       v.cancelada_apos_instalar_em,
       (select jsonb_build_object('id', c.id, 'aberta_em', c.aberta_em, 'motivo', c.motivo, 'descricao', c.descricao, 'valor', c.valor,
                                  'status', c.status, 'prazo_em', c.prazo_em, 'resposta', c.resposta)
          from public.nio_contestacoes c
         where c.ciclo in (j.ciclo, j.ciclo_ativacao) and c.status <> 'cancelada'
           and ((j.venda_id is not null and c.venda_id = j.venda_id) or (j.venda_id is null and c.nio_contrato = j.contrato))
         order by c.aberta_em desc limit 1)                                  as contestacao,
       coalesce(pl.nome_curto, pl.nome)                                      as plano_nome,
       v.vendido_em,
       v.instalado_em,
       j.ciclo_ativacao,
       (select public._plano_nome(public._plano_nio_difere(v.plano_id, x ->> 'oferta'))
          from jsonb_array_elements(j.linhas) x
         where v.id is not null and x ->> 'tipo' = 'extrato_comissao' and public._plano_nio_difere(v.plano_id, x ->> 'oferta') is not null
         limit 1)                                                            as plano_nio,
       (select jsonb_agg(distinct jsonb_build_object('codigo', ca.codigo, 'nome', ca.nome))
          from jsonb_array_elements(j.linhas) x
          join public.config_adicionais ca on ca.nio_produto = x ->> 'produto'
         where v.id is not null and x ->> 'familia' = 'SVA' and (x ->> 'comissao')::numeric > 0
           and not exists (select 1 from public.venda_adicionais va where va.venda_id = v.id and va.adicional_id = ca.id)) as adicionais_nio
  from j
  left join public.vendas v on v.id = j.venda_id
  left join public.usuarios u on u.id = v.vendedor_id
  left join public.config_planos pl on pl.id = v.plano_id;
revoke all on public.v_conciliacao from anon;
grant select on public.v_conciliacao to authenticated, service_role;
comment on view public.v_conciliacao is
  'Conciliação por ciclo × venda (0371, 0549): prevista × paga na quinzena em que a Nio pagou (ou em que é esperada), com as linhas da Nio, o plano e os adicionais que só a Nio mostra.';

-- ── 6. o que o OSAB de agora já mostra: corrige MEI/NMEI e abre as divergências de plano, sem esperar o próximo arquivo ──
do $$
declare r record; imp uuid;
begin
  select i.id into imp from public.importacoes i
   where exists (select 1 from public.nio_osab o where o.importacao_id = i.id) order by i.criado_em desc limit 1;
  for r in select v.id, o.flg_mei, o.pedido from public.nio_osab o join public.vendas v on v.nio_pedido = o.pedido
            where o.importacao_id = imp and o.flg_mei in ('MEI', 'NMEI') loop
    perform public._osab_segmento(r.id, r.flg_mei, r.pedido, imp);
  end loop;
  if imp is not null then perform public._osab_conciliar(imp); end if;
end $$;

notify pgrst, 'reload schema';

commit;
