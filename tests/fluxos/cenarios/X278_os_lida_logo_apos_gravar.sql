-- id: X278
-- titulo: OS lida logo após gravar (0559, 17/12): a volta de minuto escolhe a OS nova nunca lida, uma vez a cada 3 min e até 4 vezes; lida, sai; varredura pedida continua na frente
-- tipo: atual
-- Ricardo, 17/12: "tem como esse número aparecer logo em seguida a gravação da OS?". Dados inventados.
select sim.como('servico');
update public.os_varreduras set estado = 'terminada', terminada_em = now() where estado in ('pedida', 'rodando');
update public.vendas set nio_os_em = now() - interval '2 days' where nio_os_em > now() - interval '6 hours';   -- só a OS do cenário é nova
select public.os_varredura_proxima() as p \gset
select sim.confere('sem OS nova e sem pedido: nada a fazer', :'p'::jsonb ->> 'id' is null and :'p'::jsonb ->> 'tipo' is null, :'p');

select sim.venda_pronta('Nova X278') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '44' || sim._conv(:'c'), 'dia', (current_date + 4)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select '44' || sim._conv(:'c') as ped \gset
select sim.confere('antes da volta, a faixa "novas" está vazia', not exists (select 1 from public.os_fila('novas')), '');
select public.os_varredura_proxima() as p \gset
select sim.confere('OS gravada agora: a volta de minuto manda buscar', :'p'::jsonb ->> 'tipo' = 'novas' and :'p'::jsonb ->> 'id' is null, :'p');
select coalesce(string_agg(pedido, ','), '') as f from public.os_fila('novas') \gset
select sim.confere('e busca só ela', :'f' = :'ped', :'f');
select public.os_varredura_proxima() as p \gset
select sim.confere('no minuto seguinte não pede de novo', :'p'::jsonb ->> 'tipo' is null, :'p');
update public.os_busca_nova set ultima_em = now() - interval '4 minutes' where pedido = :'ped';
select public.os_varredura_proxima() as p \gset
select sim.confere('não lida em 3 min: tenta outra vez', :'p'::jsonb ->> 'tipo' = 'novas', :'p');
update public.os_busca_nova set ultima_em = now() - interval '4 minutes', tentativas = 4 where pedido = :'ped';
select public.os_varredura_proxima() as p \gset
select sim.confere('depois de 4 tentativas para; segue na volta de 15 min', :'p'::jsonb ->> 'tipo' is null and exists (select 1 from public.os_fila('hoje') where pedido = :'ped'), :'p');
select (select count(*) from public.os_rotina) as r0 \gset
select public.os_varredura_fechar(null, '{"tipo":"novas","na_fila":1,"lidas":1,"ocupado":0,"erros":0}'::jsonb);
select sim.confere('a volta das novas não mexe no carimbo da rotina', (select count(*) from public.os_rotina) = :r0 and not exists (select 1 from public.os_rotina where tipo = 'novas'), '');

delete from public.os_busca_nova where pedido = :'ped';
select public.os_registrar_leitura(:'ped', 'operador', jsonb_build_object('status_ordem', 'Em Aprovisionamento', 'status_agendamento', 'Atribuído',
  'agendamento_data', (current_date + 4)::text, 'janela', '08:00 - 12:00', 'numero_ba', 'SA-44278001'));
select public.os_varredura_proxima() as p \gset
select sim.confere('já lida: não busca', :'p'::jsonb ->> 'tipo' is null, :'p');
select sim.confere('ninguém logado mexe nas tentativas', not has_table_privilege('authenticated', 'public.os_busca_nova', 'select')
  and not has_function_privilege('authenticated', 'public.os_varredura_proxima(text)', 'execute'), '');
