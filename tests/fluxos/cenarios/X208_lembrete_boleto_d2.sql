-- id: X208
-- titulo: 0491 (04/12, pós-venda 4/4): lembrete D−2 do boleto — instalada em 01/12 no boleto → PAG_D2 em 24/12 às 10h (vence 26/12), uma vez por fatura, a 2ª fatura no D−2 seguinte (domingo também é dia de toque desde a 0214); chave desligada, cartão, débito e "não contatar" → nada; linha da Nio com outra data → vale a da Nio; prévia e conferência
-- tipo: atual

-- 1) boleto instalado em 01/12 (15h): 1ª fatura vence em 26/12 (instalação + 25) → lembrete 24/12 às 10h
select sim.venda_pronta('Gil X208') as c \gset
select sim._servico();
select set_config('session_replication_role', 'replica', false);   -- a venda nasce instalada (pula a guarda de etapa, como o X138)
update public.vendas set status = '3_instalado', instalado_em = '2026-12-01 15:00:00-03', forma_pagamento = 'boleto' where id = sim.venda(:'c');
select set_config('session_replication_role', 'origin', false);
update public.config_templates_waba set status = 'APPROVED' where nome = 'nio_lembrete_boleto';
-- a cópia traz conversas reais: nas datas futuras deste cenário elas também "vencem" e enchem o limite de 30 da rodada da cadência.
-- Ficam de fora aqui (só o status, sem gatilho).
select set_config('session_replication_role', 'replica', false);
update public.mari_conversas mc set status = 'encerrado_humano'
 where mc.status in ('ativo', 'handoff_realizado') and not exists (select 1 from sim.cw s where s.conv = mc.chatwoot_conversation_id);
select set_config('session_replication_role', 'origin', false);
select sim.confere('vencimento calculado da 1ª fatura: 26/12 (instalação + 25 dias)',
  public._fatura_vencimento(sim.venda(:'c'), 1) = '2026-12-26'::date, coalesce(public._fatura_vencimento(sim.venda(:'c'), 1)::text, 'nulo'));
select sim.confere('as seguintes no mesmo dia do mês: 26/01 e 26/02',
  public._fatura_vencimento(sim.venda(:'c'), 2) = '2027-01-26'::date and public._fatura_vencimento(sim.venda(:'c'), 3) = '2027-02-26'::date, '');
-- chave desligada (como nasce): nada
select count(*) from sim.cadencia('2026-12-24 10:00:00-03');
select sim.confere('chave desligada: nenhum lembrete do boleto', sim.envios_de(:'c', 'cadencia:PAG_D2') = 0, 'PAG_D2: ' || sim.envios_de(:'c', 'cadencia:PAG_D2'));
update public.config_regras set valor = 'true' where chave = 'pagamento_lembrete';
select sim.confere('às 9h59 do D−2 o lembrete ainda não chegou',
  coalesce(sim.cadencia_ver(:'c', '2026-12-24 09:59:00-03') ->> 'proximo', 'nada') <> 'PAG_D2'
  or not (sim.cadencia_ver(:'c', '2026-12-24 09:59:00-03') ->> 'pode')::boolean,
  coalesce(sim.cadencia_ver(:'c', '2026-12-24 09:59:00-03')::text, 'nada'));
select sim.cadencia_ver(:'c', '2026-12-24 10:00:00-03') as v1 \gset
select sim.confere('24/12 às 10h: PAG_D2 pode sair, pelo template (janela fechada)',
  (:'v1'::jsonb ->> 'proximo') = 'PAG_D2' and (:'v1'::jsonb ->> 'pode')::boolean
  and (:'v1'::jsonb ->> 'em')::timestamptz = '2026-12-24 10:00:00-03'::timestamptz, :'v1');
