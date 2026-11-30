-- id: X169
-- titulo: 0447 (Ricardo 29/11: "O alerta precisa ir depois que enviamos essa mensagem (...) Ou seja, depois do handoff"): no handoff de dados completos o alerta de golpe entra na fila com 1 minuto de espera (chega depois da despedida da Mari), uma vez; a OS gravada depois não repete; handoff "pediu humano" não gera (Não contatar é a mesma trava da peça única, conferida no X168)
-- tipo: atual

-- A) handoff de dados completos: o alerta entra na fila com 1 minuto de espera (a despedida da Mari sai antes) e sai uma vez
select sim.lead_pronto('Ana X169') as a \gset
select sim.mari_handoff(:'a', 'dados_completos', '{}'::jsonb);
select sim.confere('handoff: o alerta de golpe está na fila, com 1 minuto de espera, na voz da Mari',
  (select count(*) from public.chatwoot_acoes where conversa_id = :'a' and payload ->> 'texto_chave' = 'bo_alerta_golpe'
      and executar_apos >= criada_em + interval '50 seconds' and executar_apos <= criada_em + interval '2 minutes'
      and not (payload ? 'como')) = 1,
  (select string_agg(status || ' · espera ' || (executar_apos - criada_em) || ' · ' || payload::text, ' | ') from public.chatwoot_acoes
    where conversa_id = :'a' and payload ->> 'texto_chave' = 'bo_alerta_golpe'));
select sim.fila_rodar();
select sim.confere('passado o minuto, o alerta saiu uma vez, citando o DDD 62',
  (select count(*) from sim.envios where conversa = :'a' and texto ilike '%golpe%' and texto like '%DDD 62%') = 1,
  (select string_agg(n || ': ' || left(texto, 50), ' | ' order by n) from sim.envios where conversa = :'a'));
select sim.confere('o alerta não tira a vez do time (o lead segue esperando o time)',
  sim.lead_de(:'a') ->> 'vez' = 'time', sim.lead_de(:'a')::text);

-- B) a OS gravada depois não repete o alerta
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'assumir');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'credito', '{"resultado":"aprovado"}');
select public.backoffice_momento(sim.venda(:'a'), 'biometria', '{"resultado":"validada"}');
select public.backoffice_momento(sim.venda(:'a'), 'os', jsonb_build_object('os', '169' || sim._conv(:'a'), 'forma', 'boleto'));
select sim.fila_rodar();
select count(*) as ng from sim.envios where conversa = :'a' and texto ilike '%golpe%' \gset
select sim.confere('OS gravada depois do handoff não repete o alerta', :ng = 1, :'ng');

-- C) handoff "pediu humano": nenhum alerta de golpe
select sim.lead_novo('Bia X169') as b \gset
select sim.cliente_escreve(:'b', 'quero falar com uma pessoa');
select sim.mari_handoff(:'b', 'pedido_humano', '{}'::jsonb);
select sim.fila_rodar();
select sim.confere('pediu humano: nenhum alerta de golpe na fila',
  not exists (select 1 from public.chatwoot_acoes where conversa_id = :'b' and payload ->> 'texto_chave' = 'bo_alerta_golpe'), null);
