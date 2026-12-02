-- id: X181
-- titulo: 0463 (caso L-644, Ricardo 01/12: "Veja por que o aviso da instalação demora 4 minutos" → "Sim, na hora"): OS gravada com a agenda e a biometria JÁ aprovada → a confirmação da instalação sai no mesmo clique (antes esperava a cadência, a cada 5 min), uma vez; cartão continua esperando o cadastro do cartão; "sem aviso" não manda nada
-- tipo: atual

-- A) boleto, biometria aprovada antes da OS: confirmação na hora, sem esperar a cadência
select sim.lead_com_venda('Adri X181') as a \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'assumir');
select public.backoffice_momento(sim.venda(:'a'), 'credito', '{"resultado":"aprovado"}');
select public.backoffice_momento(sim.venda(:'a'), 'biometria', '{"resultado":"validada"}');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'os_agendar', jsonb_build_object('os', '181' || sim._conv(:'a'), 'dia', (current_date + 3)::text, 'periodo', '13:00', 'forma', 'boleto'));
select sim.confere('a confirmação da instalação entrou na fila no mesmo clique',
  (select count(*) from public.chatwoot_acoes where conversa_id = :'a' and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_instalacao_confirmada'
      and status in ('pendente', 'executando', 'feita')) = 1,
  (select string_agg(tipo || ':' || coalesce(payload ->> 'texto_chave', '-') || ':' || status, ' | ') from public.chatwoot_acoes where conversa_id = :'a' and momento = 'os_agendar'));
select sim.fila_rodar();
select sim.confere('o cliente recebeu o dia e o período',
  exists (select 1 from sim.envios where conversa = :'a' and texto ilike '%tarde, 13h às 17h%'),
  (select string_agg(n || ': ' || left(texto, 60), ' | ' order by n) from sim.envios where conversa = :'a'));
select sim.confere('a conversa ficou marcada como avisada para essa data',
  (select instalacao_avisada_em is not null and instalacao_avisada_para is not null from public.mari_conversas where id = :'a'), null);
-- a cadência roda depois e não manda a confirmação de novo
select sim.como('servico');
select count(*) from sim.cadencia(sim.meio_dia());
select count(*) from sim.cadencia(sim.meio_dia());
select sim.fila_rodar();
select sim.confere('a cadência não repete a confirmação', sim.envios_de(:'a', 'cadencia:INSTALACAO') = 0,
  'INSTALACAO pela cadência: ' || sim.envios_de(:'a', 'cadencia:INSTALACAO'));
select sim.confere('ao todo, uma confirmação só',
  (select count(*) from sim.envios where conversa = :'a' and texto ilike '%13h às 17h%') = 1,
  (select string_agg(n || ': ' || left(texto, 50), ' | ' order by n) from sim.envios where conversa = :'a'));

-- B) "sem aviso" marcado: nada vai ao cliente no clique
select sim.lead_com_venda('Bia X181') as b \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'b'), 'assumir');
select public.backoffice_momento(sim.venda(:'b'), 'credito', '{"resultado":"aprovado"}');
select public.backoffice_momento(sim.venda(:'b'), 'biometria', '{"resultado":"validada"}');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'b'), 'os_agendar', jsonb_build_object('os', '182' || sim._conv(:'b'), 'dia', (current_date + 3)::text, 'periodo', '08:00', 'forma', 'boleto', 'sem_aviso', true));
select sim.confere('sem aviso: nenhuma confirmação na fila no clique',
  not exists (select 1 from public.chatwoot_acoes where conversa_id = :'b' and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_instalacao_confirmada'), null);

-- C) cartão: a confirmação não sai no clique (depende do cadastro do cartão)
select sim.lead_com_venda('Caio X181') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'assumir');
select public.backoffice_momento(sim.venda(:'c'), 'credito', '{"resultado":"aprovado"}');
select public.backoffice_momento(sim.venda(:'c'), 'biometria', '{"resultado":"validada"}');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '183' || sim._conv(:'c'), 'dia', (current_date + 3)::text, 'periodo', '08:00', 'forma', 'cartao'));
select sim.confere('cartão: nenhuma confirmação da instalação no clique',
  not exists (select 1 from public.chatwoot_acoes where conversa_id = :'c' and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_instalacao_confirmada'), null);
select sim.fila_rodar();
