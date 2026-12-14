-- id: X257
-- titulo: 0536 (Ricardo, 14/12): a agência lê as conversas dos anúncios dela, e só elas, sem telefone, CPF, e-mail nem nota interna nem nome de quem atendeu; continua sem ler as tabelas e o vendedor não entra
-- tipo: atual
select sim.como('servico');
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
create temp table _x257 (k text primary key, v jsonb);
grant all on _x257 to authenticated;
select id as aga from public.agencias order by criada_em, id limit 1 \gset
select id as agb from public.agencias order by criada_em, id offset 1 limit 1 \gset
select gen_random_uuid() as ua, gen_random_uuid() as ub, gen_random_uuid() as uv \gset
insert into auth.users (id, email) values (:'ua', 'x257a@teste.invalid'), (:'ub', 'x257b@teste.invalid'), (:'uv', 'x257v@teste.invalid');
insert into public.usuarios (id, nome, perfil, ativo, agencia_id) values (:'ua', 'Login A X257', 'agencia', true, :'aga'), (:'ub', 'Login B X257', 'agencia', true, :'agb'), (:'uv', 'Vendedor X257', 'vendedor', true, null)
on conflict (id) do update set nome = excluded.nome, perfil = excluded.perfil, ativo = true, agencia_id = excluded.agencia_id;
insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX257a', 'anuncio_X257_A', 'asX257a', 'conjunto_X257_A', 'cX257a', 'campanha_X257_A', 'ACTIVE', now()),
       ('adX257b', 'anuncio_X257_B', 'asX257b', 'conjunto_X257_B', 'cX257b', 'campanha_X257_B', 'ACTIVE', now()),
       ('adX257d', 'anuncio_X257_D', 'asX257d', 'conjunto_X257_D', 'cX257d', 'campanha_X257_D', 'ACTIVE', now());
select sim.lead_novo('Ana X257', 'Oi, vi o anúncio', '5531988112571') as l1 \gset
select sim.lead_novo('Bia X257', 'Oi, vi o anúncio', '5531988112572') as l2 \gset
select sim.lead_novo('Caio X257', 'Oi, vi o anúncio', '5531988112573') as l3 \gset
update public.mari_conversas set origem = 'meta_ads', canal = 'whatsapp' where id in (:'l1', :'l2', :'l3');
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X257-' || id::text, telefone, case id when :'l1' then 'adX257a' when :'l2' then 'adX257b' else 'adX257d' end, 'ad', created_at from public.mari_conversas where id in (:'l1', :'l2', :'l3');
insert into public.mari_turnos (conversa_id, papel, texto, midia) values
  (:'l1', 'lead', 'meu cpf é 529.982.247-25, tel (31) 98811-2571 e ana.x257@gmail.com, nasci 15/03/1985, CEP 36051-198 nº 120', null),
  (:'l1', 'lead', '🎤 (áudio) meu cpf é 52998224725', '[{"tipo":"audio","caminho":"pasta/segredo_x257.ogg","transcricao":"meu cpf é 52998224725"}]'),
  (:'l1', 'humano', 'Aqui é Ricardo, combinado, instalação 20/12 às 08:00 por R$ 99,90', null),
  (:'l1', 'sistema', '[registro interno X257]', null);
select sim.como('admin');
select public.meta_ads_campanha_dono('cX257a', 'agencia', :'aga') is not null and public.meta_ads_campanha_dono('cX257b', 'agencia', :'agb') is not null as ok \gset
select sim.como('servico');

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x257 values ('a_lista', public.agencia_conversas_lista()), ('a_pede_b', public.agencia_conversas_lista(:'agb')), ('a_le_a', public.agencia_conversa(:'l1')),
  ('a_le_b', public.agencia_conversa(:'l2', :'agb')), ('a_le_dharma', public.agencia_conversa(:'l3')),
  ('a_tabelas', to_jsonb((select count(*) from public.mari_turnos) + (select count(*) from public.mari_conversas) + (select count(*) from public.chatwoot_acoes)));
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ub')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x257 values ('b_lista', public.agencia_conversas_lista()), ('b_le_a', public.agencia_conversa(:'l1'));
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uv')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x257 values ('v_lista', public.agencia_conversas_lista()), ('v_le', public.agencia_conversa(:'l1'));
reset role; reset session authorization;
select sim.como('servico');

select sim.confere('cada agência vê só as conversas dela, mesmo pedindo a lista da outra',
  (select jsonb_array_length(v) = 1 and v -> 0 ->> 'id' = :'l1' from _x257 where k = 'a_lista') and (select jsonb_array_length(v) = 1 and v -> 0 ->> 'id' = :'l1' from _x257 where k = 'a_pede_b')
    and (select jsonb_array_length(v) = 1 and v -> 0 ->> 'id' = :'l2' from _x257 where k = 'b_lista'), (select string_agg(k || '=' || coalesce(v::text, 'nulo'), ' | ') from _x257 where k like '%lista%' or k = 'a_pede_b'));
select sim.confere('a conversa de outra agência ou da Dharma não abre, nem pelo id',
  (select count(*) = 3 from _x257 where k in ('a_le_b', 'a_le_dharma', 'b_le_a') and v is null), (select string_agg(k || '=' || coalesce(left(v::text, 80), 'nulo'), ' | ') from _x257 where k like '%_le_%'));
select sim.confere('telefone, CPF, e-mail, nascimento, arquivo e registro interno nunca vão',
  not exists (select 1 from _x257 where v::text ~ '988112571|98811-2571|529\.?982|@gmail|15/03/1985|segredo_x257|registro interno|Ricardo'), (select v::text from _x257 where k = 'a_le_a'));
select sim.confere('a negociação continua legível: CEP, data, hora, preço e quem falou',
  (select v::text like '%CEP 36051-198 nº 120%' and v::text like '%instalação 20/12 às 08:00 por R$ 99,90%' and v -> 'mensagens' @> '[{"quem":"time"}]' and v -> 'mensagens' @> '[{"quem":"cliente"}]' from _x257 where k = 'a_le_a'),
  (select v::text from _x257 where k = 'a_le_a'));
select sim.confere('telefone mascarado na lista', (select v -> 0 ->> 'telefone' = '(31) •••••-••71' from _x257 where k = 'a_lista'), (select v -> 0 ->> 'telefone' from _x257 where k = 'a_lista'));
select sim.confere('a agência segue sem ler as tabelas e o vendedor não recebe nada',
  (select v = '0'::jsonb from _x257 where k = 'a_tabelas') and (select count(*) = 2 from _x257 where k in ('v_lista', 'v_le') and v is null), (select string_agg(k || '=' || coalesce(left(v::text, 60), 'nulo'), ' | ') from _x257 where k in ('a_tabelas', 'v_lista', 'v_le')));
