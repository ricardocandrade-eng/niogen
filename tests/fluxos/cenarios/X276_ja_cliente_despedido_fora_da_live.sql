-- id: X276
-- titulo: 0557 (L-1418, Ricardo 17/12: "está na Live e não há ação minha e não consigo dar saída"): já cliente Nio que a Mari despediu não entra na Live pelo alarme da reclamação; golpe, "não me chame", reclamação de quem não é cliente e cliente sem resposta continuam entrando
-- tipo: atual
select sim.lead_novo('Ivo X276') as a \gset
select sim.cliente_escreve(:'a', 'Tem desconto?', false);
select sim.cliente_escreve(:'a', 'Contratei a Nio, o chip não veio e até agora eu estou sem internet', false);
select sim.mari_fala(:'a', 'Como você já é cliente Nio, quem resolve é a própria Nio, pelo App ou no 0800.');
select sim.como('backoffice');
select sim.confere('antes de a Mari encerrar: o alarme existe',
  exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'a' and x ->> 'oque' like 'Reclamação ou já cliente%'), 'não apareceu');
select sim.como('servico');
select sim.mari_handoff(:'a', 'ja_cliente_nio');
select sim.fila_rodar();
select sim.como('backoffice');
select sim.confere('a Mari despediu o já cliente: fora da Live, sem ninguém clicar (nem pelo desconto)',
  not exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'a'),
  (select left(x::text, 400) from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'a'));

-- possível golpe: continua na Live mesmo com reclamação na fala seguinte
select sim.como('servico');
select sim.lead_novo('Gil X276') as g \gset
select sim.cliente_escreve(:'g', 'Ligaram dizendo que meu contrato foi cancelado e vai para outra operadora', false);
select sim.cliente_escreve(:'g', 'Eu já sou cliente', false);
select sim.mari_fala(:'g', 'Como você já é cliente Nio, quem te atende é a própria Nio.');
select sim.mari_handoff(:'g', 'ja_cliente_nio');
select sim.fila_rodar();
select sim.como('backoffice');
select sim.confere('possível golpe continua na Live',
  exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'g' and x ->> 'oque' like '%possível golpe%'),
  coalesce((select left(x::text, 400) from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'g'), 'fora da fila'));

-- "não me chame" de um já cliente: continua na Live
select sim.como('servico');
select sim.lead_novo('Noa X276') as n \gset
select sim.cliente_escreve(:'n', 'Já sou cliente, não me mande mensagem', false);
select sim.mari_fala(:'n', 'Entendi! Quem te atende é a própria Nio.');
select sim.mari_handoff(:'n', 'ja_cliente_nio');
select sim.fila_rodar();
select sim.como('backoffice');
select sim.confere('"não me mande mensagem" continua na Live',
  exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'n'), 'fora da fila');

-- quem não é cliente Nio e reclama da internet de hoje: nada muda
select sim.como('servico');
select sim.lead_novo('Rui X276') as r \gset
select sim.cliente_escreve(:'r', 'Minha internet caiu de novo, quero trocar', false);
select sim.mari_fala(:'r', 'Me passa o CEP que eu confiro a cobertura.');
select sim.fila_rodar();
select sim.como('backoffice');
select sim.confere('reclamação de quem está em andamento continua na Live',
  exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'r' and x ->> 'oque' like 'Reclamação ou já cliente%'), 'fora da fila');
