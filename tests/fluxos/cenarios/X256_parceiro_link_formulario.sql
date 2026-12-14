-- id: X256
-- titulo: Link só de formulário do parceiro (0535): o parceiro gera e troca no Pocket; a chave não abre o Pocket nem mostra comissão; a venda entra no nome dele pela mesma porta, marcada "via formulario"; limite de consultas à parte; trocar, suspender ou desligar fecha
-- tipo: atual
-- Ricardo, 14/12 (parceiro Diego, com vários vendedores): "Ele teria apenas dois links: o dele, com acesso a tudo e esse só de
-- formulário para receber as vendas". Login do parceiro em request.jwt.claims e request.jwt.claim.sub (ver X221). Dados inventados.

select sim.como('servico');
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x256-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x256-' || :'par' || '@parceiros.niogen.app')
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
delete from public.vendas where cep = '99999256' or regexp_replace(coalesce(cliente_cpf_cnpj, ''), '\D', '', 'g') in ('52998224725', '11144477735');
delete from public.parceiro_viab_consultas where parceiro_ref = :'par';
delete from public.parceiro_form_links where parceiro_id = :'par';
update public.config_parceiros set consultas_por_dia = 1, consultas_por_dia_form = 2;

-- ── 1. o parceiro gera, no Pocket; um só por parceiro ──
-- (backoffice, e não vendedor: um vendedor do time pode ser também parceiro, com o mesmo login)
select sim.como('backoffice'); select set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
select sim.confere('quem não é parceiro não gera o link', sim.recusa('select public.parceiro_form_link(true)') is not null, '');
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select sim.confere('sem link, ver devolve vazio e não cria', public.parceiro_form_link() is null, '');
select public.parceiro_form_link(true) ->> 'chave' as k1 \gset
select sim.confere('gerar cria a chave; gerar de novo devolve a mesma',
  :'k1' ~ '^[0-9a-f]{64}$' and public.parceiro_form_link(true) ->> 'chave' = :'k1' and public.parceiro_form_link() ->> 'chave' = :'k1', :'k1');
select sim.confere('logado como parceiro, as funções do serviço são recusadas',
  sim.recusa(format('select public.parceiro_form_quem(%L)', :'k1')) is not null
  and sim.recusa(format('select public.parceiro_form_planos(%L, %L, %L, null)', :'k1', :'cid', :'uf')) is not null
  and sim.recusa(format('select public.parceiro_form_enviar(%L, %L::jsonb)', :'k1', '{}')) is not null
  and sim.recusa(format('select public._parceiro_form_como(%L)', :'k1')) is not null, '');
select sim.confere('anônimo e logado não executam as funções do serviço nem leem a tabela',
  not has_function_privilege('anon', 'public.parceiro_form_enviar(text, jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.parceiro_form_enviar(text, jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public._parceiro_form_como(text)', 'execute')
  and not has_function_privilege('anon', 'public.parceiro_form_link(boolean)', 'execute')
  and not has_table_privilege('authenticated', 'public.parceiro_form_links', 'select')
  and not has_table_privilege('anon', 'public.parceiro_form_links', 'select'), '');

-- ── 2. a chave só vale no formulário ──
select sim.como('servico'); select set_config('request.jwt.claim.sub', '', false);
select sim.confere('a chave do formulário NÃO abre o Pocket', public.parceiro_link_usar(:'k1') is null, '');
select public.parceiro_form_quem(:'k1', true) as q1 \gset
select sim.confere('a chave vale para o parceiro certo e conta a abertura',
  :'q1' = :'par' and (select usos = 1 from public.parceiro_form_links where chave = :'k1'), '');
select sim.confere('chave inventada não vale', public.parceiro_form_quem(repeat('0', 64)) is null and public.parceiro_form_quem(null) is null, '');

