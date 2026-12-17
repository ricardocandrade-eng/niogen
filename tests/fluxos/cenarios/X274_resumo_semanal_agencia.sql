-- id: X274
-- titulo: 0555 (Ricardo, 16/12): toda segunda nasce um rascunho do resumo da agência com a semana anterior; a agência só vê depois que o admin libera, marca Ciente uma vez, e nunca vê o de outra agência; os avisos e a conferência cobram o que ficou parado
-- tipo: atual
select sim.como('servico');
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
update public.config_regras set valor = valor || '{"ligado": true, "max_por_rodada": 500}'::jsonb where chave = 'push';
create temp table _x274 (k text primary key, v jsonb);
grant all on _x274 to authenticated;
select id as aga, nome as aganome from public.agencias order by criada_em, id limit 1 \gset
select id as agb from public.agencias order by criada_em, id offset 1 limit 1 \gset
select id as adm from public.usuarios where perfil = 'admin' and ativo order by id limit 1 \gset
select gen_random_uuid() as ua, gen_random_uuid() as ub, gen_random_uuid() as uk \gset
insert into auth.users (id, email) values (:'ua', 'x274a@teste.invalid'), (:'ub', 'x274b@teste.invalid'), (:'uk', 'x274k@teste.invalid');
insert into public.usuarios (id, nome, perfil, ativo, agencia_id) values (:'ua', 'Login A X274', 'agencia', true, :'aga'), (:'ub', 'Login B X274', 'agencia', true, :'agb'),
  (:'uk', 'Backoffice X274', 'backoffice', true, null)
on conflict (id) do update set nome = excluded.nome, perfil = excluded.perfil, ativo = true, agencia_id = excluded.agencia_id;
insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX274a', 'anuncio_X274_A', 'asX274a', 'conjunto_X274_A', 'cX274a', 'campanha_X274_A', 'ACTIVE', now());
insert into public.meta_ads_diario (dia, ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, gasto, impressoes, cliques, conversas)
values ('2026-12-08', 'adX274a', 'anuncio_X274_A', 'asX274a', 'conjunto_X274_A', 'cX274a', 'campanha_X274_A', 1234.40, 10, 5, 10);
-- 10 conversas na semana de 07 a 13/12: 4 já eram da Nio, 3 sem cobertura, 1 com crédito negado, 2 em andamento; e 1 fora da semana
select sim.lead_novo('Lead X274 ' || g, 'Oi, vi o anúncio', '55319881274' || lpad(g::text, 2, '0')) from generate_series(1, 11) g;
update public.mari_conversas c set origem = 'meta_ads', canal = 'whatsapp', created_at = case when g = 11 then '2026-12-14 10:00-03'::timestamptz else '2026-12-08 10:00-03' end
  from generate_series(1, 11) g where c.telefone = '55319881274' || lpad(g::text, 2, '0');
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X274-' || id::text, telefone, 'adX274a', 'ad', created_at from public.mari_conversas where telefone like '55319881274__';
select sim.como('admin');
select public.meta_ads_campanha_dono('cX274a', 'agencia', :'aga') is not null as ok \gset
select sim._servico();
-- o desfecho de cada lead, direto na coluna (só nesta cópia, com os gatilhos desligados: eles recalculam a saída)
set session_replication_role = replica;
update public.mari_conversas c set funil_destino = case when g <= 4 then 'ja_cliente_nio' when g <= 7 then 'sem_cobertura' when g = 8 then 'credito_negado' else 'em_andamento' end
  from generate_series(1, 11) g where c.telefone = '55319881274' || lpad(g::text, 2, '0');
set session_replication_role = origin;
update public.push_subscriptions set ativo = false;
insert into public.push_subscriptions (perfil, endpoint, keys, ativo) values (:'adm', 'https://push.invalid/X274-adm', '{"p256dh":"x","auth":"y"}', true),
  (:'ua', 'https://push.invalid/X274-a', '{"p256dh":"x","auth":"y"}', true);

