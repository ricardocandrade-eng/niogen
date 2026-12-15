-- id: X261
-- titulo: 0542 (Ricardo, 15/12, L-1361/1368/1369): a aba "Não responderam" da Live traz quem não falou depois da 1ª resposta da Mari há 20 min; não é Reforço nem tarefa; sai quando responde, ao Soprar, no Agora não e com a janela fechada; a última chamada da Mari não sai a menos de 45 min do sopro
-- tipo: atual
select sim.como('servico');
-- A: só a mensagem do anúncio, calado há 40 min · B: igual, mas a Mari acabou de responder · C: respondeu à abertura · D: janela fechada · E: Agora não
select sim.lead_novo('Ana X261') as a \gset
select sim.lead_novo('Caio X261') as c \gset
select sim.cliente_escreve(:'c', '🏡 Pra minha casa', false);
select sim.mari_fala(:'c', 'Perfeito, residencial. Me manda a rua e o bairro (ou o CEP).');
select sim.lead_novo('Davi X261') as d \gset
select sim.lead_novo('Edu X261') as e \gset
select sim.fila_rodar();
select sim.passa(:'a', interval '40 minutes');
select sim.passa(:'c', interval '40 minutes');
select sim.passa(:'d', interval '23 hours 30 minutes');
select sim.passa(:'e', interval '2 hours');
select sim.lead_novo('Bia X261') as b \gset
-- como na produção (L-1369): o próximo toque da Mari está agendado
update public.mari_conversas set cadencia_proximo_em = now() + interval '10 minutes' where id in (:'a', :'e');

select sim.como('backoffice');
select public.live2_fila()::text as k \gset
select sim.confere('quem só mandou a 1ª mensagem e calou aparece em "Não responderam"',
  exists (select 1 from jsonb_array_elements((:'k')::jsonb -> 'nao_responderam') x where x ->> 'conversa_id' = :'a' and x ->> 'sinal' = 'nao_abriu'
            and (x ->> 'escrever_ate')::timestamptz > now() and x ->> 'chegou_em' is not null and x ->> 'proximo_toque_em' is not null), (:'k')::jsonb ->> 'nao_responderam');
