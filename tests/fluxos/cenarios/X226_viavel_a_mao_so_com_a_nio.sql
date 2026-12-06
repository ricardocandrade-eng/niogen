-- id: X226
-- titulo: 0504 (caso L-957): depois que o portal disse não (elegível pelos 200 m), o "Viável" à mão na venda só grava com a resposta da Nio registrada (pendência "confirmar viabilidade" destravou) (sem o Viável a OS não sai: trava 0393, X186); venda sem "não" do portal segue livre; admin passa
-- tipo: atual
-- Ricardo, 05/12: "4 vale para todas" · "Sim, faça a trava".
select sim.lead_com_venda('Andre X226') as c \gset
select sim.lead_com_venda('Livre X226') as c2 \gset
select sim.lead_com_venda('Admin X226') as c3 \gset
select sim.como('servico');
-- como no L-957: a Mari passou o lead "só pelos 200 m" e a venda não tem a viabilidade do portal
update public.mari_conversas set cobertura_decisao = 'elegivel_200m' where id in (:'c', :'c3');
update public.vendas set nio_viab_resultado = null, nio_viab_origem = null, nio_viab_em = null where id in (sim.venda(:'c'), sim.venda(:'c2'), sim.venda(:'c3'));
select sim.como('backoffice');
select sim.venda(:'c')::text as v \gset
select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'viabilidade', '{"resultado":"viavel"}'::jsonb)$q$, :'v')), '') as r1 \gset
select sim.confere('elegível pelos 200 m: o "Viável" à mão é recusado e diz o que fazer', :'r1' ilike '%Não dá para registrar "Viável" à mão%200 m%Enviei à Nio%', :'r1');
-- "Enviei à Nio" (pendência aberta): ainda recusa
select public.pendencia_abrir(:'v'::uuid, 'viabilidade_confirmar', 'Formulário enviado à Nio: Liberação da fachada (200 m)', ((now() at time zone 'America/Sao_Paulo')::date + 2)) as pend \gset
select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'viabilidade', '{"resultado":"viavel"}'::jsonb)$q$, :'v')), '') as r2 \gset
select sim.confere('com o pedido à Nio aguardando, ainda recusa', :'r2' ilike '%Não dá para registrar%', :'r2');
-- "A Nio respondeu" (pendência destravou): o "Viável" à mão passa
select (select id from public.venda_pendencias where venda_id = :'v'::uuid and motivo = 'viabilidade_confirmar' and encerrada_em is null)::text as pid \gset
select public.pendencia_encerrar(:'pid'::uuid, 'destravou', 'A Nio respondeu: liberação da fachada (200 m) feito');
select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'viabilidade', '{"resultado":"viavel"}'::jsonb)$q$, :'v')), '') as r4 \gset
select sim.confere('com a resposta da Nio registrada, o "Viável" à mão grava', :'r4' = ''
  and (select nio_viab_resultado = 'viavel' and nio_viab_origem = 'manual' from public.vendas where id = :'v'::uuid), :'r4');
-- venda sem nenhum "não" do portal: livre como antes (X186)
select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'viabilidade', '{"resultado":"viavel"}'::jsonb)$q$, sim.venda(:'c2'))), '') as r5 \gset
select sim.confere('venda sem "não" do portal: o "Viável" à mão segue livre', :'r5' = '', :'r5');
-- admin decide caso a caso
select sim.como('admin');
select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'viabilidade', '{"resultado":"viavel"}'::jsonb)$q$, sim.venda(:'c3'))), '') as r6 \gset
select sim.confere('admin passa', :'r6' = '', :'r6');
select sim._servico();