select count(*) from sim.cadencia('2026-12-24 10:00:00-03');
select sim.confere('o lembrete sai uma vez, com o nome, o vencimento e os 3 caminhos, sem valor',
  sim.envios_de(:'c', 'cadencia:PAG_D2') = 1
  and exists (select 1 from sim.envios where conversa = :'c' and por = 'cadencia:PAG_D2'
               and texto like '%Gil%' and texto like '%26/12%' and texto like '%App Nio%' and texto like '%3605-1000%'
               and texto like '%negociacao.niointernet.com.br%' and texto not like '%R$%'),
  'PAG_D2: ' || sim.envios_de(:'c', 'cadencia:PAG_D2'));
select sim.confere('registro: fatura 1 lembrada, vencimento 26/12',
  exists (select 1 from public.pagamento_lembretes where venda_id = sim.venda(:'c') and fatura = 1 and vencimento = '2026-12-26' and fonte = 'calculado'),
  (select string_agg(fatura || ' ' || vencimento || ' ' || fonte, '; ') from public.pagamento_lembretes where venda_id = sim.venda(:'c')));
select count(*) from sim.cadencia('2026-12-24 15:00:00-03');
select count(*) from sim.cadencia('2026-12-25 10:00:00-03');
select sim.confere('uma vez por fatura: nada de novo no mesmo dia nem na véspera do vencimento',
  sim.envios_de(:'c', 'cadencia:PAG_D2') = 1, 'PAG_D2: ' || sim.envios_de(:'c', 'cadencia:PAG_D2'));
select count(*) from sim.cadencia('2026-12-26 10:00:00-03');
select sim.confere('no dia do vencimento (D0) nada sai', sim.envios_de(:'c', 'cadencia:PAG_D2') = 1, '');
-- 2ª fatura: vence 26/01/2027 (terça); o D−2 é domingo 24/01, dia de toque (0214) → 24/01 às 10h
select sim.confere('2ª fatura: o lembrete fica para 24/01 às 10h',
  (select a.n = 2 and a.d2_em = '2027-01-24 10:00:00-03'::timestamptz
     from public._pag_lembrete_alvo(sim.venda(:'c'), 1, '2026-12-27 10:00:00-03', (select cidade from public.mari_conversas where id = :'c')) a),
  (select string_agg(a.n || ' ' || a.vencimento || ' ' || a.d2_em, '; ')
     from public._pag_lembrete_alvo(sim.venda(:'c'), 1, '2026-12-27 10:00:00-03', (select cidade from public.mari_conversas where id = :'c')) a));
select count(*) from sim.cadencia('2027-01-24 10:00:00-03');
select sim.confere('a 2ª fatura ganha o seu lembrete',
  sim.envios_de(:'c', 'cadencia:PAG_D2') = 2
  and exists (select 1 from sim.envios where conversa = :'c' and por = 'cadencia:PAG_D2' and texto like '%26/01%'),
  'PAG_D2: ' || sim.envios_de(:'c', 'cadencia:PAG_D2'));

-- 2) cartão e débito automático: nada
select sim.venda_pronta('Hel X208') as h \gset
select sim._servico();
select set_config('session_replication_role', 'replica', false);   -- a venda nasce instalada (pula a guarda de etapa, como o X138)
update public.vendas set status = '3_instalado', instalado_em = '2026-12-01 15:00:00-03', forma_pagamento = 'cartao' where id = sim.venda(:'h');
select set_config('session_replication_role', 'origin', false);
select sim.confere('cartão: sem lembrete do boleto',
  coalesce(sim.cadencia_ver(:'h', '2026-12-24 10:00:00-03') ->> 'proximo', 'nada') <> 'PAG_D2',
  coalesce(sim.cadencia_ver(:'h', '2026-12-24 10:00:00-03')::text, 'nada'));
update public.vendas set forma_pagamento = 'dacc' where id = sim.venda(:'h');
select sim.confere('débito automático: sem lembrete do boleto',
  coalesce(sim.cadencia_ver(:'h', '2026-12-24 10:00:00-03') ->> 'proximo', 'nada') <> 'PAG_D2',
  coalesce(sim.cadencia_ver(:'h', '2026-12-24 10:00:00-03')::text, 'nada'));

