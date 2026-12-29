-- id: X282
-- titulo: 0563 (28/12): a comissão do parceiro sai em duas partes: R$ 100 na sexta seguinte à instalação confirmada, sem esperar o extrato, e o restante quando a Nio paga; o já lançado não muda; nada é pago a mais
-- tipo: atual
select sim.lead_com_venda('Ana X282') as a \gset
select sim.lead_com_venda('Bia X282') as b \gset
select sim.lead_com_venda('Cau X282') as c \gset
select sim.lead_com_venda('Duda X282') as d \gset
select sim.lead_com_venda('Eva X282') as e \gset
select sim.como('servico');
select sim.venda(:'a') as va \gset
select sim.venda(:'b') as vb \gset
select sim.venda(:'c') as vc \gset
select sim.venda(:'d') as vd \gset
select sim.venda(:'e') as ve \gset
select id as par from public.parceiros where status = 'ativo' and pix_chave is not null and pix_titular_conferido_em is not null order by id limit 1 \gset
select plano_id as plano from public.parceiro_comissao where parceiro_id is null and valor > 0 order by plano_id limit 1 \gset
select (now() at time zone 'America/Sao_Paulo')::date as hoje \gset
select public.parceiro_sexta_de(:'hoje'::date) as sexta \gset
select sim.confere('a regra nasceu ligada: R$ 100, com o dia de início', (select parte_instalacao_valor = 100 and parte_instalacao_desde is not null from public.config_parceiros));

set session_replication_role = replica;
update public.config_parceiros set parte_instalacao_desde = :'hoje'::date;
update public.parceiros set largada_valor = 0, largada_paga_em = null where id = :'par';
delete from public.parceiro_comissao where parceiro_id = :'par' and plano_id = :plano;
insert into public.parceiro_comissao (parceiro_id, plano_id, valor) values (:'par', :plano, 250);
update public.vendas set origem = 'parceiro_pap', parceiro_id = :'par', conferencia_status = 'aprovada', status = '2_aguardando_instalacao',
       plano_id = :plano, nio_situacao = 'Em Aprovisionamento', nio_venda_valida = null, instalado_em = null, parceiro_indevida = false
 where id in (:'va', :'vb', :'vc', :'vd', :'ve');
set session_replication_role = origin;

-- A e C instalam hoje; B instalou ontem (antes da regra)
update public.vendas set status = '3_instalado', nio_situacao = 'Concluído', instalado_em = now() where id in (:'va', :'vc');
update public.vendas set status = '3_instalado', nio_situacao = 'Concluído', instalado_em = now() - interval '1 day' where id = :'vb';
select sim.confere('A nasceu em duas partes: 100 na sexta seguinte e 150 com a data do ciclo',
  (select count(*) = 2 and sum(valor) = 250
      and bool_and(case tipo when 'comissao_instalacao' then valor = 100 and vence_em = :'sexta'::date
                             else tipo = 'comissao' and valor = 150 and vence_em is not distinct from public.parceiro_vence_em(venda_id) end)
     from public.parceiro_pagamentos where venda_id = :'va'),
  (select string_agg(concat_ws(' ', tipo, valor, vence_em), ' | ') from public.parceiro_pagamentos where venda_id = :'va'));
select sim.confere('B, instalada antes da regra, fica inteira',
  (select count(*) = 1 and bool_and(tipo = 'comissao' and valor = 250) from public.parceiro_pagamentos where venda_id = :'vb'));
select public.parceiro_lancar_instalacao(:'va'), public.parceiro_lancar_instalacao(:'vb');
update public.config_parceiros set parte_instalacao_desde = :'hoje'::date - 30;
select public.parceiro_lancar_instalacao(:'vb');
select sim.confere('lançar de novo não cria nem divide nada',
  (select count(*) = 2 and sum(valor) = 250 from public.parceiro_pagamentos where venda_id = :'va')
  and (select count(*) = 1 and sum(valor) = 250 from public.parceiro_pagamentos where venda_id = :'vb'));

-- comissão que cabe na 1ª parte: uma parte só, sem alerta de "sem comissão"
set session_replication_role = replica;
update public.parceiro_comissao set valor = 90 where parceiro_id = :'par' and plano_id = :plano;
set session_replication_role = origin;
update public.vendas set status = '3_instalado', nio_situacao = 'Concluído', instalado_em = now() where id = :'vd';
select public.parceiro_lancar_instalacao(:'vd');
select sim.confere('comissão de R$ 90: sai inteira na 1ª parte, uma vez, sem evento de falta',
  (select count(*) = 1 and bool_and(tipo = 'comissao_instalacao' and valor = 90) from public.parceiro_pagamentos where venda_id = :'vd')
  and not exists (select 1 from public.eventos_venda where venda_id = :'vd' and tipo = 'parceiro_sem_comissao'));
select sim.confere('a conferência não aponta venda sem comissão entre estas',
  (select i ->> 'texto' not like '%L-' || (select lead_numero from public.vendas where id = :'vd') || '%'
     from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'parceiro_sem_comissao'));

select id as p1 from public.parceiro_pagamentos where venda_id = :'va' and tipo = 'comissao_instalacao' \gset
select id as p2 from public.parceiro_pagamentos where venda_id = :'va' and tipo = 'comissao' \gset
select id as c1 from public.parceiro_pagamentos where venda_id = :'vc' and tipo = 'comissao_instalacao' \gset
select public.parceiro_recalcular_vencimentos();
select sim.confere('recalcular o calendário não mexe na data da 1ª parte', (select vence_em = :'sexta'::date from public.parceiro_pagamentos where id = :p1));

