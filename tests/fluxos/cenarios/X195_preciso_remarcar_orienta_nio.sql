-- id: X195
-- titulo: 0480 (03/12): "Preciso remarcar" → a Mari orienta na hora o WhatsApp da Nio (quem remarca é o cliente), uma vez por agendamento; o time segue com a vez para confirmar
-- tipo: atual
-- Casos reais: L-199 (o time explicou à mão que tem que ser o cliente, pela Nio) e L-644 (pediu para remarcar em 02/12, ninguém
-- orientou, e a visita de 03/12 caiu como "7065 – LOCAL FECHADO"). Regra do Ricardo, 03/12: remarcar/cancelar só pelo cliente.
select sim.venda_pronta('Remarca X195') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '97' || sim._conv(:'c'), 'dia', (current_date + 4)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select count(*) from sim.cadencia(sim.meio_dia());
select sim.cliente_escreve(:'c', 'Preciso remarcar');
select sim.fila_rodar();
select sim.confere('o time segue com a vez (confirmar que o cliente remarcou)', sim.lead_de(:'c') ->> 'vez' = 'time', sim.lead_de(:'c')::text);
select count(*) as n, coalesce(max(payload ->> 'content'), '') as txt from public.chatwoot_acoes
 where venda_id = sim.venda(:'c') and tipo = 'mensagem' and payload ->> 'texto_chave' = 'bo_instalacao_remarcar' \gset
select sim.confere('a Mari orienta na hora: quem remarca é o cliente, pelo WhatsApp da Nio', :'n'::int = 1 and :'txt' like '%3605-1000%', :'txt');
select sim.confere('o time recebe a nota na conversa',
  exists (select 1 from public.chatwoot_acoes where venda_id = sim.venda(:'c') and tipo = 'nota' and payload ->> 'content' like '%Preciso remarcar%'), '');

-- o cliente toca de novo no botão: não repete a orientação
select sim.cliente_escreve(:'c', 'Preciso remarcar');
select sim.fila_rodar();
select sim.confere('o segundo toque não repete a mensagem',
  (select count(*) from public.chatwoot_acoes where venda_id = sim.venda(:'c') and tipo = 'mensagem'
     and payload ->> 'texto_chave' = 'bo_instalacao_remarcar') = 1, '');

-- a confirmação do agendamento não convida mais a remarcar "por aqui" como se o time remarcasse
select sim.confere('a confirmação do agendamento fala da Nio, não do time remarcando',
  (select texto from public.config_mari_textos where chave = 'bo_instalacao_confirmada') like '%remarcar%com a Nio%', '');
