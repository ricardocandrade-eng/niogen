-- id: X247
-- titulo: 0525 (Ricardo 11/12, "Pode criar o campo CPF do sócio no Pocket"): venda de empresa (MEI/Empresa) pelo Pocket exige o CPF do sócio válido e grava em vendas.cliente_cpf_socio; Pessoa não usa o campo; a venda nasce como antes
-- tipo: atual

-- Montagem igual à do X233 (login do parceiro em request.jwt.claims e request.jwt.claim.sub). Dados inventados.
select sim.como('servico');
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x247-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x247-' || :'par' || '@parceiros.niogen.app')
 where id = :'par' and auth_user_id is null;
select auth_user_id as uid from public.parceiros where id = :'par' \gset
insert into public.parceiro_aceites (parceiro_id, versao)
select :'par', c.termo_versao_vigente from public.config_parceiros c where c.termo_versao_vigente is not null
on conflict do nothing;
-- uma cidade da área com um plano de empresa (NMEI) e um de pessoa (PF), vigentes
select a.cidade as cid, upper(a.uf) as uf,
       (select pl.id from public.config_planos pl where pl.cluster = a.cluster and pl.ativo and 'NMEI' = any (pl.segmentos)
           and pl.vigencia_inicio <= current_date and (pl.vigencia_fim is null or pl.vigencia_fim >= current_date) order by pl.preco limit 1) as plemp,
       (select pl.id from public.config_planos pl where pl.cluster = a.cluster and pl.ativo and pl.variante in ('regular', 'oferta50') and pl.portfolio = 'varejo'
           and 'PF' = any (pl.segmentos) and pl.vigencia_inicio <= current_date and (pl.vigencia_fim is null or pl.vigencia_fim >= current_date) order by pl.preco limit 1) as plpf
  from public.config_area a
 where a.ativo and a.bairro is null and a.cluster is not null
 order by (select count(*) from public.config_planos pl where pl.cluster = a.cluster and pl.ativo and 'NMEI' = any (pl.segmentos)) = 0, a.id limit 1 \gset
delete from public.vendas where cep = '99999247' or regexp_replace(coalesce(cliente_cpf_cnpj, ''), '\D', '', 'g') in ('11222333000181', '52998224725');
select public.parceiro_viab_registrar(:'par', '99999247', '10', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":30}', null);
select public.parceiro_viab_registrar(:'par', '99999247', '20', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":30}', null);
select sim.confere('montagem: parceiro com login, cidade com plano de empresa e de pessoa', :'uid' is not null and :'plemp' is not null and :'plpf' is not null, :'cid');
select sim.confere('a coluna cliente_cpf_socio existe e só aceita 11 números',
  exists (select 1 from pg_constraint where conname = 'vendas_cliente_cpf_socio_chk'), '');

-- ── 1. empresa sem CPF do sócio, ou com CPF errado: recusada ──
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select coalesce(sim.recusa(format('select public.parceiro_enviar_venda(%L::jsonb)', jsonb_build_object('cliente_nome', 'Empresa Teste X247 Ltda',
  'cliente_doc', '11.222.333/0001-81', 'cliente_whatsapp', '32988247001', 'cep', '99999247', 'numero', '10', 'cidade', :'cid', 'uf', :'uf',
  'segmento', 'NMEI', 'forma_pagamento', 'boleto', 'plano_id', :'plemp')::text)), '') as r1 \gset
select coalesce(sim.recusa(format('select public.parceiro_enviar_venda(%L::jsonb)', jsonb_build_object('cliente_nome', 'Empresa Teste X247 Ltda',
  'cliente_doc', '11.222.333/0001-81', 'cliente_cpf_socio', '123.456.789-00', 'cliente_whatsapp', '32988247001', 'cep', '99999247', 'numero', '10',
  'cidade', :'cid', 'uf', :'uf', 'segmento', 'NMEI', 'forma_pagamento', 'boleto', 'plano_id', :'plemp')::text)), '') as r2 \gset
select sim.confere('empresa sem CPF do sócio é recusada com a frase do sócio', :'r1' ~ 'CPF do sócio', coalesce(nullif(:'r1', ''), 'aceitou'));
select sim.confere('empresa com CPF do sócio de dígito errado é recusada', :'r2' ~ 'CPF do sócio', coalesce(nullif(:'r2', ''), 'aceitou'));

-- ── 2. empresa com CPF do sócio válido: grava; pessoa: o campo fica vazio ──
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Empresa Teste X247 Ltda', 'cliente_doc', '11.222.333/0001-81',
  'cliente_cpf_socio', '529.982.247-25', 'cliente_whatsapp', '32988247001', 'cep', '99999247', 'numero', '10', 'cidade', :'cid', 'uf', :'uf',
  'segmento', 'NMEI', 'forma_pagamento', 'boleto', 'plano_id', :'plemp')) ->> 'venda_id' as v1 \gset
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Pessoa Teste X247', 'cliente_doc', '111.444.777-35',
  'cliente_cpf_socio', '529.982.247-25', 'cliente_whatsapp', '32988247002', 'cep', '99999247', 'numero', '20', 'cidade', :'cid', 'uf', :'uf',
  'segmento', 'PF', 'forma_pagamento', 'boleto', 'plano_id', :'plpf')) ->> 'venda_id' as v2 \gset
select sim.como('servico');
select sim.confere('empresa: CNPJ no documento e o CPF do sócio na coluna própria, só números',
  (select cliente_cpf_cnpj = '11222333000181' and cliente_cpf_socio = '52998224725' and segmento = 'NMEI' from public.vendas where id = :'v1'), '');
select sim.confere('pessoa: o CPF do sócio enviado é ignorado', (select cliente_cpf_socio is null from public.vendas where id = :'v2'), '');
select sim.confere('a venda do Pocket nasce como antes (qualificado, parceiro)',
  (select count(*) from public.vendas where id in (:'v1', :'v2') and status = '0_qualificado' and origem = 'parceiro_pap' and parceiro_id = :'par') = 2, '');

delete from public.vendas where id in (:'v1', :'v2');