-- 1) a rotina: domingo e quinta não fazem; segunda faz; rodar de novo não duplica
select set_config('request.jwt.claims', '{}', false);
insert into _x274 values ('quinta', to_jsonb(public._agencia_resumo_rodar('2026-12-17'))), ('domingo', to_jsonb(public._agencia_resumo_rodar('2026-12-20')));
insert into _x274 values ('segunda', to_jsonb(public._agencia_resumo_rodar('2026-12-14')));
insert into _x274 values ('terca', to_jsonb(public._agencia_resumo_rodar('2026-12-15'))), ('claims', to_jsonb(coalesce(current_setting('request.jwt.claims', true), '')));
select id as r1 from public.agencia_resumos where agencia_id = :'aga' and de = '2026-12-07' \gset
insert into _x274 select 'r1', to_jsonb(r) from public.agencia_resumos r where id = :r1;
select sim.como('servico');
insert into _x274 values ('p1', public.push_pendentes()), ('p1b', public.push_pendentes());

-- 2) rascunho: a agência não vê nem marca; o backoffice não lista nem libera
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x274 values ('a_antes', public.agencia_resumo_ver()), ('a_lista', public.agencia_resumos_lista()), ('a_tabela', to_jsonb(has_table_privilege('public.agencia_resumos', 'select')));
do $$ begin perform public.agencia_resumo_ciente((select (v ->> 'id')::bigint from _x274 where k = 'r1')); insert into _x274 values ('a_ciente_antes', '"passou"');
exception when others then insert into _x274 values ('a_ciente_antes', to_jsonb(sqlerrm)); end $$;
do $$ begin perform public.agencia_resumo_mudar((select (v ->> 'id')::bigint from _x274 where k = 'r1'), 'liberar'); insert into _x274 values ('a_libera', '"passou"');
exception when others then insert into _x274 values ('a_libera', to_jsonb(sqlerrm)); end $$;
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uk')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x274 values ('k_lista', public.agencia_resumos_lista());
do $$ begin perform public.agencia_resumo_fazer('ag_1'); insert into _x274 values ('k_faz', '"passou"');
exception when others then insert into _x274 values ('k_faz', to_jsonb(sqlerrm)); end $$;
reset role; reset session authorization;

-- 3) o admin ajusta e libera
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'adm')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x274 values ('adm_lista', public.agencia_resumos_lista()), ('adm_libera', public.agencia_resumo_mudar(:r1, 'liberar', 'Texto ajustado pelo Ricardo para a agência.'));
do $$ begin perform public.agencia_resumo_mudar((select (v ->> 'id')::bigint from _x274 where k = 'r1'), 'salvar', 'mudando depois de liberar'); insert into _x274 values ('adm_tarde', '"passou"');
exception when others then insert into _x274 values ('adm_tarde', to_jsonb(sqlerrm)); end $$;
reset role; reset session authorization;
select sim.como('servico');
update public.agencia_resumos set liberado_em = now() - interval '4 days' where id = :r1;
insert into _x274 values ('p2', public.push_pendentes()), ('conf_parado', public.conferencia_itens('dharma'));

-- 4) a outra agência não vê nem marca; a dona vê, marca, e marcar de novo não é erro
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ub')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x274 values ('b_ver', public.agencia_resumo_ver());
do $$ begin perform public.agencia_resumo_ciente((select (v ->> 'id')::bigint from _x274 where k = 'r1')); insert into _x274 values ('b_ciente', '"passou"');
exception when others then insert into _x274 values ('b_ciente', to_jsonb(sqlerrm)); end $$;
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
insert into _x274 values ('a_ver', public.agencia_resumo_ver()), ('a_ciente', public.agencia_resumo_ciente(:r1));
insert into _x274 values ('a_ciente2', public.agencia_resumo_ciente(:r1)), ('a_ver2', public.agencia_resumo_ver());
reset role; reset session authorization;
select sim.como('servico');
insert into _x274 values ('p3', public.push_pendentes()), ('conf_ok', public.conferencia_itens('dharma'));

