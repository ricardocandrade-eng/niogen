-- id: X169
-- titulo: 0461 (Ricardo 01/12: "receio da mensagem de alerta de golpe estar esfriando nossos leads" → "Sim, depois da OS e com esse texto"; desfaz a 0447): o handoff de dados completos NÃO manda mais o alerta de golpe; ele sai uma vez quando a OS é gravada, com o texto calmo (sem sirene); handoff "pediu humano" também não manda
-- tipo: atual

-- A) handoff de dados completos: nenhum alerta na fila nem enviado
select sim.lead_pronto('Ana X169') as a \gset
select sim.mari_handoff(:'a', 'dados_completos', '{}'::jsonb);
select sim.fila_rodar();
select sim.confere('handoff de dados completos: nenhum alerta de golpe (nem na fila, nem enviado)',
  not exists (select 1 from public.chatwoot_acoes where conversa_id = :'a' and payload ->> 'texto_chave' = 'bo_alerta_golpe')
  and not exists (select 1 from sim.envios where conversa = :'a' and texto like '%DDD 62%'),
  (select string_agg(status || ' · ' || payload::text, ' | ') from public.chatwoot_acoes
    where conversa_id = :'a' and payload ->> 'texto_chave' = 'bo_alerta_golpe'));

-- B) a OS gravada manda o alerta, uma vez, com o texto calmo
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'assumir');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'credito', '{"resultado":"aprovado"}');
select public.backoffice_momento(sim.venda(:'a'), 'biometria', '{"resultado":"validada"}');
select public.backoffice_momento(sim.venda(:'a'), 'os', jsonb_build_object('os', '169' || sim._conv(:'a'), 'forma', 'boleto'));
select sim.fila_rodar();
select count(*) as ng from sim.envios where conversa = :'a' and texto like '%DDD 62%' \gset
select sim.confere('OS gravada: o alerta saiu uma vez', :ng = 1, :'ng');
select sim.confere('o texto não abre com sirene nem com "golpe", e diz que o pedido está confirmado',
  (select texto not like '🚨%' and left(texto, 40) not ilike '%golpe%' and texto like '%Seu pedido está confirmado%'
     from public.config_mari_textos where chave = 'bo_alerta_golpe'),
  (select left(texto, 80) from public.config_mari_textos where chave = 'bo_alerta_golpe'));

-- C) handoff "pediu humano": nenhum alerta de golpe
select sim.lead_novo('Bia X169') as b \gset
select sim.cliente_escreve(:'b', 'quero falar com uma pessoa');
select sim.mari_handoff(:'b', 'pedido_humano', '{}'::jsonb);
select sim.fila_rodar();
select sim.confere('pediu humano: nenhum alerta de golpe na fila',
  not exists (select 1 from public.chatwoot_acoes where conversa_id = :'b' and payload ->> 'texto_chave' = 'bo_alerta_golpe'), null);
