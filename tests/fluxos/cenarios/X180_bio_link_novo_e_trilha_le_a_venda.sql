-- id: X180
-- titulo: 0462 (caso L-644, Ricardo 01/12: "Não recebeu as mensagens de biometria (...) Os dados do plano e do agendamento também continuam em branco na trilha dos dados coletados"): link NOVO de biometria (outro protocolo) avisa o cliente de novo, o mesmo protocolo nunca repete; e a trilha "Dados" enxerga forma de pagamento e período que estão na venda
-- tipo: atual

-- A) venda com o 1º link avisado; horas depois a Nio manda OUTRO link (outro protocolo): nota e aviso de novo
select sim.lead_com_venda('Adri X180') as a \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'credito', '{"resultado":"aprovado"}');
select sim.fila_rodar();
select regexp_replace(cliente_cpf_cnpj, '\D', '', 'g') as cpf from public.vendas where id = sim.venda(:'a') \gset
select to_char(now() at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI') as agora \gset
select to_char((now() - interval '5 hours') at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI') as antes \gset
select sim.como('servico');
select public.ged360_registrar(jsonb_build_array(jsonb_build_object('protocolo', 'X180A' || sim._conv(:'a'), 'cpf_cnpj', :'cpf',
  'data_envio', :'antes', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK ENVIADO')));
select sim.fila_rodar();
select count(*) as n1 from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'mensagem' and payload ->> 'texto_chave' like 'bo_ged_biometria%'
   and status in ('pendente', 'executando', 'feita') \gset
select sim.confere('1º link: o cliente recebeu o aviso (1 mensagem)', :n1 = 1, :'n1');
-- o 1º aviso foi há 5 horas (como no L-644: 13h40 e 18h30)
update public.chatwoot_acoes set criada_em = criada_em - interval '5 hours' where conversa_id = :'a';

select sim.como('servico');
select public.ged360_registrar(jsonb_build_array(
  jsonb_build_object('protocolo', 'X180A' || sim._conv(:'a'), 'cpf_cnpj', :'cpf', 'data_envio', :'antes', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK ENVIADO'),
  jsonb_build_object('protocolo', 'X180B' || sim._conv(:'a'), 'cpf_cnpj', :'cpf', 'data_envio', :'agora', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK ENVIADO')));
select sim.fila_rodar();
select count(*) as n2 from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'mensagem' and payload ->> 'texto_chave' like 'bo_ged_biometria%'
   and status in ('pendente', 'executando', 'feita') \gset
select sim.confere('link NOVO (outro protocolo): o cliente recebe o aviso de novo (2 no total)', :n2 = 2, :'n2');
select sim.confere('o aviso do link novo tem texto próprio ("um novo link")',
  exists (select 1 from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_ged_biometria_novo'
           and payload ->> 'content' ilike '%novo link da biometria%'), null);
select sim.confere('a nota ao time diz que é um NOVO link, com o protocolo',
  exists (select 1 from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'nota'
           and payload ->> 'content' like '%GED360%NOVO link%protocolo X180B%'),
  (select string_agg(left(payload ->> 'content', 90), ' | ') from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'nota'));

-- B) a leitura seguinte, igual (o robô lê a cada 5 min): não repete
select sim.como('servico');
select public.ged360_registrar(jsonb_build_array(
  jsonb_build_object('protocolo', 'X180A' || sim._conv(:'a'), 'cpf_cnpj', :'cpf', 'data_envio', :'antes', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK ENVIADO'),
  jsonb_build_object('protocolo', 'X180B' || sim._conv(:'a'), 'cpf_cnpj', :'cpf', 'data_envio', :'agora', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK ENVIADO')));
select sim.fila_rodar();
select count(*) as n3 from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'mensagem' and payload ->> 'texto_chave' like 'bo_ged_biometria%'
   and status in ('pendente', 'executando', 'feita') \gset
select sim.confere('o mesmo protocolo lido de novo não repete o aviso', :n3 = 2, :'n3');

-- C) a trilha "Dados" enxerga a forma de pagamento e o período que estão na venda (a conversa segue como estava)
select sim.lead_com_venda('Bia X180') as b \gset
select sim.como('servico');
update public.mari_conversas set forma_pagamento = null, instalacao_preferencia = null where id = :'b';
update public.vendas set forma_pagamento = null, instalacao_preferencia = null, instalacao_turno = null where id = sim.venda(:'b');
select sim.confere('antes do pedido: forma de pagamento e período faltam na trilha',
  (select count(*) from public.v_mari_quadro q, jsonb_array_elements(q.itens::jsonb) i
    where q.id = :'b' and i ->> 'codigo' in ('pagamento', 'periodo') and i ->> 'estado' = 'vazio') = 2,
  (select string_agg((i ->> 'codigo') || '=' || (i ->> 'estado'), ' ') from public.v_mari_quadro q, jsonb_array_elements(q.itens::jsonb) i where q.id = :'b'));
update public.vendas set forma_pagamento = 'boleto', instalacao_turno = 'tarde' where id = sim.venda(:'b');
select sim.confere('pedido feito (forma e período na venda): a trilha mostra os dois preenchidos',
  (select count(*) from public.v_mari_quadro q, jsonb_array_elements(q.itens::jsonb) i
    where q.id = :'b' and i ->> 'codigo' in ('pagamento', 'periodo') and i ->> 'estado' <> 'vazio') = 2,
  (select string_agg((i ->> 'codigo') || '=' || (i ->> 'estado'), ' ') from public.v_mari_quadro q, jsonb_array_elements(q.itens::jsonb) i where q.id = :'b'));
select sim.confere('a outra view da trilha (jornada) mostra o mesmo',
  (select count(*) from public.v_mari_quadro_jornada q, jsonb_array_elements(q.itens::jsonb) i
    where q.id = :'b' and i ->> 'codigo' in ('pagamento', 'periodo') and i ->> 'estado' <> 'vazio') = 2, null);
select sim.confere('a conversa não foi alterada (sem cópia de dado)',
  (select forma_pagamento is null and instalacao_preferencia is null from public.mari_conversas where id = :'b'), null);

-- D) lead SEM venda (a Mari atendendo, crédito aprovado gravado pelo backoffice): link novo também avisa de novo, uma vez
select sim.lead_pronto('Davi X180') as d \gset
select sim.como('backoffice');
select public.lead_registrar_consulta(:'d', 'credito', 'aprovado_todas');
select sim.fila_rodar();
select sim.confere('o lead segue sem venda', sim.venda(:'d') is null, null);
select public._so_digitos(dados ->> 'cpf') as cpfd from public.mari_conversas where id = :'d' \gset
select sim.como('servico');
select public.ged360_registrar(jsonb_build_array(jsonb_build_object('protocolo', 'X180C' || sim._conv(:'d'), 'cpf_cnpj', :'cpfd',
  'data_envio', :'agora', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK ENVIADO')));
select sim.fila_rodar();
update public.chatwoot_acoes set criada_em = criada_em - interval '5 hours' where conversa_id = :'d';
select sim.como('servico');
select public.ged360_registrar(jsonb_build_array(jsonb_build_object('protocolo', 'X180D' || sim._conv(:'d'), 'cpf_cnpj', :'cpfd',
  'data_envio', :'agora', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK ENVIADO')));
select sim.fila_rodar();
select sim.como('servico');
select public.ged360_registrar(jsonb_build_array(jsonb_build_object('protocolo', 'X180D' || sim._conv(:'d'), 'cpf_cnpj', :'cpfd',
  'data_envio', :'agora', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK ENVIADO')));
select sim.fila_rodar();
select count(*) as nd from public.chatwoot_acoes where conversa_id = :'d' and tipo = 'mensagem' and payload ->> 'texto_chave' like 'bo_ged_biometria%'
   and status in ('pendente', 'executando', 'feita') \gset
select sim.confere('lead sem venda: 1º link e link novo avisados, o mesmo protocolo não repete (2 no total)', :nd = 2, :'nd');
