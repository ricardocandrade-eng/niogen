-- id: X201
-- titulo: 0485 (04/12, pós-venda 1/4): o "sinal verde" para a Mari atender na vez do time — falso na vez da Mari; verdadeiro depois do handoff sem fala humana; falso depois que uma pessoa do time fala; falso com atendente atribuído; volta a valer num episódio novo
-- tipo: atual
select sim.lead_pronto('Lia X201') as c \gset
select sim.confere('vez da Mari (venda em andamento): não é recepção',
  not (select public._mari_pode_recepcionar(m) from public.mari_conversas m where m.id = :'c'), '');

select sim.mari_handoff(:'c', 'dados_completos');
select sim.fila_rodar();
select sim.confere('depois do handoff, sem fala humana e sem atendente: pode recepcionar',
  (select public._mari_pode_recepcionar(m) from public.mari_conversas m where m.id = :'c'),
  (select jsonb_build_object('status', status, 'agente', chatwoot_agente, 'cw', chatwoot_status)::text from public.mari_conversas where id = :'c'));

select sim.time_fala_no_chatwoot(:'c', 'Oi Lia, aqui é do time, já vi seu pedido');
select sim.confere('uma pessoa do time falou no episódio: a Mari cala',
  not (select public._mari_pode_recepcionar(m) from public.mari_conversas m where m.id = :'c'), '');

-- episódio novo (o Chatwoot encerrou o ciclo depois da fala do time): volta a valer
select sim._servico();
update public.mari_conversas set ciclo_anterior = coalesce(ciclo_anterior, '{}'::jsonb) || jsonb_build_object('encerrado_em', now() + interval '1 second')
 where id = :'c';
select sim.confere('fala humana de um episódio anterior não conta',
  not exists (select 1 from public.mari_turnos t where t.conversa_id = :'c' and t.papel = 'humano' and t.created_at > now() + interval '1 second')
  and (select public._mari_pode_recepcionar(m) from public.mari_conversas m where m.id = :'c'), '');

-- outro handoff, com atendente atribuído no Chatwoot
select sim.lead_pronto('Nina X201') as d \gset
select sim.mari_handoff(:'d', 'dados_completos');
select sim.fila_rodar();
select sim.time_no_chatwoot(:'d', '{"agente":"Atendente"}');
select sim.confere('atendente atribuído: a Mari cala',
  not (select public._mari_pode_recepcionar(m) from public.mari_conversas m where m.id = :'d'),
  (select coalesce(chatwoot_agente, 'sem agente') from public.mari_conversas where id = :'d'));
