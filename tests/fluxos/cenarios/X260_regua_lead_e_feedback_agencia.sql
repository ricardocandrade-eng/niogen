-- id: X260
-- titulo: 0541 (Ricardo, 14/12): a régua do lead mede do "viável + interesse" até a 1ª mensagem do consultor no horário do time, o admin e o backoffice (0547) veem sempre, a agência só depois de liberar; a agência comenta o atendimento da conversa dela e o admin responde
-- tipo: atual
select sim.como('servico');
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
update public.config_meta_ads_regras set valor = 0 where parceiro_id = 'dharma' and chave = 'regua_agencia_liberada';
create temp table _x260 (k text primary key, v jsonb);
grant all on _x260 to authenticated;
select id as aga from public.agencias order by criada_em, id limit 1 \gset
select id as agb from public.agencias order by criada_em, id offset 1 limit 1 \gset
select id as adm from public.usuarios where perfil = 'admin' and ativo order by id limit 1 \gset
select gen_random_uuid() as ua, gen_random_uuid() as ub, gen_random_uuid() as uk, gen_random_uuid() as uv \gset
insert into auth.users (id, email) values (:'ua', 'x260a@teste.invalid'), (:'ub', 'x260b@teste.invalid'), (:'uk', 'x260k@teste.invalid'), (:'uv', 'x260v@teste.invalid');
insert into public.usuarios (id, nome, perfil, ativo, agencia_id) values (:'ua', 'Login A X260', 'agencia', true, :'aga'), (:'ub', 'Login B X260', 'agencia', true, :'agb'), (:'uk', 'Backoffice X260', 'backoffice', true, null), (:'uv', 'Vendedor X260', 'vendedor', true, null)
on conflict (id) do update set nome = excluded.nome, perfil = excluded.perfil, ativo = true, agencia_id = excluded.agencia_id;
insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX260a', 'anuncio_X260_A', 'asX260a', 'conjunto_X260_A', 'cX260a', 'campanha_X260_A', 'ACTIVE', now()),
       ('adX260b', 'anuncio_X260_B', 'asX260b', 'conjunto_X260_B', 'cX260b', 'campanha_X260_B', 'ACTIVE', now());
select sim.lead_novo('Ana X260', 'Oi, vi o anúncio', '5531988112601') as l1 \gset
select sim.lead_novo('Bia X260', 'Oi, vi o anúncio', '5531988112602') as l2 \gset
select sim.lead_novo('Caio X260', 'Oi, vi o anúncio', '5531988112603') as l3 \gset
update public.mari_conversas set origem = 'meta_ads', canal = 'whatsapp' where id in (:'l1', :'l2', :'l3');
select 'L-' || lead_numero as l1lead from public.mari_conversas where id = :'l1' \gset
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X260-' || id::text, telefone, case id when :'l2' then 'adX260b' else 'adX260a' end, 'ad', created_at from public.mari_conversas where id in (:'l1', :'l2', :'l3');
delete from public.mari_turnos where conversa_id in (:'l1', :'l3');   -- só as mensagens com hora marcada abaixo
-- L1: viável no portal às 10h de uma quarta, escolheu o plano às 10h05, o consultor escreveu às 10h45 (40 min: fora do prazo de 30).
-- Antes do interesse uma pessoa do time já tinha escrito (09h50): não conta. Depois, o cliente esperou 20 min por uma resposta.
update public.mari_conversas set nio_viab_resultado = 'viavel', nio_viab_em = '2026-12-09 10:00-03', cep = '36051198' where id = :'l1';
insert into public.mari_turnos (conversa_id, papel, texto, tags, created_at) values
  (:'l1', 'humano', 'Aqui é Ricardo, oi!', '{"sem_resposta": true}', '2026-12-09 09:50-03'),
  (:'l1', 'lead', 'Quero o Fibra', null, '2026-12-09 10:04-03'),
  (:'l1', 'mari', 'Boa escolha, o Fibra.', '{"plano_escolhido": "V-REG-FIBRA"}', '2026-12-09 10:05-03'),
  (:'l1', 'humano', 'Sou o consultor, vamos seguir?', '{"sem_resposta": true}', '2026-12-09 10:45-03'),
  (:'l1', 'lead', 'Vamos', null, '2026-12-09 10:50-03'),
  (:'l1', 'humano', 'Me passa o e-mail?', '{"sem_resposta": true}', '2026-12-09 11:10-03');