-- C: a Nio cancelou antes de pagar a 1ª parte
set session_replication_role = replica;
update public.vendas set nio_venda_valida = false where id = :'vc';
set session_replication_role = origin;
select sim.como('admin');
select sim.confere('1ª parte de venda invalidada pela Nio não sai sem motivo',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L)', :'c1', :'par' || '/x282_0.jpg')) like '%Não liberada%');
select sim.confere('o restante antes do extrato continua pedindo antecipação',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L)', :'p2', :'par' || '/x282_0.jpg')) like '%Não liberada%'
  and sim.recusa(format('select public.parceiro_pagar(array[%s, %s]::bigint[], %L)', :'p1', :'p2', :'par' || '/x282_0.jpg')) like '%Não liberada%');
select public.parceiro_pagar(array[:p1]::bigint[], :'par' || '/x282_1.jpg')::text as r1 \gset
select sim.como('servico');
select sim.confere('a 1ª parte paga sem extrato e sem virar antecipação; o restante segue em aberto',
  (select status = 'pago' and antecipado_motivo is null and valor = 100 from public.parceiro_pagamentos where id = :p1)
  and (select status = 'previsto' and valor = 150 from public.parceiro_pagamentos where id = :p2)
  and (:'r1'::jsonb ->> 'total')::numeric = 100 and (:'r1'::jsonb ->> 'antecipados')::int = 0
  and not exists (select 1 from public.eventos_venda where venda_id = :'va' and tipo = 'parceiro_antecipado'), :'r1');

-- a Nio paga A: libera e paga só o restante
set session_replication_role = replica;
insert into public.comissao_lancamentos (parceiro_id, venda_id, tipo, valor, ciclo, data_ref, origem, chave_nio)
values ('dharma', :'va', 'extrato_comissao', 350, '2031-01-1Q', '2031-01-05', 'extrato', '{"linha":"1"}');
set session_replication_role = origin;
select sim.como('admin');
select public.parceiro_liberar(array[:'va']::uuid[])::text as l1 \gset
select public.parceiro_pagar(array[:p2]::bigint[], :'par' || '/x282_2.jpg')::text as r2 \gset
select sim.como('servico');
select sim.confere('liberou e pagou só os R$ 150; no total saíram R$ 250',
  (:'l1'::jsonb ->> 'total')::numeric = 150 and (:'r2'::jsonb ->> 'total')::numeric = 150
  and (select sum(valor) = 250 and bool_and(status = 'pago') from public.parceiro_pagamentos where venda_id = :'va'), :'l1' || ' ' || :'r2');

-- E: o extrato chega antes de a 1ª parte ser paga; depois, indevida cancela as duas
set session_replication_role = replica;
update public.parceiro_comissao set valor = 250 where parceiro_id = :'par' and plano_id = :plano;
set session_replication_role = origin;
update public.vendas set status = '3_instalado', nio_situacao = 'Concluído', instalado_em = now() where id = :'ve';
select sim.confere('o texto do parceiro diz a 1ª parte e o restante', public._parceiro_parte_texto(:'ve') like '1ª parte: R$ 100,00 até %O restante sai quando a Nio pagar.', public._parceiro_parte_texto(:'ve'));
set session_replication_role = replica;
insert into public.comissao_lancamentos (parceiro_id, venda_id, tipo, valor, ciclo, data_ref, origem, chave_nio)
values ('dharma', :'ve', 'extrato_comissao', 350, '2031-01-1Q', '2031-01-05', 'extrato', '{"linha":"2"}');
set session_replication_role = origin;
select sim.como('admin');
select public.parceiro_liberar(array[:'ve']::uuid[])::text as l2 \gset
select sim.confere('a 1ª parte em aberto não impede liberar o restante, e não entra no valor liberado', (:'l2'::jsonb ->> 'total')::numeric = 150, :'l2');
select public.parceiro_marcar_indevida(:'ve', true, 'teste X282');
select sim.como('servico');
select sim.confere('venda indevida cancela as duas partes', (select count(*) = 2 and bool_and(status = 'cancelado') from public.parceiro_pagamentos where venda_id = :'ve'));

-- desligar e religar
update public.config_parceiros set parte_instalacao_valor = null;
select sim.confere('desligada: nada a dividir e o cadastro público não promete', public._parceiro_parte_instalacao(:'vb', 250) = 250 and not (public.parceiro_programa() ->> 'parte_na_instalacao')::boolean);
update public.config_parceiros set parte_instalacao_valor = 120;
select sim.confere('religada: vale das instalações de hoje em diante', (select parte_instalacao_desde = :'hoje'::date from public.config_parceiros));
-- o Pocket: as funções abrem para o parceiro
update public.parceiros set auth_user_id = coalesce(auth_user_id, (select id from public.usuarios order by id limit 1)) where id = :'par';
select auth_user_id as uid from public.parceiros where id = :'par' \gset
select set_config('request.jwt.claims', json_build_object('sub', :'uid', 'role', 'authenticated')::text, false);
select sim.confere('Pocket: extrato com os dois nomes, resumo com o valor da regra e a venda paga',
  (select count(*) filter (where tipo_texto = '1ª parte da comissão') >= 1 and count(*) filter (where tipo_texto = 'Restante da comissão') >= 1 from public.parceiro_meus_pagamentos())
  and (public.parceiro_resumo() ->> 'parte_instalacao')::numeric = 120
  and (select situacao = 'paga' from public.parceiro_minhas_vendas() where venda_id = :'va'));
