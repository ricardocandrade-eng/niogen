-- id: X271
-- titulo: 0552 (Ricardo 16/12: "Pode consertar a Mari para não falar de biometria com empresa"): crédito negado, pedido aberto e aviso do cartão fora da janela não falam de biometria nem de CPF de parente com empresa; pessoa física segue como hoje
-- tipo: atual
-- A) crédito negado com a Mari atendendo: empresa
select sim.lead_pronto('Empresa A X271') as a \gset
select sim._servico();
update public.mari_conversas set segmento = 'empresas', mei = true, plano_escolhido = 'E-REG-FIBRA' where id = :'a';
select public.mari_credito_gravar(:'a', '{"resultado": "negado"}'::jsonb);
select sim.fila_rodar();
select sim.confere('negado em empresa: saiu o texto próprio',
  exists (select 1 from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_credito_negado_empresa'
           and status in ('pendente', 'executando', 'feita')),
  (select string_agg(coalesce(payload ->> 'texto_chave', '?') || ':' || status, ' | ') from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'mensagem'));
select sim.confere('negado em empresa: nada de biometria nem de parente, ao cliente ou na nota',
  not exists (select 1 from public.chatwoot_acoes where conversa_id = :'a' and momento = 'credito' and payload ->> 'content' ~* 'biometri|parente|familiar como'),
  (select string_agg(payload ->> 'content', ' | ') from public.chatwoot_acoes where conversa_id = :'a' and momento = 'credito'));
select sim.confere('negado em empresa: a Mari passa ao time na próxima fala',
  (select dados ->> 'credito_negado_avisado' = 'true' and dados ->> 'credito_negado_sistema' = 'true' from public.mari_conversas where id = :'a'), null);

-- B) (controle) pessoa física: o parente como titular, como hoje
select sim.lead_pronto('Pessoa B X271') as b \gset
select sim._servico();
select public.mari_credito_gravar(:'b', '{"resultado": "negado"}'::jsonb);
select sim.fila_rodar();
select sim.confere('pessoa física: segue o texto do parente',
  exists (select 1 from public.chatwoot_acoes where conversa_id = :'b' and payload ->> 'texto_chave' = 'bo_credito_negado' and payload ->> 'content' ~ 'biometria'), null);

-- C) pedido gravado antes da OS
select sim.lead_pronto('Empresa C X271') as c \gset
select sim._servico();
update public.mari_conversas set segmento = 'empresas', mei = false, plano_escolhido = 'E-REG-FIBRA' where id = :'c';
select sim.mari_handoff(:'c', 'dados_completos', '{}'::jsonb);
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'credito', '{"resultado":"aprovado"}');
select sim.como('admin');   -- "pedido" sozinho é só do admin (0111)
select public.backoffice_momento(sim.venda(:'c'), 'pedido', jsonb_build_object('pedido', 'PX' || sim._conv(:'c'), 'motivo', 'teste do cenário X271'))::text as rc \gset
select sim.confere('pedido de empresa: aviso próprio, sem etiqueta nem fala de link de biometria',
  exists (select 1 from public.chatwoot_acoes where conversa_id = :'c' and momento = 'pedido' and payload ->> 'texto_chave' = 'bo_pedido_empresa')
  and not exists (select 1 from public.chatwoot_acoes where conversa_id = :'c' and momento = 'pedido' and payload::text ~* 'biometria-pendente|link da biometria'),
  :'rc' || ' · ' || coalesce((select string_agg(payload::text, ' | ') from public.chatwoot_acoes where conversa_id = :'c' and momento = 'pedido'), 'nada'));

-- D) cartão fora da janela de 24 h: o template de empresa, nunca o que diz "Sua biometria foi aprovada"
select sim.como('servico');
select sim._servico();
select sim.confere('o template de empresa existe e não fala de biometria',
  (select corpo !~* 'biometri' and corpo ~ 'pedido da sua empresa' from public.config_templates_waba where nome = 'nio_cartao_cadastro_empresa'), null);
select sim.lead_pronto('Empresa D X271') as d \gset
select sim._servico();
update public.mari_conversas set segmento = 'empresas', mei = false, plano_escolhido = 'E-REG-FIBRA', forma_pagamento = 'cartao' where id = :'d';
select sim.mari_handoff(:'d', 'dados_completos', '{}'::jsonb);
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'d'), 'credito', '{"resultado":"aprovado"}');
select public.backoffice_momento(sim.venda(:'d'), 'os_agendar', jsonb_build_object('os', '93' || sim._conv(:'d'), 'dia', (current_date + 6)::text, 'periodo', '13:00', 'forma', 'cartao'));
select sim.fila_rodar();
select sim.passa(:'d', '2 days');
select sim._servico();
select coalesce(string_agg(x.proximo_passo || ':' || coalesce(x.template, '—'), ' | '), 'nada') as passos
  from public.mari_cadencia_avaliar(sim.meio_dia(), :'d') x \gset
select sim.confere('cartão com a janela fechada: template de empresa', :'passos' ~ 'nio_cartao_cadastro_empresa' and :'passos' !~ 'nio_cartao_cadastro( |$)', :'passos');
