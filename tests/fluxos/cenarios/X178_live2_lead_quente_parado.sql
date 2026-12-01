-- id: X178
-- titulo: 0459 (Ricardo, 01/12: "são leads quentes e nossas regras precisam jogá-los na Live como prioridade" — casos L-641 e L-666): lead com o time, viável ou com venda em fechamento, que estava respondendo e calou depois da fala do time volta à fila da Live 2.0 em 20 min como "🔥 Lead quente parado", com urgência 4 e os botões Falar, Ligar e Já chamei; lead frio não entra; o time escrever de novo, a baixa ou a resposta do cliente tiram a linha; 4 h depois da última fala do cliente a regra não vale mais
-- tipo: atual
select sim.como('servico');
insert into public.config_regras (chave, valor, descricao) values
  ('time_horario', '{"1": [0, 24], "2": [0, 24], "3": [0, 24], "4": [0, 24], "5": [0, 24], "6": [0, 24], "7": [0, 24]}'::jsonb, 'X178: time aberto o dia todo')
on conflict (chave) do update set valor = excluded.valor;
update public.config_regras set valor = valor || '{"hora_ini": 0, "hora_fim": 24}'::jsonb where chave = 'live2_pesos';

-- ───────── quente (viável, com o time), frio (sem viabilidade) e venda em fechamento ─────────
select sim.lead_novo('Angelica X178') as c \gset
select sim.mari_fala(:'c', 'Oi! Sou a Mari, da Nio. Tem complemento, tipo casa A ou B?');
update public.mari_conversas set nio_viab_resultado = 'viavel' where id = :'c';
select sim.lead_novo('Fria X178') as b \gset
select sim.mari_fala(:'b', 'Oi! Sou a Mari, da Nio. Qual o seu CEP?');
select sim.lead_com_venda('Maria X178') as v \gset
select sim.como('backoffice');
select public.backoffice_conversa(:'c', 'atribuir', 'eu');
select public.backoffice_conversa(:'b', 'atribuir', 'eu');
select sim.fila_rodar();
select sim.como('servico');
update public.mari_conversas set humano_atribuido = true where id = :'v';
select sim.cliente_escreve(:'c', 'Pode ser sim, como eu faço?', false);
select sim.cliente_escreve(:'b', 'Como funciona a internet de vocês?', false);
select sim.cliente_escreve(:'v', 'Que dia vocês vêm instalar?', false);
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_responder(:'c', 'Me passe por favor o seu nome completo e CPF');
select public.backoffice_responder(:'b', 'É fibra até a sua casa. Me passa o seu CEP');
select public.backoffice_responder(:'v', 'A Nio te mandou o link da biometria por WhatsApp e por e-mail');
select sim.fila_rodar();
select public.live2_fila()::text as f \gset
select sim.confere('logo depois da fala do time, nenhum dos três é "lead quente parado"',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'fonte' = 'quente'),
  (select string_agg(x ->> 'nome', ', ') from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'fonte' = 'quente'));

select sim.como('servico');
select sim.espera(:'c', '25 minutes');
select sim.espera(:'b', '25 minutes');
select sim.espera(:'v', '25 minutes');
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select coalesce((select x::text from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'), '{}') as lc \gset
select coalesce((select x::text from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'v'), '{}') as lv \gset
select sim.confere('25 min calado: o lead viável com o time entra como "🔥 Lead quente parado", urgência 4',
  (:'lc')::jsonb ->> 'fonte' = 'quente' and (:'lc')::jsonb ->> 'sub' = 'engajado' and (:'lc')::jsonb ->> 'oque' like '🔥 Lead quente parado%'
  and ((:'lc')::jsonb ->> 'urg')::int = 4 and (:'lc')::jsonb ->> 'tipo' = 'ligar', left(:'lc', 500));
select sim.confere('a linha tem Falar com o cliente (principal) e "Já chamei ✓" (live2_baixa de 2 h)',
  exists (select 1 from jsonb_array_elements((:'lc')::jsonb -> 'acoes') a where a ->> 'a' = 'abrir' and (a ->> 'principal')::boolean)
  and exists (select 1 from jsonb_array_elements((:'lc')::jsonb -> 'acoes') a
               where a ->> 'fn' = 'live2_baixa' and a -> 'args' ->> 'p_k' = 'c:' || :'c' and (a -> 'args' ->> 'p_horas')::int = 2),
  ((:'lc')::jsonb -> 'acoes')::text);
select sim.confere('a venda em fechamento (sem OS) também entra, como "fechando"',
  (:'lv')::jsonb -> 'fontes' ? 'quente:fechando' and ((:'lv')::jsonb ->> 'urg')::int >= 4, left(:'lv', 500));
select sim.confere('o lead frio (sem viabilidade) não entra como quente',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'b' and x -> 'fontes' ? 'quente:engajado'),
  (select left(x::text, 300) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'b'));

-- ───────── o time chama de novo: a linha sai e o relógio recomeça ─────────
select public.backoffice_responder(:'c', 'Vamos seguir, Angelica?');
select sim.fila_rodar();
select public.live2_fila()::text as f \gset
select sim.confere('o time escreveu de novo: a linha sai da fila',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c' and x -> 'fontes' ? 'quente:engajado'),
  (select left(x::text, 300) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'));
select sim.como('servico');
select sim.espera(:'c', '25 minutes');
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('mais 25 min calado: a linha volta',
  exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c' and x ->> 'fonte' = 'quente'),
  (select left(x::text, 300) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'));

-- ───────── "Já chamei ✓" dá baixa; o cliente responder devolve como Responder ─────────
select public.live2_baixa('c:' || :'c', 'cobrei', 2);
select public.live2_fila()::text as f \gset
select sim.confere('"Já chamei ✓": a linha sai da fila',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'),
  (select left(x::text, 300) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'));
select sim.como('servico');
select sim.cliente_escreve(:'c', 'Desculpa a demora, meu nome é Angelica Souza', false);
select sim.fila_rodar();
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('o cliente respondeu: volta como Responder, sem o selo de quente',
  exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'responder' and not x -> 'fontes' ? 'quente:engajado'),
  (select left(x::text, 300) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'));

-- ───────── passou a janela de 4 h da última fala do cliente: valem as regras de antes ─────────
select sim.como('servico');
select sim.lead_novo('Tarde X178') as e \gset
select sim.mari_fala(:'e', 'Oi! Sou a Mari, da Nio. Tem complemento?');
update public.mari_conversas set nio_viab_resultado = 'viavel' where id = :'e';
select sim.como('backoffice');
select public.backoffice_conversa(:'e', 'atribuir', 'eu');
select sim.fila_rodar();
select sim.como('servico');
select sim.cliente_escreve(:'e', 'Não tem complemento não', false);
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_responder(:'e', 'Me passe por favor o seu nome completo e CPF');
select sim.fila_rodar();
select sim.como('servico');
select sim.espera(:'e', '5 hours');
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('5 h depois da última fala do cliente, não é mais "lead quente parado"',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'e' and x -> 'fontes' ? 'quente:engajado'),
  (select left(x::text, 300) from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'e'));

-- ───────── desligado em config: ninguém entra ─────────
select sim.como('servico');
update public.config_regras set valor = valor || '{"ligado": false}'::jsonb where chave = 'live2_quente';
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('com "ligado": false a regra não gera linha nenhuma',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x -> 'fontes' ? 'quente:engajado' or x -> 'fontes' ? 'quente:fechando'),
  null);
