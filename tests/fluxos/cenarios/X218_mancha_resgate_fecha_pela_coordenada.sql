-- id: X218
-- titulo: 0496 (P173): tarefa do resgate da mancha — coordenada CONFIRMADA fora da mancha ou em célula bloqueada fecha a tarefa (sai do Conferir); provável, livre e borda não fecham
-- tipo: atual
-- mancha de teste (MG): livre (lon -43.355..-43.345), semi ao lado (-43.345..-43.335) e bloqueada longe (-43.300..-43.290)
select gen_random_uuid() as carga \gset
select public.mancha_lote(:'carga', 'MG', '[
 {"uf":"MG","city":"TESTE","name":"T-LIVRE","cell":"L1","cell_status_sales":"Sem Restrição","ocup":"5,0E-1","hp":"300","coordinates":"-43.355,-21.765,0 -43.345,-21.765,0 -43.345,-21.755,0 -43.355,-21.755,0 -43.355,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-SEMI","cell":"S1","cell_status_sales":"Semi bloqueado","ocup":"0,9","hp":"200","coordinates":"-43.345,-21.765,0 -43.335,-21.765,0 -43.335,-21.755,0 -43.345,-21.755,0 -43.345,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-BLOQ","cell":"B1","cell_status_sales":"Bloqueado","ocup":"1","hp":"100","coordinates":"-43.300,-21.765,0 -43.290,-21.765,0 -43.290,-21.755,0 -43.300,-21.755,0 -43.300,-21.765,0"}
]'::jsonb, 'teste') as lote \gset
select sim.confere('a carga de teste entrou (3 células)', (public.mancha_fechar(:'carga', 'MG', 'teste', 3) ->> 'celulas')::int = 3, :'lote');
-- dois leads que saíram como sem cobertura; o resgate (coordenada provável do CEP) põe os dois numa célula livre
select sim.lead_pronto('Ana X218') as c \gset
select sim.lead_pronto('Bia X218') as c2 \gset
select sim._servico();
select public.mari_viab_gravar(:'c', '{"resultado":"sem_viabilidade","geo":{"lat":-21.760,"lon":-43.250,"origem":"cep"}}'::jsonb, '{"match":"nenhum","total_fachadas_no_cep":0}'::jsonb, null) as r \gset
select public.mari_viab_gravar(:'c2', '{"resultado":"sem_viabilidade","geo":{"lat":-21.760,"lon":-43.250,"origem":"cep"}}'::jsonb, '{"match":"nenhum","total_fachadas_no_cep":0}'::jsonb, null) as r2 \gset
select sim.confere('os dois saíram como sem_cobertura', :'r'::jsonb ->> 'decisao' = 'sem_cobertura' and :'r2'::jsonb ->> 'decisao' = 'sem_cobertura', :'r');
select public.mancha_resgate_gravar(jsonb_build_array(
  jsonb_build_object('conversa_id', :'c', 'lat', -21.760, 'lon', -43.350, 'saida_em', now()),
  jsonb_build_object('conversa_id', :'c2', 'lat', -21.760, 'lon', -43.350, 'saida_em', now()))) as g \gset
select sim.confere('resgate: 2 tarefas abertas', (:'g'::jsonb ->> 'resgatados')::int = 2, :'g');
select sim.como('backoffice');
-- coordenada provável fora: não fecha (o CEP erra; quem decide é a coordenada colada)
select public.mancha_coordenada(:'c', null, -21.760, -43.250, 'tela') as p1 \gset
select sim.confere('provável fora da mancha: a tarefa segue aberta',
  not (:'p1'::jsonb ->> 'resgate_fechado')::boolean and (select estado from public.mancha_resgate where conversa_id = :'c') = 'aberto', :'p1');
-- coordenada confirmada dentro da célula livre: segue aberta (o time chama o cliente)
select public.mancha_coordenada(:'c', null, -21.7601, -43.3500, 'atendente') as p2 \gset
select sim.confere('confirmada dentro da célula livre: segue aberta',
  not (:'p2'::jsonb ->> 'resgate_fechado')::boolean and (select estado from public.mancha_resgate where conversa_id = :'c') = 'aberto', :'p2');
-- coordenada confirmada fora da mancha: fecha, com a nota, e sai do Conferir
select public.mancha_coordenada(:'c', null, -21.760, -43.250, 'atendente') as p3 \gset
select sim.confere('confirmada fora da mancha: a tarefa fecha (descartado, com a nota)',
  (:'p3'::jsonb ->> 'resgate_fechado')::boolean
  and (select estado = 'descartado' and nota like 'coordenada confirmada: fora da mancha%' and decidido_em is not null from public.mancha_resgate where conversa_id = :'c'), :'p3');
select sim.confere('sai do Conferir',
  not exists (select 1 from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'mancha_resgate'), '');
select sim.confere('a decisão do lead não muda (Saída não reabre pela coordenada)',
  (select cobertura_decisao from public.mari_conversas where id = :'c') = 'sem_cobertura', '');
-- o outro lead: confirmada numa célula bloqueada também fecha; o resgate do primeiro não é tocado de novo
select public.mancha_coordenada(:'c2', null, -21.760, -43.295, 'atendente') as p4 \gset
select sim.confere('confirmada em célula bloqueada: fecha',
  (:'p4'::jsonb ->> 'resgate_fechado')::boolean
  and (select estado = 'descartado' and nota like 'coordenada confirmada: célula bloqueada%' from public.mancha_resgate where conversa_id = :'c2'), :'p4');
select public.mancha_coordenada(:'c', null, -21.760, -43.250, 'atendente') as p5 \gset
select sim.confere('colar de novo não fecha duas vezes', not (:'p5'::jsonb ->> 'resgate_fechado')::boolean, :'p5');
select sim._servico();
