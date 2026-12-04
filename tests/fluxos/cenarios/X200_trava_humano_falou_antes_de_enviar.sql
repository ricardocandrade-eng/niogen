-- id: X200
-- titulo: 0485 (04/12, pós-venda 1/4 — "os dois falarem ao mesmo tempo"): a Mari está respondendo e uma pessoa do time fala (ou assume) no meio-tempo → a conferência do 7b acusa "humano_falou", a resposta é descartada e registrada, e as mensagens não voltam para a fila; sem fala humana, só os pendentes (como antes)
-- tipo: atual
select sim.lead_pronto('Rita X200') as c \gset
select sim.cliente_escreve(:'c', 'Qual o valor mesmo?', false) as r0 \gset
select sim._servico();
select (select ultima_entrada_ts from public.mari_conversas where id = :'c') as ts \gset
select public.mari_consolidar(:'c', :'ts') as k \gset
select sim.confere('a Mari pegou a mensagem para responder', (:'k'::jsonb) ->> 'resultado' = 'ok', :'k');
select (select min(x::bigint) from jsonb_array_elements_text((:'k'::jsonb) -> 'turno_ids') x) as desde \gset
select (select array_agg(x::bigint) from jsonb_array_elements_text((:'k'::jsonb) -> 'turno_ids') x)::text as ids \gset

-- sem ninguém no meio: nada a descartar (o 7c segue para o envio)
select sim.confere('sem fala humana: a conferência volta vazia',
  not exists (select 1 from public.mari_conferir_envio(:'c', :'desde')), '');

-- o cliente manda outra mensagem: como antes, volta o pendente (a execução mais nova responde)
select sim.cliente_escreve(:'c', 'E a instalação?', false, '0 minutes') as r1 \gset
select sim.confere('mensagem nova do cliente: a conferência devolve o pendente',
  exists (select 1 from public.mari_conferir_envio(:'c', :'desde') where papel = 'lead'), '');
select sim._servico();
update public.mari_turnos set pendente = false where conversa_id = :'c' and papel = 'lead';

-- uma pessoa do time fala no Chatwoot enquanto a Mari pensa
select sim.time_fala_no_chatwoot(:'c', 'Oi Rita, aqui é a Ana, já te respondo');
select sim.confere('fala humana depois da mensagem: a conferência acusa humano_falou',
  exists (select 1 from public.mari_conferir_envio(:'c', :'desde') where papel = 'humano_falou'), '');
select sim._servico();
select public.mari_abortar(:'c', :'ids'::bigint[], 'humano_falou');
select sim.confere('o descarte fica registrado',
  exists (select 1 from public.mari_descartes d where d.conversa_id = :'c' and d.motivo = 'humano_falou'), '');
select sim.confere('as mensagens não voltam para a fila (a pessoa já respondeu)',
  not exists (select 1 from public.mari_turnos t where t.conversa_id = :'c' and t.pendente), '');
select sim.confere('a trava da conversa é liberada',
  (select processando_ate from public.mari_conversas where id = :'c') is null, '');

-- sem motivo, o mari_abortar segue como antes (devolve para a fila)
select sim.lead_pronto('Bia X200') as d \gset
select sim.cliente_escreve(:'d', 'Oi?', false) as s0 \gset
select sim._servico();
select (select ultima_entrada_ts from public.mari_conversas where id = :'d') as ts2 \gset
select public.mari_consolidar(:'d', :'ts2') as k2 \gset
select (select array_agg(x::bigint) from jsonb_array_elements_text((:'k2'::jsonb) -> 'turno_ids') x)::text as ids2 \gset
select (select min(x::bigint) from jsonb_array_elements_text((:'k2'::jsonb) -> 'turno_ids') x) as desde2 \gset
select public.mari_abortar(:'d', :'ids2'::bigint[]);
select sim.confere('mari_abortar sem motivo devolve as mensagens para a fila (como antes)',
  (select bool_and(pendente) from public.mari_turnos t where t.id = any (:'ids2'::bigint[])), '');

-- alguém assume a conversa no Chatwoot (sem falar): também descarta
select sim.time_no_chatwoot(:'d', '{"agente":"Atendente"}');
select sim.confere('atendente atribuído no meio-tempo: a conferência acusa humano_falou',
  exists (select 1 from public.mari_conferir_envio(:'d', :'desde2') where papel = 'humano_falou'), '');
