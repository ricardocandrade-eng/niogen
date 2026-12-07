-- id: X229
-- titulo: 0507 (Ricardo 07/12): duas agências na mesma conta da Meta — cada login lê só as campanhas da SUA agência (tabelas e funções de tela), não escolhe outra pelo parâmetro, a prévia do admin por agência dá o número de cada uma, login ou campanha de agência sem agência é recusado, e a vigia acusa se a separação sumir
-- tipo: atual
select sim.como('servico');
-- o cenário monta o próprio estado: toda campanha que já existe na cópia fica com a Dharma
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
create temp table _x229 (k text primary key, v text);
grant all on _x229 to authenticated;
select id as aga from public.agencias order by criada_em, id limit 1 \gset

-- quem não é admin não cadastra agência nem lê a lista
select sim.como('backoffice');
do $$ begin perform public.agencia_salvar(null, 'Agência X229 intrusa'); raise exception 'PASSOU'; exception when others then
  insert into _x229 values ('bo_salvar', sqlerrm); end $$;
do $$ begin perform public.agencias_lista(); raise exception 'PASSOU'; exception when others then
  insert into _x229 values ('bo_lista', sqlerrm); end $$;
select sim.como('servico');
select sim.confere('backoffice não cadastra agência nem lê a lista (só o admin)',
  (select v from _x229 where k = 'bo_salvar') <> 'PASSOU' and (select v from _x229 where k = 'bo_lista') <> 'PASSOU',
  (select string_agg(k || '=' || v, ' / ') from _x229 where k like 'bo_%'));

-- o admin cadastra a segunda agência
select sim.como('admin');
select public.agencia_salvar(null, 'Agência X229 B') ->> 'id' as agb \gset
do $$ begin perform public.agencia_salvar(null, ' agência x229 b '); raise exception 'PASSOU'; exception when others then
  insert into _x229 values ('nome_repetido', sqlerrm); end $$;
select sim.como('servico');
insert into _x229 values ('aga', :'aga'), ('agb', :'agb');
select sim.confere('a segunda agência nasce com id próprio e nome repetido é recusado',
  :'agb' <> :'aga' and (select v from _x229 where k = 'nome_repetido') <> 'PASSOU', :'agb' || ' / ' || (select v from _x229 where k = 'nome_repetido'));

-- com duas agências, login de agência SEM agência é recusado (com uma só, o banco preenche — é o que os cenários antigos usam)
do $$ begin
  update public.usuarios set perfil = 'agencia', agencia_id = null where id = (select id from public.usuarios where perfil = 'vendedor' order by id limit 1);
  raise exception 'PASSOU';
exception when others then insert into _x229 values ('login_sem_ag', sqlerrm); end $$;
select sim.confere('com duas agências, login de agência sem agência é recusado',
  (select v from _x229 where k = 'login_sem_ag') ~ 'qual agência', (select v from _x229 where k = 'login_sem_ag'));

-- um login para cada agência
select gen_random_uuid() as ua, gen_random_uuid() as ub \gset
insert into auth.users (id, email) values (:'ua', 'x229a@teste.invalid'), (:'ub', 'x229b@teste.invalid');
insert into public.usuarios (id, nome, perfil, ativo, agencia_id)
values (:'ua', 'Login A X229', 'agencia', true, :'aga'), (:'ub', 'Login B X229', 'agencia', true, :'agb')
on conflict (id) do update set nome = excluded.nome, perfil = excluded.perfil, ativo = true, agencia_id = excluded.agencia_id;
select sim.confere('perfil que não é agência nunca guarda agência (o banco limpa)',
  (select count(*) from public.usuarios where perfil <> 'agencia' and agencia_id is not null) = 0
    and (select count(*) from public.usuarios where perfil = 'agencia' and agencia_id is null) = 0, 'sobrou vínculo');

-- uma campanha de cada agência, com gasto e um lead de anúncio cada
insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX229a', 'AG_anuncio_X229_A', 'asX229a', 'AG_conjunto_X229_A', 'cX229a', 'AG_campanha_X229_A', 'ACTIVE', now()),
       ('adX229b', 'AG_anuncio_X229_B', 'asX229b', 'AG_conjunto_X229_B', 'cX229b', 'AG_campanha_X229_B', 'ACTIVE', now());
