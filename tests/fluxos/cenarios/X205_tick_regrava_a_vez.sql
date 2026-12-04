-- id: X205
-- titulo: 0488 (04/12): o recálculo de 1 min regrava a VEZ quando ela muda e a situação não (caso Bruno: em espera, vez do time gravada, vez da Nio calculada — preso na Live 2.0)
-- tipo: atual
-- Ricardo, 04/12: "Sim, consertar" (presos da Live 2.0). O tick só olhava a situação; a vez gravada ficava velha até o próximo evento.
select sim.venda_pronta('Vez X205') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '98' || sim._conv(:'c'), 'dia', (current_date + 4)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select coalesce((select situacao || '/' || coalesce(vez, '-') from public.v_lead_situacao where venda_id = sim.venda(:'c')), '') as calc \gset
select sim.confere('venda com OS agendada: aguardando a instalação, vez da Nio', :'calc' = 'instalacao_aguardando/nio', :'calc');

-- a vez gravada fica velha, como a do Bruno depois da 0487 (a regra mudou, nenhum evento do lead veio depois). Lá era "em
-- espera" (pendência da venda); aqui sem pendência, que o R9 cobraria no Chatwoot (snoozed) — lacuna antiga, fora deste conserto.
select sim.como('servico');
update public.lead_estado set vez = 'time' where venda_id = sim.venda(:'c');
select public._lead_estado_tick(now());
select sim.fila_rodar();
select coalesce((select situacao || '/' || coalesce(vez, '-') from public.lead_estado where venda_id = sim.venda(:'c')), '') as grav \gset
select sim.confere('o recálculo regrava a vez (mesma situação)', :'grav' = 'instalacao_aguardando/nio', :'grav');
select sim.confere('a troca só de vez não entra no histórico de situações',
  not exists (select 1 from public.lead_estado_mudancas where venda_id = sim.venda(:'c') and evento = 'prazo:vez'), '');
