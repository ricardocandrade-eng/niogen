-- id: X245
-- titulo: 0523 (11/12): leitura das OS por faixas (hoje ⊂ proximas ⊂ abertas), carimbo da rotina por volta, varredura que não leu não trava o botão, item da conferência
-- tipo: atual
-- Ricardo, 11/12 (Instalações): "definir uma periodicidade... sem que eu precise ficar atualizando a todo momento" e "dá um gargalo
-- quando eu clico para Atualizar tudo". Medido: varredura com o robô ocupado terminava com 0 de 11 lidas e travava o botão 15 min.
-- 14/12: a cópia já traz as voltas reais da rotina (0523 no ar); o cenário começa sem nenhuma.
delete from public.os_rotina where parceiro_id = 'dharma';

-- ── A. quatro OS abertas: instala hoje · amanhã · daqui a 4 dias · daqui a 4 dias com pendência do cliente ──
select sim.venda_pronta('Hoje X245') as h \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'h'), 'os_agendar', jsonb_build_object('os', '45' || sim._conv(:'h'), 'dia', current_date::text, 'periodo', '13:00', 'forma', 'boleto'));
select sim.venda_pronta('Amanha X245') as a \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'os_agendar', jsonb_build_object('os', '46' || sim._conv(:'a'), 'dia', (current_date + 1)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.venda_pronta('Longe X245') as l \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'l'), 'os_agendar', jsonb_build_object('os', '47' || sim._conv(:'l'), 'dia', (current_date + 4)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.venda_pronta('Pendencia X245') as p \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'p'), 'os_agendar', jsonb_build_object('os', '48' || sim._conv(:'p'), 'dia', (current_date + 4)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select public.os_registrar_leitura('47' || sim._conv(:'l'), 'operador',
  jsonb_build_object('status_ordem', 'Em Aprovisionamento', 'status_agendamento', 'Agendamento Realizado',
                     'agendamento_data', (current_date + 4)::text, 'janela', '08:00 - 12:00', 'numero_ba', 'SA-47'));
select public.os_registrar_leitura('46' || sim._conv(:'a'), 'operador',
  jsonb_build_object('status_ordem', 'Em Aprovisionamento', 'status_agendamento', 'Agendamento Realizado',
                     'agendamento_data', (current_date + 1)::text, 'janela', '08:00 - 12:00', 'numero_ba', 'SA-46'));
select public.os_registrar_leitura('48' || sim._conv(:'p'), 'operador',
  jsonb_build_object('status_ordem', 'Pendência Cliente', 'status_agendamento', 'Agendamento Cancelado',
                     'agendamento_data', (current_date + 4)::text, 'janela', '08:00 - 12:00', 'pendencia', '7065 - LOCAL FECHADO', 'numero_ba', 'SA-48'));
select sim.fila_rodar();
select sim.como('servico');

select array['45' || sim._conv(:'h'), '46' || sim._conv(:'a'), '47' || sim._conv(:'l'), '48' || sim._conv(:'p')] as meus \gset
select coalesce(string_agg(left(pedido, 2), ',' order by left(pedido, 2)), '') as f from public.os_fila('hoje') where pedido = any (:'meus'::text[]) \gset
select sim.confere('faixa "hoje": só a OS que instala hoje', :'f' = '45', :'f');
select coalesce(string_agg(left(pedido, 2), ',' order by left(pedido, 2)), '') as f from public.os_fila('proximas') where pedido = any (:'meus'::text[]) \gset
select sim.confere('faixa "proximas": hoje, amanhã e a com pendência — a de daqui a 4 dias sem pendência fica de fora', :'f' = '45,46,48', :'f');
select coalesce(string_agg(left(pedido, 2), ',' order by left(pedido, 2)), '') as f from public.os_fila('abertas') where pedido = any (:'meus'::text[]) \gset
select sim.confere('faixa "abertas": as quatro', :'f' = '45,46,47,48', :'f');
select sim.confere('as faixas ficam uma dentro da outra (hoje ⊂ proximas ⊂ abertas)',
  not exists (select 1 from public.os_fila('hoje') x where not exists (select 1 from public.os_fila('proximas') y where y.pedido = x.pedido))
  and not exists (select 1 from public.os_fila('proximas') x where not exists (select 1 from public.os_fila('abertas') y where y.pedido = x.pedido)), '');

-- ── B. o carimbo da rotina: uma gravação por volta; volta incompleta não conta como conferida ──
select (public.os_varredura_fechar(null, '{"tipo":"hoje","na_fila":1,"lidas":1,"ocupado":0,"erros":0}'::jsonb) ->> 'completa') as c1 \gset
select sim.confere('volta agendada "hoje" completa: anotada', :'c1' = 'true'
  and (select completa_em is not null and lidas = 1 from public.os_rotina where parceiro_id = 'dharma' and tipo = 'hoje'), :'c1');
select public.os_varredura_fechar(null, '{"tipo":"abertas","na_fila":4,"lidas":2,"ocupado":2,"erros":0}'::jsonb);
select sim.confere('volta "abertas" com o robô ocupado em 2 OS: anotada, mas não vale como conferida',
  (select completa_em is null and ocupado = 2 and volta_em is not null from public.os_rotina where parceiro_id = 'dharma' and tipo = 'abertas'), '');
select sim.confere('uma linha por faixa, não por OS', (select count(*) from public.os_rotina where parceiro_id = 'dharma') = 2, '');
select sim.como('backoffice');
select public.os_varredura_estado() as e \gset
select sim.confere('a tela recebe: as de hoje conferidas, todas ainda não, e a volta que não completou',
  (:'e'::jsonb #>> '{rotina,hoje}') is not null and (:'e'::jsonb #>> '{rotina,abertas}') is null
  and (:'e'::jsonb #>> '{rotina,incompleta,tipo}') = 'abertas' and (:'e'::jsonb #>> '{rotina,incompleta,lidas}') = '2', (:'e'::jsonb -> 'rotina')::text);
select sim.como('servico');
select public.os_varredura_fechar(null, '{"tipo":"abertas","na_fila":4,"lidas":4,"ocupado":0,"erros":0}'::jsonb);
select sim.como('backoffice');
select public.os_varredura_estado() as e \gset
select sim.confere('volta completa de todas: confere também as faixas menores e o aviso da incompleta sai',
  (:'e'::jsonb #>> '{rotina,abertas}') is not null and (:'e'::jsonb #>> '{rotina,proximas}') = (:'e'::jsonb #>> '{rotina,abertas}')
  and (:'e'::jsonb #>> '{rotina,hoje}') = (:'e'::jsonb #>> '{rotina,abertas}') and (:'e'::jsonb #> '{rotina,incompleta}') is null, (:'e'::jsonb -> 'rotina')::text);
select sim.como('servico');
select public.os_varredura_fechar(null, '{"tipo":"hoje","na_fila":1,"lidas":0,"ocupado":0,"erros":1,"falha":true}'::jsonb);
select sim.confere('volta com erro não apaga a conferência anterior',
  (select completa_em is not null and completa_em < volta_em and erros = 1 from public.os_rotina where parceiro_id = 'dharma' and tipo = 'hoje'), '');

-- ── C. "Atualizar todas": a varredura que não leu nada não trava o botão; a que leu, trava pelo intervalo ──
update public.os_varreduras set estado = 'terminada', terminada_em = now() - interval '2 hours', pedida_em = pedida_em - interval '2 hours'
 where estado in ('pedida', 'rodando') or pedida_em > now() - interval '2 hours';
select sim.como('backoffice');
select public.os_varredura_pedir() as p1 \gset
select sim.confere('o backoffice pede a varredura', (:'p1'::jsonb ->> 'ok') = 'true', :'p1');
select sim.como('servico');
select (public.os_varredura_proxima() ->> 'id')::bigint as v1 \gset
select public.os_varredura_fechar(:v1, '{"tipo":"abertas","na_fila":4,"lidas":0,"ocupado":4,"erros":0}'::jsonb);
select sim.como('backoffice');
select public.os_varredura_estado() as e \gset
select sim.confere('robô ocupado, 0 de 4 lidas: o botão NÃO fica travado pelo intervalo',
  (:'e'::jsonb ->> 'pode') = 'true' and (:'e'::jsonb #>> '{ultima,lidas}') = '0', :'e');
select public.os_varredura_pedir() as p2 \gset
select sim.confere('dá para pedir de novo na hora', (:'p2'::jsonb ->> 'ok') = 'true', :'p2');
select sim.como('servico');
select (public.os_varredura_proxima() ->> 'id')::bigint as v2 \gset
select public.os_varredura_fechar(:v2, '{"tipo":"abertas","na_fila":4,"lidas":4,"ocupado":0,"erros":0}'::jsonb);
select sim.como('backoffice');
select public.os_varredura_estado() as e \gset
select sim.confere('a varredura que leu as 4 segura o botão pelo intervalo, como antes',
  (:'e'::jsonb ->> 'pode') = 'false' and (:'e'::jsonb ->> 'motivo') = 'intervalo', :'e');
select sim.confere('e ela também carimba a faixa "abertas"',
  (select lidas = 4 and completa_em = volta_em from public.os_rotina where parceiro_id = 'dharma' and tipo = 'abertas'), '');

-- ── D. conferência diária: rotina em dia = ok; parada há mais de 14 h com OS aberta = atenção ──
select sim.como('servico');
select coalesce((select x ->> 'nivel' from jsonb_array_elements(public.conferencia_itens('dharma')) x where x ->> 'codigo' = 'os_rotina'), 'sem item') as n1 \gset
select sim.confere('conferência: rotina em dia → ok', :'n1' = 'ok', :'n1');
update public.os_rotina set completa_em = now() - interval '15 hours', volta_em = now() - interval '15 hours' where parceiro_id = 'dharma' and tipo = 'abertas';
select coalesce((select x ->> 'nivel' from jsonb_array_elements(public.conferencia_itens('dharma')) x where x ->> 'codigo' = 'os_rotina'), 'sem item') as n2 \gset
select sim.confere('conferência: 15 h sem volta completa de todas → atenção', :'n2' = 'atencao', :'n2');
