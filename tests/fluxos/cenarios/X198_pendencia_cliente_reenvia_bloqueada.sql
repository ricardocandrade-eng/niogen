-- id: X198
-- titulo: 0483 (03/12, caso L-644): a orientação da Pendência Cliente bloqueada por janela fechada (template em análise) sai por template quando a Meta aprova, na próxima leitura da OS; a bloqueada antiga sai da conferência; sem template, a leitura repetida não grava outra bloqueada
-- tipo: atual
update public.config_templates_waba set status = 'PENDING' where nome = 'nio_pendencia_cliente';
select sim.venda_pronta('Janela X198') as a \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'os_agendar', jsonb_build_object('os', '98' || sim._conv(:'a'), 'dia', current_date::text, 'periodo', '13:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select sim.passa(:'a', '25 hours');
select public.os_registrar_leitura('98' || sim._conv(:'a'), 'operador',
  jsonb_build_object('status_ordem', 'Pendência Cliente', 'status_agendamento', 'Agendamento Cancelado',
                     'agendamento_data', current_date::text, 'janela', '13:00 - 18:00', 'pendencia', '7065 - LOCAL FECHADO'));
select count(*) filter (where status = 'bloqueada') as bl, count(*) as tot from public.chatwoot_acoes
 where venda_id = sim.venda(:'a') and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_os_pendencia_cliente' \gset
select sim.confere('janela fechada e template em análise: a orientação fica bloqueada', :'bl'::int = 1 and :'tot'::int = 1, :'bl' || '/' || :'tot');

-- a leitura repetida, ainda sem template, não grava outra bloqueada
select public.os_registrar_leitura('98' || sim._conv(:'a'), 'operador',
  jsonb_build_object('status_ordem', 'Pendência Cliente', 'status_agendamento', 'Agendamento Cancelado',
                     'agendamento_data', current_date::text, 'janela', '13:00 - 18:00', 'pendencia', '7065 - LOCAL FECHADO'));
update public.os_andamento set pendencia = pendencia where pedido = '98' || sim._conv(:'a');
select sim.confere('sem template, a leitura repetida não grava outra bloqueada',
  (select count(*) from public.chatwoot_acoes where venda_id = sim.venda(:'a') and tipo = 'mensagem'
     and payload ->> 'texto_chave' = 'bo_os_pendencia_cliente') = 1, '');

-- a Meta aprova: na próxima passagem pelo gatilho, sai por template e a bloqueada sai da conferência
update public.config_templates_waba set status = 'APPROVED' where nome = 'nio_pendencia_cliente';
update public.os_andamento set pendencia = pendencia where pedido = '98' || sim._conv(:'a');
select count(*) filter (where status = 'pendente' and payload ->> 'template' = 'nio_pendencia_cliente') as pend,
       count(*) filter (where status = 'bloqueada') as bl2,
       count(*) filter (where status = 'cancelada') as canc
  from public.chatwoot_acoes
 where venda_id = sim.venda(:'a') and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_os_pendencia_cliente' \gset
select sim.confere('template aprovado: a orientação sai por template', :'pend'::int = 1, :'pend');
select sim.confere('a bloqueada antiga sai da conferência (substituída)', :'bl2'::int = 0 and :'canc'::int = 1, :'bl2' || '/' || :'canc');
select sim.confere('nunca fora das 9h–21h',
  (select bool_and(a.executar_apos >= coalesce(public.mari_proximo_horario(a.criada_em, c.cidade), a.criada_em))
     from public.chatwoot_acoes a join public.mari_conversas c on c.id = a.conversa_id
    where a.venda_id = sim.venda(:'a') and a.tipo = 'mensagem' and a.status = 'pendente'
      and a.payload ->> 'texto_chave' = 'bo_os_pendencia_cliente'), '');

-- e não repete depois de mandada
update public.os_andamento set pendencia = pendencia where pedido = '98' || sim._conv(:'a');
select sim.confere('depois de sair por template, não repete',
  (select count(*) from public.chatwoot_acoes where venda_id = sim.venda(:'a') and tipo = 'mensagem'
     and payload ->> 'texto_chave' = 'bo_os_pendencia_cliente' and status <> 'cancelada') = 1, '');
update public.config_templates_waba set status = 'PENDING' where nome = 'nio_pendencia_cliente';
