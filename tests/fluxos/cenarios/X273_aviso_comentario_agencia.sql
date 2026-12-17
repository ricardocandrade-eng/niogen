-- id: X273
-- titulo: 0554 (Ricardo, 16/12): a agência comenta o atendimento e o admin recebe aviso no celular; o admin responde e só aquela agência recebe; um aviso por comentário, sem repetir no dia seguinte; o aviso da régua (0541) não derruba mais a rodada
-- tipo: atual
select sim.como('servico');
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
delete from public.agencia_feedback;
update public.config_regras set valor = valor || '{"ligado": true, "vapid_publica": "CHAVE_X273", "max_por_rodada": 500}'::jsonb where chave = 'push';
create temp table _x273 (k text primary key, v jsonb);
grant all on _x273 to authenticated;
select id as aga, nome as aganome from public.agencias order by criada_em, id limit 1 \gset
select id as agb from public.agencias order by criada_em, id offset 1 limit 1 \gset
select id as adm from public.usuarios where perfil = 'admin' and ativo order by id limit 1 \gset
select gen_random_uuid() as ua, gen_random_uuid() as ub, gen_random_uuid() as uk, gen_random_uuid() as uv \gset
insert into auth.users (id, email) values (:'ua', 'x273a@teste.invalid'), (:'ub', 'x273b@teste.invalid'), (:'uk', 'x273k@teste.invalid'), (:'uv', 'x273v@teste.invalid');
insert into public.usuarios (id, nome, perfil, ativo, agencia_id) values (:'ua', 'Login A X273', 'agencia', true, :'aga'), (:'ub', 'Login B X273', 'agencia', true, :'agb'),
  (:'uk', 'Backoffice X273', 'backoffice', true, null), (:'uv', 'Vendedor X273', 'vendedor', true, null)
on conflict (id) do update set nome = excluded.nome, perfil = excluded.perfil, ativo = true, agencia_id = excluded.agencia_id;
insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX273a', 'anuncio_X273_A', 'asX273a', 'conjunto_X273_A', 'cX273a', 'campanha_X273_A', 'ACTIVE', now());
select sim.lead_novo('Ana X273', 'Oi, vi o anúncio', '5531988112731') as l1 \gset
select sim.lead_novo('Bia X273', 'Oi, vi o anúncio', '5531988112732') as l2 \gset
update public.mari_conversas set origem = 'meta_ads', canal = 'whatsapp' where id in (:'l1', :'l2');
select 'L-' || lead_numero as l1lead from public.mari_conversas where id = :'l1' \gset
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X273-' || id::text, telefone, 'adX273a', 'ad', created_at from public.mari_conversas where id in (:'l1', :'l2');
select sim.como('admin');
select public.meta_ads_campanha_dono('cX273a', 'agencia', :'aga') is not null as ok \gset

-- 1) cada login liga os avisos no próprio aparelho: a agência pode, o vendedor não
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x273 values ('a_chave', to_jsonb(public.push_chave())), ('a_config', (select to_jsonb(count(*)) from public.config_regras)),
  ('a_liga', public.push_inscrever('https://push.invalid/X273-a', '{"p256dh":"x","auth":"y"}'::jsonb, 'X273')),
  ('a_testa', public.push_testar());
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ub')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x273 values ('b_liga', public.push_inscrever('https://push.invalid/X273-b', '{"p256dh":"x","auth":"y"}'::jsonb, 'X273'));
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uk')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x273 values ('k_liga', public.push_inscrever('https://push.invalid/X273-k', '{"p256dh":"x","auth":"y"}'::jsonb, 'X273'));
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uv')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x273 values ('v_chave', to_jsonb(public.push_chave()));
do $$ begin perform public.push_inscrever('https://push.invalid/X273-v', '{"p256dh":"x","auth":"y"}'::jsonb, 'X273');
  insert into _x273 values ('v_liga', '"passou"');
exception when others then insert into _x273 values ('v_liga', to_jsonb(sqlerrm)); end $$;
reset role; reset session authorization;
select sim._servico();
update public.push_subscriptions set ativo = false where endpoint not like 'https://push.invalid/X273-%';
insert into public.push_subscriptions (perfil, endpoint, keys, ativo) values (:'adm', 'https://push.invalid/X273-adm', '{"p256dh":"x","auth":"y"}', true);

-- 2) a agência comenta: só o admin recebe, uma vez
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x273 values ('grava_a', public.agencia_feedback_gravar(:'l1', E'O consultor demorou\n  40 minutos para entrar.'));
reset role; reset session authorization;
select sim.como('servico');
insert into _x273 values ('p1', public.push_pendentes());
insert into _x273 values ('p2', public.push_pendentes());
-- "amanhã": o envio é de ontem e o comentário ainda está nas 12 h
update public.push_envios set dia = dia - 1 where gatilho = 'agencia_comentou';
insert into _x273 values ('p3', public.push_pendentes());

-- 3) o admin responde: só a agência A recebe, uma vez
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'adm')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x273 values ('grava_adm', public.agencia_feedback_gravar(null, 'Você tem razão, já ajustamos o horário.', null, :'l1lead'));
reset role; reset session authorization;
select sim.como('servico');
insert into _x273 values ('p4', public.push_pendentes());
insert into _x273 values ('p5', public.push_pendentes());

