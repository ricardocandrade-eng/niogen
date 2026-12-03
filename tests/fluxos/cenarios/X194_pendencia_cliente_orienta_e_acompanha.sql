-- id: X194
-- titulo: 0478 (03/12): OS em "Pendência Cliente" com código conhecido (7065 local fechado, 7029 agendamento) → lead em Pendência da Nio, Mari orienta o cliente a remarcar pelo WhatsApp da Nio (uma vez), código desconhecido só avisa o time, Nio reagendou → a marca sai
-- tipo: atual
-- Casos reais: L-644 (OS 12415506, 7065 – LOCAL FECHADO, boleto, visita cancelada) e L-946 (OS 12436072, 7029 – AGENDAMENTO DO PEDIDO,
-- cartão cadastrado depois, "Agendamento Realizado"): o L-946 ficou "aguardando instalação", em silêncio, até a visita.

-- ── A. 7065 · local fechado · visita cancelada (caso L-644) ──
select sim.venda_pronta('Local X194') as a \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'os_agendar', jsonb_build_object('os', '94' || sim._conv(:'a'), 'dia', current_date::text, 'periodo', '13:00', 'forma', 'boleto'));
select sim.fila_rodar();
select count(*) as msg_antes from public.chatwoot_acoes where venda_id = sim.venda(:'a') and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_os_pendencia_cliente' \gset
select sim.como('servico');
select public.os_registrar_leitura('94' || sim._conv(:'a'), 'operador',
  jsonb_build_object('status_ordem', 'Pendência Cliente', 'status_agendamento', 'Agendamento Cancelado',
                     'agendamento_data', current_date::text, 'janela', '13:00 - 18:00', 'pendencia', '7065 - LOCAL FECHADO'));
select coalesce(nio_pendencia_cod, '') as cod, coalesce(nio_pendencia_desc, '') as pdesc from public.vendas where id = sim.venda(:'a') \gset
select sim.confere('7065: a pendência da OS vai para a venda (código e texto)', :'cod' = '7065' and :'pdesc' = 'LOCAL FECHADO', :'cod' || ' · ' || :'pdesc');
select coalesce((select status from public.v_leads where venda_id = sim.venda(:'a')), '') as st \gset
select sim.confere('7065: o lead fica em Pendência da Nio (vez do time)', :'st' = 'pendencia_nio', :'st');
select count(*) as msg, coalesce(max(payload ->> 'content'), '') as txt from public.chatwoot_acoes
 where venda_id = sim.venda(:'a') and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_os_pendencia_cliente' \gset
select sim.confere('7065: a Mari orienta o cliente a remarcar pelo WhatsApp da Nio', :'msg'::int - :'msg_antes'::int = 1 and :'txt' like '%3605-1000%' and :'txt' like '%ningu%', :'txt');
select sim.confere('7065: o time recebe a nota na conversa',
  exists (select 1 from public.chatwoot_acoes where venda_id = sim.venda(:'a') and tipo = 'nota' and payload ->> 'content' like '%7065%'), '');
select sim.confere('7065: a mensagem nunca sai fora das 9h–21h',
  (select bool_and(executar_apos >= coalesce(public.mari_proximo_horario(a.criada_em, c.cidade), a.criada_em))
     from public.chatwoot_acoes a join public.mari_conversas c on c.id = a.conversa_id
    where a.venda_id = sim.venda(:'a') and a.tipo = 'mensagem' and a.payload ->> 'texto_chave' = 'bo_os_pendencia_cliente'), '');

-- a mesma leitura de novo não manda outra mensagem
select public.os_registrar_leitura('94' || sim._conv(:'a'), 'operador',
  jsonb_build_object('status_ordem', 'Pendência Cliente', 'status_agendamento', 'Agendamento Cancelado',
                     'agendamento_data', current_date::text, 'janela', '13:00 - 18:00', 'pendencia', '7065 - LOCAL FECHADO'));
select sim.confere('7065: a leitura repetida não repete a mensagem',
  (select count(*) from public.chatwoot_acoes where venda_id = sim.venda(:'a') and tipo = 'mensagem'
     and payload ->> 'texto_chave' = 'bo_os_pendencia_cliente') - :'msg_antes'::int = 1, '');

-- a Nio reagendou (o cliente remarcou): a marca sai e o lead volta a aguardar a instalação
select public.os_registrar_leitura('94' || sim._conv(:'a'), 'operador',
  jsonb_build_object('status_ordem', 'Em Aprovisionamento', 'status_agendamento', 'Agendamento Realizado',
                     'agendamento_data', (current_date + 3)::text, 'janela', '08:00 - 12:00', 'pendencia', ''));
select coalesce(nio_pendencia_cod, '') as cod2 from public.vendas where id = sim.venda(:'a') \gset
select coalesce((select status from public.v_leads where venda_id = sim.venda(:'a')), '') as st2 \gset
select sim.confere('reagendada na Nio: a pendência sai da venda e o lead deixa a Pendência da Nio', :'cod2' = '' and :'st2' <> 'pendencia_nio', :'st2');

-- ── B. 7029 · agendamento do pedido, com "Agendamento Realizado" (caso L-946) ──
select sim.venda_pronta('Agenda X194') as b \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'b'), 'os_agendar', jsonb_build_object('os', '95' || sim._conv(:'b'), 'dia', (current_date + 5)::text, 'periodo', '13:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select public.os_registrar_leitura('95' || sim._conv(:'b'), 'operador',
  jsonb_build_object('status_ordem', 'Pendência Cliente', 'status_agendamento', 'Agendamento Realizado',
                     'agendamento_data', (current_date + 5)::text, 'janela', '13:00 - 18:00', 'pendencia', '7029 - AGENDAMENTO DO PEDIDO'));
select coalesce((select status from public.v_leads where venda_id = sim.venda(:'b')), '') as st3 \gset
select sim.confere('7029 com "Agendamento Realizado": o lead sai de "aguardando instalação" para Pendência da Nio', :'st3' = 'pendencia_nio', :'st3');
select sim.confere('7029: a Mari orienta o cliente (agendamento a confirmar na Nio)',
  exists (select 1 from public.chatwoot_acoes where venda_id = sim.venda(:'b') and tipo = 'mensagem'
            and payload ->> 'texto_chave' = 'bo_os_pendencia_cliente' and payload ->> 'content' like '%3605-1000%'), '');

-- ── C. código que ainda não conhecemos: o time vê, a Mari não fala nada ──
select sim.venda_pronta('Novo X194') as n \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'n'), 'os_agendar', jsonb_build_object('os', '96' || sim._conv(:'n'), 'dia', (current_date + 2)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select public.os_registrar_leitura('96' || sim._conv(:'n'), 'operador',
  jsonb_build_object('status_ordem', 'Pendência Cliente', 'status_agendamento', 'Agendamento Cancelado',
                     'agendamento_data', (current_date + 2)::text, 'janela', '08:00 - 12:00', 'pendencia', '7999 - MOTIVO NOVO'));
select coalesce((select status from public.v_leads where venda_id = sim.venda(:'n')), '') as st4 \gset
select sim.confere('código desconhecido: o lead também fica em Pendência da Nio', :'st4' = 'pendencia_nio', :'st4');
select sim.confere('código desconhecido: nenhuma mensagem automática ao cliente',
  not exists (select 1 from public.chatwoot_acoes where venda_id = sim.venda(:'n') and tipo = 'mensagem'
                and payload ->> 'texto_chave' = 'bo_os_pendencia_cliente'), '');
