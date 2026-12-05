-- id: X212
-- titulo: 0492 (P169): ponto a 80 m da borda de uma célula livre (fora dela) → conferir_no_mapa → elegivel_mancha (nunca Saída automática)
-- tipo: regra_nova
-- mancha de teste (MG): livre (lon -43.355..-43.345), semi ao lado (-43.345..-43.335) e bloqueada longe (-43.300..-43.290)
select gen_random_uuid() as carga \gset
select public.mancha_lote(:'carga', 'MG', '[
 {"uf":"MG","city":"TESTE","name":"T-LIVRE","cell":"L1","cell_status_sales":"Sem Restrição","ocup":"5,0E-1","hp":"300","coordinates":"-43.355,-21.765,0 -43.345,-21.765,0 -43.345,-21.755,0 -43.355,-21.755,0 -43.355,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-SEMI","cell":"S1","cell_status_sales":"Semi bloqueado","ocup":"0,9","hp":"200","coordinates":"-43.345,-21.765,0 -43.335,-21.765,0 -43.335,-21.755,0 -43.345,-21.755,0 -43.345,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-BLOQ","cell":"B1","cell_status_sales":"Bloqueado","ocup":"1","hp":"100","coordinates":"-43.300,-21.765,0 -43.290,-21.765,0 -43.290,-21.755,0 -43.300,-21.755,0 -43.300,-21.765,0"}
]'::jsonb, 'teste') as lote \gset
select sim.confere('a carga de teste entrou (3 células)', (public.mancha_fechar(:'carga', 'MG', 'teste', 3) ->> 'celulas')::int = 3, :'lote');
select public._mancha_ponto(-21.760, -43.355774) as p \gset
select sim.confere('a 80 m da borda: conferir_no_mapa', :'p'::jsonb ->> 'situacao' = 'conferir_no_mapa' and (:'p'::jsonb ->> 'livre_perto_m')::numeric between 70 and 90, :'p');
select sim.lead_pronto('Ana X212') as c \gset
select sim._servico();
select public.mari_viab_gravar(:'c', '{"resultado":"sem_viabilidade","geo":{"lat":-21.760,"lon":-43.355774,"origem":"cep"}}'::jsonb, '{"match":"nenhum","total_fachadas_no_cep":0}'::jsonb, null) as r \gset
select sim.confere('conferir no mapa → elegivel_mancha', :'r'::jsonb ->> 'decisao' = 'elegivel_mancha', :'r');
select sim.confere('não virou Saída', sim.lead_de(:'c') ->> 'destino' = 'em_andamento', sim.lead_de(:'c')::text);
select sim.confere('a 300 m da borda: fora', public._mancha_ponto(-21.760, -43.3580) ->> 'situacao' = 'fora', public._mancha_ponto(-21.760, -43.3580)::text);
-- o atendente cola a coordenada do Maps (confirmada): dentro da célula livre
select sim.como('backoffice');
select public.mancha_coordenada(:'c', null, -21.7601, -43.3500, 'atendente') as m1 \gset
select sim.confere('coordenada colada: célula livre, precisão confirmada, decisão elegivel_mancha',
  :'m1'::jsonb -> 'mancha' ->> 'situacao' = 'livre' and :'m1'::jsonb -> 'mancha' ->> 'precisao' = 'confirmada' and :'m1'::jsonb ->> 'decisao' = 'elegivel_mancha', :'m1');
select public.mancha_coordenada(:'c', null, -21.760, -43.250, 'tela') as m2 \gset
select sim.confere('um ponto provável depois não passa por cima do confirmado',
  :'m2'::jsonb ->> 'decisao' = 'elegivel_mancha' and (select cobertura_detalhe -> 'mancha' ->> 'precisao' from public.mari_conversas where id = :'c') = 'confirmada', :'m2');
select sim._servico();
select sim.confere('as duas consultas ficam registradas', (select count(*) from public.mancha_consultas where conversa_id = :'c' and origem in ('atendente', 'tela')) = 2, '');