-- 4) comentário já respondido antes da rodada não avisa o admin; comentário antigo não avisa ninguém; aviso da régua passa
insert into public.agencia_feedback (conversa_id, agencia_id, de, texto, autor, criado_em) values
  (:'l2', :'aga', 'agencia', 'Comentário velho', :'ua', now() - interval '2 days');
insert into _x273 values ('p6', public.push_pendentes());
insert into public.agencia_feedback (conversa_id, agencia_id, de, texto, autor) values (:'l2', :'aga', 'agencia', 'Comentário novo', :'ua');
insert into public.agencia_feedback (conversa_id, agencia_id, de, texto, autor) values (:'l2', :'aga', 'dharma', 'Resposta na hora', :'adm');
create or replace function public._regua_avisos()
returns table (conversa_id uuid, lead_numero bigint, marco int, como text, prazo_min numeric, prazo_em timestamptz)
language sql stable security definer set search_path = public as $$
  select id, lead_numero, 10, 'escolheu o plano'::text, 30::numeric, now() from public.mari_conversas where telefone = '5531988112732' $$;
insert into _x273 values ('p7', public.push_pendentes());

create temp view _x273v as
  select k, x ->> 'endpoint' as ep, x -> 'payload' ->> 'gatilho' as g, x -> 'payload' as p from _x273, jsonb_array_elements(v) x where k ~ '^p\d$';
select sim.confere('a agência liga e testa os avisos no aparelho dela, sem ler as configurações; o vendedor não',
  (select v = '"CHAVE_X273"' from _x273 where k = 'a_chave') and (select v = '0' from _x273 where k = 'a_config') and (select v ->> 'ok' = 'true' from _x273 where k = 'a_liga')
    and (select (v ->> 'aparelhos')::int = 1 from _x273 where k = 'a_testa')
    and (select coalesce(v, 'null') = 'null' from _x273 where k = 'v_chave') and (select v::text like '%não recebe avisos%' from _x273 where k = 'v_liga'),
  (select string_agg(k || '=' || coalesce(left(v::text, 70), 'nulo'), ' | ') from _x273 where k ~ 'chave|config|liga|testa'));
select sim.confere('a agência comentou: o aviso sai só para o admin, com a agência, o lead, o trecho e o endereço que abre o comentário',
  (select count(*) = 1 and bool_and(ep like '%X273-adm' and p ->> 'titulo' = '💬 ' || :'aganome' || ' comentou o atendimento'
          and p ->> 'corpo' = :'l1lead' || ' — O consultor demorou 40 minutos para entrar.'
          and p ->> 'url' = 'metaads.html?de=push&fb=' || :'l1lead') from _x273v where k = 'p1' and g = 'agencia_comentou'),
  (select string_agg(ep || ' ' || p::text, ' | ') from _x273v where k = 'p1' and g in ('agencia_comentou', 'dharma_respondeu')));
select sim.confere('o mesmo comentário não avisa de novo, nem no dia seguinte',
  not exists (select 1 from _x273v where k in ('p2', 'p3') and g = 'agencia_comentou'), (select string_agg(k, ',') from _x273v where g = 'agencia_comentou'));
select sim.confere('o admin respondeu: só o aparelho daquela agência recebe, uma vez',
  (select count(*) = 1 and bool_and(k = 'p4' and ep like '%X273-a' and p ->> 'titulo' = '💬 A Dharma respondeu seu comentário'
          and p ->> 'url' = 'conversas_agencia.html?de=push&fb=' || :'l1lead' || '#' || :'l1lead') from _x273v where k in ('p4', 'p5') and g = 'dharma_respondeu'),
  (select string_agg(k || ' ' || ep || ' ' || p::text, ' | ') from _x273v where k in ('p4', 'p5') and g = 'dharma_respondeu'));
select sim.confere('a agência nunca recebe outro tipo de aviso',
  not exists (select 1 from _x273v where (ep like '%X273-a' or ep like '%X273-b') and g not in ('dharma_respondeu', 'teste')),
  (select string_agg(distinct ep || ' ' || g, ' | ') from _x273v where ep like '%X273-a' or ep like '%X273-b'));
select sim.confere('comentário antigo não avisa; o que já foi respondido não cobra o admin, mas a resposta chega à agência',
  not exists (select 1 from _x273v where k in ('p6', 'p7') and g = 'agencia_comentou')
    and (select count(*) = 1 and bool_and(ep like '%X273-a') from _x273v where k = 'p7' and g = 'dharma_respondeu'),
  (select string_agg(k || ' ' || ep || ' ' || g, ' | ') from _x273v where k in ('p6', 'p7')));
select sim.confere('o aviso da régua (10 min sem consultor) chega ao admin e não derruba a rodada',
  (select count(*) = 1 and bool_and(ep like '%X273-adm') from _x273v where k = 'p7' and g = 'regua_prazo'),
  (select string_agg(ep || ' ' || g, ' | ') from _x273v where k = 'p7'));
select sim.como('admin');
select sim.confere('a vigia da agência não acusa as funções de aviso',
  not exists (select 1 from jsonb_array_elements_text(public.agencia_leituras_indevidas()) a where a ~ 'push|feedback'), (select public.agencia_leituras_indevidas()::text));
select sim.como('servico');
