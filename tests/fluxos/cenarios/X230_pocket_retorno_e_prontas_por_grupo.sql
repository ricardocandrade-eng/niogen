-- id: X230
-- titulo: Pocket e extensão (0508): o parceiro lê "Sem viabilidade", "Negado" e "Aprovado · todas as formas / só cartão" em vez de "Enviada"; a lista da extensão larga a venda sem viabilidade e a de crédito negado e separa a que espera a biometria
-- tipo: atual
-- Ricardo, 07/12: "o lead L-1230 é uma venda do parceiro Diego e ela foi negada na análise de crédito, mas no Pocket ela aparece
-- pro vendedor como 'Enviada'" · "Não estou conseguindo dar baixa nas ativações".
-- Na cópia local, auth.uid() lê request.jwt.claim.sub antes de request.jwt.claims: o login do parceiro vai nas duas variáveis (ver X221).

select sim.como('servico');
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x230-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x230-' || :'par' || '@parceiros.niogen.app')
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
delete from public.vendas where cep = '99999230';

-- o parceiro envia a venda pelo Pocket
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Cliente Retorno X230', 'cliente_doc', '52998224725',
  'cliente_whatsapp', '32988230001', 'cep', '99999230', 'numero', '1', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
  'forma_pagamento', 'boleto', 'plano_id', :'plano')) ->> 'venda_id' as vv \gset

-- as duas leituras, guardadas em funções do cenário (cada uma com o seu login)
create or replace function pg_temp.pocket(p_uid text, p_venda uuid) returns jsonb language plpgsql as $f$
declare r jsonb;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', p_uid)::text, false), set_config('request.jwt.claim.sub', p_uid, false);
  select to_jsonb(x) into r from public.parceiro_minhas_vendas() x where x.venda_id = p_venda;
  perform sim.como('servico');
  perform set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
  return r;
end $f$;
create or replace function pg_temp.pronta(p_venda uuid) returns text language plpgsql as $f$
declare g text;
begin
  perform sim.como('backoffice');
  perform set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
  select x.grupo into g from public.portal_prontas() x where x.venda_id = p_venda;
  perform sim.como('servico');
  perform set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
  return coalesce(g, 'fora');
end $f$;

-- ── 1. recém-enviada ──
update public.vendas set nio_viab_resultado = null, credito_resultado = null where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('recém-enviada: o parceiro lê "Enviada"', (:'p'::jsonb) ->> 'status_texto' = 'Enviada', :'p');
select sim.confere('recém-enviada: está na lista da extensão, para ativar', pg_temp.pronta(:'vv') = 'ativar', pg_temp.pronta(:'vv'));

-- ── 2. viável, sem crédito ainda: continua "Enviada" ──
update public.vendas set nio_viab_resultado = 'viavel' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('viável sem crédito: ainda "Enviada"', (:'p'::jsonb) ->> 'status_texto' = 'Enviada', :'p');

-- ── 3. crédito negado (caso L-1230) ──
update public.vendas set credito_resultado = 'negado' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('crédito negado: o parceiro lê "Negado", sem valor', (:'p'::jsonb) ->> 'status_texto' = 'Negado'
  and (:'p'::jsonb) ->> 'situacao' = 'negado' and (:'p'::jsonb) ->> 'valor' is null, :'p');
select sim.confere('crédito negado: sai da lista da extensão', pg_temp.pronta(:'vv') = 'fora', pg_temp.pronta(:'vv'));

-- ── 4. titular trocado (o crédito volta a vazio): volta à lista e a "Enviada" ──
update public.vendas set credito_resultado = null where id = :'vv';
select sim.confere('crédito apagado pela troca de titular: volta à lista, para ativar', pg_temp.pronta(:'vv') = 'ativar', pg_temp.pronta(:'vv'));

-- ── 5. aprovado: o tipo da aprovação ──
update public.vendas set credito_resultado = 'aprovado' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('aprovado: "Aprovado · todas as formas", com valor', (:'p'::jsonb) ->> 'status_texto' = 'Aprovado · todas as formas'
  and (:'p'::jsonb) ->> 'valor' is not null, :'p');
update public.vendas set credito_resultado = 'so_cartao' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('só cartão: "Aprovado · só cartão"', (:'p'::jsonb) ->> 'status_texto' = 'Aprovado · só cartão', :'p');
select sim.confere('aprovado sem biometria enviada: na lista, para ativar', pg_temp.pronta(:'vv') = 'ativar', pg_temp.pronta(:'vv'));

-- ── 6. link da biometria enviado: espera o cliente (casos L-1123 e L-1133) ──
update public.vendas set biometria_status = 'pendente', biometria_link_enviado_em = now() where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('biometria enviada: "Esperando biometria" e o tipo da aprovação no detalhe',
  (:'p'::jsonb) ->> 'status_texto' = 'Esperando biometria' and (:'p'::jsonb) ->> 'detalhe' = 'Aprovado · só cartão', :'p');
select sim.confere('biometria enviada: na lista, no grupo "aguardando"', pg_temp.pronta(:'vv') = 'aguardando', pg_temp.pronta(:'vv'));
update public.vendas set biometria_status = 'validada', biometria_validada_em = now() where id = :'vv';
select sim.confere('biometria validada: volta para ativar', pg_temp.pronta(:'vv') = 'ativar', pg_temp.pronta(:'vv'));

-- ── 7. sem viabilidade (casos L-1231 e L-1016) ──
update public.vendas set credito_resultado = null, biometria_status = 'nao_enviada', biometria_link_enviado_em = null, biometria_validada_em = null,
       nio_viab_resultado = 'sem_viabilidade' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('sem viabilidade: o parceiro lê "Sem viabilidade"', (:'p'::jsonb) ->> 'status_texto' = 'Sem viabilidade', :'p');
select sim.confere('sem viabilidade: sai da lista da extensão', pg_temp.pronta(:'vv') = 'fora', pg_temp.pronta(:'vv'));

-- ── 8. saída pela porta: o motivo reduzido ──
select sim.como('backoffice'); select set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
select public.lead_sair(null, :'vv', 'fachada_nao_atendida');
select sim.como('servico'); select set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('saída por fachada não atendida: "Sem viabilidade" (não "Cancelada")',
  (select status from public.vendas where id = :'vv') = 'saida' and (:'p'::jsonb) ->> 'status_texto' = 'Sem viabilidade', :'p');
select sim.confere('em saída: fora da lista da extensão', pg_temp.pronta(:'vv') = 'fora', pg_temp.pronta(:'vv'));
update public.vendas set saida_motivo = 'credito_negado' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('saída por crédito negado: "Negado"', (:'p'::jsonb) ->> 'status_texto' = 'Negado', :'p');
update public.vendas set saida_motivo = 'recusou' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('outra saída: continua "Cancelada"', (:'p'::jsonb) ->> 'status_texto' = 'Cancelada', :'p');
