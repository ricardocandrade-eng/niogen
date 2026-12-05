-- id: X213
-- titulo: Conciliação OSAB × NIOGEN (0493): a forma de pagamento da Nio corrige a venda (com evento); crédito só no cartão não troca e vira divergência; pedido vivo sem venda, venda fora da OSAB e dia da venda diferente viram divergência; o Ciente esconde; o OSAB seguinte que bate resolve
-- tipo: atual
-- Ricardo, 04/12: "se houver divergência precisa corrigir o Niogen" · "Ou se as vendas estivessem no Niogen e viesse na Osab? Alertaria?" · "A Osab precisa ser vista como extrato e funcionar como uma conciliação".

select sim.como('servico');
select sim.lead_com_venda('Ana X213') as c1 \gset
select sim.venda(:'c1') as v1 \gset
select sim.lead_com_venda('Bruno X213') as c2 \gset
select sim.venda(:'c2') as v2 \gset
select sim.lead_com_venda('Carla X213') as c3 \gset
select sim.venda(:'c3') as v3 \gset
select '92131' || sim._conv(:'c1') as p1, '92132' || sim._conv(:'c2') as p2, '92133' || sim._conv(:'c3') as p3,
       '92134' || sim._conv(:'c1') as p4, '92135' || sim._conv(:'c1') as p5 \gset
select ((now() at time zone 'America/Sao_Paulo')::date - 1)::text as ontem, ((now() at time zone 'America/Sao_Paulo')::date - 2)::text as anteontem,
       ((now() at time zone 'America/Sao_Paulo')::date - 5)::text as d5, ((now() at time zone 'America/Sao_Paulo')::date - 10)::text as d10,
       ((now() at time zone 'America/Sao_Paulo')::date)::text as hoje \gset

-- três vendas aguardando instalação (montadas direto, sem os gatilhos: o cenário é a conciliação, não a venda)
set session_replication_role = replica;
update public.vendas set status = '2_aguardando_instalacao', nio_pedido = :'p1', nio_os = :'p1', forma_pagamento = 'dacc', credito_resultado = 'aprovado',
       vendido_em = (:'ontem' || ' 12:00')::timestamp at time zone 'America/Sao_Paulo' where id = :'v1';
update public.vendas set status = '2_aguardando_instalacao', nio_pedido = :'p2', nio_os = :'p2', forma_pagamento = 'cartao', credito_resultado = 'so_cartao',
       vendido_em = (:'ontem' || ' 12:00')::timestamp at time zone 'America/Sao_Paulo' where id = :'v2';
update public.vendas set status = '2_aguardando_instalacao', nio_pedido = :'p3', nio_os = :'p3', forma_pagamento = 'boleto', credito_resultado = 'aprovado',
       vendido_em = (:'d5' || ' 12:00')::timestamp at time zone 'America/Sao_Paulo' where id = :'v3';
set session_replication_role = origin;
-- o gatilho de entrada na venda carimba vendido_em = agora: o dia da venda vem numa segunda atualização
-- (venda no cartão só ganha vendido_em com o cartão pago — vendas_venda_bruta: a v2 fica sem)
update public.vendas set vendido_em = (:'ontem' || ' 12:00')::timestamp at time zone 'America/Sao_Paulo' where id = :'v1';
update public.vendas set vendido_em = (:'d5' || ' 12:00')::timestamp at time zone 'America/Sao_Paulo' where id = :'v3';
select sim.confere('montagem: as três vendas aguardando instalação, com o dia da venda do cenário',
  (select count(*) = 3 and bool_and(status = '2_aguardando_instalacao') from public.vendas where id in (:'v1', :'v2', :'v3')
     and (id = :'v2' or (vendido_em at time zone 'America/Sao_Paulo')::date < (now() at time zone 'America/Sao_Paulo')::date)),
  (select string_agg(status || ' ' || coalesce(vendido_em::text, '∅') || ' ' || coalesce(credito_resultado, '∅'), ' | ') from public.vendas where id in (:'v1', :'v2', :'v3')));
-- outras vendas da cópia não entram na conta deste cenário
update public.osab_conciliacao set resolvida_em = now() where resolvida_em is null;

select public.osab_importar('X213 a', jsonb_build_array(
  jsonb_build_object('pedido', :'p1', 'situacao', 'Em Aprovisionamento', 'meio_pagamento', 'Boleto Digital', 'dt_ref', :'hoje',
                     'data_abertura', :'anteontem' || 'T00:00:00-03:00'),
  jsonb_build_object('pedido', :'p2', 'situacao', 'Em Aprovisionamento', 'meio_pagamento', 'Boleto Digital', 'dt_ref', :'hoje',
                     'data_abertura', :'anteontem' || 'T00:00:00-03:00'),
  jsonb_build_object('pedido', :'p4', 'situacao', 'Em Aprovisionamento', 'meio_pagamento', 'Boleto Digital', 'dt_ref', :'hoje',
                     'data_abertura', :'ontem' || 'T00:00:00-03:00', 'localidade', 'JUIZ DE FORA'),
  jsonb_build_object('pedido', :'p5', 'situacao', 'Cancelado', 'meio_pagamento', 'Boleto Digital', 'dt_ref', :'hoje',
                     'data_abertura', :'d10' || 'T00:00:00-03:00'))) as r \gset

