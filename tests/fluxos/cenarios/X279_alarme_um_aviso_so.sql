-- id: X279
-- titulo: 0560 (Ricardo, 17/12: "Pode deixar apenas o alerta de 15 min"): um WhatsApp só por episódio, aos 15 min — a Mari parada é registrada aos 3 min (push e pulso) sem WhatsApp; a vez do time não tem mais lembrete
-- tipo: atual
insert into public.config_regras (chave, valor, descricao) values ('resumo_destino_whatsapp', '"5500000000001"', 'sim X279')
on conflict (chave) do nothing;

-- 1) Mari parada
select sim.lead_pronto('Real X279') as c \gset
select sim.cliente_escreve(:'c', 'Quanto fica o plano de 1 giga?', false) as r1 \gset
select sim._servico();
select sim.passa(:'c', '4 minutes');
select public.mari_alarme_proximos() as a1 \gset
select sim.confere('4 min: nenhum WhatsApp',
  not exists (select 1 from jsonb_array_elements(:'a1'::jsonb) e where e -> 'params' ->> 1 = sim._conv(:'c')), :'a1');
select sim.confere('mas o episódio está aberto e registrado (push e pulso)',
  exists (select 1 from public.mari_alarmes a where a.conversa_id = :'c' and a.tipo = 'mari' and a.resolvido_em is null and a.avisado_em is not null), null);
select sim.passa(:'c', '12 minutes');
select public.mari_alarme_proximos() as a2 \gset
select sim.confere('16 min: sai o WhatsApp',
  (select count(*) from jsonb_array_elements(:'a2'::jsonb) e where e -> 'params' ->> 1 = sim._conv(:'c')) = 1, :'a2');
select sim.passa(:'c', '1 hour');
select public.mari_alarme_proximos() as a3 \gset
select sim.confere('1 h depois: não repete',
  not exists (select 1 from jsonb_array_elements(:'a3'::jsonb) e where e -> 'params' ->> 1 = sim._conv(:'c')), :'a3');
select sim.mari_fala(:'c', 'O Super de 1 Giga sai R$ 170 no boleto.');

-- 2) Mari parada vista só depois dos 15 min (o fluxo ficou fora do ar): um aviso, na hora, sem repetir
select sim.lead_pronto('Tarde X279') as d \gset
select sim.cliente_escreve(:'d', 'Tem plano de 600 mega?', false) as r2 \gset
select sim._servico();
select sim.passa(:'d', '20 minutes');
select public.mari_alarme_proximos() as b1 \gset
select sim.confere('visto aos 20 min: avisa na hora',
  (select count(*) from jsonb_array_elements(:'b1'::jsonb) e where e -> 'params' ->> 1 = sim._conv(:'d')) = 1, :'b1');
select public.mari_alarme_proximos() as b2 \gset
select sim.confere('e não repete no minuto seguinte',
  not exists (select 1 from jsonb_array_elements(:'b2'::jsonb) e where e -> 'params' ->> 1 = sim._conv(:'d')), :'b2');
select sim.mari_fala(:'d', 'Tem sim!');

-- 3) vez do time: avisa no prazo (15 min) e não manda o lembrete de 30 min
update public.config_regras set valor = 'false' where chave = 'mari_pos_venda_recepcao';
select sim.venda_pronta('Rosa X279') as t \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'t'), 'os_agendar', jsonb_build_object('os', '94' || sim._conv(:'t'), 'dia', (current_date + 5)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.cliente_escreve(:'t', 'Que dia o técnico vem mesmo?') as r3 \gset
select sim.fila_rodar();
select sim.passa(:'t', '1 day');
select sim._servico();
select public.mari_alarme_proximos() as t1 \gset
select sim.confere('vez do time: sai um WhatsApp, dizendo que é com o TIME',
  (select count(*) from jsonb_array_elements(:'t1'::jsonb) e where e -> 'params' ->> 1 = sim._conv(:'t') and e -> 'params' ->> 2 like '%TIME%') = 1, :'t1');
select sim.passa(:'t', '40 minutes');
select public.mari_alarme_proximos() as t2 \gset
select sim.confere('40 min depois: sem lembrete',
  not exists (select 1 from jsonb_array_elements(:'t2'::jsonb) e where e -> 'params' ->> 1 = sim._conv(:'t')), :'t2');
select sim.time_fala_no_chatwoot(:'t', 'Oi Rosa! A visita está marcada.');
