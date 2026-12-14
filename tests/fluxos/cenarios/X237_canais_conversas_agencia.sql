-- id: X237
-- titulo: 0515 (Ricardo, 10/12): a lista de conversas da tela Canais — cada agência lê só as conversas das campanhas DELA (não escolhe outra pelo parâmetro), com CEP e número coletados, viabilidade, crédito, etapa, situação gravada e "parou de responder"; desde 14/12 (0534, Ricardo: "Agência vê tudo") também nome e endereço; nunca telefone nem CPF; vendedor não lê; a prévia do admin dá a agência pedida
-- tipo: atual
select sim.como('servico');
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
create temp table _x237 (k text primary key, v text);
grant all on _x237 to authenticated;
select id as aga from public.agencias order by criada_em, id limit 1 \gset
select sim.como('admin');
select public.agencia_salvar(null, 'Agência X237 B') ->> 'id' as agb \gset
select sim.como('servico');

select gen_random_uuid() as ua, gen_random_uuid() as ub, gen_random_uuid() as uv \gset
insert into auth.users (id, email) values (:'ua', 'x237a@teste.invalid'), (:'ub', 'x237b@teste.invalid');
insert into public.usuarios (id, nome, perfil, ativo, agencia_id)
values (:'ua', 'Login A X237', 'agencia', true, :'aga'), (:'ub', 'Login B X237', 'agencia', true, :'agb')
on conflict (id) do update set nome = excluded.nome, perfil = excluded.perfil, ativo = true, agencia_id = excluded.agencia_id;

insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX237a', 'AG_anuncio_X237_A', 'asX237a', 'AG_conjunto_X237_A', 'cX237a', 'AG_campanha_X237_A', 'ACTIVE', now()),
       ('adX237b', 'AG_anuncio_X237_B', 'asX237b', 'AG_conjunto_X237_B', 'cX237b', 'AG_campanha_X237_B', 'ACTIVE', now());
insert into public.meta_ads_diario (dia, ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, gasto, impressoes, alcance, cliques, conversas, atualizado_em)
values ((now() at time zone 'America/Sao_Paulo')::date, 'adX237a', 'AG_anuncio_X237_A', 'asX237a', 'AG_conjunto_X237_A', 'cX237a', 'AG_campanha_X237_A', 30, 3000, 2000, 60, 1, now()),
       ((now() at time zone 'America/Sao_Paulo')::date, 'adX237b', 'AG_anuncio_X237_B', 'asX237b', 'AG_conjunto_X237_B', 'cX237b', 'AG_campanha_X237_B', 70, 7000, 5000, 90, 1, now());

-- um lead de anúncio para cada agência; o da A com CEP, número, viabilidade e crédito negado (a Mari falou por último)
select sim.lead_novo('Ana X237', 'Oi, vi o anúncio', '5531990002371') as la \gset
select sim.lead_novo('Bia X237', 'Oi, vi o anúncio', '5531990002372') as lb \gset
update public.mari_conversas set origem = 'meta_ads', cep = '36010000', numero = '120', cidade = 'Juiz de Fora', uf = 'MG',
       dentro_area = true, cobertura_decisao = 'viavel', nio_viab_resultado = 'viavel', credito_resultado = 'negado', credito_em = now()
 where id = :'la';
update public.mari_conversas set origem = 'meta_ads', cep = '36020000', numero = '7' where id = :'lb';
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X237a', telefone, 'adX237a', 'ad', created_at from public.mari_conversas where id = :'la';
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X237b', telefone, 'adX237b', 'ad', created_at from public.mari_conversas where id = :'lb';
select sim.como('admin');
select public.meta_ads_campanha_dono('cX237a', 'agencia', :'aga') is not null as ok_a \gset
select public.meta_ads_campanha_dono('cX237b', 'agencia', :'agb') is not null as ok_b \gset
select sim.como('servico');

-- o que cada login lê, com o RLS valendo; p_outra = a agência do outro, pedida pelo parâmetro
create or replace function pg_temp.le(p text, p_outra text) returns void language plpgsql as $$
begin
  insert into _x237 values
    (p || ':lista', public.meta_ads_conversas(null, null)::text),
    (p || ':lista_outra', public.meta_ads_conversas(null, null, true, p_outra)::text);
