-- id: X255
-- titulo: 0534 (Ricardo, 14/12): a lista do Canais traz o nome e o endereço completo do lead (da venda quando ela tem rua, senão o da conversa, sem misturar os dois), nunca o telefone — nem quando o WhatsApp manda o número no lugar do nome — e a resposta traz os cliques no link só das campanhas de cada agência e só do período
-- tipo: atual
select sim.como('servico');
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
create temp table _x255 (k text primary key, v jsonb);
grant all on _x255 to authenticated;
select id as aga from public.agencias order by criada_em, id limit 1 \gset
select gen_random_uuid() as ua \gset
insert into auth.users (id, email) values (:'ua', 'x255a@teste.invalid');
insert into public.usuarios (id, nome, perfil, ativo, agencia_id) values (:'ua', 'Login A X255', 'agencia', true, :'aga')
on conflict (id) do update set nome = excluded.nome, perfil = excluded.perfil, ativo = true, agencia_id = excluded.agencia_id;
insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX255a', 'anuncio_X255_A', 'asX255a', 'conjunto_X255_A', 'cX255a', 'campanha_X255_A', 'ACTIVE', now());
insert into public.meta_ads_posicionamento_diario (dia, adset_id, adset_nome, campanha_id, campanha_nome, plataforma, posicao, gasto, impressoes, cliques, cliques_link, conversas)
values ((now() at time zone 'America/Sao_Paulo')::date, 'asX255a', 'conjunto_X255_A', 'cX255a', 'campanha_X255_A', 'facebook', 'feed', 10, 1000, 90, 40, 1),
       ((now() at time zone 'America/Sao_Paulo')::date, 'asX255a', 'conjunto_X255_A', 'cX255a', 'campanha_X255_A', 'instagram', 'feed', 10, 500, 30, 15, 1),
       ((now() at time zone 'America/Sao_Paulo')::date - 10, 'asX255a', 'conjunto_X255_A', 'cX255a', 'campanha_X255_A', 'facebook', 'feed', 10, 800, 70, 100, 1),
       ((now() at time zone 'America/Sao_Paulo')::date, 'asX255o', 'conjunto_X255_O', 'cX255o', 'campanha_X255_O', 'facebook', 'feed', 10, 9000, 900, 700, 1);

-- 1: só conversa, rua confirmada pela Mari · 2: WhatsApp sem nome (veio o telefone) e sem endereço · 3: com venda, endereço da venda
select sim.lead_novo('Ana X255', 'Oi, vi o anúncio', '5531990002551') as l1 \gset
select sim.lead_novo('55 31 99000-2552', 'Oi, vi o anúncio', '5531990002552') as l2 \gset
select sim.lead_com_venda('Gil X255') as l3 \gset
update public.mari_conversas set origem = 'meta_ads', canal = 'whatsapp', cep = '36010000', numero = '120', complemento = 'apto 2', cidade = 'Juiz de Fora', uf = 'MG',
       endereco_cep = '{"logradouro":"Rua do CEP","bairro":"Centro"}'::jsonb, dados = coalesce(dados, '{}'::jsonb) || '{"rua_confirmada":"Rua Halfeld"}'::jsonb where id = :'l1';
update public.mari_conversas set origem = 'meta_ads', canal = 'whatsapp', nome_contato = '55 31 99000-2552', dados = coalesce(dados, '{}'::jsonb) - 'nome', cep = null, numero = null, complemento = null,
       cidade = null, uf = null, endereco_cep = null where id = :'l2';
update public.mari_conversas set origem = 'meta_ads', canal = 'whatsapp', complemento = 'casa velha' where id = :'l3';
update public.vendas set cliente_nome = 'Gil Titular X255', logradouro = 'Avenida Rio Branco', numero = '2000', complemento = null, bairro = 'Alto dos Passos', cidade = 'Juiz de Fora', uf = 'MG', cep = '36025000'
 where id = sim.venda(:'l3');
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X255-' || id::text, telefone, 'adX255a', 'ad', created_at from public.mari_conversas where id in (:'l1', :'l2', :'l3');
select sim.como('admin');
select public.meta_ads_campanha_dono('cX255a', 'agencia', :'aga') is not null as ok_a \gset
select sim.como('servico');

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x255 values ('hoje', public.meta_ads_conversas((now() at time zone 'America/Sao_Paulo')::date, null)), ('tudo', public.meta_ads_conversas(null, null));
reset role; reset session authorization;
select sim.como('admin');
set session authorization authenticator; set role authenticated;
insert into _x255 values ('admin', public.meta_ads_conversas((now() at time zone 'America/Sao_Paulo')::date, null));
reset role; reset session authorization;
select sim.como('servico');
create or replace function pg_temp.linha(p uuid) returns jsonb language sql as $$
  select x from _x255, jsonb_array_elements(v -> 'linhas') x where k = 'tudo'
     and x ->> 'lead' = (select coalesce('L-' || lead_numero::text, 'C-' || left(id::text, 6)) from public.mari_conversas where id = p) $$;

select sim.confere('sem venda: nome do lead e endereço completo da conversa, com a rua confirmada na frente da rua do CEP',
  pg_temp.linha(:'l1') ->> 'nome' = 'Ana X255' and pg_temp.linha(:'l1') ->> 'endereco' = 'Rua Halfeld, 120, apto 2 · Centro · Juiz de Fora/MG · CEP 36010-000',
  pg_temp.linha(:'l1')::text);
select sim.confere('WhatsApp com o telefone no lugar do nome: a linha vem, sem nome e sem endereço',
  pg_temp.linha(:'l2') is not null and pg_temp.linha(:'l2') ->> 'nome' is null and pg_temp.linha(:'l2') ->> 'endereco' is null, coalesce(pg_temp.linha(:'l2')::text, 'sem linha'));
select sim.confere('com venda: titular e endereço da venda, sem o complemento da conversa',
  pg_temp.linha(:'l3') ->> 'nome' = 'Gil Titular X255' and pg_temp.linha(:'l3') ->> 'endereco' = 'Avenida Rio Branco, 2000 · Alto dos Passos · Juiz de Fora/MG · CEP 36025-000',
  coalesce(pg_temp.linha(:'l3')::text, 'sem linha'));
select sim.confere('cliques no link: a agência soma só a campanha dela e só o período; o admin soma todas',
  (select (v ->> 'cliques')::int = 55 and (v ->> 'impressoes')::int = 1500 from _x255 where k = 'hoje') and (select (v ->> 'cliques')::int = 155 from _x255 where k = 'tudo')
    and (select (v ->> 'cliques')::int >= 755 from _x255 where k = 'admin'),
  (select string_agg(k || '=' || (v ->> 'cliques') || '/' || (v ->> 'impressoes'), ' · ') from _x255));
select sim.confere('nenhum telefone na resposta', not exists (select 1 from _x255, public.mari_conversas c
    where c.id in (:'l1', :'l2', :'l3') and (v::text like '%' || c.telefone || '%' or v::text like '%99000-2552%')),
  (select string_agg(k || ': ' || substring(v::text from '.{60}99000.{30}'), ' / ') from _x255));