-- 5) rascunho novo toma o lugar do velho; liberar o novo tira o liberado sem Ciente; descartado não volta pela rotina
insert into public.agencia_resumos (agencia_id, de, ate, numeros, texto) values (:'aga', '2026-11-30', '2026-12-06', '{}', 'Rascunho velho esquecido');
select set_config('request.jwt.claims', '{}', false);
select public._agencia_resumo_criar(:'aga', '2026-12-08', '2026-12-14', 1, null) as r2 \gset
insert into _x274 select 'velho', to_jsonb(situacao) from public.agencia_resumos where texto = 'Rascunho velho esquecido';
insert into public.agencia_resumos (agencia_id, de, ate, numeros, texto, situacao, liberado_em) values (:'aga', '2026-11-23', '2026-11-29', '{}', 'Liberado sem ciente', 'liberado', now());
select sim.como('admin');
select public.agencia_resumo_mudar(:r2, 'liberar') is not null as ok \gset
insert into _x274 select 'liberado_velho', to_jsonb(situacao) from public.agencia_resumos where texto = 'Liberado sem ciente';
select public.agencia_resumo_mudar(:r2, 'descartar') is not null as ok \gset
update public.agencia_resumos set situacao = 'descartado' where id = :r1;
select set_config('request.jwt.claims', '{}', false);
insert into _x274 values ('descartado', to_jsonb(public._agencia_resumo_rodar('2026-12-14')));

create temp view _x274v as select k, x ->> 'endpoint' as ep, x -> 'payload' ->> 'gatilho' as g, x -> 'payload' as p from _x274, jsonb_array_elements(v) x where k ~ '^p\d';
select sim.confere('o rascunho nasce só na segunda (ou nos dois dias seguintes), um por semana, e não mexe em quem está logado',
  (select string_agg(k || v::text, ',' order by k) = 'domingo0,quinta0,segunda1,terca0' from _x274 where k in ('quinta', 'domingo', 'segunda', 'terca')) and (select v = '"{}"' from _x274 where k = 'claims'),
  (select string_agg(k || v::text, ',' order by k) from _x274 where k in ('quinta', 'domingo', 'segunda', 'terca', 'claims')));
select sim.confere('os números são os da semana anterior, sem contar a mesma pessoa duas vezes',
  (select v ->> 'de' = '2026-12-07' and v ->> 'ate' = '2026-12-13' and v -> 'numeros' @> '{"conversas": 10, "ja_nio": 4, "sem_cobertura": 3, "credito_negado": 1, "vendas": 0}'
          and (v -> 'numeros' ->> 'gasto')::numeric = 1234.40 from _x274 where k = 'r1'), (select (v -> 'numeros')::text from _x274 where k = 'r1'));
select sim.confere('o texto traz resultado, perdas e sugestões, sem comissão nem nome de cliente',
  (select t like '%Oi, ' || :'aganome' || '!%de 07/12 a 13/12%' and t like '%R$ 1.234 investidos, 10 conversas e nenhuma venda até agora.%' and t like '%8 das 10 conversas%'
          and t like '%1. Rever a localização%' and t like '%2. Incluir no anúncio%"anuncio_X274_A", 4 das 10%' and t !~* 'comiss|Lead X274|\mL-\d' from (select v ->> 'texto' as t from _x274 where k = 'r1') z),
  (select v ->> 'texto' from _x274 where k = 'r1'));
