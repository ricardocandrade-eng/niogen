-- id: X197
-- titulo: 0482 (03/12): o cartão da Live do "Preciso remarcar" diz que o cliente remarca na Nio (o time confirma e grava), não "reagendar no portal"
-- tipo: atual
-- Ricardo, 03/12: remarcar/cancelar a OS é só do cliente, pela Nio ("Sim, troca").
select sim.venda_pronta('Remarca X197') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '96' || sim._conv(:'c'), 'dia', (current_date + 4)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select count(*) from sim.cadencia(sim.meio_dia());
select sim.cliente_escreve(:'c', 'Preciso remarcar');
select sim.fila_rodar();
select coalesce(string_agg(j::text, ' | '), '') as linha from public.v_jornada j where j.venda_id = sim.venda(:'c') \gset
select sim.confere('o cartão diz que o cliente remarca na Nio', :'linha' like '%cliente remarca na Nio · confirmar e gravar%', left(:'linha', 400));
select sim.confere('o cartão não manda mais reagendar no portal', :'linha' not like '%reagendar no portal%', '');