end $$;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
select pg_temp.le('A', :'agb');
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ub')::text, false);
set session authorization authenticator; set role authenticated;
select pg_temp.le('B', :'aga');
reset role; reset session authorization;
select sim.como('vendedor');
set session authorization authenticator; set role authenticated;
select coalesce(public.meta_ads_conversas(null, null)::text, 'NULO') as vend \gset
reset role; reset session authorization;
select sim.como('admin');
set session authorization authenticator; set role authenticated;
select public.meta_ads_conversas(null, null, true, :'agb')::text as pb, public.meta_ads_conversas(null, null)::text as todas \gset
reset role; reset session authorization;
select sim.como('servico');

select sim.confere('a agência A lê só a conversa da campanha dela, com CEP, número, viabilidade, crédito e situação',
  (select jsonb_array_length(v::jsonb -> 'linhas') from _x237 where k = 'A:lista') = 1
    and (select (v::jsonb -> 'linhas' -> 0) @> '{"cep":"36010000","numero":"120","cobertura":"viavel","viab_nio":"viavel","credito":"negado","ad_id":"adX237a"}'::jsonb from _x237 where k = 'A:lista')
    and (select v::jsonb -> 'linhas' -> 0 ->> 'situacao' from _x237 where k = 'A:lista') is not null
    and (select v::jsonb -> 'linhas' -> 0 ->> 'lead' from _x237 where k = 'A:lista') is not null,
  (select v from _x237 where k = 'A:lista'));
select sim.confere('a Mari falou por último: a linha diz que o cliente parou de responder, desde quando e com quantos toques',
  (select v::jsonb -> 'linhas' -> 0 ->> 'ultima_quem' from _x237 where k = 'A:lista') = 'Mari'
    and (select v::jsonb -> 'linhas' -> 0 ->> 'sem_resposta_desde' from _x237 where k = 'A:lista') is not null
    and (select (v::jsonb -> 'linhas' -> 0 ->> 'toques_sem_resposta')::int from _x237 where k = 'A:lista') >= 1
    and (select (v::jsonb -> 'linhas' -> 0 ->> 'resp1_s') from _x237 where k = 'A:lista') is not null,
  (select v from _x237 where k = 'A:lista'));
select sim.confere('a linha leva o nome do lead (0534) e nunca o telefone nem o CPF; o nome do lead de uma agência não aparece para a outra',
  (select v::jsonb -> 'linhas' -> 0 ->> 'nome' from _x237 where k = 'A:lista') = 'Ana X237'
    and (select bool_and(v not like '%5531990002371%' and v not like '%5531990002372%' and v not like '%"telefone"%' and v not like '%cpf%') from _x237)
    and (select bool_and(v not like '%Bia X237%') from _x237 where k like 'A:%') and (select bool_and(v not like '%Ana X237%') from _x237 where k like 'B:%')
    and :'pb' not like '%Ana X237%' and :'pb' not like '%5531990002372%',
  (select string_agg(k || '=' || left(v, 200), ' / ') from _x237));
select sim.confere('a agência não escolhe outra pelo parâmetro (A pede a B e continua lendo a A; B só a B)',
  (select v from _x237 where k = 'A:lista_outra') = (select v from _x237 where k = 'A:lista')
    and (select jsonb_array_length(v::jsonb -> 'linhas') from _x237 where k = 'B:lista') = 1
    and (select v::jsonb -> 'linhas' -> 0 ->> 'ad_id' from _x237 where k = 'B:lista') = 'adX237b'
    and (select v::jsonb -> 'linhas' -> 0 ->> 'cep' from _x237 where k = 'B:lista_outra') = '36020000',
  (select string_agg(k || '=' || left(v, 200), ' / ') from _x237 where k like 'B:%' or k = 'A:lista_outra'));
select sim.confere('vendedor não lê a lista; a prévia do admin dá só a agência pedida; sem prévia o admin vê as duas',
  :'vend' = 'NULO'
    and jsonb_array_length(:'pb'::jsonb -> 'linhas') = 1 and :'pb'::jsonb -> 'linhas' -> 0 ->> 'ad_id' = 'adX237b'
    and (select count(*) from jsonb_array_elements(:'todas'::jsonb -> 'linhas') x where x ->> 'ad_id' in ('adX237a', 'adX237b')) = 2,
  :'vend' || ' / ' || left(:'pb', 300));