select sim.confere('a forma de pagamento da Nio corrige a venda (débito → boleto), com evento osab_corrigiu, sem mexer no dia da venda',
  (select forma_pagamento = 'boleto' and (vendido_em at time zone 'America/Sao_Paulo')::date = :'ontem'::date from public.vendas where id = :'v1')
  and exists (select 1 from public.eventos_venda where venda_id = :'v1' and tipo = 'osab_corrigiu' and detalhe ->> 'de' = 'dacc'),
  (select forma_pagamento from public.vendas where id = :'v1'));
select sim.confere('crédito só no cartão: a Nio com boleto não troca a forma e vira divergência "pagamento"',
  (select forma_pagamento = 'cartao' from public.vendas where id = :'v2')
  and exists (select 1 from public.osab_conciliacao where tipo = 'pagamento' and pedido = :'p2' and resolvida_em is null),
  (select forma_pagamento from public.vendas where id = :'v2'));
select sim.confere('pedido vivo na Nio sem venda vira divergência "sem_venda"; o cancelado não',
  exists (select 1 from public.osab_conciliacao where tipo = 'sem_venda' and pedido = :'p4' and resolvida_em is null)
  and not exists (select 1 from public.osab_conciliacao where pedido = :'p5'),
  (select string_agg(tipo || ':' || pedido, ', ') from public.osab_conciliacao where resolvida_em is null));
select sim.confere('venda viva que a Nio não mostra (vendida há 5 dias) vira "fora_da_osab"',
  exists (select 1 from public.osab_conciliacao where tipo = 'fora_da_osab' and pedido = :'p3' and venda_id = :'v3' and resolvida_em is null), '');
select sim.confere('dia da venda depois da abertura na Nio vira "data_venda"; venda no cartão sem dia (não pago) não',
  exists (select 1 from public.osab_conciliacao where tipo = 'data_venda' and pedido = :'p1' and resolvida_em is null)
  and not exists (select 1 from public.osab_conciliacao where tipo = 'data_venda' and pedido = :'p2'),
  (select string_agg(v.nio_pedido || ' vendido ' || (v.vendido_em at time zone 'America/Sao_Paulo')::text || ' abertura ' || coalesce((o.data_abertura at time zone 'America/Sao_Paulo')::text, '∅')
          || ' div ' || coalesce((select string_agg(tipo, '/') from public.osab_conciliacao c where c.pedido = v.nio_pedido and c.resolvida_em is null), '-'), ' | ')
     from public.vendas v left join public.nio_osab o on o.pedido = v.nio_pedido where v.id in (:'v1', :'v2')));
select sim.confere('o resumo da importação traz a conciliação (corrigidas e divergências)',
  (:'r'::jsonb #>> '{conciliacao,corrigidas}')::int >= 1 and (:'r'::jsonb #>> '{conciliacao,divergencias}')::int >= 4, :'r');

-- Ciente: só admin/backoffice; esconde da conta
select id as d4 from public.osab_conciliacao where tipo = 'sem_venda' and pedido = :'p4' \gset
select sim.como('vendedor');
select sim.confere('vendedor não marca Ciente', sim.recusa(format('select public.osab_conciliacao_ciente(%s)', :'d4')) is not null, '');
select sim.como('backoffice');
select public.osab_conciliacao_ciente(:'d4');
select sim.confere('Ciente grava autor e hora', (select ciente_em is not null and ciente_por is not null from public.osab_conciliacao where id = :'d4'), '');
select sim.confere('a conferência diária tem o item da conciliação',
  position($m$'codigo', 'osab_conciliacao'$m$ in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) > 0, '');

-- o OSAB seguinte bate: P2 no cartão, P3 aparece, P4 some → tudo resolvido (a data do P2 continua)
select sim.como('servico');
select public.osab_importar('X213 b', jsonb_build_array(
  jsonb_build_object('pedido', :'p1', 'situacao', 'Em Aprovisionamento', 'meio_pagamento', 'Boleto Digital', 'dt_ref', :'hoje',
                     'data_abertura', :'ontem' || 'T00:00:00-03:00'),
  jsonb_build_object('pedido', :'p2', 'situacao', 'Em Aprovisionamento', 'meio_pagamento', 'Cartão de Crédito', 'dt_ref', :'hoje',
                     'data_abertura', :'ontem' || 'T00:00:00-03:00'),
  jsonb_build_object('pedido', :'p3', 'situacao', 'Em Aprovisionamento', 'meio_pagamento', 'Boleto Digital', 'dt_ref', :'hoje',
                     'data_abertura', :'d5' || 'T00:00:00-03:00'))) as r2 \gset
select sim.confere('o OSAB seguinte que bate resolve as divergências (o mesmo dia não vira data_venda)',
  not exists (select 1 from public.osab_conciliacao where pedido in (:'p1', :'p2', :'p3', :'p4') and resolvida_em is null),
  (select string_agg(tipo || ':' || pedido, ', ') from public.osab_conciliacao where pedido in (:'p1', :'p2', :'p3', :'p4') and resolvida_em is null));
select sim.confere('a forma que a Nio já bate não gera evento de novo',
  (select count(*) from public.eventos_venda where venda_id = :'v1' and tipo = 'osab_corrigiu') = 1, '');
