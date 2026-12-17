-- id: X277
-- titulo: Código SA (0558, 17/12): o Pocket recebe o SA da OS da venda (nunca o do pedido antigo), e a OS recém-gravada sem SA entra na volta de 15 min até ser lida
-- tipo: atual
-- Ricardo, 17/12: "Todas as vendas que ativo do Parceiro PAP, eles pedem o código SA". Dados inventados.
select sim.venda_pronta('Codigo X277') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '49' || sim._conv(:'c'), 'dia', (current_date + 4)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select sim.venda(:'c') as vv, '49' || sim._conv(:'c') as ped \gset
create or replace function pg_temp.nas_faixas(p text) returns text language sql as $f$
  select concat_ws(',', case when exists (select 1 from public.os_fila('hoje') where pedido = p) then 'hoje' end,
                        case when exists (select 1 from public.os_fila('proximas') where pedido = p) then 'proximas' end,
                        case when exists (select 1 from public.os_fila('abertas') where pedido = p) then 'abertas' end) $f$;

select pg_temp.nas_faixas(:'ped') as f \gset
select sim.confere('OS nova, instala em 4 dias, sem SA: entra na volta de 15 min', :'f' = 'hoje,proximas,abertas', :'f');
select public._pocket_os(:'vv', 'instalacao') as o \gset
select sim.confere('antes da leitura o SA vem vazio', :'o'::jsonb ? 'sa' and :'o'::jsonb ->> 'sa' is null, :'o');

-- só o pedido antigo (refeito) foi lido: o SA dele não pode aparecer como o desta OS
insert into public.os_andamento (pedido, venda_id, estado, numero_ba, mudou_em) values ('99277999', :'vv', 'cancelada', 'SA-11111111', now());
select public._pocket_os(:'vv', 'instalacao') as o \gset
select sim.confere('SA do pedido antigo não aparece', :'o'::jsonb ->> 'sa' is null, :'o');

select public.os_registrar_leitura(:'ped', 'operador', jsonb_build_object('status_ordem', 'Em Aprovisionamento', 'status_agendamento', 'Atribuído',
  'agendamento_data', (current_date + 4)::text, 'janela', '08:00 - 12:00', 'numero_ba', 'SA-49277001'));
select public._pocket_os(:'vv', 'instalacao') as o \gset
select sim.confere('lida: o Pocket recebe o SA', :'o'::jsonb ->> 'sa' = 'SA-49277001' and :'o'::jsonb ->> 'os' = :'ped', :'o');
select pg_temp.nas_faixas(:'ped') as f \gset
select sim.confere('com o SA, volta para a leitura de hora em hora', :'f' = 'abertas', :'f');

-- reagendou: a Nio troca o SA
select public.os_registrar_leitura(:'ped', 'operador', jsonb_build_object('status_ordem', 'Em Aprovisionamento', 'status_agendamento', 'Atribuído',
  'agendamento_data', (current_date + 5)::text, 'janela', '13:00 - 18:00', 'numero_ba', 'SA-49277002'));
select sim.confere('reagendada: vale o SA novo', public._pocket_os(:'vv', 'instalacao') ->> 'sa' = 'SA-49277002', '');

-- sem SA há mais de 6 h: não fica pesando na volta de 15 min
update public.os_andamento set numero_ba = null where pedido = :'ped';
update public.vendas set nio_os_em = now() - interval '7 hours' where id = :'vv';
select pg_temp.nas_faixas(:'ped') as f \gset
select sim.confere('depois de 6 h sem SA, só de hora em hora', :'f' = 'abertas', :'f');