-- 3) a Nio diz outro vencimento (28/12) → vale o da Nio: lembrete sábado 26/12 às 10h
select sim.venda_pronta('Ivo X208') as i \gset
select sim._servico();
select set_config('session_replication_role', 'replica', false);   -- a venda nasce instalada (pula a guarda de etapa, como o X138)
update public.vendas set status = '3_instalado', instalado_em = '2026-12-01 15:00:00-03', forma_pagamento = 'boleto',
       nio_pedido = '71' || sim._conv(:'i') where id = sim.venda(:'i');
select set_config('session_replication_role', 'origin', false);
insert into public.nio_faturas_abertas (nr_ordem, venda_id, nr_fatura, indicador, dt_ativacao, dt_geracao, dt_vencimento, status_pgto, dias_atraso)
values ('71' || sim._conv(:'i'), sim.venda(:'i'), '900' || sim._conv(:'i'), 'FPD', '2026-12-01', '2026-12-03', '2026-12-28', 'NAO PAGA', 0);
select sim.confere('com a linha da Nio, vale o vencimento dela (28/12), não o cálculo (26/12)',
  public._fatura_vencimento(sim.venda(:'i'), 1) = '2026-12-28'::date and public._fatura_vencimento(sim.venda(:'i'), 1, true) = '2026-12-26'::date, '');
select sim.confere('em 24/12 às 10h ainda não (o D−2 da Nio é 26/12)',
  coalesce(sim.cadencia_ver(:'i', '2026-12-24 10:00:00-03') ->> 'proximo', 'nada') <> 'PAG_D2',
  coalesce(sim.cadencia_ver(:'i', '2026-12-24 10:00:00-03')::text, 'nada'));
select sim.cadencia_ver(:'i', '2026-12-26 10:00:00-03') as v3 \gset
select sim.confere('26/12 às 10h: PAG_D2 da Nio',
  (:'v3'::jsonb ->> 'proximo') = 'PAG_D2' and (:'v3'::jsonb ->> 'em')::timestamptz = '2026-12-26 10:00:00-03'::timestamptz, :'v3');
select sim.como('admin');
select sim.confere('prévia: Ivo pela Nio (1ª fatura); Gil, já lembrado da 1ª e da 2ª, pelo cálculo na 3ª (26/02)',
  exists (select 1 from public.pagamento_lembretes_previstos(90, '2026-12-20 12:00:00-03') p where p.venda_id = sim.venda(:'i') and p.fonte = 'nio' and p.fatura = 1 and p.vencimento = '2026-12-28')
  and exists (select 1 from public.pagamento_lembretes_previstos(90, '2026-12-20 12:00:00-03') p where p.venda_id = sim.venda(:'c') and p.fonte = 'calculado' and p.fatura = 3 and p.texto like '%26/02%'),
  (select string_agg(p.cliente || ' ' || p.fatura || ' ' || p.fonte || ' ' || p.vencimento, '; ') from public.pagamento_lembretes_previstos(90, '2026-12-20 12:00:00-03') p where p.cliente like '%X208'));
select sim.confere('conferência: item "Lembrete do boleto (D−2)"',
  exists (select 1 from jsonb_array_elements(public.conferencia_itens('dharma')) x where x ->> 'codigo' = 'pagamento_lembrete'),
  '');
select sim.como('servico');

-- 4) "não contatar": nada
select sim.venda_pronta('Jo X208') as j \gset
select sim._servico();
select set_config('session_replication_role', 'replica', false);   -- a venda nasce instalada (pula a guarda de etapa, como o X138)
update public.vendas set status = '3_instalado', instalado_em = '2026-12-01 15:00:00-03', forma_pagamento = 'boleto' where id = sim.venda(:'j');
select set_config('session_replication_role', 'origin', false);
update public.mari_conversas set nao_contatar = true where id = :'j';
select count(*) from sim.cadencia('2026-12-24 10:00:00-03');
select sim.confere('"não contatar": sem lembrete do boleto', sim.envios_de(:'j', 'cadencia:PAG_D2') = 0, 'PAG_D2: ' || sim.envios_de(:'j', 'cadencia:PAG_D2'));
update public.config_regras set valor = 'false' where chave = 'pagamento_lembrete';
