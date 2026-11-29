-- id: X167
-- titulo: 0445 (Ricardo, 28/11: "A, mas separada dos outros dois" — caso Maurício): a despedida de cortesia do cliente ("Vc tb🥰", "obrigado") logo depois de uma fala do time sem pergunta não devolve a vez ao time — vale a resposta do time como última: a tarefa não abre na Live 2.0, não há cutucada, não é cliente esperando (nem furo) e, quando a janela fecha, a conversa volta para a Mari; "ok" em resposta a uma pergunta do time e fala que não é cortesia continuam abrindo tarefa; se ele escrever de novo, volta
-- tipo: atual
select sim.como('servico');
insert into public.config_regras (chave, valor, descricao) values
  ('time_horario', '{"1": [0, 24], "2": [0, 24], "3": [0, 24], "4": [0, 24], "5": [0, 24], "6": [0, 24], "7": [0, 24]}'::jsonb, 'X167: time aberto o dia todo')
on conflict (chave) do update set valor = excluded.valor;

-- ───────── 1) despedida de cortesia depois de uma fala do time sem pergunta ─────────
select sim.lead_novo('Mauricio X167') as a \gset
select sim.mari_fala(:'a', 'Oi! Sou a Mari, da Nio. Qual o seu CEP?');
select sim.como('backoffice');
select public.backoffice_conversa(:'a', 'atribuir', 'eu');
select sim.fila_rodar();
select sim.como('servico');
select sim.cliente_escreve(:'a', 'Por enquanto não vou pedir sua internet, me aguarda até a semana que vem', false);
select sim.fila_rodar();
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('o cliente escreveu de verdade: é tarefa de Responder',
  exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a' and x ->> 'tipo' = 'responder'),
  (select left(x::text, 300) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'));
select public.backoffice_responder(:'a', 'Combinado então! Fico no aguardo. Tenha um ótimo final de semana 💚');
select sim.fila_rodar();
select sim.como('servico');
select sim.cliente_escreve(:'a', 'Vc tb🥰', false);
select sim.fila_rodar();
select sim.tique();
select sim.confere('depois do "Vc tb🥰" a vez continua do cliente (esperando o cliente)',
  (select e.situacao = 'time_esperando' and e.vez = 'cliente' from public.lead_estado e where e.conversa_id = :'a' and e.venda_id is null),
  (select row(e.situacao, e.vez)::text from public.lead_estado e where e.conversa_id = :'a' and e.venda_id is null));
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('"Vc tb🥰" depois da despedida do time não abre tarefa na Live 2.0',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'),
  (select left(x::text, 400) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'));
select sim.confere('não é cliente esperando, nem furo de cobertura',
  not coalesce((select c.cliente_esperando from public.v_conversas c where c.id = :'a'), false)
  and not exists (select 1 from jsonb_array_elements(public.live2_cobertura_conferir() -> 'furos') x where x ->> 'conversa_id' = :'a'),
  (select c.cliente_esperando::text from public.v_conversas c where c.id = :'a'));

-- 3 h depois: sem cutucada (ele se despediu)
select sim.como('servico');
select sim.espera(:'a', '3 hours 10 minutes');
select sim.tique();
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('3 h depois não há "Cutucar o cliente" para quem se despediu',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'),
  (select left(x::text, 400) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'));

-- a janela fecha: a conversa volta para a Mari
select sim.como('servico');
select sim.espera(:'a', '21 hours 30 minutes');
select sim.tique();
select sim.fila_rodar();
select sim.tique();
select sim.confere('janela fechada (24 h da última fala dele): a conversa volta para a Mari, sem dono',
  (select e.situacao = 'mari_atendendo' from public.lead_estado e where e.conversa_id = :'a' and e.venda_id is null)
  and (select not coalesce(m.humano_atribuido, false) from public.mari_conversas m where m.id = :'a'),
  (select row(e.situacao, e.vez)::text from public.lead_estado e where e.conversa_id = :'a' and e.venda_id is null));

-- ───────── 2) depois da cortesia ele escreve de novo, de verdade: volta ─────────
select sim.lead_novo('Nadia X167') as n \gset
select sim.mari_fala(:'n', 'Oi! Sou a Mari, da Nio. Qual o seu CEP?');
select sim.como('backoffice');
select public.backoffice_conversa(:'n', 'atribuir', 'eu');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_responder(:'n', 'Oi, Nadia! Qualquer coisa estou por aqui.');
select sim.fila_rodar();
select sim.como('servico');
select sim.cliente_escreve(:'n', 'Obrigada', false);
select sim.fila_rodar();
select sim.cliente_escreve(:'n', 'Pensando bem, qual o valor do plano de 700 mega?', false);
select sim.fila_rodar();
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('cortesia seguida de pergunta de verdade: a tarefa de Responder está na fila',
  exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'n' and x ->> 'tipo' = 'responder'),
  (select left(x::text, 300) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'n'));

-- ───────── 3) "ok" como RESPOSTA a uma pergunta do time continua sendo tarefa ─────────
select sim.como('servico');
select sim.lead_novo('Olga X167') as b \gset
select sim.mari_fala(:'b', 'Oi! Sou a Mari, da Nio. Qual o seu CEP?');
select sim.como('backoffice');
select public.backoffice_conversa(:'b', 'atribuir', 'eu');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_responder(:'b', 'Oi, Olga! Posso consultar o seu CPF para ver o crédito?');
select sim.fila_rodar();
select sim.como('servico');
select sim.cliente_escreve(:'b', 'Ok', false);
select sim.fila_rodar();
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('"Ok" em resposta a uma pergunta do time continua tarefa de Responder',
  exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'b' and x ->> 'tipo' = 'responder'),
  (select left(x::text, 300) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'b'));

-- ───────── 4) conversa com a Mari não muda: cortesia depois de fala da Mari segue como hoje ─────────
select sim.como('servico');
select sim.lead_novo('Paulo X167') as p \gset
select sim.mari_fala(:'p', 'Oi! Sou a Mari, da Nio. Me chama quando quiser ver os planos.');
select sim.cliente_escreve(:'p', 'Obrigado', false);
select sim.fila_rodar();
select sim.confere('cortesia numa conversa da Mari não mexe em nada: segue com a Mari',
  (select e.situacao = 'mari_atendendo' from public.lead_estado e where e.conversa_id = :'p' and e.venda_id is null),
  (select e.situacao from public.lead_estado e where e.conversa_id = :'p' and e.venda_id is null));