select sim.confere('não é Reforço nem tarefa da fila',
  not exists (select 1 from jsonb_array_elements((:'k')::jsonb -> 'reforco') x where x ->> 'conversa_id' = :'a')
  and not exists (select 1 from jsonb_array_elements((:'k')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'),
  (select string_agg(x::text, ' | ') from jsonb_array_elements((:'k')::jsonb -> 'reforco' || ((:'k')::jsonb -> 'fila')) x where x ->> 'conversa_id' = :'a'));
select sim.confere('ficam de fora: Mari acabou de responder, cliente respondeu, janela fechada',
  not exists (select 1 from jsonb_array_elements((:'k')::jsonb -> 'nao_responderam') x where x ->> 'conversa_id' in (:'b', :'c', :'d')), (:'k')::jsonb ->> 'nao_responderam');
select sim.confere('a janela que fecha primeiro vem em cima',
  (select min(o) filter (where v ->> 'conversa_id' = :'e') < min(o) filter (where v ->> 'conversa_id' = :'a')
     from jsonb_array_elements((:'k')::jsonb -> 'nao_responderam') with ordinality x(v, o)), (:'k')::jsonb ->> 'nao_responderam');

-- Agora não e Soprar tiram da aba; o sopro sai como fala da Mari e a situação não muda
select public.reforco_registrar(:'e', 'nao_abriu', 'agora_nao', 'nao_vale');
select public.reforco_soprar(:'a', 'nao_abriu', 'Oi! Consigo conferir agora mesmo se a fibra chega aí. Qual é a sua rua?');
select sim.como('servico');
select sim.fila_rodar();
select sim.como('backoffice');
select public.live2_fila()::text as k2 \gset
select sim.confere('Soprar e Agora não tiram a linha',
  not exists (select 1 from jsonb_array_elements((:'k2')::jsonb -> 'nao_responderam') x where x ->> 'conversa_id' in (:'a', :'e')), (:'k2')::jsonb ->> 'nao_responderam');
select sim.confere('o sopro saiu como fala da Mari e o lead segue com ela',
  exists (select 1 from public.mari_turnos t where t.conversa_id = :'a' and t.papel = 'mari' and t.tags ->> 'backoffice' = 'sopro')
  and (select situacao from public.lead_estado where conversa_id = :'a') = 'mari_atendendo', 'sem turno');
select sim.confere('a medição separa pelo sinal',
  exists (select 1 from jsonb_array_elements(public.reforco_resultado(7)) x where x ->> 'sinal' = 'nao_abriu' and x ->> 'modo' = 'soprar'), public.reforco_resultado(7)::text);

-- passado o descanso de 2 h sem resposta, volta; quando o cliente responde, sai
select sim.como('servico');
update public.reforco_log set em = em - interval '3 hours' where conversa_id = :'a';
select sim.como('backoffice');
select public.live2_fila()::text as k3 \gset
select sim.confere('continua calado 2 h depois do sopro: volta para a aba',
  exists (select 1 from jsonb_array_elements((:'k3')::jsonb -> 'nao_responderam') x where x ->> 'conversa_id' = :'a'), (:'k3')::jsonb ->> 'nao_responderam');
select sim.como('servico');
select sim.cliente_escreve(:'a', 'É na Rua Halfeld', false);
select sim.como('backoffice');
select public.live2_fila()::text as k4 \gset
select sim.confere('o cliente respondeu: sai da aba',
  not exists (select 1 from jsonb_array_elements((:'k4')::jsonb -> 'nao_responderam') x where x ->> 'conversa_id' = :'a'), (:'k4')::jsonb ->> 'nao_responderam');

-- a última chamada (F5) espera 45 min do sopro: cliente falou às 18h10, sopro às 14h00 do dia seguinte (F5 seria 14h10)
select sim.como('servico');
select sim.lead_novo('Gabi X261') as g \gset
select ((((now() at time zone 'America/Sao_Paulo')::date + 1) + time '14:00') at time zone 'America/Sao_Paulo')::text as t \gset
update public.mari_turnos set created_at = (:'t')::timestamptz - interval '19 hours 50 minutes' where conversa_id = :'g' and papel = 'lead';
update public.mari_turnos set created_at = (:'t')::timestamptz - interval '19 hours 49 minutes' where conversa_id = :'g' and papel = 'mari';
update public.mari_conversas set ultima_msg_lead_at = (:'t')::timestamptz - interval '19 hours 50 minutes',
       ultima_msg_mari_at = (:'t')::timestamptz - interval '19 hours 49 minutes', cadencia_passo = 'F4', cadencia_passo_em = (:'t')::timestamptz - interval '5 hours' where id = :'g';
select sim.confere('sem sopro, a última chamada sai às 14h10',
  (select proximo_passo = 'F5' and pode_enviar from public.mari_cadencia_avaliar((:'t')::timestamptz + interval '11 minutes', :'g')),
  (select row_to_json(x)::text from public.mari_cadencia_avaliar((:'t')::timestamptz + interval '11 minutes', :'g') x));
insert into public.mari_turnos (conversa_id, papel, texto, tags, created_at)
values (:'g', 'mari', 'Oi! Posso conferir o seu endereço agora?', '{"backoffice":"sopro"}'::jsonb, (:'t')::timestamptz);
select sim.confere('com o sopro às 14h00, ela espera pelo menos 45 min',
  (select not pode_enviar and proximo_passo = 'F5' and proximo_em >= (:'t')::timestamptz + interval '45 minutes' from public.mari_cadencia_avaliar((:'t')::timestamptz + interval '11 minutes', :'g')),
  (select row_to_json(x)::text from public.mari_cadencia_avaliar((:'t')::timestamptz + interval '11 minutes', :'g') x));
