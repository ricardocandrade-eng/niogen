-- id: X233
-- titulo: 0511 (Ricardo 09/12, "ponto de referência, que quando estiver vazio o sistema já pode gravar 'Nenhum'. Isso vale inclusive para todas as vendas do Niogen"): referência vazia vira "Nenhum" em qualquer gravação; a que veio (ficha, Pocket, Mari) fica; o Pocket grava a referência enviada
-- tipo: atual

-- Mesmo cuidado do X221: na cópia local o login do parceiro vai em request.jwt.claims e em request.jwt.claim.sub.

-- ── 1. o gatilho, numa venda que já existe ──
select sim.como('servico');
select id as vx from public.vendas order by criado_em desc limit 1 \gset
update public.vendas set ponto_referencia = '   ' where id = :'vx';
select sim.confere('referência em branco grava "Nenhum"', (select ponto_referencia from public.vendas where id = :'vx') = 'Nenhum', '');
update public.vendas set ponto_referencia = 'Perto da praça X233' where id = :'vx';
select sim.confere('referência escrita fica como veio', (select ponto_referencia from public.vendas where id = :'vx') = 'Perto da praça X233', '');
update public.vendas set ponto_referencia = null where id = :'vx';
select sim.confere('apagar a referência na ficha volta a "Nenhum"', (select ponto_referencia from public.vendas where id = :'vx') = 'Nenhum', '');
select sim.confere('a referência lida no portal (extensão) entra por cima do "Nenhum"',
  position('nullif(btrim(v.ponto_referencia), ''Nenhum'')' in pg_get_functiondef('public.venda_dados_do_portal(uuid, jsonb)'::regprocedure)) > 0, '');
select sim.confere('o gatilho roda depois do da Mari (a referência que ela coletou vale primeiro)',
  exists (select 1 from pg_trigger where tgrelid = 'public.vendas'::regclass and tgname = 'vendas_referencia_da_mari')
  and 'vendas_referencia_da_mari' < 'vendas_referencia_nenhum'
  and exists (select 1 from pg_trigger where tgrelid = 'public.vendas'::regclass and tgname = 'vendas_referencia_nenhum'), '');

-- ── 2. Pocket: parceiro ativo com login, termo aceito, cidade da área com plano PF (montagem do X221) ──
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x233-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x233-' || :'par' || '@parceiros.niogen.app')
 where id = :'par' and auth_user_id is null;
select auth_user_id as uid from public.parceiros where id = :'par' \gset
insert into public.parceiro_aceites (parceiro_id, versao)
select :'par', c.termo_versao_vigente from public.config_parceiros c where c.termo_versao_vigente is not null
on conflict do nothing;
select a.cidade as cid, upper(a.uf) as uf, pl.id as plano
  from public.config_area a
  join public.config_planos pl on pl.cluster = a.cluster and pl.ativo and pl.variante in ('regular', 'oferta50') and pl.portfolio = 'varejo'
   and 'PF' = any (pl.segmentos) and pl.vigencia_inicio <= current_date and (pl.vigencia_fim is null or pl.vigencia_fim >= current_date)
 where a.ativo and a.bairro is null and a.cluster is not null
 order by a.id, pl.preco limit 1 \gset
delete from public.vendas where cep = '99999233' or regexp_replace(coalesce(cliente_cpf_cnpj, ''), '\D', '', 'g') in ('52998224725', '11144477735');
select public.parceiro_viab_registrar(:'par', '99999233', '10', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":30}', null);
select public.parceiro_viab_registrar(:'par', '99999233', '20', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":30}', null);
select sim.confere('montagem: parceiro com login, cidade e plano', :'uid' is not null and :'plano' is not null, :'cid');

-- ── 3. o Pocket grava a referência que veio; sem referência, "Nenhum" ──
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Cliente Com Referencia X233', 'cliente_doc', '52998224725',
  'cliente_whatsapp', '32988233001', 'cep', '99999233', 'numero', '10', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
  'forma_pagamento', 'boleto', 'plano_id', :'plano', 'ponto_referencia', '  Próximo ao bar  ')) ->> 'venda_id' as v1 \gset
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Cliente Sem Referencia X233', 'cliente_doc', '11144477735',
  'cliente_whatsapp', '32988233002', 'cep', '99999233', 'numero', '20', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
  'forma_pagamento', 'boleto', 'plano_id', :'plano')) ->> 'venda_id' as v2 \gset
select sim.como('servico');
select sim.confere('Pocket com referência: grava sem os espaços', (select ponto_referencia from public.vendas where id = :'v1') = 'Próximo ao bar', '');
select sim.confere('Pocket sem referência: grava "Nenhum"', (select ponto_referencia from public.vendas where id = :'v2') = 'Nenhum', '');
select sim.confere('a venda do Pocket nasce como antes (qualificado, parceiro, conferência pendente)',
  (select count(*) from public.vendas where id in (:'v1', :'v2') and status = '0_qualificado' and origem = 'parceiro_pap' and parceiro_id = :'par') = 2, '');

delete from public.vendas where id in (:'v1', :'v2');
