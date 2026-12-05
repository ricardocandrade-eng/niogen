-- id: X210
-- titulo: 0492 (P169): portal sem viabilidade + ponto em célula SEMI bloqueada → mancha_semi (pendência "conferir com a Nio"), sem descarte e sem Saída
-- tipo: regra_nova
-- mancha de teste (MG): livre (lon -43.355..-43.345), semi ao lado (-43.345..-43.335) e bloqueada longe (-43.300..-43.290)
select gen_random_uuid() as carga \gset
select public.mancha_lote(:'carga', 'MG', '[
 {"uf":"MG","city":"TESTE","name":"T-LIVRE","cell":"L1","cell_status_sales":"Sem Restrição","ocup":"5,0E-1","hp":"300","coordinates":"-43.355,-21.765,0 -43.345,-21.765,0 -43.345,-21.755,0 -43.355,-21.755,0 -43.355,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-SEMI","cell":"S1","cell_status_sales":"Semi bloqueado","ocup":"0,9","hp":"200","coordinates":"-43.345,-21.765,0 -43.335,-21.765,0 -43.335,-21.755,0 -43.345,-21.755,0 -43.345,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-BLOQ","cell":"B1","cell_status_sales":"Bloqueado","ocup":"1","hp":"100","coordinates":"-43.300,-21.765,0 -43.290,-21.765,0 -43.290,-21.755,0 -43.300,-21.755,0 -43.300,-21.765,0"}
]'::jsonb, 'teste') as lote \gset
select sim.confere('a carga de teste entrou (3 células)', (public.mancha_fechar(:'carga', 'MG', 'teste', 3) ->> 'celulas')::int = 3, :'lote');
select sim.lead_com_venda('Rui X210') as c \gset
select sim._servico();
select public.mari_viab_gravar(:'c', '{"resultado":"sem_viabilidade","geo":{"lat":-21.760,"lon":-43.340,"origem":"cep"}}'::jsonb, '{"match":"nenhum","total_fachadas_no_cep":0}'::jsonb, null) as r \gset
select sim.confere('decisão: mancha_semi', :'r'::jsonb ->> 'decisao' = 'mancha_semi', :'r');
select sim.confere('célula semi guardada', (select cobertura_detalhe -> 'mancha' ->> 'situacao' = 'semi' from public.mari_conversas where id = :'c'), '');
select sim.confere('não virou Saída', sim.lead_de(:'c') ->> 'destino' = 'em_andamento', sim.lead_de(:'c')::text);
select sim.confere('escada: "Célula semi bloqueada: conferir com a Nio", vez do time', sim.lead_de(:'c') ->> 'status' = 'mancha_semi' and sim.lead_de(:'c') ->> 'vez' = 'time', sim.lead_de(:'c')::text);