insert into public.meta_ads_diario (dia, ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, gasto, impressoes, alcance, cliques, conversas, atualizado_em)
values ((now() at time zone 'America/Sao_Paulo')::date, 'adX229a', 'AG_anuncio_X229_A', 'asX229a', 'AG_conjunto_X229_A', 'cX229a', 'AG_campanha_X229_A', 30, 3000, 2000, 60, 1, now()),
       ((now() at time zone 'America/Sao_Paulo')::date, 'adX229b', 'AG_anuncio_X229_B', 'asX229b', 'AG_conjunto_X229_B', 'cX229b', 'AG_campanha_X229_B', 70, 7000, 5000, 90, 1, now());
select sim.lead_novo('Ana X229', 'Oi, vi o anúncio', '5531990002291') as la \gset
select sim.lead_novo('Bia X229', 'Oi, vi o anúncio', '5531990002292') as lb \gset
update public.mari_conversas set origem = 'meta_ads' where id in (:'la', :'lb');
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X229a', telefone, 'adX229a', 'ad', created_at from public.mari_conversas where id = :'la';
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X229b', telefone, 'adX229b', 'ad', created_at from public.mari_conversas where id = :'lb';

-- com duas agências, "é da agência" sem dizer qual é recusado; dizendo, grava
select sim.como('admin');
do $$ begin perform public.meta_ads_campanha_dono('cX229a', 'agencia'); raise exception 'PASSOU'; exception when others then
  insert into _x229 values ('dono_sem_ag', sqlerrm); end $$;
select public.meta_ads_campanha_dono('cX229a', 'agencia', :'aga') ->> 'agencia_id' as dono_a \gset
select public.meta_ads_campanha_dono('cX229b', 'agencia', :'agb') ->> 'agencia_id' as dono_b \gset
select (select count(*) from jsonb_array_elements(public.meta_ads_campanhas_lista()) x
         where (x ->> 'campanha_id' = 'cX229a' and x ->> 'agencia_id' = :'aga') or (x ->> 'campanha_id' = 'cX229b' and x ->> 'agencia_nome' = 'Agência X229 B')) as lista_ok \gset
select (select (x ->> 'logins')::int * 10 + (x ->> 'campanhas')::int from jsonb_array_elements(public.agencias_lista()) x where x ->> 'id' = :'agb') as lista_b \gset
select sim.como('servico');
select sim.confere('campanha "da agência" sem dizer qual é recusada; dizendo, cada campanha fica com a sua agência',
  (select v from _x229 where k = 'dono_sem_ag') ~ 'qual agência' and :'dono_a' = :'aga' and :'dono_b' = :'agb' and :lista_ok = 2 and :lista_b = 11,
  (select v from _x229 where k = 'dono_sem_ag') || ' / ' || :'dono_a' || ' / ' || :'dono_b' || ' / ' || :'lista_ok' || ' / ' || :'lista_b');

-- o que cada login lê, com o RLS valendo. p_outra = a agência do outro, que ele tenta pedir pelo parâmetro.
create or replace function pg_temp.le(p text, p_outra text) returns void language plpgsql as $$
declare q bigint;
begin
  insert into _x229 values
    (p || ':diario', (select count(*) from public.meta_ads_diario)::text),
    (p || ':diario_a', (select count(*) from public.meta_ads_diario where campanha_id = 'cX229a')::text),
    (p || ':diario_b', (select count(*) from public.meta_ads_diario where campanha_id = 'cX229b')::text),
    (p || ':anuncios', (select coalesce(string_agg(ad_id, ',' order by ad_id), '') from public.meta_ads_anuncios)),
    (p || ':camp', (select coalesce(string_agg(c, ',' order by c), '') from public.agencia_campanhas() c)),
    (p || ':camp_outra', (select coalesce(string_agg(c, ',' order by c), '') from public.agencia_campanhas(p_outra) c)),
    (p || ':res', public.meta_ads_resultado()::text),
    (p || ':graf', public.meta_ads_graficos(null, null)::text),
    (p || ':graf_outra', public.meta_ads_graficos(null, null, true, p_outra)::text),
    (p || ':atend', public.meta_ads_atendimento(null, null)::text),
    (p || ':mot', public.meta_ads_motivos_saida(null, null)::text),
    (p || ':funil', public.funil_anuncio_destino(null, null, true, p_outra)::text),
    (p || ':dia', (select coalesce(sum(gasto), 0) from public.meta_ads_dia())::text),
    (p || ':dia_outra', (select coalesce(sum(gasto), 0) from public.meta_ads_dia(true, p_outra))::text);
  begin
    q := (select count(*) from public.agencias);
  exception when others then q := -1;
  end;
  insert into _x229 values (p || ':agencias', q::text);