-- L3: o plano foi escolhido às 20h50 de uma quarta: o relógio corre 10 min até as 21h e o resto no dia seguinte, a partir das 9h
update public.mari_conversas set nio_viab_resultado = 'viavel', nio_viab_em = '2026-12-09 20:40-03', cep = '36051198' where id = :'l3';
insert into public.mari_turnos (conversa_id, papel, texto, tags, created_at) values
  (:'l3', 'mari', 'Boa escolha, o Fibra.', '{"plano_escolhido": "V-REG-FIBRA"}', '2026-12-09 20:50-03'),
  (:'l3', 'humano', 'Bom dia!', '{"sem_resposta": true}', '2026-12-10 09:15-03');
select sim.como('admin');
select public.meta_ads_campanha_dono('cX260a', 'agencia', :'aga') is not null and public.meta_ads_campanha_dono('cX260b', 'agencia', :'agb') is not null as ok \gset
insert into _x260 values ('adm_regua', public.regua_agencia(null, null, :'aga'));
select sim.como('servico');

-- agência A antes da liberação; comenta a conversa dela e tenta a da B
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x260 values ('a_regua_antes', public.regua_agencia(null, null, null)),
  ('a_grava', public.agencia_feedback_gravar(:'l1', 'O consultor demorou 40 minutos para entrar.'));
do $$ begin perform public.agencia_feedback_gravar((select id from public.mari_conversas where telefone = '5531988112602'), 'tentando a da outra agência');
  insert into _x260 values ('a_grava_b', '"passou"');
exception when others then insert into _x260 values ('a_grava_b', to_jsonb(sqlerrm)); end $$;
reset role; reset session authorization;
-- backoffice não escreve
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uk')::text, false);
set session authorization authenticator; set role authenticated;
do $$ begin perform public.agencia_feedback_gravar((select id from public.mari_conversas where telefone = '5531988112601'), 'backoffice tentando');
  insert into _x260 values ('k_grava', '"passou"');
exception when others then insert into _x260 values ('k_grava', to_jsonb(sqlerrm)); end $$;
insert into _x260 values ('k_regua', public.regua_agencia(null, null, null));
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uv')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x260 values ('v_regua', public.regua_agencia(null, null, null));
reset role; reset session authorization;
-- o admin responde
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'adm')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x260 values ('adm_grava', public.agencia_feedback_gravar(null, 'O cliente escolheu às 10h05 e o consultor entrou às 10h45: anotado.', null, :'l1lead'));
reset role; reset session authorization;
-- liberada: a agência A vê a régua dela; a B lê só os comentários dela
select sim.como('servico');
update public.config_meta_ads_regras set valor = 1 where parceiro_id = 'dharma' and chave = 'regua_agencia_liberada';
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x260 values ('a_regua_depois', public.regua_agencia(null, null, :'agb')), ('a_lista', public.agencia_feedback_lista()),
  ('a_tabela', to_jsonb(has_table_privilege('public.agencia_feedback', 'select')));
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ub')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x260 values ('b_lista', public.agencia_feedback_lista());
reset role; reset session authorization;
select sim.como('servico');
update public.config_meta_ads_regras set valor = 0 where parceiro_id = 'dharma' and chave = 'regua_agencia_liberada';
insert into _x260 values ('conferencia', public.conferencia_itens('dharma'));
update public.agencia_feedback set criado_em = now() - interval '2 days' where conversa_id = :'l1';
delete from public.agencia_feedback where conversa_id = :'l1' and de = 'dharma';
insert into _x260 values ('conferencia_sem_replica', public.conferencia_itens('dharma'));

select sim.confere('o relógio começa no interesse depois de viável e mede até a 1ª mensagem do consultor depois dele (40 min, fora do prazo)',
  (select x ->> 'inicio_em' is not null and (x ->> 'inicio_em')::timestamptz = '2026-12-09 10:05-03' and (x ->> 'assumiu_em')::timestamptz = '2026-12-09 10:45-03'
          and (x ->> 'ate_assumir_min')::numeric = 40 and x ->> 'prazo_status' = 'atrasou' and (x ->> 'prazo_em')::timestamptz = '2026-12-09 10:35-03'
          and x ->> 'interesse_como' = 'escolheu o plano' and (x ->> 'nivel')::int = 3 and (x ->> 'maior_espera_min')::numeric = 20
     from _x260, jsonb_array_elements(v -> 'linhas') x where k = 'adm_regua' and x ->> 'id' = :'l1'),
  (select x::text from _x260, jsonb_array_elements(v -> 'linhas') x where k = 'adm_regua' and x ->> 'id' = :'l1'));
