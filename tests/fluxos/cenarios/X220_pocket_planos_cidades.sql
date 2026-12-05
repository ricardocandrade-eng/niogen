-- id: X220
-- titulo: Pocket › Planos (0498): o parceiro ativo lê as cidades da área (config_area ativa, com cluster) e os planos vigentes com a SUA comissão; cidade desligada some; quem não é parceiro ativo não lê
-- tipo: atual
-- Ricardo, 05/12: "incluir no Pocket o portifólio de planos da Nio e as cidades cobertas, lembrando que deve ser voltado para uso do celular".

select sim.como('servico');
-- um parceiro ativo com login do Pocket (se a cópia não tiver, cria o login técnico)
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x220-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x220-' || :'par' || '@parceiros.niogen.app')
 where id = :'par' and auth_user_id is null;
select auth_user_id as uid from public.parceiros where id = :'par' \gset
select sim.confere('montagem: parceiro ativo com login', :'uid' is not null, '');

-- uma cidade da área desligada (não pode aparecer)
select id as area_off, cidade as cid_off, uf as uf_off from public.config_area where ativo and bairro is null order by id limit 1 \gset
update public.config_area set ativo = false where id = :'area_off';

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false);
select public.parceiro_tabela() as t \gset
select sim.confere('as cidades são as da área ativa, uma linha por cidade/UF',
  jsonb_array_length((:'t'::jsonb) -> 'cidades') =
    (select count(distinct (upper(uf), public.area_norm(cidade))) from public.config_area where ativo and bairro is null and cluster is not null),
  jsonb_array_length((:'t'::jsonb) -> 'cidades')::text);
select sim.confere('a cidade desligada não aparece',
  not exists (select 1 from jsonb_array_elements((:'t'::jsonb) -> 'cidades') c
               where c ->> 0 = upper(:'uf_off') and c ->> 1 = :'cid_off'
                 and not exists (select 1 from public.config_area a where a.ativo and upper(a.uf) = upper(:'uf_off') and a.cidade = :'cid_off')), '');
select sim.confere('os planos são os vigentes (regular/oferta50) e cada um traz a comissão DESTE parceiro',
  jsonb_array_length((:'t'::jsonb) -> 'planos') =
    (select count(*) from public.config_planos where ativo and variante in ('regular', 'oferta50')
       and vigencia_inicio <= current_date and (vigencia_fim is null or vigencia_fim >= current_date))
  and not exists (select 1 from jsonb_array_elements((:'t'::jsonb) -> 'planos') x
                   where (x ->> 'comissao')::numeric is distinct from public.parceiro_comissao_valor(:'par'::uuid, (x ->> 'id')::bigint)),
  jsonb_array_length((:'t'::jsonb) -> 'planos')::text);
select sim.confere('todo cluster de cidade tem plano de casa',
  not exists (select 1 from jsonb_array_elements((:'t'::jsonb) -> 'cidades') c
               where not exists (select 1 from jsonb_array_elements((:'t'::jsonb) -> 'planos') x
                                  where x ->> 'cluster' = c ->> 2 and x ->> 'portfolio' = 'varejo')), '');
select sim.confere('a observação interna do plano não vai para o Pocket',
  not exists (select 1 from jsonb_array_elements((:'t'::jsonb) -> 'planos') x where x ? 'observacao' or x ? 'obs'), '');

select sim.como('servico');
update public.parceiros set status = 'suspenso', status_motivo = 'teste X220' where id = :'par';
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false);
select sim.confere('parceiro suspenso não lê a tabela', sim.recusa('select public.parceiro_tabela()') is not null, '');
select sim.como('vendedor');
select sim.confere('login do NIOGEN (não parceiro) não lê pela porta do Pocket', sim.recusa('select public.parceiro_tabela()') is not null, '');
select sim.como('servico');
update public.parceiros set status = 'ativo' where id = :'par';
update public.config_area set ativo = true where id = :'area_off';
