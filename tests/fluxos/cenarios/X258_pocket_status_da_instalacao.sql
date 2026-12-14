-- id: X258
-- titulo: Pocket (0538): em Minhas vendas, a venda com OS mostra o mesmo status da tela Instalações (Agendada, Em campo, Aguardando pagamento, Pendência, Instalada, Cancelada), com dia, janela, texto da Nio e a pendência; sem OS nada muda
-- tipo: atual
-- Ricardo, 14/12: "Ele precisa ver os mesmos status que vejo no Niogen, na tela Instalações" · "A pendência precisa aparecer inline".
-- A regra espelha docs/assets/vendasos.js. Na cópia local, o login do parceiro vai em duas variáveis (ver X221). Dados inventados.

select sim.como('servico');
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x258-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x258-' || :'par' || '@parceiros.niogen.app')
 where id = :'par' and auth_user_id is null;
select auth_user_id as uid from public.parceiros where id = :'par' \gset
insert into public.parceiro_aceites (parceiro_id, versao)
select :'par', c.termo_versao_vigente from public.config_parceiros c where c.termo_versao_vigente is not null on conflict do nothing;
select a.cidade as cid, upper(a.uf) as uf, pl.id as plano
  from public.config_area a
  join public.config_planos pl on pl.cluster = a.cluster and pl.ativo and pl.variante in ('regular', 'oferta50') and pl.portfolio = 'varejo'
   and 'PF' = any (pl.segmentos) and pl.vigencia_inicio <= current_date and (pl.vigencia_fim is null or pl.vigencia_fim >= current_date)
 where a.ativo and a.bairro is null and a.cluster is not null
 order by a.id, pl.preco limit 1 \gset
delete from public.vendas where cep = '99999258';

-- o parceiro envia a venda pelo Pocket
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Maria Clara Souza X258', 'cliente_doc', '52998224725',
  'cliente_whatsapp', '32988258001', 'cep', '99999258', 'numero', '1', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
  'forma_pagamento', 'boleto', 'plano_id', :'plano')) ->> 'venda_id' as vv \gset

-- as duas leituras, guardadas em funções do cenário (cada uma com o seu login)
create or replace function pg_temp.pocket(p_uid text, p_venda uuid) returns jsonb language plpgsql as $f$
declare r jsonb;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', p_uid)::text, false), set_config('request.jwt.claim.sub', p_uid, false);
  select to_jsonb(x) into r from public.parceiro_minhas_vendas() x where x.venda_id = p_venda;
  perform sim.como('servico');
  perform set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
  return r;
end $f$;

select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('sem OS: a coluna vem vazia e o status é o de sempre', :'p'::jsonb -> 'os' = 'null'::jsonb and :'p'::jsonb ->> 'status_texto' = 'Enviada', :'p');

-- monta a OS e troca o que a Nio diz dela
select (now() at time zone 'America/Sao_Paulo')::date as hoje \gset
update public.vendas set nio_viab_resultado = 'viavel', credito_resultado = 'aprovado', biometria_status = 'validada', nio_pedido = '99258001', nio_os = '99258001',
       instalacao_agendada_para = ((:'hoje'::date + 1)::text || ' 08:00-03')::timestamptz where id = :'vv';
create or replace function pg_temp.nio(p_venda uuid, p_estado text, p_ordem text, p_agend text, p_pend text, p_dia date) returns void language sql as $f$
  delete from public.os_andamento where venda_id = p_venda;
  insert into public.os_andamento (pedido, venda_id, estado, status_ordem, status_agendamento, pendencia, agendamento_data, janela, mudou_em)
  values ('99258001', p_venda, p_estado, p_ordem, p_agend, p_pend, p_dia, '08:00 - 12:00', now()),
         ('99258999', p_venda, 'cancelada', 'Cancelado', null, null, p_dia, '13:00 - 18:00', now() + interval '1 minute');   -- pedido antigo, refeito
$f$;

delete from public.venda_pendencias where venda_id = :'vv';
select pg_temp.nio(:'vv', 'agendada', 'Em Aprovisionamento', 'Atribuído', null, :'hoje'::date + 1);
select pg_temp.pocket(:'uid', :'vv') -> 'os' as o \gset
select sim.confere('agendada: dia, janela e texto da Nio; vale o pedido que é a OS da venda, não o antigo',
  :'o'::jsonb ->> 'situacao' = 'agendada' and :'o'::jsonb ->> 'nome' = 'Agendada' and (:'o'::jsonb ->> 'pilula')::boolean and :'o'::jsonb ->> 'os' = '99258001'
  and :'o'::jsonb ->> 'data' = (:'hoje'::date + 1)::text and :'o'::jsonb ->> 'janela' = '08h–12h'
  and :'o'::jsonb ->> 'status_nio' = 'Em Aprovisionamento · Atribuído' and :'o'::jsonb ->> 'pendencia' is null, :'o');

