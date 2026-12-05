-- id: X221
-- titulo: Pocket › Ver se tem Nio (0499): DFV com a fachada = verde (envia, DFV viável na venda); CEP com fachada viável mas não esta, ou dentro da mancha, ou qualquer dúvida = amarelo (envia com a pendência "Confirmar viabilidade com a Nio"); CEP sem fachada e fora da mancha = vermelho (não envia); só a service_role grava a consulta
-- tipo: atual
-- Ricardo, 05/12: "Se der viabilidade, ok, sinaliza o vendedor que pode seguir. Se der sem fachada e fora da mancha, já sinaliza a
-- inviabilidade. Se der: DFV próximo dos 200 metros ou dentro da mancha, sinaliza que a confirmação precisa ser realizada pelo
-- back office" · "Entra com pendência."

-- Na cópia local, auth.uid() lê request.jwt.claim.sub antes de request.jwt.claims (sem o nullif da produção) e o
-- parceiro_uid_suspender do envio deixa claim.sub = '' na sessão: por isso o login do parceiro vai nas duas variáveis.

-- ── 1. a regra (pura) ──
select sim.como('servico');
select sim.confere('fachada no DFV = verde',
  public._pocket_viab_veredito('{"viabilidade":"viavel","total_fachadas_no_cep":40}', null) ->> 'veredito' = 'verde', '');
select sim.confere('CEP com fachada viável, mas não este número = amarelo (200 m)',
  public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":12}', null) ->> 'motivo' = 'dfv_200m', '');
select sim.confere('CEP sem fachada, dentro de célula livre ou semi = amarelo (mancha)',
  public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"livre"}') ->> 'veredito' = 'amarelo'
  and public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"semi"}') ->> 'motivo' = 'dentro_da_mancha'
  and public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"conferir_no_mapa"}') ->> 'veredito' = 'amarelo', '');
select sim.confere('CEP sem fachada e fora da mancha a mais de 200 m = vermelho; a 150 m = amarelo',
  public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"fora","distancia_m":900}') ->> 'veredito' = 'vermelho'
  and public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"fora","distancia_m":150}') ->> 'veredito' = 'amarelo', '');
select sim.confere('célula bloqueada longe da borda = vermelho; perto da borda = amarelo',
  public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"bloqueada","borda_m":800}') ->> 'veredito' = 'vermelho'
  and public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"bloqueada","borda_m":60}') ->> 'veredito' = 'amarelo', '');
select sim.confere('dúvida nunca é vermelho: DFV sem resposta, sem ponto, UF sem mancha',
  public._pocket_viab_veredito(null, null) ->> 'veredito' = 'amarelo'
  and public._pocket_viab_veredito('{"erro":"timeout"}', null) ->> 'veredito' = 'amarelo'
  and public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"sem_ponto"}') ->> 'veredito' = 'amarelo'
  and public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"sem_carga"}') ->> 'veredito' = 'amarelo'
  and public._pocket_viab_veredito('{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', null) ->> 'veredito' = 'amarelo', '');

-- ── 2. montagem: parceiro ativo com login, termo aceito, cidade da área com plano de casa PF ──
select id as par from public.parceiros where status = 'ativo' order by auth_user_id is null, id limit 1 \gset
insert into auth.users (id, email)
select gen_random_uuid(), 'x221-' || :'par' || '@parceiros.niogen.app'
 where not exists (select 1 from public.parceiros where id = :'par' and auth_user_id is not null);
update public.parceiros set auth_user_id = (select id from auth.users where email = 'x221-' || :'par' || '@parceiros.niogen.app')
 where id = :'par' and auth_user_id is null;
select auth_user_id as uid from public.parceiros where id = :'par' \gset
insert into public.parceiro_aceites (parceiro_id, versao)
select :'par', c.termo_versao_vigente from public.config_parceiros c where c.termo_versao_vigente is not null
on conflict do nothing;
select a.cidade as cid, upper(a.uf) as uf, pl.id as plano
  from public.config_area a
  join public.config_planos pl on pl.cluster = a.cluster and pl.ativo and pl.variante in ('regular', 'oferta50') and pl.portfolio = 'varejo'
   and 'PF' = any (pl.segmentos) and pl.vigencia_inicio <= current_date and (pl.vigencia_fim is null or pl.vigencia_fim >= current_date)
 where a.ativo and a.bairro is null and a.cluster is not null
 order by a.id, pl.preco limit 1 \gset
delete from public.vendas where cep = '99999221' or regexp_replace(coalesce(cliente_cpf_cnpj, ''), '\D', '', 'g') in ('52998224725', '11144477735', '39053344705');
select sim.confere('montagem: parceiro com login, cidade e plano', :'uid' is not null and :'plano' is not null, :'cid');

-- ── 3. só a service_role grava a consulta ──
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select sim.confere('o parceiro não grava a consulta direto',
  sim.recusa(format('select public.parceiro_viab_registrar(%L, %L, %L, null, %L, null)', :'par', '99999221', '10', '{"viabilidade":"viavel"}')) is not null, '');
select sim.como('vendedor');
select sim.confere('login do NIOGEN também não grava a consulta',
  sim.recusa(format('select public.parceiro_viab_registrar(%L, %L, %L, null, %L, null)', :'par', '99999221', '10', '{"viabilidade":"viavel"}')) is not null, '');

