-- id: X263
-- titulo: 0544 (L-1370, Ricardo 15/12): "Nada a responder" tira da Live o alarme "Reclamação ou já cliente Nio" e o de desconto, mesmo sem fala de pessoa; fala nova que acende o alarme traz de volta
-- tipo: atual
select sim.lead_novo('Leo X263') as c \gset
-- 0557: o já cliente que a Mari despediu nem entra mais na fila (X276); aqui o alarme é o de quem segue em andamento
select sim.cliente_escreve(:'c', 'Minha internet caiu de novo', false);
select sim.mari_fala(:'c', 'Me passa o CEP que eu confiro a cobertura.');
select sim.fila_rodar();
select sim.como('backoffice');
select sim.confere('antes da baixa: a linha está na fila',
  exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'c' and x ->> 'oque' like 'Reclamação ou já cliente%'), 'não apareceu');
select public.backoffice_conversa_dispensar(:'c');
select sim.confere('"Nada a responder" tira o alarme da reclamação',
  not exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'c' and x ->> 'oque' like 'Reclamação ou já cliente%'),
  (select left(x::text, 400) from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'c'));

-- o mesmo alarme com o lead na Mari: a baixa tira, e uma fala nova que acende o alarme traz de volta
select sim.como('servico');
select sim.lead_novo('Duda X263') as d \gset
select sim.cliente_escreve(:'d', 'Tem desconto?', false);
select sim.mari_fala(:'d', 'O valor é o da tabela da Nio, travado até 2030.');
select sim.fila_rodar();
select sim.como('backoffice');
select sim.confere('pediu desconto: está na fila',
  exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'d' and x ->> 'oque' like 'Pediu desconto%'), 'não apareceu');
select public.backoffice_conversa_dispensar(:'d');
select sim.confere('a baixa apaga o alarme do desconto',
  not exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'d' and x ->> 'oque' like 'Pediu desconto%'), 'continuou');
select sim.como('servico');
select sim.passa(:'d', interval '10 minutes');
select sim.cliente_escreve(:'d', 'Abaixa o valor que eu fecho', false);
select sim.mari_fala(:'d', 'Consigo manter o preço travado até 2030.');
select sim.como('backoffice');
select sim.confere('fala nova depois da baixa: o alarme volta',
  exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'d' and x ->> 'oque' like 'Pediu desconto%'), 'não voltou');
