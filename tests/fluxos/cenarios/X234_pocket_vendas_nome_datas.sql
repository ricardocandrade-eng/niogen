-- id: X234
-- titulo: Pocket (0512): a lista de vendas do parceiro traz o nome completo do cliente, o dia da venda, o dia agendado enquanto não instala e o dia em que instalou
-- tipo: atual
-- Ricardo, 09/12: "pode aparecer o nome completo do cliente e não precisa aparecer o bairro. Coloque pequeno também, a data da venda
-- e a data da instalação".
-- Na cópia local, auth.uid() lê request.jwt.claim.sub antes de request.jwt.claims: o login do parceiro vai nas duas variáveis (ver X221).

select sim.como('servico');
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x234-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x234-' || :'par' || '@parceiros.niogen.app')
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
delete from public.vendas where cep = '99999234';

-- o parceiro envia a venda pelo Pocket
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Maria Clara Souza X234', 'cliente_doc', '52998224725',
  'cliente_whatsapp', '32988234001', 'cep', '99999234', 'numero', '1', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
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

select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('recém-enviada: nome completo, dia da venda = hoje (Brasília), sem instalação',
  (:'p'::jsonb) ->> 'cliente_nome' = 'Maria Clara Souza X234' and (:'p'::jsonb) ->> 'primeiro_nome' = 'Maria'
  and (:'p'::jsonb) ->> 'venda_em' = ((now() at time zone 'America/Sao_Paulo')::date)::text
  and (:'p'::jsonb) ->> 'instalada_em' is null and (:'p'::jsonb) ->> 'agendada_para' is null, :'p');

-- agendada: o dia marcado aparece
update public.vendas set nio_viab_resultado = 'viavel', credito_resultado = 'aprovado', biometria_status = 'validada',
       instalacao_agendada_para = ((current_date + 3)::text || ' 12:00-03')::timestamptz where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('agendada: situação "instalacao" e o dia marcado',
  (:'p'::jsonb) ->> 'situacao' = 'instalacao' and (:'p'::jsonb) ->> 'agendada_para' = (current_date + 3)::text, :'p');

-- saída: o dia agendado some
update public.vendas set credito_resultado = 'negado', instalacao_agendada_para = null where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('negada: sem dia agendado nem de instalação, nome completo continua',
  (:'p'::jsonb) ->> 'situacao' = 'negado' and (:'p'::jsonb) ->> 'agendada_para' is null and (:'p'::jsonb) ->> 'cliente_nome' like 'Maria Clara%', :'p');

-- quem lê a função no banco (tela Início) continua funcionando
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select sim.confere('parceiro_resumo segue respondendo', (public.parceiro_resumo() ->> 'status') = 'ativo', '');
select sim.como('servico'); select set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
