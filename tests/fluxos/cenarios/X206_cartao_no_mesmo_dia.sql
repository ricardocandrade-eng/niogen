-- id: X206
-- titulo: 0489 (04/12, pós-venda 3/4, caso L-946): cartão cobrado no mesmo dia da biometria — aviso na hora, lembrete CARTAO2 2 h depois, reforço CARTAO3 às 19h (ou 2 h depois do lembrete da tarde; passou das 21h → 9h); biometria às 20h30 → o lembrete às 9h; OS fora de "Aguardando Pagamento" para a cadência; sem cadastro às 9h do dia seguinte → "agora" para o time (v_jornada) e prazo da v_leads; item na conferência
-- tipo: atual

-- 1) biometria aprovada às 10h → CARTAO 10h, CARTAO2 12h, CARTAO3 19h
select sim.venda_pronta('Cora X206') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '61' || sim._conv(:'c'), 'dia', (current_date + 5)::text, 'periodo', '08:00', 'forma', 'cartao'));
select sim.fila_rodar();
select sim._servico();
select (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') as d0 \gset
-- o aviso (bo_cartao_link) saiu às 10h, com a biometria; o cliente falou às 9h50 (janela aberta)
update public.vendas set biometria_validada_em = :'d0'::timestamptz + interval '10 hours' where id = sim.venda(:'c');
update public.mari_conversas set cartao_avisado_em = :'d0'::timestamptz + interval '10 hours',
       ultima_entrada_ts = :'d0'::timestamptz + interval '9 hours 50 minutes' where id = :'c';
-- as falas do backoffice (OS, cartão) foram gravadas na hora real do teste: ficam antes do aviso, como seria no dia
update public.mari_turnos set created_at = :'d0'::timestamptz + interval '9 hours 50 minutes' - interval '5 minutes' where conversa_id = :'c' and created_at > :'d0'::timestamptz + interval '9 hours 50 minutes' - interval '5 minutes';
select sim.confere('o aviso do cartão cobra o cadastro hoje, sem pedir "me avisa"',
  (select texto from public.config_mari_textos where chave = 'bo_cartao_link') like '%hoje%'
  and (select texto from public.config_mari_textos where chave = 'bo_cartao_link') not ilike '%me avisa quando%'
  and (select texto from public.config_mari_textos where chave = 'mari_cartao_lembrete') ilike '%ainda hoje%', '');
select sim.cadencia_ver(:'c', :'d0'::timestamptz + interval '11 hours 59 minutes') as v1 \gset
select sim.confere('às 11h59 o lembrete ainda espera, marcado para as 12h',
  (:'v1'::jsonb ->> 'proximo') = 'CARTAO2' and not (:'v1'::jsonb ->> 'pode')::boolean
  and (:'v1'::jsonb ->> 'em')::timestamptz = :'d0'::timestamptz + interval '12 hours', :'v1');
select count(*) from sim.cadencia(:'d0'::timestamptz + interval '12 hours');
select sim.confere('CARTAO2 sai às 12h (2 h depois do aviso)', sim.envios_de(:'c', 'cadencia:CARTAO2') = 1, 'CARTAO2: ' || sim.envios_de(:'c', 'cadencia:CARTAO2'));
select sim.cadencia_ver(:'c', :'d0'::timestamptz + interval '18 hours') as v2 \gset
select sim.confere('o reforço CARTAO3 fica para as 19h',
  (:'v2'::jsonb ->> 'proximo') = 'CARTAO3' and not (:'v2'::jsonb ->> 'pode')::boolean
  and (:'v2'::jsonb ->> 'em')::timestamptz = :'d0'::timestamptz + interval '19 hours', :'v2');
select count(*) from sim.cadencia(:'d0'::timestamptz + interval '19 hours');
select sim.confere('CARTAO3 sai às 19h, texto curto de "conseguiu cadastrar?"',
  sim.envios_de(:'c', 'cadencia:CARTAO3') = 1
  and exists (select 1 from sim.envios where conversa = :'c' and por = 'cadencia:CARTAO3' and texto ilike '%conseguiu fazer o cadastro do cartão%travou%'),
  'CARTAO3: ' || sim.envios_de(:'c', 'cadencia:CARTAO3'));
select sim.confere('depois do reforço, nada mais automático do cartão (o time é que cobra)',
  sim.cadencia_ver(:'c', :'d0'::timestamptz + interval '20 hours') is null
  or (sim.cadencia_ver(:'c', :'d0'::timestamptz + interval '20 hours') ->> 'proximo') not like 'CARTAO%',
  coalesce(sim.cadencia_ver(:'c', :'d0'::timestamptz + interval '20 hours')::text, 'nada'));

-- 2) biometria às 20h30 → CARTAO na hora, o lembrete às 9h do dia seguinte; o reforço depois dele, nunca fora de 9h–21h
select sim.venda_pronta('Davi X206') as n \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'n'), 'os_agendar', jsonb_build_object('os', '62' || sim._conv(:'n'), 'dia', (current_date + 5)::text, 'periodo', '13:00', 'forma', 'cartao'));
select sim.fila_rodar();
select sim._servico();
update public.vendas set biometria_validada_em = :'d0'::timestamptz + interval '20 hours 30 minutes' where id = sim.venda(:'n');
update public.mari_conversas set cartao_avisado_em = :'d0'::timestamptz + interval '20 hours 30 minutes',
       ultima_entrada_ts = :'d0'::timestamptz + interval '20 hours 20 minutes' where id = :'n';
