-- id: X235
-- titulo: 0513 (Ricardo 10/12, caso L-1297): venda com crédito "aprovado" e o portal nega por débito na Nio — a extensão grava negado com o motivo; a venda fica negada, com evento e pendência "cadastro travado", nota ao time e nenhuma mensagem ao cliente; o negado comum segue pedindo outro CPF
-- tipo: atual

-- A) venda aprovada; o portal nega no CPF do titular por débito na Nio
select sim.lead_com_venda('Pai X235') as a \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'credito', '{"resultado": "aprovado", "origem": "ficha"}'::jsonb);
select sim.fila_rodar();
select count(*) as msg_antes from public.chatwoot_acoes where venda_id = sim.venda(:'a') and tipo = 'mensagem' \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'credito', '{"resultado": "negado", "motivo": "debito_nio", "origem": "extensao"}'::jsonb) ->> 'resumo' as res \gset
select sim.fila_rodar();
select sim.confere('débito: a venda passa a negado', (select credito_resultado from public.vendas where id = sim.venda(:'a')) = 'negado',
  (select credito_resultado from public.vendas where id = sim.venda(:'a')));
select sim.confere('débito: o resumo diz o motivo', :'res' like '%débito na Nio%', :'res');
select sim.confere('débito: evento na trilha', exists (select 1 from public.eventos_venda where venda_id = sim.venda(:'a') and tipo = 'credito_debito_nio'
  and detalhe ->> 'antes' = 'aprovado'), null);
select sim.confere('débito: pendência de cadastro travado, não de outro CPF',
  exists (select 1 from public.venda_pendencias where venda_id = sim.venda(:'a') and encerrada_em is null and motivo = 'cadastro_nio')
  and not exists (select 1 from public.venda_pendencias where venda_id = sim.venda(:'a') and encerrada_em is null and motivo = 'credito_outro_cpf'),
  (select string_agg(motivo, ', ') from public.venda_pendencias where venda_id = sim.venda(:'a') and encerrada_em is null));
select count(*) as msg_depois from public.chatwoot_acoes where venda_id = sim.venda(:'a') and tipo = 'mensagem' \gset
select sim.confere('débito: nenhuma mensagem nova ao cliente', :msg_depois = :msg_antes, :'msg_antes' || ' → ' || :'msg_depois');
select sim.confere('débito: nota ao time com a negociação',
  exists (select 1 from public.chatwoot_acoes where venda_id = sim.venda(:'a') and tipo = 'nota'
           and payload ->> 'content' like '%DÉBITO NA NIO%' and payload ->> 'content' like '%consultar o crédito de novo%'), null);

-- B) negado comum (sem motivo): continua a pendência de outro CPF
select sim.lead_com_venda('Filho X235') as b \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'b'), 'credito', '{"resultado": "negado", "origem": "extensao"}'::jsonb);
select sim.fila_rodar();
select sim.confere('negado comum: pendência de outro CPF',
  exists (select 1 from public.venda_pendencias where venda_id = sim.venda(:'b') and encerrada_em is null and motivo = 'credito_outro_cpf'),
  (select string_agg(motivo, ', ') from public.venda_pendencias where venda_id = sim.venda(:'b') and encerrada_em is null));
select sim.confere('negado comum: sem evento de débito',
  not exists (select 1 from public.eventos_venda where venda_id = sim.venda(:'b') and tipo = 'credito_debito_nio'), null);
