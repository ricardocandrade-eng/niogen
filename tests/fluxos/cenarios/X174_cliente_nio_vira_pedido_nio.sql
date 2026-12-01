-- id: X174
-- titulo: 0455 (Ricardo, 01/12): Saída "Já é cliente Nio" dada a quem só tinha pedido Nio em andamento troca para "Já tem pedido Nio" (CPF ou endereço) — só o admin, com motivo; o cliente não recebe mensagem e deixa de ficar silenciado
-- tipo: atual
-- 1) conversa sem venda: Saída "Já é cliente Nio" → o backoffice não troca; o admin troca, com motivo
select sim.lead_pronto('Cpf X174') as c \gset
select sim.como('backoffice');
select public.lead_sair(:'c', null, 'ja_cliente_nio', 'cliente ativo');
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('começa como cliente Nio', public._porta_situacao(:'c', null::uuid) = 'cliente_nio', public._porta_situacao(:'c', null::uuid));
select sim.como('backoffice');
select coalesce(sim.recusa(format($q$select public.lead_sair(%L, null, 'pedido_nio_cpf')$q$, :'c')), '') as rec \gset
select sim.confere('o backoffice não troca: é do admin', :'rec' ilike '%admin%', coalesce(nullif(:'rec', ''), 'aceitou'));
select sim.como('admin');
select coalesce(sim.recusa(format($q$select public.lead_sair(%L, null, 'pedido_nio_cpf')$q$, :'c')), '') as rec2 \gset
select sim.confere('o admin sem motivo: o banco pede o motivo', :'rec2' like '%MOTIVO_ADMIN%', coalesce(nullif(:'rec2', ''), 'aceitou'));
select count(*) as m0 from public.chatwoot_acoes a where a.conversa_id = :'c' and a.tipo = 'mensagem' \gset
select public.porta_motivo_preparar('teste do X174: o portal acusou pedido em andamento, não Nio instalada');
select public.lead_sair(:'c', null, 'pedido_nio_cpf');
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('virou Saída que pode voltar', public._porta_situacao(:'c', null::uuid) = 'saida_pode_voltar', public._porta_situacao(:'c', null::uuid));
select sim.confere('o motivo é pedido Nio no CPF', (select saida_motivo || '/' || funil_destino from public.mari_conversas where id = :'c') = 'pedido_nio_cpf/pedido_nio',
  (select coalesce(saida_motivo, 'null') || '/' || coalesce(funil_destino, 'null') from public.mari_conversas where id = :'c'));
select sim.confere('a troca não manda mensagem ao cliente', (select count(*) from public.chatwoot_acoes a where a.conversa_id = :'c' and a.tipo = 'mensagem') = :m0,
  (select count(*)::text from public.chatwoot_acoes a where a.conversa_id = :'c' and a.tipo = 'mensagem'));
select sim.confere('a etiqueta troca no Chatwoot', (sim.cw_de(:'c') -> 'etiquetas') ? 'saida-pedido-nio' and not ((sim.cw_de(:'c') -> 'etiquetas') ? 'saida-ja-cliente'), sim.cw_de(:'c')::text);
-- o cliente escreve depois: não fica mais em silêncio — fala fixa e a conversa abre para o time (0383)
select sim.passa(:'c', '1 day');
select sim.cliente_escreve(:'c', 'O pedido de lá foi cancelado') as r1 \gset
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('quem escreve depois vai para o time', exists (select 1 from public.chatwoot_acoes a where a.conversa_id = :'c'
  and a.tipo = 'mensagem' and a.payload ->> 'texto_chave' = 'volta_ao_time'), :'r1');
select sim.passa(:'c', '25 hours');
select public.porta('prazo:fora_fechar', :'c', null::uuid);
select sim.fila_rodar();
select sim.como('servico');

-- 2) lead com venda: troca para "pedido Nio no endereço" e a venda guarda o motivo novo
select sim.lead_com_venda('Endereco X174') as c2 \gset
select sim.como('backoffice');
select public.lead_sair(:'c2', sim.venda(:'c2'), 'ja_cliente_nio', 'cliente ativo', null, null, false);
select sim.fila_rodar();
select sim.como('admin');
select public.porta_motivo_preparar('teste do X174: pedido em andamento no endereço');
select public.lead_sair(:'c2', sim.venda(:'c2'), 'pedido_nio_endereco', null, null, 'correção de motivo', false);
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('com venda: pode voltar', public._porta_situacao(:'c2', null::uuid) = 'saida_pode_voltar', public._porta_situacao(:'c2', null::uuid));
select sim.confere('a venda guarda o motivo novo', (select status || '/' || saida_motivo from public.vendas where id = sim.venda(:'c2')) = 'saida/pedido_nio_endereco',
  (select coalesce(status, 'null') || '/' || coalesce(saida_motivo, 'null') from public.vendas where id = sim.venda(:'c2')));

-- 3) Saída definitiva (crédito negado) continua sem troca: não é este o caso
select sim.lead_pronto('Credito X174') as c3 \gset
select sim.como('backoffice');
select public.lead_sair(:'c3', null, 'credito_negado');
select sim.fila_rodar();
select sim.como('admin');
select public.porta_motivo_preparar('teste do X174: definitiva não troca');
select coalesce(sim.recusa(format($q$select public.lead_sair(%L, null, 'pedido_nio_cpf')$q$, :'c3')), '') as rec3 \gset
select sim.confere('Saída definitiva segue recusando a troca', :'rec3' <> '', 'aceitou');
select sim.como('servico');