-- ── 4. verde: envia, a venda nasce com DFV viável e sem pendência ──
select sim.como('servico');
select public.parceiro_viab_registrar(:'par', '99999-221', '10', null, '{"fonte":"api","viabilidade":"viavel","total_fachadas_no_cep":30,"classificacao":"ALTO"}', null) as rv \gset
select sim.confere('registrar verde devolve o veredito e o id', (:'rv'::jsonb) ->> 'veredito' = 'verde' and (:'rv'::jsonb) ? 'consulta_id', :'rv');
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_consultar_endereco('99999221', '10', null, :'cid', :'uf', null) as cv \gset
select sim.confere('consulta verde: pode seguir, cobertura tem', (:'cv'::jsonb) ->> 'cobertura' = 'tem' and ((:'cv'::jsonb) ->> 'pode_seguir')::boolean, :'cv');
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Cliente Verde X221', 'cliente_doc', '52998224725',
  'cliente_whatsapp', '32988221001', 'cep', '99999221', 'numero', '10', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
  'forma_pagamento', 'boleto', 'plano_id', :'plano')) ->> 'venda_id' as vv \gset
select sim.como('servico');
select sim.confere('venda verde: DFV viável (auto), sem pendência',
  exists (select 1 from public.vendas where id = :'vv' and dfv_viabilidade = 'viavel' and dfv_origem = 'auto' and dfv_classificacao = 'ALTO')
  and not exists (select 1 from public.venda_pendencias where venda_id = :'vv'), '');

-- ── 5. amarelo (200 m): envia com a pendência "Confirmar viabilidade com a Nio" ──
select public.parceiro_viab_registrar(:'par', '99999221', '20', null, '{"fonte":"api","viabilidade":"nao_encontrado","total_fachadas_no_cep":7}', null) as ra \gset
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_consultar_endereco('99999221', '20', null, :'cid', :'uf', null) as ca \gset
select sim.confere('consulta amarela: pode seguir, cobertura a confirmar, motivo 200 m',
  (:'ca'::jsonb) ->> 'cobertura' = 'confirmar' and ((:'ca'::jsonb) ->> 'pode_seguir')::boolean and (:'ca'::jsonb) ->> 'motivo' = 'dfv_200m', :'ca');
select public.parceiro_enviar_venda(jsonb_build_object('cliente_nome', 'Cliente Amarelo X221', 'cliente_doc', '11144477735',
  'cliente_whatsapp', '32988221002', 'cep', '99999221', 'numero', '20', 'cidade', :'cid', 'uf', :'uf', 'segmento', 'PF',
  'forma_pagamento', 'boleto', 'plano_id', :'plano')) as ea \gset
select sim.como('servico');
select sim.confere('venda amarela: pendência viabilidade_confirmar aberta para amanhã, DFV "não encontrado", mensagem diz que confirma',
  exists (select 1 from public.venda_pendencias pe where pe.venda_id = ((:'ea'::jsonb) ->> 'venda_id')::uuid and pe.motivo = 'viabilidade_confirmar'
           and pe.encerrada_em is null and pe.revisar_em = (now() at time zone 'America/Sao_Paulo')::date + 1 and pe.descricao like 'Pocket (parceiro):%')
  and exists (select 1 from public.vendas where id = ((:'ea'::jsonb) ->> 'venda_id')::uuid and dfv_viabilidade = 'nao_encontrado')
  and (:'ea'::jsonb) ->> 'mensagem' like '%confirma a cobertura%', :'ea');

-- ── 6. vermelho: não envia ──
insert into public.parceiro_viab_consultas (parceiro_ref, cep, numero, dfv, mancha, veredito, motivo)
values (:'par', '99999221', '30', '{"viabilidade":"nao_encontrado","total_fachadas_no_cep":0}', '{"situacao":"fora","distancia_m":2000}', 'vermelho', 'fora_da_mancha');
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'uid')::text, false), set_config('request.jwt.claim.sub', :'uid', false);
select public.parceiro_consultar_endereco('99999221', '30', null, :'cid', :'uf', null) as cr \gset
select sim.confere('consulta vermelha: não pode seguir, diz que está fora da área da Nio',
  not ((:'cr'::jsonb) ->> 'pode_seguir')::boolean and (:'cr'::jsonb) ->> 'cobertura' = 'sem' and (:'cr'::jsonb) ->> 'mensagem' like '%fora da área%', :'cr');
select sim.confere('envio vermelho é recusado',
  sim.recusa(format('select public.parceiro_enviar_venda(%L::jsonb)', jsonb_build_object('cliente_nome', 'Cliente Vermelho X221',
    'cliente_doc', '39053344705', 'cliente_whatsapp', '32988221003', 'cep', '99999221', 'numero', '30', 'cidade', :'cid', 'uf', :'uf',
    'segmento', 'PF', 'forma_pagamento', 'boleto', 'plano_id', :'plano'))) is not null, '');

-- ── 7. sem consulta (edge function fora do ar) = amarelo, como antes ──
select public.parceiro_consultar_endereco('99999221', '40', null, :'cid', :'uf', null) as cs \gset
select sim.confere('sem consulta registrada: pode seguir com o backoffice confirmando',
  ((:'cs'::jsonb) ->> 'pode_seguir')::boolean and (:'cs'::jsonb) ->> 'cobertura' = 'confirmar' and (:'cs'::jsonb) ->> 'motivo' = 'sem_consulta', :'cs');
select sim.como('servico');
