-- id: X242
-- titulo: 0520 (Ricardo, 10/12: "Coloque a biometria real na lista, igual à ficha"): na lista Conversa por conversa, a linha da conversa com venda traz o status da biometria da venda, o envio do link lido no GED360 e o rótulo do resultado; conversa sem venda vem sem biometria
-- tipo: novo
select sim.como('servico');
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX242', 'anuncio_X242', 'asX242', 'conjunto_X242', 'cX242', 'campanha_X242', 'ACTIVE', now());

-- conversa com venda, biometria com o link enviado (como o robô do GED360 grava)
select sim.lead_com_venda('Gil X242') as c \gset
update public.mari_conversas set origem = 'meta_ads', canal = 'whatsapp' where id = :'c';
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X242a', telefone, 'adX242', 'ad', created_at from public.mari_conversas where id = :'c';
insert into public.nio_biometria (protocolo, cpf_cnpj, resultado, venda_id, data_envio, ultima_leitura)
values ('X242-' || sim._conv(:'c'), '00000000000', 'LINK ENVIADO', sim.venda(:'c'), now() - interval '1 hour', now());
update public.vendas set biometria_status = 'pendente', biometria_link_enviado_em = now() - interval '1 hour' where id = sim.venda(:'c');

-- conversa sem venda, do mesmo anúncio
select sim.lead_novo('Ana X242', 'Oi, vi o anúncio', '5531990002401') as s \gset
update public.mari_conversas set origem = 'meta_ads' where id = :'s';
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X242b', telefone, 'adX242', 'ad', created_at from public.mari_conversas where id = :'s';

select sim.como('admin');
set session authorization authenticator; set role authenticated;
select (select x from jsonb_array_elements(public.meta_ads_conversas(null, null) -> 'linhas') x
         where x ->> 'lead' = (select coalesce('L-' || lead_numero::text, 'C-' || left(id::text, 6)) from public.mari_conversas where id = :'c'))::text as lv \gset
select (select x from jsonb_array_elements(public.meta_ads_conversas(null, null) -> 'linhas') x
         where x ->> 'lead' = (select coalesce('L-' || lead_numero::text, 'C-' || left(id::text, 6)) from public.mari_conversas where id = :'s'))::text as ls \gset
reset role; reset session authorization;
select sim.como('servico');

select sim.confere('conversa com venda: vem o status da biometria, o envio do link e o rótulo do GED360',
  (:'lv'::jsonb ->> 'bio_status') = 'pendente' and (:'lv'::jsonb ->> 'bio_link_em') is not null and coalesce(:'lv'::jsonb ->> 'bio_ged', '') <> ''
    and (:'lv'::jsonb ->> 'bio_validada_em') is null,
  coalesce(:'lv', 'sem linha'));
select sim.confere('conversa sem venda: sem biometria', :'ls' is not null and (:'ls'::jsonb ->> 'bio_status') is null and (:'ls'::jsonb ->> 'bio_link_em') is null,
  coalesce(:'ls', 'sem linha'));
select sim.confere('a linha não leva protocolo nem CPF', :'lv' not like '%X242-%' and :'lv' not like '%00000000000%', :'lv');

-- validada pela Nio: vem a data
update public.vendas set biometria_status = 'validada', biometria_validada_em = now() where id = sim.venda(:'c');
select sim.como('admin');
set session authorization authenticator; set role authenticated;
select (select x from jsonb_array_elements(public.meta_ads_conversas(null, null) -> 'linhas') x
         where x ->> 'lead' = (select coalesce('L-' || lead_numero::text, 'C-' || left(id::text, 6)) from public.mari_conversas where id = :'c'))::text as lv2 \gset
reset role; reset session authorization;
select sim.como('servico');
select sim.confere('biometria validada: vem o status e a data', (:'lv2'::jsonb ->> 'bio_status') = 'validada' and (:'lv2'::jsonb ->> 'bio_validada_em') is not null,
  coalesce(:'lv2', 'sem linha'));