end $$;

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
select pg_temp.le('A', :'agb');
reset role; reset session authorization;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ub')::text, false);
set session authorization authenticator; set role authenticated;
select pg_temp.le('B', :'aga');
reset role; reset session authorization;

-- a prévia do admin, por agência e com as duas juntas; e o admin sem a prévia
select sim.como('admin');
set session authorization authenticator; set role authenticated;
select public.meta_ads_resultado(true, :'aga')::text as pa_res, public.meta_ads_graficos(null, null, true, :'aga')::text as pa_graf,
       public.meta_ads_atendimento(null, null, true, :'aga')::text as pa_atend, public.meta_ads_motivos_saida(null, null, true, :'aga')::text as pa_mot,
       (select coalesce(sum(gasto), 0) from public.meta_ads_dia(true, :'aga'))::text as pa_dia,
       public.meta_ads_resultado(true, :'agb')::text as pb_res, public.meta_ads_graficos(null, null, true, :'agb')::text as pb_graf,
       (select coalesce(sum(gasto), 0) from public.meta_ads_dia(true, :'agb'))::text as pb_dia,
       (select coalesce(sum(gasto), 0) from public.meta_ads_dia(true))::text as pt_dia,
       (select coalesce(string_agg(c, ',' order by c), '') from public.agencia_campanhas(:'agb') c) as pb_camp,
       (select coalesce(string_agg(c, ',' order by c), '') from public.agencia_campanhas() c) as pt_camp \gset
reset role; reset session authorization;
select sim.como('servico');

select sim.confere('a agência A lê só a campanha dela nas tabelas da Meta',
  (select v from _x229 where k = 'A:diario_a')::int >= 1 and (select v from _x229 where k = 'A:diario_b') = '0'
    and (select v from _x229 where k = 'A:diario') = (select v from _x229 where k = 'A:diario_a')
    and (select v from _x229 where k = 'A:anuncios') = 'adX229a' and (select v from _x229 where k = 'A:camp') = 'cX229a',
  (select string_agg(k || '=' || v, ', ' order by k) from _x229 where k in ('A:diario', 'A:diario_a', 'A:diario_b', 'A:anuncios', 'A:camp')));
select sim.confere('a agência B lê só a campanha dela nas tabelas da Meta',
  (select v from _x229 where k = 'B:diario_b')::int >= 1 and (select v from _x229 where k = 'B:diario_a') = '0'
    and (select v from _x229 where k = 'B:diario') = (select v from _x229 where k = 'B:diario_b')
    and (select v from _x229 where k = 'B:anuncios') = 'adX229b' and (select v from _x229 where k = 'B:camp') = 'cX229b',
  (select string_agg(k || '=' || v, ', ' order by k) from _x229 where k in ('B:diario', 'B:diario_a', 'B:diario_b', 'B:anuncios', 'B:camp')));
select sim.confere('as funções de tela dão a cada agência só o que é dela (gasto 30 e 70, 1 conversa cada)',
  (select v from _x229 where k = 'A:dia')::numeric = 30 and (select v from _x229 where k = 'B:dia')::numeric = 70
    and (select sum((x ->> 'n')::int) from jsonb_array_elements((select v from _x229 where k = 'A:res')::jsonb -> 'conversas') x) = 1
    and (select sum((x ->> 'n')::int) from jsonb_array_elements((select v from _x229 where k = 'B:res')::jsonb -> 'conversas') x) = 1
    and ((select v from _x229 where k = 'A:atend')::jsonb -> 'total' ->> 'conversas')::int = 1
    and (select sum((x ->> 'gasto')::numeric) from jsonb_array_elements((select v from _x229 where k = 'A:graf')::jsonb -> 'midia') x) = 30
    and (select sum((x ->> 'gasto')::numeric) from jsonb_array_elements((select v from _x229 where k = 'B:graf')::jsonb -> 'midia') x) = 70,
  (select string_agg(k || '=' || v, ', ' order by k) from _x229 where k in ('A:dia', 'B:dia')));
select sim.confere('nenhuma função entrega a uma agência o nome, o id ou o gasto da campanha da outra',
  (select string_agg(v, ' ') from _x229 where k like 'A:%') !~ '(X229_B|cX229b|adX229b)'
    and (select string_agg(v, ' ') from _x229 where k like 'B:%') !~ '(X229_A|cX229a|adX229a)',
  coalesce((select string_agg(k, ',') from _x229 where (k like 'A:%' and v ~ '(X229_B|cX229b|adX229b)') or (k like 'B:%' and v ~ '(X229_A|cX229a|adX229a)')), ''));
