-- id: X239
-- titulo: 0517 (Ricardo, 10/12: "Mostra o prazo vencido só para o admin, não para a agência"): na lista Conversa por conversa, o prazo da situação que já venceu vai para o admin e o backoffice, e não vai para a agência nem para a prévia "Ver como a agência"; prazo no futuro vai para todos
-- tipo: atual
select sim.como('servico');
update public.meta_ads_campanhas_dono set dono = 'dharma', classificada_em = now() where dono is distinct from 'dharma';
create temp table _x239 (k text primary key, v text);
grant all on _x239 to authenticated;
select id as aga from public.agencias order by criada_em, id limit 1 \gset

select gen_random_uuid() as ua \gset
insert into auth.users (id, email) values (:'ua', 'x239a@teste.invalid');
insert into public.usuarios (id, nome, perfil, ativo, agencia_id) values (:'ua', 'Login A X239', 'agencia', true, :'aga')
on conflict (id) do update set nome = excluded.nome, perfil = excluded.perfil, ativo = true, agencia_id = excluded.agencia_id;

insert into public.meta_ads_anuncios (ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, status_efetivo, atualizado_em)
values ('adX239a', 'AG_anuncio_X239_A', 'asX239a', 'AG_conjunto_X239_A', 'cX239a', 'AG_campanha_X239_A', 'ACTIVE', now());
insert into public.meta_ads_diario (dia, ad_id, ad_nome, adset_id, adset_nome, campanha_id, campanha_nome, gasto, impressoes, alcance, cliques, conversas, atualizado_em)
values ((now() at time zone 'America/Sao_Paulo')::date, 'adX239a', 'AG_anuncio_X239_A', 'asX239a', 'AG_conjunto_X239_A', 'cX239a', 'AG_campanha_X239_A', 30, 3000, 2000, 60, 1, now());
select sim.lead_novo('Ana X239', 'Oi, vi o anúncio', '5531990002391') as la \gset
update public.mari_conversas set origem = 'meta_ads', cep = '36010000', numero = '120' where id = :'la';
insert into public.meta_referrals (parceiro_id, wamid, telefone, ad_id, source_type, recebido_em)
select 'dharma', 'wamid.X239a', telefone, 'adX239a', 'ad', created_at from public.mari_conversas where id = :'la';
select sim.como('admin');
select public.meta_ads_campanha_dono('cX239a', 'agencia', :'aga') is not null as ok_a \gset
select sim.como('servico');

-- guarda o prazo de verdade e troca por um vencido (volta no fim)
select coalesce(prazo_em::text, '') as prazo_orig from public.lead_estado where conversa_id = :'la' order by em desc nulls last limit 1 \gset
create or replace function pg_temp.le(p text) returns void language plpgsql as $$
begin
  insert into _x239 values (p, (public.meta_ads_conversas(null, null) -> 'linhas' -> 0 ->> 'prazo_em'));
end $$;
create or replace function pg_temp.le_previa(p text, ag text) returns void language plpgsql as $$
begin
  insert into _x239 values (p, (public.meta_ads_conversas(null, null, true, ag) -> 'linhas' -> 0 ->> 'prazo_em'));
end $$;
create or replace function pg_temp.le_admin(p text) returns void language plpgsql as $$
begin
  insert into _x239 values (p, (select x ->> 'prazo_em' from jsonb_array_elements(public.meta_ads_conversas(null, null) -> 'linhas') x where x ->> 'ad_id' = 'adX239a'));
end $$;

update public.lead_estado set prazo_em = now() - interval '2 hours' where conversa_id = :'la';
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
select pg_temp.le('agencia_vencido');
reset role; reset session authorization;
select sim.como('admin');
set session authorization authenticator; set role authenticated;
select pg_temp.le_admin('admin_vencido'); select pg_temp.le_previa('previa_vencido', :'aga');
reset role; reset session authorization;
select sim.como('backoffice');
set session authorization authenticator; set role authenticated;
select pg_temp.le_admin('backoffice_vencido');
reset role; reset session authorization;
select sim.como('servico');
update public.lead_estado set prazo_em = now() + interval '2 hours' where conversa_id = :'la';
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ua')::text, false);
set session authorization authenticator; set role authenticated;
select pg_temp.le('agencia_futuro');
reset role; reset session authorization;
select sim.como('admin');
set session authorization authenticator; set role authenticated;
select pg_temp.le_admin('admin_futuro'); select pg_temp.le_previa('previa_futuro', :'aga');
reset role; reset session authorization;
select sim.como('backoffice');
set session authorization authenticator; set role authenticated;
select pg_temp.le_admin('backoffice_futuro');
reset role; reset session authorization;
select sim.como('servico');
update public.lead_estado set prazo_em = nullif(:'prazo_orig', '')::timestamptz where conversa_id = :'la';

select sim.confere('prazo vencido: a agência e a prévia "Ver como a agência" não recebem; admin e backoffice recebem',
  (select v from _x239 where k = 'agencia_vencido') is null and (select v from _x239 where k = 'previa_vencido') is null
    and (select v from _x239 where k = 'admin_vencido') is not null and (select v from _x239 where k = 'backoffice_vencido') is not null,
  (select string_agg(k || '=' || coalesce(v, 'nulo'), ' / ' order by k) from _x239 where k like '%vencido'));
select sim.confere('prazo no futuro: vai para todos (agência, prévia, admin e backoffice)',
  (select count(*) from _x239 where k like '%futuro' and v is not null) = 4,
  (select string_agg(k || '=' || coalesce(v, 'nulo'), ' / ' order by k) from _x239 where k like '%futuro'));
