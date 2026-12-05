-- id: X214
-- titulo: 0494 (P169): o CSV da mancha é lido no próprio banco (o n8n caiu por memória com o de MG) — cabeçalho pelos nomes, linha em branco e CRLF não atrapalham; colunas mudadas ou arquivo vazio mantêm a carga anterior; sem pg_net nada é pedido
-- tipo: atual
select E'\uFEFFname;aging;uf;city;locality;station;cell_classification;cell_sales_status;survey_sales_status;cell;majority_group;hc;hp;hp_viable;hp_viable_total;blocked_hp_sale;ocup;Priority;hc_expected;achievement;coordinates;cell_status;cell_status_sales;\r\n'
    || E'\r\n'
    || E'T-LIVRE;0;MG;TESTE;TESTE;TST;-;Sem Restrição de Vendas;-;T-LIVRE;-;0;300;300;300;0;5,0E-1;0;0;0;-43.355,-21.765,0 -43.345,-21.765,0 -43.345,-21.755,0 -43.355,-21.755,0 -43.355,-21.765,0;-;Sem Restrição de Vendas;\r\n'
    || E'T-SEMI;0;MG;TESTE;TESTE;TST;-;Semi bloqueado;-;T-SEMI;-;0;200;200;200;0;9,0E-1;0;0;0;-43.345,-21.765,0 -43.335,-21.765,0 -43.335,-21.755,0 -43.345,-21.755,0 -43.345,-21.765,0;-;Semi bloqueado;\r\n'
    || E'T-BLOQ;0;MG;TESTE;TESTE;TST;-;Bloqueado;-;T-BLOQ;-;0;100;100;100;0;1;0;0;0;-43.300,-21.765,0 -43.290,-21.765,0 -43.290,-21.755,0 -43.300,-21.755,0 -43.300,-21.765,0;-;Bloqueado;\r\n' as csv \gset
select public.mancha_csv_carregar('mg', :'csv', 'teste-X214') as r \gset
select sim.confere('o CSV entrou: 3 células (1 livre, 1 semi, 1 bloqueada)',
  (:'r'::jsonb ->> 'ok')::boolean and (:'r'::jsonb ->> 'celulas')::int = 3 and (:'r'::jsonb ->> 'livre')::int = 1
  and (:'r'::jsonb ->> 'semi')::int = 1 and (:'r'::jsonb ->> 'bloqueada')::int = 1, :'r');
select sim.confere('o ponto dentro da célula livre é achado', public._mancha_ponto(-21.760, -43.350) ->> 'situacao' = 'livre', public._mancha_ponto(-21.760, -43.350)::text);
select sim.confere('ocupação lida em notação da Nio (5,0E-1 = 0,5)', (select ocupacao from public.nio_mancha_celulas where nome = 'T-LIVRE') = 0.5, '');
-- colunas mudaram (sem "coordinates"): mantém a carga anterior
select public.mancha_csv_carregar('MG', E'name;uf;cell_status_sales\nX;MG;Sem Restrição\n', 'teste-colunas') as r2 \gset
select sim.confere('colunas mudadas: não apaga a carga anterior', (:'r2'::jsonb ->> 'ok')::boolean = false
  and (:'r2'::jsonb ->> 'colunas_ok')::boolean = false and (select count(*) from public.nio_mancha_celulas where uf = 'MG') = 3, :'r2');
select public.mancha_csv_carregar('MG', '', 'teste-vazio') as r3 \gset
select sim.confere('arquivo vazio: não apaga a carga anterior', (:'r3'::jsonb ->> 'ok')::boolean = false
  and (select count(*) from public.nio_mancha_celulas where uf = 'MG') = 3, :'r3');
select sim.confere('as falhas ficam em importacoes', (select count(*) from public.importacoes where tipo = 'mancha_nio' and aplicadas = 0) >= 2, '');
-- sem pg_net (a cópia do portão): pedir e processar não fazem nada
select sim.confere('sem pg_net, mancha_baixar não pede', coalesce((public.mancha_baixar(array['MG']) ->> 'ok')::boolean, true) = false
  or to_regprocedure('net.http_get(text,jsonb,jsonb,integer)') is not null, public.mancha_baixar(array['MG'])::text);
select sim.confere('sem pg_net, mancha_processar não quebra', public.mancha_processar() ? 'ok', public.mancha_processar()::text);
