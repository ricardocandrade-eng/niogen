-- id: X240
-- titulo: Pocket (0518): viabilidade "indisponível" (o portal não decidiu, ex.: unidade a confirmar) não aparece ao parceiro como "Sem viabilidade"
-- tipo: atual
-- Ricardo, 10/12 (L-1305): "antes que eu tenha ativado a venda, ela aparece como 'sem viabilidade' pra ele".
-- Mesma montagem do X230 (login do parceiro nas duas variáveis do jwt).

select sim.como('servico');
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x240-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x240-' || :'par' || '@parceiros.niogen.app')
 where id = :'par' and auth_user_id is null;
select auth_user_id as uid from public.parceiros where id = :'par' \gset
insert into public.parceiro_aceites (parceiro_id, versao)
select :'par', c.termo_versao_vigente from public.config_parceiros c where c.termo_versao_vigente is not null on conflict do nothing;
select a.cidade as cid, upper(a.uf) as uf, pl.id as plano
  from public.config_area a
  join public.config_planos pl on pl.cluster = a.cluster and pl.ativo and pl.variante in ('regular', 'oferta50') and pl.portfolio = 'varejo'
   and 'PF' = any (pl.segmentos) and pl.vigencia_inicio <= current_date and (pl.vigencia_fim is null or pl.vigencia_fim >= current_date)
 where a.ativo and a.bairro is null and a.cluster is not null
 order by a.id, pl.preco limit 1 \gset
delete from public.vendas where cep = '99999240';

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Cliente Unidade X240', 'cliente_doc', '52998224725',
  'cliente_whatsapp', '32988240001', 'cep', '99999240', 'numero', '1', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
  'forma_pagamento', 'boleto', 'plano_id', :'plano')) ->> 'venda_id' as vv \gset

create or replace function pg_temp.pocket(p_uid text, p_venda uuid) returns jsonb language plpgsql as $f$
declare r jsonb;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', p_uid)::text, false), set_config('request.jwt.claim.sub', p_uid, false);
  select to_jsonb(x) into r from public.parceiro_minhas_vendas() x where x.venda_id = p_venda;
  perform sim.como('servico');
  perform set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
  return r;
end $f$;

-- ── 1. o robô não decidiu (unidade a confirmar): continua "Enviada" ──
select sim.como('servico');
update public.vendas set nio_viab_resultado = 'indisponivel', credito_resultado = null where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('indisponível: o parceiro lê "Enviada", não "Sem viabilidade"', (:'p'::jsonb) ->> 'status_texto' = 'Enviada', :'p');
select sim.confere('indisponível: o valor da comissão continua', (:'p'::jsonb) ->> 'valor' is not null, :'p');

-- ── 2. depois do crédito aprovado: "Aprovado · todas as formas" ──
update public.vendas set credito_resultado = 'aprovado' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('indisponível + crédito aprovado: "Aprovado · todas as formas"', (:'p'::jsonb) ->> 'status_texto' = 'Aprovado · todas as formas', :'p');

-- ── 3. sem viabilidade de verdade: continua "Sem viabilidade" ──
update public.vendas set credito_resultado = null, nio_viab_resultado = 'sem_viabilidade' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('sem viabilidade do portal: continua "Sem viabilidade"', (:'p'::jsonb) ->> 'status_texto' = 'Sem viabilidade', :'p');

