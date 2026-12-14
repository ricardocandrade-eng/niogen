-- id: X199
-- titulo: 0484 (03/12, caso L-641): depois da insistência da indicação, o "Sim" sem telefone recebe o pedido do nome e do WhatsApp (uma vez) em vez de encerrar calado; "não"/"obrigada" encerra em silêncio e não acende "cliente esperando"; outra fala vai ao time
-- tipo: atual
-- premissa (13/12): este cenário confere o caminho sem a recepção da Mari no pós-venda (0383). Na produção a chave está ligada desde
-- 04/12; o caminho ligado é conferido no X203.
update public.config_regras set valor = 'false' where chave = 'mari_pos_venda_recepcao';
select sim.venda_pronta('Maria X199') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '92' || sim._conv(:'c'), 'dia', (current_date + 2)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.passa(:'c', '2 days');
select sim.instalou(:'c');
select sim.espera(:'c', '90 minutes');
select sim.cliente_escreve(:'c', 'Tudo certo') as r0 \gset
select sim.fila_rodar();
select sim.cliente_escreve(:'c', 'Blz') as r1 \gset
select sim.fila_rodar();
select sim.confere('"Blz" depois do pedido: a Mari insiste uma vez (como antes)',
  exists (select 1 from public.chatwoot_acoes a where a.conversa_id = :'c' and a.payload ->> 'texto_chave' = 'indicacao_insistir'), '');

-- o caso L-641: "Sim" depois da insistência
select sim.cliente_escreve(:'c', 'Sim') as r2 \gset
select sim.fila_rodar();
select sim.confere('"Sim" depois da insistência: sai o pedido do nome e do WhatsApp',
  (select count(*) from public.chatwoot_acoes a where a.conversa_id = :'c' and a.payload ->> 'texto_chave' = 'indicacao_manda_contato') = 1,
  (select count(*)::text from public.chatwoot_acoes a where a.conversa_id = :'c' and a.payload ->> 'texto_chave' = 'indicacao_manda_contato'));
select sim.confere('o pedido de indicação continua aberto, esperando o contato',
  (select estado from public.pos_instalacao where conversa_id = :'c' order by criado_em desc limit 1) = 'pediu',
  (select estado from public.pos_instalacao where conversa_id = :'c' order by criado_em desc limit 1));

-- a cliente diz "Sim" de novo: não repete o pedido; encerra calado e não vira "cliente esperando"
select sim.cliente_escreve(:'c', 'Sim') as r3 \gset
select sim.fila_rodar();
select sim.confere('o pedido do contato sai uma vez só',
  (select count(*) from public.chatwoot_acoes a where a.conversa_id = :'c' and a.payload ->> 'texto_chave' = 'indicacao_manda_contato') = 1, '');
select sim.confere('2º "Sim" sem contato: a indicação encerra',
  (select estado from public.pos_instalacao where conversa_id = :'c' order by criado_em desc limit 1) = 'encerrada',
  (select estado from public.pos_instalacao where conversa_id = :'c' order by criado_em desc limit 1));
select sim.espera(:'c', '10 minutes');
select sim.confere('encerrada pelo sistema não acende "cliente esperando" (alarme da Mari / Pulso)',
  not exists (select 1 from public.v_mari_sem_resposta s where s.id = :'c'), '');

-- outro instalado: depois da insistência manda uma pergunta (sem telefone, sem "sim"/"não") → vai ao time, não some
select sim.venda_pronta('Joana X199') as d \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'d'), 'os_agendar', jsonb_build_object('os', '93' || sim._conv(:'d'), 'dia', (current_date + 2)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.passa(:'d', '2 days');
select sim.instalou(:'d');
select sim.espera(:'d', '90 minutes');
select sim.cliente_escreve(:'d', 'Tudo certo') as s0 \gset
select sim.fila_rodar();
select sim.cliente_escreve(:'d', 'Blz') as s1 \gset
select sim.fila_rodar();
select sim.cliente_escreve(:'d', 'Como faço pra trocar a senha do wifi?') as s2 \gset
select sim.fila_rodar();
select sim.confere('pergunta depois da insistência vai ao time (com_time)',
  (select estado from public.pos_instalacao where conversa_id = :'d' order by criado_em desc limit 1) = 'com_time',
  (select estado from public.pos_instalacao where conversa_id = :'d' order by criado_em desc limit 1));
select sim.confere('e a nota de pós-venda chama o time',
  exists (select 1 from public.chatwoot_acoes a where a.conversa_id = :'d' and a.momento = 'pos_venda' and a.tipo = 'nota'), '');