select sim.confere('rascunho: a agência não vê, não marca, não libera e não lê a tabela; o backoffice não lista nem faz',
  (select bool_and(coalesce(v, 'null') = 'null') from _x274 where k in ('a_antes', 'a_lista', 'k_lista')) and (select v = 'false' from _x274 where k = 'a_tabela')
    and (select v::text like '%não está mais disponível%' from _x274 where k = 'a_ciente_antes') and (select bool_and(v::text like '%Só o admin%') from _x274 where k in ('a_libera', 'k_faz')),
  (select string_agg(k || '=' || coalesce(left(v::text, 60), 'nulo'), ' | ') from _x274 where k ~ '^[ak]_'));
select sim.confere('o admin vê o rascunho na lista e, depois de liberar, o texto não muda mais',
  (select exists (select 1 from jsonb_array_elements(v) a, jsonb_array_elements(a -> 'resumos') r where a ->> 'id' = :'aga' and r ->> 'id' = :'r1' and r ->> 'situacao' = 'rascunho') from _x274 where k = 'adm_lista')
    and (select v::text like '%saiu do rascunho%' from _x274 where k = 'adm_tarde'), (select left(v::text, 300) from _x274 where k = 'adm_lista'));
select sim.confere('liberado: só a agência dona vê, com o texto ajustado, e marca Ciente; marcar de novo não dá erro',
  (select coalesce(v, 'null') = 'null' from _x274 where k = 'b_ver') and (select v::text like '%não está mais disponível%' from _x274 where k = 'b_ciente')
    and (select v ->> 'texto' = 'Texto ajustado pelo Ricardo para a agência.' and v ->> 'ciente_em' is null from _x274 where k = 'a_ver')
    and (select a.v ->> 'ciente_em' = b.v ->> 'ciente_em' and c.v ->> 'ciente_em' is not null from _x274 a, _x274 b, _x274 c where a.k = 'a_ciente' and b.k = 'a_ciente2' and c.k = 'a_ver2'),
  (select string_agg(k || '=' || coalesce(left(v::text, 90), 'nulo'), ' | ') from _x274 where k ~ '^(b_|a_ver|a_ciente)'));
select sim.confere('avisos: pronto, sem Ciente e Ciente, um de cada, só no aparelho do admin',
  (select string_agg(k || ':' || g, ',' order by k, g) = 'p1:resumo_pronto,p2:resumo_sem_ciente,p3:resumo_ciente' and bool_and(ep like '%X274-adm' and p ->> 'url' = 'metaads.html?de=push&resumo=1') from _x274v where g like 'resumo%'),
  (select string_agg(k || ':' || g || ' ' || ep, ' | ') from _x274v where g like 'resumo%'));
select sim.confere('a conferência acusa o liberado sem Ciente e se cala depois dele',
  (select x ->> 'nivel' = 'atencao' and x ->> 'texto' like '%sem Ciente%' from _x274, jsonb_array_elements(v) x where k = 'conf_parado' and x ->> 'codigo' = 'agencia_resumo_parado')
    and (select x ->> 'nivel' = 'ok' from _x274, jsonb_array_elements(v) x where k = 'conf_ok' and x ->> 'codigo' = 'agencia_resumo_parado'),
  (select string_agg(k || '=' || (x ->> 'texto'), ' | ') from _x274, jsonb_array_elements(v) x where k like 'conf%' and x ->> 'codigo' = 'agencia_resumo_parado'));
select sim.confere('rascunho velho e liberado velho saem de cena; o descartado não volta sozinho',
  (select bool_and(v = '"substituido"') from _x274 where k in ('velho', 'liberado_velho')) and (select v = '0' from _x274 where k = 'descartado'),
  (select string_agg(k || '=' || v::text, ' | ') from _x274 where k in ('velho', 'liberado_velho', 'descartado')));
select sim.como('admin');
select sim.confere('a vigia da agência não acusa as funções do resumo', not exists (select 1 from jsonb_array_elements_text(public.agencia_leituras_indevidas()) a where a ~ 'resumo'),
  (select public.agencia_leituras_indevidas()::text));
select sim.como('servico');