-- as falas do backoffice (OS, cartão) foram gravadas na hora real do teste: ficam antes do aviso, como seria no dia
update public.mari_turnos set created_at = :'d0'::timestamptz + interval '20 hours 20 minutes' - interval '5 minutes' where conversa_id = :'n' and created_at > :'d0'::timestamptz + interval '20 hours 20 minutes' - interval '5 minutes';
select sim.cadencia_ver(:'n', :'d0'::timestamptz + interval '20 hours 45 minutes') as w1 \gset
select sim.confere('biometria às 20h30: o lembrete vai para as 9h do dia seguinte',
  (:'w1'::jsonb ->> 'proximo') = 'CARTAO2' and (:'w1'::jsonb ->> 'em')::timestamptz = :'d0'::timestamptz + interval '1 day 9 hours', :'w1');
select count(*) from sim.cadencia(:'d0'::timestamptz + interval '22 hours 30 minutes');
select sim.confere('nada sai às 22h30 (fora de 9h–21h)', sim.envios_de(:'n', 'cadencia:CARTAO2') = 0, '');
select count(*) from sim.cadencia(:'d0'::timestamptz + interval '1 day 9 hours');
select sim.confere('o lembrete sai às 9h', sim.envios_de(:'n', 'cadencia:CARTAO2') = 1, 'CARTAO2: ' || sim.envios_de(:'n', 'cadencia:CARTAO2'));
-- lembrete da tarde: saiu às 20h → reforço 2 h depois passaria das 21h → 9h do dia seguinte
update public.mari_conversas set cartao_lembrete_em = :'d0'::timestamptz + interval '20 hours', cartao_reforco_em = null where id = :'n';
select sim.cadencia_ver(:'n', :'d0'::timestamptz + interval '20 hours 30 minutes') as w2 \gset
select sim.confere('lembrete às 20h: o reforço vai para as 9h do dia seguinte',
  (:'w2'::jsonb ->> 'proximo') = 'CARTAO3' and (:'w2'::jsonb ->> 'em')::timestamptz = :'d0'::timestamptz + interval '1 day 9 hours', :'w2');
update public.mari_conversas set cartao_lembrete_em = :'d0'::timestamptz + interval '17 hours 30 minutes' where id = :'n';
select sim.confere('lembrete às 17h30: o reforço sai 2 h depois (19h30)',
  (sim.cadencia_ver(:'n', :'d0'::timestamptz + interval '18 hours') ->> 'em')::timestamptz = :'d0'::timestamptz + interval '19 hours 30 minutes',
  sim.cadencia_ver(:'n', :'d0'::timestamptz + interval '18 hours')::text);

-- 3) a OS sai de "Aguardando Pagamento" (a Consulta OS leu o cadastro) → a cadência do cartão para
select sim.venda_pronta('Edu X206') as p \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'p'), 'os_agendar', jsonb_build_object('os', '63' || sim._conv(:'p'), 'dia', (current_date + 5)::text, 'periodo', '08:00', 'forma', 'cartao'));
select sim.fila_rodar();
select sim._servico();
update public.vendas set biometria_validada_em = :'d0'::timestamptz + interval '10 hours' where id = sim.venda(:'p');
update public.mari_conversas set cartao_avisado_em = :'d0'::timestamptz + interval '10 hours',
       ultima_entrada_ts = :'d0'::timestamptz + interval '9 hours 50 minutes' where id = :'p';
