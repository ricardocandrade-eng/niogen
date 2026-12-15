-- id: X265
-- titulo: 0546 (Ricardo, 15/12): lead que nunca respondeu à Mari e o time assumiu e chamou fica na aba "Não responderam", fora da fila principal sem a cutucada de 3 h; quem já tinha conversado segue com a cutucada na fila; respondeu, sai da aba e vai para a fila; aos 24 h volta para a Mari
-- tipo: atual
select sim.como('servico');
select sim.lead_novo('Ana X265') as a \gset
select sim.lead_novo('Caio X265') as c \gset
select sim.cliente_escreve(:'c', 'Pra minha casa', false);
select sim.mari_fala(:'c', 'Me manda a rua e o bairro.');
select sim.fila_rodar();
select sim.passa(:'a', interval '2 hours');
select sim.passa(:'c', interval '2 hours');
select sim.como('backoffice');
select public.backoffice_responder(:'a', 'Oi, aqui é do time da Nio. Posso te ajudar?');
select public.backoffice_responder(:'c', 'Oi, aqui é do time da Nio. Posso te ajudar?');
select sim.como('servico');
select sim.fila_rodar();
select sim.passa(:'a', interval '8 hours');
select sim.passa(:'c', interval '8 hours');
-- passadas as 3 h (no horário do time, pela conta da própria função), só quem conversou gera cutucada
delete from public.config_regras where chave = 'time_horario';
insert into public.config_regras (chave, valor, descricao) values ('time_horario', '{"1":[0,24],"2":[0,24],"3":[0,24],"4":[0,24],"5":[0,24],"6":[0,24],"7":[0,24]}', 'X265');
select public._lead_estado_tick(now());
select sim.confere('frio: sem cutucada, vez do cliente, prazo = fim da janela',
  (select situacao = 'time_esperando' and vez = 'cliente' and prazo_em > now() from public.lead_estado where conversa_id = :'a')
  and not (public._cutucada(:'a') ->> 'agora')::boolean, (select row_to_json(e)::text from public.lead_estado e where conversa_id = :'a') || public._cutucada(:'a')::text);
select sim.confere('quem já conversou: cutucada, vez do time',
  (select situacao = 'time_agora' and vez = 'time' from public.lead_estado where conversa_id = :'c') and (public._cutucada(:'c') ->> 'agora')::boolean,
  (select row_to_json(e)::text from public.lead_estado e where conversa_id = :'c') || public._cutucada(:'c')::text);
select sim.como('backoffice');
select public.live2_fila()::text as k \gset
select sim.confere('o frio assumido está na aba, com o time e a hora de voltar para a Mari',
  exists (select 1 from jsonb_array_elements((:'k')::jsonb -> 'nao_responderam') x where x ->> 'conversa_id' = :'a' and (x ->> 'com_time')::boolean
            and x ->> 'time_falou_em' is not null and (x ->> 'volta_mari_em')::timestamptz > now()), (:'k')::jsonb ->> 'nao_responderam');
select sim.confere('e não está na fila principal', not exists (select 1 from jsonb_array_elements((:'k')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'),
  (select x::text from jsonb_array_elements((:'k')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'));
select sim.confere('quem já tinha respondido à Mari segue na fila, fora da aba',
  exists (select 1 from jsonb_array_elements((:'k')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c')
  and not exists (select 1 from jsonb_array_elements((:'k')::jsonb -> 'nao_responderam') x where x ->> 'conversa_id' = :'c'), (:'k')::jsonb ->> 'nao_responderam');

-- um terceiro responde ao time: vira tarefa
select sim.como('servico');
select sim.lead_novo('Bia X265') as b \gset
select sim.passa(:'b', interval '2 hours');
select sim.como('backoffice');
select public.backoffice_responder(:'b', 'Oi, posso te ajudar?');
select sim.como('servico');
select sim.fila_rodar();
select sim.cliente_escreve(:'b', 'Quero sim, qual o valor?', false);
select sim.como('backoffice');
select public.live2_fila()::text as k2 \gset
select sim.confere('respondeu: sai da aba e está na fila',
  exists (select 1 from jsonb_array_elements((:'k2')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'b')
  and not exists (select 1 from jsonb_array_elements((:'k2')::jsonb -> 'nao_responderam') x where x ->> 'conversa_id' = :'b'), (:'k2')::jsonb ->> 'nao_responderam');

-- 24 h da última fala do cliente: volta para a Mari; se ele escrever, é ela quem atende
select sim.como('servico');
select sim.passa(:'a', interval '15 hours');
select public._conversas_volta_mari();
select sim.fila_rodar();
select sim.confere('aos 24 h a conversa voltou para a Mari, sem dono',
  (select not coalesce(humano_atribuido, false) and chatwoot_agente is null from public.mari_conversas where id = :'a')
  and (select situacao from public.lead_estado where conversa_id = :'a') = 'mari_atendendo',
  (select situacao from public.lead_estado where conversa_id = :'a'));
