-- id: X176
-- titulo: 0457 (caso L-641, Ricardo 01/12: "o sistema disparou duas mensagens automáticas no meio da conversa com o humano"): com uma pessoa do time conduzindo, o aviso do crédito vira nota para ela (não vai ao cliente), a venda que nasce sozinha no crédito aprovado não dispara o alerta de golpe (ele sai na OS), e aviso automático espera a pessoa ficar 10 min sem escrever
-- tipo: novo

-- A) L-641: a pessoa conversa, consulta o crédito pela ficha e ele aprova — nada sai para o cliente
select sim.lead_pronto('Maria X176') as a \gset
select sim.como('servico');
update public.mari_conversas set plano_escolhido = null, forma_pagamento = null where id = :'a';
select sim.time_no_chatwoot(:'a', '{"agente":"Atendente"}');
select sim.time_fala_no_chatwoot(:'a', 'Me passa seu nome completo e CPF bem rapidinho que já peço agora');
select count(*) as antes from sim.envios where conversa = :'a' \gset
select sim.como('backoffice');
select public.lead_registrar_consulta(:'a', 'credito', 'aprovado_todas');
select sim.fila_rodar();
select sim.confere('crédito aprovado com a pessoa conduzindo: a venda nasceu sozinha (0356 não mudou)', sim.venda(:'a') is not null, null);
select sim.confere('o aviso do crédito NÃO foi ao cliente',
  not exists (select 1 from sim.envios where conversa = :'a' and texto ilike '%análise de crédito%')
  and not exists (select 1 from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'mensagem' and payload ->> 'texto_chave' like 'bo_credito%'),
  (select string_agg(n || ': ' || left(texto, 60), ' | ' order by n) from sim.envios where conversa = :'a'));
select sim.confere('a pessoa recebeu a nota com o texto pronto',
  (select count(*) from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'nota'
      and payload ->> 'rotulo' like 'aviso do crédito segurado%' and payload ->> 'content' like '%Texto pronto%análise de crédito%') = 1,
  (select string_agg(left(payload ->> 'content', 80), ' | ') from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'nota'));
select sim.confere('o resultado ficou marcado como avisado (a Mari não repete)',
  (select coalesce((dados ->> 'credito_aprovado_avisado')::boolean, false) from public.mari_conversas where id = :'a'), null);
select sim.confere('a venda automática NÃO disparou o alerta de golpe',
  not exists (select 1 from public.chatwoot_acoes where conversa_id = :'a' and payload ->> 'texto_chave' = 'bo_alerta_golpe'),
  (select string_agg(status || ' · ' || (payload ->> 'rotulo'), ' | ') from public.chatwoot_acoes where conversa_id = :'a' and payload ->> 'texto_chave' = 'bo_alerta_golpe'));
select sim.confere('a vez continua do time', sim.lead_de(:'a') ->> 'vez' = 'time', sim.lead_de(:'a')::text);

-- B) a OS é gravada: agora o pedido existe e o alerta de golpe sai, uma vez
select sim.como('backoffice');
select public.venda_dados_do_portal(sim.venda(:'a'), jsonb_build_object('plano', 'V-REG-FIBRA', 'forma', 'boleto'));
select public.backoffice_momento(sim.venda(:'a'), 'biometria', '{"resultado":"validada"}');
select public.backoffice_momento(sim.venda(:'a'), 'os', jsonb_build_object('os', '175' || sim._conv(:'a'), 'forma', 'boleto'));
select sim.passa(:'a', '11 minutes');
select sim.fila_rodar();
select sim.confere('com a OS gravada o alerta de golpe saiu uma vez',
  (select count(*) from sim.envios where conversa = :'a' and texto like '%DDD 62%') = 1,
  (select string_agg(n || ': ' || left(texto, 50), ' | ' order by n) from sim.envios where conversa = :'a'));

-- C) aviso automático (criado sem pessoa logada) com a pessoa escrevendo: espera; 10 min de silêncio dela: sai
select sim.lead_com_venda('Bia X176') as b \gset
select sim.time_no_chatwoot(:'b', '{"agente":"Atendente"}');
select sim.time_fala_no_chatwoot(:'b', 'Qual plano você escolheu?');
select sim.como('servico');
select public._golpe_alerta(c, c.venda_id, 'os', 'alerta de golpe (X176)') from public.mari_conversas c where c.id = :'b';
select sim.fila_rodar();
select sim.confere('pessoa escreveu agora: o aviso automático ficou na fila, segurado',
  (select count(*) from public.chatwoot_acoes where conversa_id = :'b' and payload ->> 'texto_chave' = 'bo_alerta_golpe'
      and status = 'pendente' and executar_apos > now() and payload ? 'segurada') = 1
  and not exists (select 1 from sim.envios where conversa = :'b' and texto like '%DDD 62%'),
  (select string_agg(status || ' · ' || (executar_apos - now()) || ' · ' || payload::text, ' | ') from public.chatwoot_acoes
    where conversa_id = :'b' and payload ->> 'texto_chave' = 'bo_alerta_golpe'));