select sim.confere('o relógio conta só no horário do time: interesse às 20h50, consultor às 9h15 do dia seguinte = 25 min, no prazo',
  (select (x ->> 'ate_assumir_min')::numeric = 25 and x ->> 'prazo_status' = 'no_prazo' and (x ->> 'prazo_em')::timestamptz = '2026-12-10 09:20-03'
     from _x260, jsonb_array_elements(v -> 'linhas') x where k = 'adm_regua' and x ->> 'id' = :'l3'),
  (select x::text from _x260, jsonb_array_elements(v -> 'linhas') x where k = 'adm_regua' and x ->> 'id' = :'l3'));
select sim.confere('antes de liberar, a agência não vê a régua; o admin e o backoffice veem (0547), com o nome das agências; o vendedor nunca',
  (select v is null from _x260 where k = 'a_regua_antes') and (select v is null from _x260 where k = 'v_regua')
    and (select jsonb_array_length(v -> 'linhas') = 3 and v -> 'agencias' ? :'aga' and v -> 'agencias' ? :'agb' from _x260 where k = 'k_regua') and (select jsonb_array_length(v -> 'linhas') = 2 from _x260 where k = 'adm_regua'),
  (select string_agg(k || '=' || coalesce(left(v::text, 60), 'nulo'), ' | ') from _x260 where k in ('a_regua_antes', 'k_regua', 'v_regua', 'adm_regua')));
select sim.confere('liberada, a agência vê só os leads dela (mesmo pedindo os da outra) e sem o nome de quem atendeu',
  (select v -> 'agencia' = 'true'::jsonb and jsonb_array_length(v -> 'linhas') = 2 and not (v::text like '%Ricardo%') and not (v ? 'agencias') from _x260 where k = 'a_regua_depois'),
  (select left(v::text, 300) from _x260 where k = 'a_regua_depois'));
select sim.confere('a agência comenta a conversa dela, não a da outra; o backoffice não escreve; o admin responde como Dharma (pelo nº do lead)',
  (select v ->> 'de' = 'agencia' from _x260 where k = 'a_grava') and (select v::text like '%não é de um anúncio%' from _x260 where k = 'a_grava_b')
    and (select v::text like '%Só a agência%' from _x260 where k = 'k_grava') and (select v ->> 'de' = 'dharma' from _x260 where k = 'adm_grava'),
  (select string_agg(k || '=' || left(v::text, 80), ' | ') from _x260 where k like '%grava%'));
select sim.confere('cada agência lê só os comentários das conversas dela, em ordem, e nunca a tabela direto',
  (select jsonb_array_length(v -> :'l1lead') = 2 and v -> :'l1lead' -> 0 ->> 'de' = 'agencia' and v -> :'l1lead' -> 1 ->> 'de' = 'dharma' from _x260 where k = 'a_lista')
    and (select v = '{}'::jsonb from _x260 where k = 'b_lista') and (select v = 'false'::jsonb from _x260 where k = 'a_tabela'),
  (select string_agg(k || '=' || left(v::text, 120), ' | ') from _x260 where k in ('a_lista', 'b_lista', 'a_tabela')));
select sim.confere('a conferência acusa o comentário da agência sem réplica há mais de 24 h, e não acusa o respondido',
  (select x ->> 'nivel' = 'ok' from _x260, jsonb_array_elements(v) x where k = 'conferencia' and x ->> 'codigo' = 'agencia_feedback_sem_replica')
    and (select x ->> 'nivel' = 'atencao' and x ->> 'texto' like '%L-%' from _x260, jsonb_array_elements(v) x where k = 'conferencia_sem_replica' and x ->> 'codigo' = 'agencia_feedback_sem_replica'),
  (select string_agg(k || '=' || (x ->> 'texto'), ' | ') from _x260, jsonb_array_elements(v) x where k like 'conferencia%' and x ->> 'codigo' = 'agencia_feedback_sem_replica'));
select sim.como('admin');
select sim.confere('a vigia da agência não acusa as funções novas', not exists (select 1 from jsonb_array_elements_text(public.agencia_leituras_indevidas()) a where a ~ 'regua|feedback'),
  (select public.agencia_leituras_indevidas()::text));
