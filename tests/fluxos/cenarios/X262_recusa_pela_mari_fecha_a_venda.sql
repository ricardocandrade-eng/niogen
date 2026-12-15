-- id: X262
-- titulo: 0543 (L-1133, Ricardo 15/12): cliente em Saída volta só para dizer que não tem interesse → a Mari passa recusa e a venda qualificada, sem pedido nem OS, sai junto com a conversa; se ele voltar, a venda volta; com pedido na Nio a venda fica para uma pessoa decidir
-- tipo: atual
select sim.lead_com_venda('Jane X262') as c \gset
select sim.como('backoffice');
select public.lead_sair(:'c', sim.venda(:'c'), 'sem_resposta');
select sim.fila_rodar();
select sim.passa(:'c', '2 days');
select sim.como('servico');
select sim.cliente_escreve(:'c', 'Não tenho interesse', false);
select sim.fila_rodar();
select sim.confere('o cliente voltou: a venda reabre em Qualificado', (select status = '0_qualificado' from public.vendas where id = sim.venda(:'c')), (select status from public.vendas where id = sim.venda(:'c')));
select sim.mari_handoff(:'c', 'recusa_compra');
select sim.fila_rodar();
select sim.confere('conversa e venda saem juntas, com o motivo',
  sim.lead_de(:'c') ->> 'destino' = 'saida' and (select status = 'saida' and saida_motivo = 'recusou' from public.vendas where id = sim.venda(:'c')),
  (select status || '/' || coalesce(saida_motivo, '-') from public.vendas where id = sim.venda(:'c')));
select sim.confere('a Conferência não acusa venda viva com lead em Saída',
  not exists (select 1 from jsonb_array_elements(public.conferencia_itens()) x where x ->> 'codigo' = 'venda_viva_lead_saida' and x ->> 'texto' like '%Jane%'), 'acusou');
select sim.confere('nada foi para mari_erros', not exists (select 1 from public.mari_erros where conversa_id = :'c' and no_n8n = '_porta_mari_destino'), (select string_agg(mensagem, ' | ') from public.mari_erros where conversa_id = :'c'));
select sim.passa(:'c', '1 day');
select sim.cliente_escreve(:'c', 'Pensei melhor, quero sim');
select sim.fila_rodar();
select sim.confere('se ele voltar a querer, conversa e venda voltam',
  sim.lead_de(:'c') ->> 'destino' = 'em_andamento' and (select status = '0_qualificado' and saida_motivo is null from public.vendas where id = sim.venda(:'c')),
  sim.lead_de(:'c')::text || ' ' || (select status from public.vendas where id = sim.venda(:'c')));

-- com pedido aberto na Nio a venda não é fechada pela Mari
select sim.lead_com_venda('Pedro X262') as p \gset
select sim.como('backoffice');
select public.lead_sair(:'p', sim.venda(:'p'), 'sem_resposta');
select sim.fila_rodar();
select sim.passa(:'p', '2 days');
select sim.como('servico');
select sim.cliente_escreve(:'p', 'Não quero mais', false);
select sim.fila_rodar();
update public.vendas set nio_pedido = '99X262' where id = sim.venda(:'p');
select sim.mari_handoff(:'p', 'recusa_compra');
select sim.fila_rodar();
select sim.confere('com pedido na Nio a venda fica e a Conferência cobra',
  (select status <> 'saida' from public.vendas where id = sim.venda(:'p'))
  and exists (select 1 from jsonb_array_elements(public.conferencia_itens()) x where x ->> 'codigo' = 'venda_viva_lead_saida' and x ->> 'texto' like '%Pedro%'),
  (select status from public.vendas where id = sim.venda(:'p')));
-- arruma para as regras gerais
select sim.como('backoffice');
select public.lead_sair(:'p', sim.venda(:'p'), 'recusou', 'desistiu', null, null, true);
select sim.fila_rodar();
