-- id: X209
-- titulo: 0492 (P169): portal sem viabilidade + DFV nada + ponto dentro de célula LIVRE da mancha da Nio → elegivel_mancha, a Mari não encerra (não é Saída), escada do time; a mancha fica registrada
-- tipo: regra_nova
-- mancha de teste (MG): livre (lon -43.355..-43.345), semi ao lado (-43.345..-43.335) e bloqueada longe (-43.300..-43.290)
select gen_random_uuid() as carga \gset
select public.mancha_lote(:'carga', 'MG', '[
 {"uf":"MG","city":"TESTE","name":"T-LIVRE","cell":"L1","cell_status_sales":"Sem Restrição","ocup":"5,0E-1","hp":"300","coordinates":"-43.355,-21.765,0 -43.345,-21.765,0 -43.345,-21.755,0 -43.355,-21.755,0 -43.355,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-SEMI","cell":"S1","cell_status_sales":"Semi bloqueado","ocup":"0,9","hp":"200","coordinates":"-43.345,-21.765,0 -43.335,-21.765,0 -43.335,-21.755,0 -43.345,-21.755,0 -43.345,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-BLOQ","cell":"B1","cell_status_sales":"Bloqueado","ocup":"1","hp":"100","coordinates":"-43.300,-21.765,0 -43.290,-21.765,0 -43.290,-21.755,0 -43.300,-21.755,0 -43.300,-21.765,0"}
]'::jsonb, 'teste') as lote \gset
select sim.confere('a carga de teste entrou (3 células)', (public.mancha_fechar(:'carga', 'MG', 'teste', 3) ->> 'celulas')::int = 3, :'lote');
select sim.lead_com_venda('Lia X209') as c \gset
select sim._servico();
select public.mari_viab_gravar(:'c', '{"resultado":"sem_viabilidade","geo":{"lat":-21.760,"lon":-43.350,"origem":"cep"}}'::jsonb, '{"match":"nenhum","total_fachadas_no_cep":0}'::jsonb, null) as r \gset
select sim.confere('decisão: elegivel_mancha', :'r'::jsonb ->> 'decisao' = 'elegivel_mancha', :'r');
select sim.confere('a conversa guarda a decisão e a célula', (select cobertura_decisao = 'elegivel_mancha' and cobertura_detalhe -> 'mancha' ->> 'situacao' = 'livre' and cobertura_detalhe -> 'mancha' -> 'celula' ->> 'nome' = 'T-LIVRE' from public.mari_conversas where id = :'c'), (select cobertura_detalhe::text from public.mari_conversas where id = :'c'));
select sim.confere('ponto do CEP = provável, registrado em mancha_consultas', exists (select 1 from public.mancha_consultas where conversa_id = :'c' and origem = 'cep' and precisao = 'provavel' and situacao = 'livre' and decisao_depois = 'elegivel_mancha'), '');
select sim.confere('não virou Saída (a Mari não encerra)', sim.lead_de(:'c') ->> 'destino' = 'em_andamento', sim.lead_de(:'c')::text);
select sim.confere('a escada diz "Sem viabilidade no portal: conferir mancha", vez do time, com prazo', sim.lead_de(:'c') ->> 'status' = 'conferir_mancha' and sim.lead_de(:'c') ->> 'vez' = 'time' and sim.lead_de(:'c') ->> 'prazo' is not null, sim.lead_de(:'c')::text);
-- chave desligada: a mancha não entra (volta ao portal + DFV)
update public.config_regras set valor = valor || '{"ligado": false}' where chave = 'mancha';
select sim.confere('mancha desligada → não avalia (decisão volta a ser portal + DFV)', public._mancha_avaliar('sem_viabilidade', '{"lat":-21.76,"lon":-43.35}') is null, '');
update public.config_regras set valor = valor || '{"ligado": true}' where chave = 'mancha';
select sim.confere('ligada de novo → avalia', public._mancha_avaliar('sem_viabilidade', '{"lat":-21.76,"lon":-43.35}') ->> 'situacao' = 'livre', '');