-- ── 3. consulta: limite à parte do limite do parceiro ──
select public.parceiro_viab_registrar(:'par', '99999256', '1', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":9}', null, true);
select public.parceiro_viab_registrar(:'par', '99999256', '2', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":9}', null, true);
select sim.confere('formulário no limite (2 de 2); o Pocket do parceiro continua com 0 de 1',
  not (public.parceiro_viab_cota(:'par', '99999256', '3', true) ->> 'pode')::boolean
  and (public.parceiro_viab_cota(:'par', '99999256', '3') ->> 'usadas')::int = 0
  and (public.parceiro_viab_cota(:'par', '99999256', '3') ->> 'pode')::boolean, '');
select public.parceiro_form_consultar(:'k1', '99999256', '1', null, :'cid', :'uf', null) as c1 \gset
select sim.confere('consulta: só pode_seguir, cobertura e mensagem', (:'c1'::jsonb ->> 'pode_seguir')::boolean and :'c1'::jsonb ->> 'cobertura' = 'tem'
  and (select array_agg(k order by k) from jsonb_object_keys(:'c1'::jsonb) k) = array['cobertura', 'mensagem', 'pode_seguir'], :'c1');

-- ── 4. planos sem comissão ──
select public.parceiro_form_planos(:'k1', :'cid', :'uf', null) as pls \gset
select sim.confere('planos da cidade, e a palavra comissão não aparece',
  jsonb_array_length(:'pls'::jsonb) > 0 and :'pls' !~* 'comiss' and :'pls'::jsonb @> jsonb_build_array(jsonb_build_object('plano_id', :'plano'::bigint)), left(:'pls', 200));
select sim.confere('depois de cada chamada a sessão volta a ser a do serviço',
  auth.role() = 'service_role' and coalesce(current_setting('request.jwt.claim.sub', true), '') = '', '');

-- ── 5. envio: entra no nome do parceiro; a resposta não mostra nada ──
select public.parceiro_form_enviar(:'k1', jsonb_build_object('cliente_nome', 'Cliente Form X256', 'cliente_doc', '529.982.247-25',
  'cliente_whatsapp', '32988256001', 'cep', '99999256', 'numero', '1', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
  'forma_pagamento', 'boleto', 'plano_id', :'plano')) as e1 \gset
select sim.confere('a resposta traz só a mensagem', (select array_agg(k) from jsonb_object_keys(:'e1'::jsonb) k) = array['mensagem'] and :'e1' like '%Enviada%', :'e1');
select id as v1 from public.vendas where cep = '99999256' and numero = '1' \gset
select sim.confere('a venda nasce igual à do Pocket, com a cobertura consultada',
  (select parceiro_id = :'par' and origem = 'parceiro_pap' and status = '0_qualificado' and dfv_viabilidade = 'viavel' from public.vendas where id = :'v1'), '');
select sim.confere('o evento guarda que veio pelo formulário, e o link conta a venda',
  (select detalhe ->> 'via' = 'formulario' and detalhe ->> 'parceiro_id' = :'par' from public.eventos_venda where venda_id = :'v1' and tipo = 'parceiro_enviou')
  and (select vendas = 1 from public.parceiro_form_links where chave = :'k1'), '');
select sim.confere('o mesmo cliente de novo é recusado, como no Pocket',
  sim.recusa(format('select public.parceiro_form_enviar(%L, %L::jsonb)', :'k1', jsonb_build_object('cliente_nome', 'Cliente Form X256', 'cliente_doc', '52998224725',
  'cliente_whatsapp', '32988256001', 'cep', '99999256', 'numero', '2', 'cidade', :'cid', 'uf', :'uf', 'plano_id', :'plano')::text)) like '%já está em atendimento%', '');
-- sem consulta (limite do dia acabou): entra a confirmar, com pendência
select public.parceiro_form_enviar(:'k1', jsonb_build_object('cliente_nome', 'Outro Form X256', 'cliente_doc', '11144477735',
  'cliente_whatsapp', '32988256002', 'cep', '99999256', 'numero', '3', 'cidade', :'cid', 'uf', :'uf', 'plano_id', :'plano'));
select sim.confere('limite acabou: a venda entra assim mesmo, com a pendência de confirmar a cobertura',
  exists (select 1 from public.vendas v join public.venda_pendencias x on x.venda_id = v.id and x.motivo = 'viabilidade_confirmar'
           where v.cep = '99999256' and v.numero = '3' and v.parceiro_id = :'par'), '');
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select sim.confere('as duas aparecem em Minhas vendas do parceiro',
  (select count(*) = 2 from public.parceiro_minhas_vendas() m join public.vendas v on v.id = m.venda_id where v.cep = '99999256'), '');

-- ── 6. fechar: trocar, suspender, desligar ──
select public.parceiro_form_link_trocar() ->> 'chave' as k2 \gset
select sim.como('servico'); select set_config('request.jwt.claim.sub', '', false);
select sim.confere('trocar: o antigo para na hora, com motivo; o novo vale',
  :'k2' <> :'k1' and public.parceiro_form_quem(:'k1') is null and public.parceiro_form_quem(:'k2') = :'par'::uuid
  and sim.recusa(format('select public.parceiro_form_planos(%L, %L, %L, null)', :'k1', :'cid', :'uf')) like '%não vale mais%'
  and (select revogado_motivo is not null from public.parceiro_form_links where chave = :'k1'), '');
update public.parceiros set status = 'suspenso', status_motivo = 'teste X256' where id = :'par';
select sim.confere('suspenso não entra', public.parceiro_form_quem(:'k2') is null, '');
update public.parceiros set status = 'ativo' where id = :'par';
select sim.confere('reativado volta com o mesmo link', public.parceiro_form_quem(:'k2') = :'par'::uuid, '');
update public.parceiros set status = 'desligado', status_motivo = 'teste X256' where id = :'par';
select sim.confere('desligado: o link é revogado sozinho',
  (select revogado_em is not null and revogado_motivo = 'parceiro desligado' from public.parceiro_form_links where chave = :'k2'), '');

-- ── 7. a gaveta do backoffice separa o Pocket do formulário ──
select sim.como('backoffice'); select set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
select public.parceiro_viab_resumo(:'par') as rs \gset
select sim.confere('resumo: 0 de 1 no Pocket, 2 de 2 no formulário, 2 vendas recebidas',
  (:'rs'::jsonb ->> 'hoje')::int = 0 and (:'rs'::jsonb ->> 'limite_dia')::int = 1 and (:'rs'::jsonb ->> 'form_hoje')::int = 2
  and (:'rs'::jsonb ->> 'form_limite_dia')::int = 2 and (:'rs'::jsonb ->> 'form_vendas')::int = 2, :'rs');
