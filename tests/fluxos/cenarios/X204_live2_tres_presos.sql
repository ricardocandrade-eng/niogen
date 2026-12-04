-- id: X204
-- titulo: 0487 (04/12): três presos na Live 2.0 — "Pediu para remarcar" termina com a data nova da Nio; conversa teste_duplicada não vira "responder"; venda apagada leva a situação gravada junto
-- tipo: atual
-- Ricardo, 04/12: "Todos foram tratados e não consigo tirá-los da Live" → "Sim, consertar". Casos reais: Juliana (L-918: remarcou na
-- Nio, operador leu 05/12 13h–18h, cliente confirmou, lead seguia "agendar instalação"), Bruno (idem, 11/12), "Ricardo" (conversa
-- teste_duplicada com "Cliente escreveu · responder") e "Cliente" (situação gravada de uma venda apagada pelo #zerar).

-- ── A. Preciso remarcar → a Nio grava a data nova → sai do "remarcar" sem o clique Agendar ──
select sim.venda_pronta('Remarca X204') as a \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'os_agendar', jsonb_build_object('os', '97' || sim._conv(:'a'), 'dia', (current_date + 4)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select count(*) from sim.cadencia(sim.meio_dia());
select sim.cliente_escreve(:'a', 'Preciso remarcar');
select sim.fila_rodar();
select coalesce((select status from public.v_leads where venda_id = sim.venda(:'a')), '') as st1 \gset
select sim.confere('o cliente pediu para remarcar: status remarcar', :'st1' = 'remarcar', :'st1');

-- a Nio regravou a visita (o cliente remarcou pelo WhatsApp da Nio) e o operador leu
select public.os_registrar_leitura('97' || sim._conv(:'a'), 'operador',
  jsonb_build_object('status_ordem', 'Em Aprovisionamento', 'status_agendamento', 'Agendamento Realizado',
                     'agendamento_data', (current_date + 7)::text, 'janela', '13:00 - 18:00', 'pendencia', ''));
select sim.fila_rodar();
select coalesce((select status from public.v_leads where venda_id = sim.venda(:'a')), '') as st2 \gset
select coalesce((select situacao || '/' || coalesce(vez, '-') from public.lead_estado where venda_id = sim.venda(:'a')), '') as le2 \gset
select sim.confere('data nova da Nio depois do pedido: sai do remarcar', :'st2' <> 'remarcar', :'st2');
select sim.confere('situação gravada volta a aguardar a instalação, com a vez da Nio', :'le2' like 'instalacao_aguardando/%' and :'le2' not like '%/time', :'le2');

-- pedir para remarcar DE NOVO, depois da data nova, volta a ser tarefa do time
select count(*) from sim.cadencia(sim.meio_dia());
select sim.cliente_escreve(:'a', 'Preciso remarcar');
select sim.fila_rodar();
select coalesce((select status from public.v_leads where venda_id = sim.venda(:'a')), '') as st3 \gset
select sim.confere('novo pedido de remarcar depois da data nova volta a valer', :'st3' = 'remarcar', :'st3');

-- ── B. conversa teste_duplicada: o cliente escreve e não vira tarefa ──
-- como no caso real: depois da Saída o Chatwoot foi reaberto com alguém do time de agente, e o cliente escreveu
select sim.lead_novo('Dupla X204') as t \gset
select sim.como('backoffice');
select public.lead_sair(:'t', null, 'teste_duplicada');
select sim.fila_rodar();
select sim.como('servico');
select sim.cliente_escreve(:'t', 'Oi, tudo bem?', false);
select sim.time_no_chatwoot(:'t', '{"status":"open","agente":"Atendente"}');
update public.mari_conversas set humano_atribuido = true where id = :'t';
select sim.fila_rodar();
select sim.confere('teste_duplicada: a fala do cliente não vira "responder" na jornada',
  not exists (select 1 from public.v_jornada j where j.conversa_id = :'t' and j.precisa_acao),
  coalesce((select string_agg(j.o_que_fazer, ' | ') from public.v_jornada j where j.conversa_id = :'t'), '-'));
-- o time fecha de novo no Chatwoot (as regras gerais da Saída são conferidas no fim)
update public.mari_conversas set humano_atribuido = false where id = :'t';
select sim.time_no_chatwoot(:'t', '{"status":"resolved","agente":""}');
select sim.fila_rodar();

-- ── C. venda apagada (#zerar de teste) leva a situação gravada junto ──
select sim.venda_pronta('Zera X204') as z \gset
select sim.venda(:'z') as zv \gset
select sim.confere('a venda tem situação gravada', exists (select 1 from public.lead_estado where venda_id = :'zv'), '');
select sim.como('servico');
delete from public.vendas where id = :'zv';
select sim.fila_rodar();
select sim.confere('venda apagada: nenhuma situação gravada aponta para ela',
  not exists (select 1 from public.lead_estado where venda_id = :'zv'), '');
select sim.confere('nenhum lead_estado órfão no banco',
  not exists (select 1 from public.lead_estado e where (e.venda_id is not null and not exists (select 1 from public.vendas v where v.id = e.venda_id))
                                                     or (e.conversa_id is not null and not exists (select 1 from public.mari_conversas c where c.id = e.conversa_id))), '');
