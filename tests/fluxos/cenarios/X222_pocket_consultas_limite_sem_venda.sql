-- id: X222
-- titulo: Pocket (0500): o parceiro consulta no máximo N endereços diferentes por dia (repetir o mesmo não gasta; passou, o banco recusa); a gaveta do parceiro mostra as consultas e os endereços viáveis que não viraram venda
-- tipo: atual
-- Ricardo, 05/12: "limitar o número de consultas por dia por vendedor, para evitar que usem para outros fins. E se possível, registrar
-- os que deram viável e não seguiram com a venda".
-- Na cópia local, auth.uid() lê request.jwt.claim.sub antes de request.jwt.claims: o login do parceiro vai nas duas variáveis (ver X221).

select sim.como('servico');
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x222-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x222-' || :'par' || '@parceiros.niogen.app')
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
delete from public.parceiro_viab_consultas where parceiro_ref = :'par';
delete from public.vendas where cep = '99999222' or regexp_replace(coalesce(cliente_cpf_cnpj, ''), '\D', '', 'g') = '52998224725';
update public.config_parceiros set consultas_por_dia = 3;

-- ── 1. o limite ──
select sim.confere('cota zerada: 0 de 3, pode', (public.parceiro_viab_cota(:'par', '99999222', '1') ->> 'usadas')::int = 0
  and (public.parceiro_viab_cota(:'par', '99999222', '1') ->> 'pode')::boolean, '');
select public.parceiro_viab_registrar(:'par', '99999222', '1', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":9,"logradouro":"RUA X222","bairro":"CENTRO"}', null) as r1 \gset
select sim.confere('a 1ª consulta devolve a cota 1 de 3', ((:'r1'::jsonb) -> 'cota' ->> 'usadas')::int = 1 and ((:'r1'::jsonb) -> 'cota' ->> 'limite')::int = 3, :'r1');
select public.parceiro_viab_registrar(:'par', '99999222', '1', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":9}', null) as r1b \gset
select sim.confere('repetir o mesmo endereço não gasta', ((:'r1b'::jsonb) -> 'cota' ->> 'usadas')::int = 1, :'r1b');
select public.parceiro_viab_registrar(:'par', '99999222', '2', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":9,"logradouro":"RUA X222"}', null);
select public.parceiro_viab_registrar(:'par', '99999222', '3', null, '{"fonte":"api","viabilidade":"nao_encontrado","total_fachadas_no_cep":9}', null);
select sim.confere('no limite: endereço novo não pode, o já consultado pode',
  not (public.parceiro_viab_cota(:'par', '99999222', '4') ->> 'pode')::boolean
  and (public.parceiro_viab_cota(:'par', '99999222', '2') ->> 'pode')::boolean, '');
select sim.confere('passou do limite: o banco recusa gravar endereço novo',
  sim.recusa(format('select public.parceiro_viab_registrar(%L, %L, %L, null, %L, null)', :'par', '99999222', '4', '{"viabilidade":"viavel"}')) like '%Limite%', '');
select sim.confere('no limite: são 3 endereços hoje',
  (select (public.parceiro_viab_cota(:'par', '99999222', '4') ->> 'usadas')::int) = 3, '');
update public.parceiro_viab_consultas set criado_em = now() - interval '1 day 1 hour' where parceiro_ref = :'par' and numero = '3';
select sim.confere('consulta de ontem não conta (2 de 3 depois de mover uma para ontem)',
  (public.parceiro_viab_cota(:'par', '99999222', '4') ->> 'usadas')::int = 2 and (public.parceiro_viab_cota(:'par', '99999222', '4') ->> 'pode')::boolean, '');

-- ── 2. viável que virou venda × viável sem venda ──
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Cliente Viavel X222', 'cliente_doc', '52998224725',
  'cliente_whatsapp', '32988222001', 'cep', '99999222', 'numero', '1', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
  'forma_pagamento', 'boleto', 'plano_id', :'plano')) ->> 'venda_id' as vv \gset
select sim.confere('o parceiro não lê o resumo das consultas', sim.recusa(format('select public.parceiro_viab_resumo(%L)', :'par')) is not null, '');
select sim.confere('o parceiro não lê a cota direto', sim.recusa(format('select public.parceiro_viab_cota(%L, %L, %L)', :'par', '99999222', '9')) is not null, '');

select sim.como('backoffice'); select set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
select public.parceiro_viab_resumo(:'par') as rs \gset
select sim.confere('resumo: 3 endereços (2 viáveis, 1 a confirmar), 1 virou venda, 1 viável sem venda (o nº 2)',
  ((:'rs'::jsonb) ->> 'enderecos')::int = 3 and ((:'rs'::jsonb) ->> 'verdes')::int = 2 and ((:'rs'::jsonb) ->> 'amarelos')::int = 1
  and ((:'rs'::jsonb) ->> 'viraram_venda')::int = 1 and ((:'rs'::jsonb) ->> 'viaveis_sem_venda')::int = 1
  and (:'rs'::jsonb) -> 'lista' -> 0 ->> 'numero' = '2' and (:'rs'::jsonb) -> 'lista' -> 0 ->> 'logradouro' = 'RUA X222'
  and ((:'rs'::jsonb) ->> 'limite_dia')::int = 3, :'rs');
select sim.como('vendedor'); select set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
select sim.confere('vendedor não lê o resumo', sim.recusa(format('select public.parceiro_viab_resumo(%L)', :'par')) is not null, '');
select sim.como('servico'); select set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
update public.config_parceiros set consultas_por_dia = 20;