select sim.passa(:'b', '11 minutes');
select sim.fila_rodar();
select sim.confere('10 min sem a pessoa escrever: o aviso saiu, uma vez',
  (select count(*) from sim.envios where conversa = :'b' and texto like '%DDD 62%') = 1,
  (select string_agg(n || ': ' || left(texto, 50), ' | ' order by n) from sim.envios where conversa = :'b'));

-- D) botão apertado por uma pessoa sai na hora, mesmo com ela escrevendo (nada mudou para o clique)
select sim.lead_com_venda('Caio X176') as d \gset
select sim.time_no_chatwoot(:'d', '{"agente":"Atendente"}');
select sim.time_fala_no_chatwoot(:'d', 'Vou abrir o seu pedido agora');
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'d'), 'assumir');
select public.backoffice_momento(sim.venda(:'d'), 'credito', '{"resultado":"aprovado"}');
select public.backoffice_momento(sim.venda(:'d'), 'biometria', '{"resultado":"validada"}');
select public.backoffice_momento(sim.venda(:'d'), 'os', jsonb_build_object('os', '176' || sim._conv(:'d'), 'forma', 'boleto'));
select sim.fila_rodar();
select sim.confere('mensagem do botão (criada pela pessoa) não fica segurada',
  not exists (select 1 from public.chatwoot_acoes where conversa_id = :'d' and tipo = 'mensagem' and payload ? 'segurada'),
  (select string_agg(status || ' · ' || (payload ->> 'rotulo'), ' | ') from public.chatwoot_acoes where conversa_id = :'d' and tipo = 'mensagem'));

-- F) o aviso do link da biometria nunca espera (lista "livres"): a Nio acabou de mandar o link e a pessoa está no portal
select sim.lead_com_venda('Fabi X176') as f \gset
select sim.time_no_chatwoot(:'f', '{"agente":"Atendente"}');
select sim.time_fala_no_chatwoot(:'f', 'Estou fazendo o seu pedido agora');
select sim.como('servico');
select public._bo_mensagem(gen_random_uuid(), 1, 'biometria', c.venda_id, c, 'bo_ged_biometria', '{}'::jsonb, null, null, 'aviso do link da biometria (X176)')
  from public.mari_conversas c where c.id = :'f';
select sim.fila_rodar();
select sim.confere('aviso da biometria sai na hora, mesmo com a pessoa escrevendo',
  exists (select 1 from sim.envios where conversa = :'f' and texto ilike '%biometria%')
  and not exists (select 1 from public.chatwoot_acoes where conversa_id = :'f' and payload ->> 'texto_chave' = 'bo_ged_biometria' and payload ? 'segurada'),
  (select string_agg(status || ' · ' || payload::text, ' | ') from public.chatwoot_acoes where conversa_id = :'f' and payload ->> 'texto_chave' = 'bo_ged_biometria'));

-- E) desligado na configuração: tudo volta a ser como antes (o aviso do crédito vai ao cliente em nome da pessoa)
select sim.como('servico');
update public.config_regras set valor = jsonb_set(valor, '{ligado}', 'false') where chave = 'aviso_pessoa_falando';
select sim.lead_pronto('Edu X176') as e \gset
select sim.time_no_chatwoot(:'e', '{"agente":"Atendente"}');
select sim.time_fala_no_chatwoot(:'e', 'Vou rodar seu crédito.');
select sim.como('backoffice');
select public.lead_registrar_consulta(:'e', 'credito', 'aprovado_todas');
select sim.fila_rodar();
select sim.confere('trava desligada: o aviso do crédito sai como antes',
  exists (select 1 from sim.envios where conversa = :'e' and texto ilike '%análise de crédito%'),
  (select string_agg(n || ': ' || left(texto, 50), ' | ' order by n) from sim.envios where conversa = :'e'));
select sim.como('servico');
update public.config_regras set valor = jsonb_set(valor, '{ligado}', 'true') where chave = 'aviso_pessoa_falando';