-- as falas do backoffice (OS, cartão) foram gravadas na hora real do teste: ficam antes do aviso, como seria no dia
update public.mari_turnos set created_at = :'d0'::timestamptz + interval '9 hours 50 minutes' - interval '5 minutes' where conversa_id = :'p' and created_at > :'d0'::timestamptz + interval '9 hours 50 minutes' - interval '5 minutes';
-- "já cadastrei" do cliente não marca nada
select sim.cliente_escreve(:'p', 'já cadastrei o cartão!', false, '0');
select sim.confere('"já cadastrei" não marca o cartão como pago', (select cartao_pago_em is null from public.vendas where id = sim.venda(:'p')), '');
insert into public.os_andamento (pedido, venda_id, estado, status_ordem, origem_ultima, mudou_em)
values ('63' || sim._conv(:'p'), sim.venda(:'p'), 'agendada', 'Agendada', 'operador', :'d0'::timestamptz + interval '11 hours')
on conflict (parceiro_id, pedido) do update set estado = 'agendada', status_ordem = 'Agendada', mudou_em = excluded.mudou_em;
select count(*) from sim.cadencia(:'d0'::timestamptz + interval '12 hours');
select count(*) from sim.cadencia(:'d0'::timestamptz + interval '19 hours');
select sim.confere('OS fora de Aguardando Pagamento: nem lembrete nem reforço',
  sim.envios_de(:'p', 'cadencia:CARTAO2') = 0 and sim.envios_de(:'p', 'cadencia:CARTAO3') = 0,
  'CARTAO2: ' || sim.envios_de(:'p', 'cadencia:CARTAO2') || ' · CARTAO3: ' || sim.envios_de(:'p', 'cadencia:CARTAO3'));

-- 4) sem cadastro às 9h do dia seguinte → "agora" para o time (antes: 48 h)
-- 06/12/2026: a âncora desta parte é ONTEM (d1), não hoje. Com "biometria ontem às 20h → prazo hoje às 9h" o cenário só fechava
-- em rodada começada depois das 9h (à 0h10 o prazo ainda não venceu: "atrasado" = false). Com anteontem às 20h → ontem às 9h, o
-- prazo já venceu a qualquer hora em que a rodada comece. A regra conferida é a mesma (_cartao_prazo_time, v_jornada, v_leads).
select (:'d0'::timestamptz - interval '1 day') as d1 \gset
select sim.venda_pronta('Fabi X206') as q \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'q'), 'os_agendar', jsonb_build_object('os', '64' || sim._conv(:'q'), 'dia', (current_date + 5)::text, 'periodo', '08:00', 'forma', 'cartao'));
select sim.fila_rodar();
select sim._servico();
update public.vendas set biometria_validada_em = :'d1'::timestamptz - interval '4 hours' where id = sim.venda(:'q');   -- anteontem, 20h
select sim.confere('_cartao_prazo_time: 9h do dia seguinte à biometria',
  public._cartao_prazo_time(:'d1'::timestamptz - interval '4 hours') = :'d1'::timestamptz + interval '9 hours', '');
select coalesce((select nivel || ' | ' || o_que_fazer from public.v_jornada where venda_id = sim.venda(:'q') limit 1), 'sem linha') as j1 \gset
select sim.confere('biometria anteontem às 20h, sem cadastro, prazo ontem às 9h: "agora" para o time ligar',
  :'j1' like 'agora | Cartão sem cadastro%', :'j1');
select sim.confere('v_leads: prazo do aguarda_cartao às 9h do dia seguinte à biometria, atrasado',
  exists (select 1 from public.v_leads l where l.venda_id = sim.venda(:'q') and l.status = 'aguarda_cartao'
           and l.prazo_em = :'d1'::timestamptz + interval '9 hours' and l.atrasado),
  (select string_agg(l.status || ' ' || coalesce(l.prazo_em::text, '-') || ' ' || l.atrasado::text, '; ') from public.v_leads l where l.venda_id = sim.venda(:'q')));
-- a da biometria às 10h de hoje (Cora) ainda não: prazo amanhã às 9h
select coalesce((select nivel from public.v_jornada where venda_id = sim.venda(:'c') limit 1), 'sem linha') as j2 \gset
select sim.confere('biometria hoje às 10h: ainda não é "agora" (prazo amanhã às 9h)', :'j2' <> 'agora', :'j2');
-- o item da conferência olha a biometria aprovada ONTEM (qualquer hora de hoje serve): a da Fabi volta para ontem às 20h
update public.vendas set biometria_validada_em = :'d0'::timestamptz - interval '4 hours' where id = sim.venda(:'q');
select sim.como('admin');
select sim.confere('conferência: "Cartão sem cadastro desde ontem" acha a venda da Fabi',
  exists (select 1 from jsonb_array_elements(public.conferencia_itens('dharma')) i
           where i ->> 'codigo' = 'cartao_sem_cadastro' and (i ->> 'n')::int >= 1 and i ->> 'texto' like '%Fabi X206%'),
  (select i::text from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'cartao_sem_cadastro'));
