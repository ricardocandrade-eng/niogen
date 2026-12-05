-- id: X211
-- titulo: 0492 (P169): ponto fora da mancha (ou em célula bloqueada) → sem_cobertura como antes; importação vazia ou com linhas ruins mantém a carga anterior e fica registrada
-- tipo: regra_nova
-- mancha de teste (MG): livre (lon -43.355..-43.345), semi ao lado (-43.345..-43.335) e bloqueada longe (-43.300..-43.290)
select gen_random_uuid() as carga \gset
select public.mancha_lote(:'carga', 'MG', '[
 {"uf":"MG","city":"TESTE","name":"T-LIVRE","cell":"L1","cell_status_sales":"Sem Restrição","ocup":"5,0E-1","hp":"300","coordinates":"-43.355,-21.765,0 -43.345,-21.765,0 -43.345,-21.755,0 -43.355,-21.755,0 -43.355,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-SEMI","cell":"S1","cell_status_sales":"Semi bloqueado","ocup":"0,9","hp":"200","coordinates":"-43.345,-21.765,0 -43.335,-21.765,0 -43.335,-21.755,0 -43.345,-21.755,0 -43.345,-21.765,0"},
 {"uf":"MG","city":"TESTE","name":"T-BLOQ","cell":"B1","cell_status_sales":"Bloqueado","ocup":"1","hp":"100","coordinates":"-43.300,-21.765,0 -43.290,-21.765,0 -43.290,-21.755,0 -43.300,-21.755,0 -43.300,-21.765,0"}
]'::jsonb, 'teste') as lote \gset
select sim.confere('a carga de teste entrou (3 células)', (public.mancha_fechar(:'carga', 'MG', 'teste', 3) ->> 'celulas')::int = 3, :'lote');
select sim.lead_pronto('Edu X211') as c \gset
select sim._servico();
select public.mari_viab_gravar(:'c', '{"resultado":"sem_viabilidade","geo":{"lat":-21.760,"lon":-43.250,"origem":"cep"}}'::jsonb, '{"match":"nenhum","total_fachadas_no_cep":0}'::jsonb, null) as r \gset
select sim.confere('fora da mancha → sem_cobertura', :'r'::jsonb ->> 'decisao' = 'sem_cobertura', :'r');
select sim.confere('situação fora registrada', exists (select 1 from public.mancha_consultas where conversa_id = :'c' and situacao = 'fora'), '');
select sim.confere('célula bloqueada → bloqueada (nunca libera)', public._mancha_ponto(-21.760, -43.295) ->> 'situacao' = 'bloqueada', public._mancha_ponto(-21.760, -43.295)::text);
select sim.confere('portal viável: a mancha nem entra', public.cobertura_decidir('viavel', 'nenhum', 'livre') = 'viavel', '');
select gen_random_uuid() as c2 \gset
select public.mancha_lote(:'c2', 'MG', '[]'::jsonb, 'vazio') as l2 \gset
select public.mancha_fechar(:'c2', 'MG', 'vazio', 7000) as f2 \gset
select sim.confere('arquivo vazio: não apaga a carga anterior', (:'f2'::jsonb ->> 'ok')::boolean = false and (select count(*) from public.nio_mancha_celulas where uf = 'MG') = 3, :'f2');
select sim.confere('a falha fica em importacoes (mancha_nio)', exists (select 1 from public.importacoes where tipo = 'mancha_nio' and aplicadas = 0 and resumo ? 'erro'), '');
-- resgate (uma vez): a Saída "sem cobertura" cujo endereço cai numa célula livre vira tarefa 🔥, sem reabrir
select sim.confere('a Saída sem cobertura com CEP e número é candidata ao resgate',
  exists (select 1 from jsonb_array_elements(public.mancha_resgate_candidatos(60)) x where x ->> 'conversa_id' = :'c'),
  (select cep || ' / ' || coalesce(numero, '-') || ' / ' || coalesce(cobertura_decisao, '-') from public.mari_conversas where id = :'c'));
select public.mancha_resgate_gravar(jsonb_build_array(jsonb_build_object('conversa_id', :'c', 'lat', -21.760, 'lon', -43.350, 'saida_em', now()))) as g \gset
select sim.confere('resgate gravado: célula livre', (:'g'::jsonb ->> 'resgatados')::int = 1 and :'g'::jsonb -> 'por_situacao' ->> 'livre' = '1', :'g');
select sim.confere('não reabre sozinho: a decisão segue sem_cobertura',
  (select cobertura_decisao from public.mari_conversas where id = :'c') = 'sem_cobertura', '');
select sim.como('backoffice');
select coalesce((select x ->> 'texto' from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'mancha_resgate'), 'nada') as t \gset
select sim.confere('tarefa 🔥 no Conferir: "Dentro da mancha da Nio (célula T-LIVRE)"', :'t' like '🔥 Dentro da mancha da Nio (célula T-LIVRE)%', :'t');
select sim.confere('o resgate não entra duas vezes', not exists (select 1 from jsonb_array_elements(public.mancha_resgate_candidatos(60)) x where x ->> 'conversa_id' = :'c'), '');
select public.mancha_resgate_decidir((select id from public.mancha_resgate where conversa_id = :'c'), 'descartado', 'cliente sem interesse') as d \gset
select sim.confere('descartado: sai do Conferir',
  not exists (select 1 from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'mancha_resgate'), :'d');
select sim._servico();
-- lead em Saída: a coordenada colada mostra a célula, mas não muda a decisão (não reabre por fora da porta)
select sim.como('backoffice');
select public.mancha_coordenada(:'c', null, -21.7601, -43.3500, 'atendente') as m3 \gset
select sim._servico();
select sim.confere('em Saída: a coordenada colada mostra a célula livre e não muda a decisão',
  :'m3'::jsonb -> 'mancha' ->> 'situacao' = 'livre' and not (:'m3'::jsonb ->> 'mudou')::boolean
  and (select cobertura_decisao from public.mari_conversas where id = :'c') = 'sem_cobertura', :'m3');