select pg_temp.nio(:'vv', 'pendencia_cliente', 'Pendência Cliente', 'Agendamento Cancelado', '7017 - CLIENTE SOLICITA OUTRA DATA', :'hoje'::date);
select pg_temp.pocket(:'uid', :'vv') -> 'os' as o \gset
select sim.confere('pendência (o exemplo do Ricardo): status e código com o texto da Nio',
  :'o'::jsonb ->> 'nome' = 'Pendência' and :'o'::jsonb ->> 'status_nio' = 'Pendência Cliente · Agendamento Cancelado'
  and :'o'::jsonb ->> 'pendencia' = '7017 - CLIENTE SOLICITA OUTRA DATA', :'o');

select pg_temp.nio(:'vv', 'pendencia_cliente', 'Pendência Cliente', 'Agendamento Cancelado', null, :'hoje'::date);
update public.vendas set nio_pendencia_cod = '7065', nio_pendencia_desc = 'LOCAL FECHADO' where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') -> 'os' as o \gset
select sim.confere('pendência lida pelo OSAB (sem código no andamento): usa o da venda', :'o'::jsonb ->> 'pendencia' = '7065 - LOCAL FECHADO', :'o');
update public.vendas set nio_pendencia_cod = null, nio_pendencia_desc = null where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') -> 'os' as o \gset
select sim.confere('pendência sem código em lugar nenhum: diz isso, não inventa', :'o'::jsonb ->> 'pendencia' = 'a Nio não informou o código', :'o');

select pg_temp.nio(:'vv', 'agendada', 'Em Aprovisionamento', 'Atribuído', null, :'hoje'::date - 1);
select pg_temp.pocket(:'uid', :'vv') -> 'os' as o \gset
select sim.confere('a data passou sem baixa: Pendência, com o motivo', :'o'::jsonb ->> 'situacao' = 'pendencia' and :'o'::jsonb ->> 'pendencia' like 'a data (%) passou sem baixa da Nio', :'o');

select pg_temp.nio(:'vv', 'em_campo', 'Em Aprovisionamento', 'Em deslocamento', null, :'hoje'::date);
select pg_temp.pocket(:'uid', :'vv') -> 'os' ->> 'nome' as n1 \gset
select pg_temp.nio(:'vv', 'aguardando_pagamento', 'Aguardando Pagamento', null, null, null);
update public.vendas set instalacao_agendada_para = null where id = :'vv';
select pg_temp.pocket(:'uid', :'vv') -> 'os' ->> 'nome' as n2 \gset
select pg_temp.nio(:'vv', 'aberta', 'Em Aprovisionamento', null, null, null);
select pg_temp.pocket(:'uid', :'vv') -> 'os' ->> 'nome' as n3 \gset
select pg_temp.nio(:'vv', 'cancelada', 'Cancelado', null, null, null);
select pg_temp.pocket(:'uid', :'vv') -> 'os' ->> 'nome' as n4 \gset
select sim.confere('em campo, aguardando pagamento, sem data e cancelada pela Nio', :'n1' = 'Em campo' and :'n2' = 'Aguardando pagamento' and :'n3' = 'Sem data' and :'n4' = 'Cancelada',
  :'n1' || ' · ' || :'n2' || ' · ' || :'n3' || ' · ' || :'n4');

-- pendência aberta pelo nosso time: só o nome do motivo, nunca a descrição
select pg_temp.nio(:'vv', 'agendada', 'Em Aprovisionamento', 'Atribuído', null, :'hoje'::date + 1);
insert into public.venda_pendencias (venda_id, motivo, descricao, quem_destrava, revisar_em)
select :'vv', codigo, 'nota interna X258', quem_destrava, :'hoje'::date + 1 from public.config_motivos_pendencia where codigo = 'viabilidade_confirmar';
select pg_temp.pocket(:'uid', :'vv') as p \gset
select sim.confere('pendência do nosso time: aparece o motivo, e a nota interna não vaza',
  :'p'::jsonb -> 'os' ->> 'pendencia' like 'em espera: %' and :'p' not like '%nota interna%', :'p'::jsonb ->> 'os');

select sim.confere('a função interna não é de quem está logado', not has_function_privilege('authenticated', 'public._pocket_os(uuid, text)', 'execute')
  and not has_function_privilege('anon', 'public.parceiro_minhas_vendas()', 'execute') and has_function_privilege('authenticated', 'public.parceiro_minhas_vendas()', 'execute'), '');
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select sim.confere('parceiro_resumo segue respondendo', (public.parceiro_resumo() ->> 'status') = 'ativo', '');
select sim.como('servico'); select set_config('request.jwt.claim.sub', '', false);
