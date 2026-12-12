-- id: X250
-- titulo: 0528 (Ricardo, 11/12): "Origem: Meta Ads · <agência>" — cada conversa e venda de anúncio traz o nome da agência da campanha (ou Dharma); sem anúncio fica de fora; o login de agência não lê
-- tipo: atual
select sim.como('servico');
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
select sim.como('admin');
select public.agencia_salvar(null, 'Agência X250') ->> 'id' as ag \gset
select sim.como('servico');
insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX250a', 'anuncio_X250_A', 'asX250a', 'conjunto_X250_A', 'cX250a', 'campanha_X250_A', 'ACTIVE', now()),
       ('adX250d', 'anuncio_X250_D', 'asX250d', 'conjunto_X250_D', 'cX250d', 'campanha_X250_D', 'ACTIVE', now());

-- venda da agência · lead da Dharma · lead de Meta Ads sem anúncio identificado
select sim.lead_com_venda('Gil X250') as a \gset
select sim.lead_novo('Ana X250', 'Oi, vi o anúncio', '5531990002501') as d \gset
select sim.lead_novo('Bia X250', 'Oi', '5531990002502') as s \gset
update public.mari_conversas set origem = 'meta_ads' where id in (:'a', :'d', :'s');
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X250a', telefone, 'adX250a', 'ad', created_at from public.mari_conversas where id = :'a';
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X250d', telefone, 'adX250d', 'ad', created_at from public.mari_conversas where id = :'d';
insert into public.meta_ads_campanhas_dono (campanha_id, campanha_nome) values ('cX250a', 'campanha_X250_A'), ('cX250d', 'campanha_X250_D') on conflict do nothing;
select sim.como('admin');
select public.meta_ads_campanha_dono('cX250a', 'agencia', :'ag') is not null as o1, public.meta_ads_campanha_dono('cX250d', 'dharma') is not null as o2 \gset
select sim.como('servico');
select sim.venda(:'a') as v \gset
select gen_random_uuid() as ua \gset
insert into auth.users (id, email) values (:'ua', 'x250@teste.invalid');
insert into public.usuarios (id, nome, perfil, ativo, agencia_id) values (:'ua', 'Login X250', 'agencia', true, :'ag')
on conflict (id) do update set nome = excluded.nome, perfil = excluded.perfil, ativo = true, agencia_id = excluded.agencia_id;

select sim.como('admin');
set session authorization authenticator; set role authenticated;
select public.meta_origem_agencias()::text as todas, public.meta_origem_agencias(null, :'v')::text as so_venda, public.meta_origem_agencias(:'d')::text as so_conv,
       public.meta_origem_agencias(:'s')::text as sem \gset
reset role; reset session authorization;
update public.usuarios set ativo = true where perfil = 'vendedor';   -- na cópia o vendedor está desativado
select sim.como('vendedor');
set session authorization authenticator; set role authenticated;
select coalesce(public.meta_origem_agencias(null, :'v')::text, 'NULO') as vend \gset
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
select coalesce(public.meta_origem_agencias()::text, 'NULO') as agl \gset
reset role; reset session authorization;
select sim.como('servico');

select sim.confere('a venda e a conversa da campanha da agência vêm com o nome dela',
  (:'todas'::jsonb -> 'Agência X250') @> jsonb_build_array(:'v', :'a') and jsonb_array_length(:'todas'::jsonb -> 'Agência X250') = 2, left(:'todas', 400));
select sim.confere('o lead da campanha da Dharma vem como Dharma', (:'todas'::jsonb -> 'Dharma') @> jsonb_build_array(:'d'), left(:'todas', 400));
select sim.confere('pela venda (ficha): só ela', :'so_venda'::jsonb = jsonb_build_object('Agência X250', :'so_venda'::jsonb -> 'Agência X250')
  and (:'so_venda'::jsonb -> 'Agência X250') @> jsonb_build_array(:'v'), :'so_venda');
select sim.confere('pela conversa (ficha): só ela', :'so_conv'::jsonb = jsonb_build_object('Dharma', jsonb_build_array(:'d')), :'so_conv');
select sim.confere('sem anúncio identificado: nada', :'sem' = '{}' and position(:'s' in :'todas') = 0, :'sem');
select sim.confere('o vendedor lê', :'vend' <> 'NULO' and :'vend' <> '{}', :'vend');
select sim.confere('o login de agência não lê', :'agl' = 'NULO', left(:'agl', 200));
select sim.como('admin');
select public.meta_ads_campanha_dono('cX250a', 'dharma') is not null as o3 \gset
select (public.meta_origem_agencias(null, :'v') -> 'Dharma') is not null as trocou \gset
select sim.como('servico');
select sim.confere('trocar o dono da campanha troca o nome', :'trocou' = 't', :'trocou');