select sim.confere('a agência não escolhe outra agência pelo parâmetro (o banco ignora e devolve só a dela)',
  (select v from _x229 where k = 'A:camp_outra') = 'cX229a' and (select v from _x229 where k = 'B:camp_outra') = 'cX229b'
    and (select v from _x229 where k = 'A:dia_outra')::numeric = 30 and (select v from _x229 where k = 'B:dia_outra')::numeric = 70
    and (select v from _x229 where k = 'A:graf_outra')::jsonb = (select v from _x229 where k = 'A:graf')::jsonb
    and (select v from _x229 where k = 'B:graf_outra')::jsonb = (select v from _x229 where k = 'B:graf')::jsonb,
  (select string_agg(k || '=' || v, ', ' order by k) from _x229 where k in ('A:camp_outra', 'B:camp_outra', 'A:dia_outra', 'B:dia_outra')));
select sim.confere('a agência não lê a lista de agências', (select v from _x229 where k = 'A:agencias') in ('0', '-1') and (select v from _x229 where k = 'B:agencias') in ('0', '-1'),
  (select v from _x229 where k = 'A:agencias') || ' / ' || (select v from _x229 where k = 'B:agencias'));
select sim.confere('a prévia do admin por agência dá exatamente o número de cada agência; sem escolher, as duas juntas',
  :'pa_res'::jsonb = (select v from _x229 where k = 'A:res')::jsonb and :'pa_graf'::jsonb = (select v from _x229 where k = 'A:graf')::jsonb
    and :'pa_atend'::jsonb = (select v from _x229 where k = 'A:atend')::jsonb and :'pa_mot'::jsonb = (select v from _x229 where k = 'A:mot')::jsonb
    and :'pa_dia'::numeric = 30 and :'pb_res'::jsonb = (select v from _x229 where k = 'B:res')::jsonb
    and :'pb_graf'::jsonb = (select v from _x229 where k = 'B:graf')::jsonb and :'pb_dia'::numeric = 70
    and :'pt_dia'::numeric = 100 and :'pb_camp' = 'cX229b' and :'pt_camp' = 'cX229a,cX229b',
  :'pa_dia' || ' / ' || :'pb_dia' || ' / ' || :'pt_dia' || ' / ' || :'pb_camp' || ' / ' || :'pt_camp');

-- agência com login ou campanha não é desativada; a vigia continua limpa e acusa se a separação sumir
select sim.como('admin');
do $$ begin perform public.agencia_salvar((select v from _x229 where k = 'agb'), 'Agência X229 B', false); raise exception 'PASSOU'; exception when others then
  insert into _x229 values ('desativar', sqlerrm); end $$;
select sim.como('servico');
select sim.confere('agência com login ou campanha não é desativada', (select v from _x229 where k = 'desativar') ~ 'Antes de desativar', (select v from _x229 where k = 'desativar'));
select sim.confere('conferência: nenhuma leitura indevida com as duas agências', public.agencia_leituras_indevidas() = '[]'::jsonb, public.agencia_leituras_indevidas()::text);
create or replace function public.agencia_campanhas(p_agencia_id text)
returns setof text language sql stable security definer set search_path = public as $$
  select d.campanha_id from public.meta_ads_campanhas_dono d
   where d.dono = 'agencia' and ((select public.sou_agencia()) or coalesce((select public.meu_perfil()), '') in ('admin', 'backoffice'))
$$;
select sim.confere('conferência: agencia_campanhas() sem a separação por agência é acusada',
  public.agencia_leituras_indevidas()::text ~ 'deixou de separar', public.agencia_leituras_indevidas()::text);

-- a campanha volta para a Dharma (chamada antiga, de 2 argumentos): a agência deixa de vê-la e o vínculo some
select sim.como('admin');
select public.meta_ads_campanha_dono('cX229b', 'dharma') ->> 'agencia_id' is null as voltou \gset
select sim.como('servico');
select sim.confere('campanha devolvida à Dharma perde o vínculo com a agência',
  :'voltou'::boolean and (select agencia_id is null and dono = 'dharma' from public.meta_ads_campanhas_dono where campanha_id = 'cX229b'), 'ficou vínculo');
