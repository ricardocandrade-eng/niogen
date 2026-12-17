-- id: X269
-- titulo: 0550 (16/12): só a venda de parceiro que veio no extrato da Nio pode ser liberada; libera a venda inteira, com autor e evento, sem pagar nem mudar a data limite; dá para desfazer até pagar; a conferência cobra o que veio e não foi liberado
-- tipo: atual
select sim.lead_com_venda('Ana X269') as a \gset
select sim.lead_com_venda('Bia X269') as b \gset
select sim.lead_com_venda('Cau X269') as c \gset
select sim.como('servico');
select sim.venda(:'a') as va \gset
select sim.venda(:'b') as vb \gset
select sim.venda(:'c') as vc \gset
select id as par from public.parceiros where status = 'ativo' and pix_chave is not null and pix_titular_conferido_em is not null order by id limit 1 \gset
select plano_id as plano from public.parceiro_comissao where parceiro_id is null and valor > 0 order by plano_id limit 1 \gset
select instalacoes_de as dia, parceiro_recebe_em as limite from public.parceiro_calendario where parceiro_id = 'dharma' order by instalacoes_de desc limit 1 \gset

-- a: tem abatimento da largada junto · c: a Nio pagou e estornou
set session_replication_role = replica;
update public.parceiros set largada_valor = 100, largada_paga_em = :'dia'::date - 5, largada_abatimento_por_venda = 50 where id = :'par';
update public.vendas set origem = 'parceiro_pap', parceiro_id = :'par', conferencia_status = 'aprovada', status = '2_aguardando_instalacao',
       plano_id = :plano, nio_situacao = 'Em Aprovisionamento', nio_venda_valida = null, instalado_em = null, parceiro_indevida = false
 where id in (:'va', :'vb', :'vc');
delete from public.parceiro_pagamentos where parceiro_id = :'par' and tipo = 'largada_abatimento';
set session_replication_role = origin;
update public.vendas set status = '3_instalado', nio_situacao = 'Concluído', instalado_em = (:'dia'::date + time '12:00') at time zone 'America/Sao_Paulo'
 where id in (:'va', :'vb', :'vc');
select sim.confere('preparo: a venda A nasceu com comissão e abatimento',
  (select count(*) = 2 from public.parceiro_pagamentos where venda_id = :'va'),
  (select string_agg(tipo || ' ' || valor, ' | ') from public.parceiro_pagamentos where venda_id = :'va'));

set session_replication_role = replica;
insert into public.comissao_lancamentos (parceiro_id, venda_id, tipo, valor, ciclo, data_ref, origem, chave_nio)
values ('dharma', :'va', 'extrato_comissao', 350, '2031-01-1Q', '2031-01-05', 'extrato', '{"linha":"1"}'),
       ('dharma', :'vc', 'extrato_comissao', 350, '2031-01-1Q', '2031-01-05', 'extrato', '{"linha":"2"}'),
       ('dharma', :'vc', 'extrato_estorno', -350, '2031-01-2Q', '2031-01-20', 'extrato', '{"linha":"3"}');
set session_replication_role = origin;

select sim.confere('situação: A veio, B não veio, C foi estornada',
  (select bool_and(situacao = 'a_liberar') and min(extrato_ciclo) = '2031-01-1Q' from public.v_parceiro_extrato where venda_id = :'va')
  and (select bool_and(situacao = 'nao_veio') from public.v_parceiro_extrato where venda_id = :'vb')
  and (select bool_and(situacao = 'estornada') from public.v_parceiro_extrato where venda_id = :'vc'),
  (select string_agg(cliente_nome || ' ' || tipo || ' ' || situacao, ' | ') from public.v_parceiro_extrato where venda_id in (:'va', :'vb', :'vc')));
select (i ->> 'n')::int as n_antes from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'parceiro_liberar' \gset
select sim.confere('conferência: o que veio e não foi liberado vira alerta', :n_antes >= 1, :'n_antes');

select sim.como('backoffice');
select sim.confere('backoffice não libera', sim.recusa(format('select public.parceiro_liberar(array[%L]::uuid[])', :'va')) is not null);
select sim.como('admin');
select sim.confere('não libera a que não veio, nem a estornada, nem junto com uma que veio',
  sim.recusa(format('select public.parceiro_liberar(array[%L]::uuid[])', :'vb')) like '%não veio no extrato%'
  and sim.recusa(format('select public.parceiro_liberar(array[%L]::uuid[])', :'vc')) is not null
  and sim.recusa(format('select public.parceiro_liberar(array[%L, %L]::uuid[])', :'va', :'vb')) is not null);
select sim.confere('lista vazia é recusada', sim.recusa('select public.parceiro_liberar(array[]::uuid[])') is not null);

select public.parceiro_liberar(array[:'va']::uuid[])::text as r \gset
select sim.como('servico');
select sim.confere('liberou a venda inteira, com autor e quinzena, sem pagar e sem mudar a data limite',
  (select count(*) = 2 and bool_and(liberado_em is not null and liberado_por is not null and liberado_ciclo = '2031-01-1Q'
            and status = 'previsto' and pago_em is null and vence_em = :'limite'::date)
     from public.parceiro_pagamentos where venda_id = :'va')
  and (select (:'r'::jsonb ->> 'total')::numeric = sum(valor) from public.parceiro_pagamentos where venda_id = :'va'), :'r');
select sim.confere('ficou o evento na venda, com autor',
  (select count(*) = 1 and bool_and(criado_por is not null) from public.eventos_venda where venda_id = :'va' and tipo = 'parceiro_liberado'));
select sim.confere('a conferência deixa de cobrar a liberada',
  (select (i ->> 'n')::int = :n_antes - 1 from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'parceiro_liberar'));

select sim.como('admin');
select sim.confere('liberar de novo é recusado', sim.recusa(format('select public.parceiro_liberar(array[%L]::uuid[])', :'va')) is not null);
select public.parceiro_liberar_desfazer(array[:'va']::uuid[])::text as d \gset
select sim.como('servico');
select sim.confere('desfez: volta a "a liberar"',
  (select bool_and(situacao = 'a_liberar' and liberado_em is null) from public.v_parceiro_extrato where venda_id = :'va'), :'d');

-- o extrato é reimportado sem a venda depois de liberada: alerta, não silêncio
select sim.como('admin');
select public.parceiro_liberar(array[:'va']::uuid[])::text as r2 \gset
select sim.como('servico');
set session_replication_role = replica;
update public.comissao_lancamentos set venda_id = null where venda_id = :'va' and origem = 'extrato';
set session_replication_role = origin;
select sim.confere('liberada que sai do extrato vira alerta',
  (select bool_and(situacao = 'saiu_do_extrato') from public.v_parceiro_extrato where venda_id = :'va')
  and (select i ->> 'texto' like '%tirou do extrato%' from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'parceiro_liberar'));

select string_agg(id::text, ',') as ids from public.parceiro_pagamentos where venda_id = :'va' \gset
select sim.como('admin');
select public.parceiro_pagar(array[:ids]::bigint[], :'par' || '/x269.pdf', 'saiu do extrato, pago no teste')::text as p \gset
select sim.confere('paga, não dá mais para desfazer', sim.recusa(format('select public.parceiro_liberar_desfazer(array[%L]::uuid[])', :'va')) is not null);
select sim.como('servico');
select sim.confere('o pagamento segue pela função de sempre e fica "pago"',
  (select bool_and(situacao = 'pago') from public.v_parceiro_extrato where venda_id = :'va'), :'p');
