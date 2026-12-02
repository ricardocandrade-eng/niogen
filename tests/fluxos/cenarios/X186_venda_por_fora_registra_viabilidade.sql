-- id: X186
-- titulo: Venda por fora (0470, caso L-918): venda sem viabilidade do portal, com crédito e biometria aprovados, está em "gravar a OS"; a OS é recusada pela falta da viabilidade, a viabilidade Viável é aceita ali mesmo e a OS passa a valer
-- tipo: atual
-- Ricardo, 02/12: "Não consigo gravar a OS" · "Cadastro de uma venda manual tem que ser o fluxo normal como se fosse a coleta dos dados da Mari".
select sim.lead_com_venda('Juliana X186') as c \gset
-- a venda feita por fora não tem a viabilidade do portal (a gaveta Nova venda grava só o DFV)
select sim.como('servico');
update public.vendas set nio_viab_resultado = null, nio_viab_origem = null, nio_viab_em = null where id = sim.venda(:'c');
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'credito', '{"resultado":"aprovado"}');
select public.backoffice_momento(sim.venda(:'c'), 'biometria', '{"resultado":"validada"}');
select sim.fila_rodar();
select sim.como('backoffice');
select coalesce((select situacao from public.v_lead_situacao where venda_id = sim.venda(:'c')), '?') as s1 \gset
select sim.confere('venda por fora com biometria aprovada está em "gravar a OS"', :'s1' = 'qualificado_os', :'s1');

select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'os', %L::jsonb)$q$, sim.venda(:'c'),
  jsonb_build_object('os', '9186' || sim._conv(:'c'), 'forma', 'boleto')::text)), '') as r1 \gset
select sim.confere('sem viabilidade, a OS é recusada pela trava (e diz o que falta)', :'r1' ilike '%viabilidade do portal%', :'r1');

select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'viabilidade', '{"resultado":"viavel"}'::jsonb)$q$,
  sim.venda(:'c'))), '') as r2 \gset
select sim.confere('a viabilidade Viável é aceita em "gravar a OS"', :'r2' = '', :'r2');
select sim.confere('a viabilidade ficou gravada, à mão, e a venda continua em "gravar a OS"',
  (select v.nio_viab_resultado = 'viavel' and v.nio_viab_origem = 'manual' and v.status = '0_qualificado'
     from public.vendas v where v.id = sim.venda(:'c'))
  and coalesce((select situacao from public.v_lead_situacao where venda_id = sim.venda(:'c')), '?') = 'qualificado_os',
  (select v.nio_viab_resultado || ' · ' || v.status from public.vendas v where v.id = sim.venda(:'c')));

select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'os', %L::jsonb)$q$, sim.venda(:'c'),
  jsonb_build_object('os', '9186' || sim._conv(:'c'), 'forma', 'boleto')::text)), '') as r3 \gset
select sim.confere('com a viabilidade, a OS passa e a venda vira venda', :'r3' = ''
  and (select status = '1_vendido' and nio_os is not null from public.vendas where id = sim.venda(:'c')), :'r3');

select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'viabilidade', '{"resultado":"viavel"}'::jsonb)$q$,
  sim.venda(:'c'))), '') as r4 \gset
select sim.confere('depois da OS a viabilidade volta a ser recusada', :'r4' ilike '%OS gravada%', :'r4');
