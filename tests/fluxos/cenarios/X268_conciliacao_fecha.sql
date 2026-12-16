-- id: X268
-- titulo: A conciliação fecha (0549): o OSAB corrige MEI/NMEI e avisa plano diferente; "Usar o plano da Nio" troca plano e segmento; o telefone fixo entra na venda; instalada no dia do arquivo é esperada na quinzena seguinte, bate se a Nio pagar lá e vira falta se não pagar
-- tipo: atual
-- Ricardo, 15/12 (extrato 1QDEZ26): "ajustar o melhor processo para a conciliação bater". Casos L-622, L-1237, L-1340 e L-1346.

select sim.como('servico');
select sim.lead_com_venda('Cliente A X268') as c1 \gset
select sim.venda(:'c1') as v1 \gset
select sim.lead_com_venda('Cliente B X268') as c2 \gset
select sim.venda(:'c2') as v2 \gset
select sim.lead_com_venda('Cliente C X268') as c3 \gset
select sim.venda(:'c3') as v3 \gset
select '92681' || sim._conv(:'c1') as p1, '92682' || sim._conv(:'c2') as p2, '92683' || sim._conv(:'c3') as p3 \gset
select id as e_ess from public.config_planos where codigo = 'E-REG-ESS' \gset
select id as e_btu from public.config_planos where codigo = 'E-BTU-ESS' \gset
select id as e_ult from public.config_planos where codigo = 'E-REG-ULT' \gset
select id as v_ess from public.config_planos where codigo = 'V-O50-ESS' \gset

-- o mapa da oferta cobre as ofertas vistas
select sim.confere('oferta da Nio → plano: 8 ofertas reais e uma desconhecida',
  (select string_agg(coalesce((select codigo from public.config_planos where id = public._plano_da_oferta(o)), '∅'), ' ' order by n)
     from unnest(array['BL_600MB_VAR_AQ_AGO26_110_95_CC_PL30', 'BL_800MB_VAR_AQ_OUT26_140_125_10GB_CC_PL30', 'BL_800MB_VAR_AQ_OUT26_70_10GB_PL30',
       'BL_1GB_VAR_AQ_OUT26_85_20GB_PL30', 'BL_1GB_VAR_AQ_OUT26_MESH_200_185_20GB2_CC_PL30', 'BL_1GB_VAR_AQ_OUT26_MESH_100_20GB2_PL30',
       'BL_700MB_PME_AQ_AGO26_110_95_10GB_CC_PL30', 'BL_1GB_PME_AQ_AGO26_180_165_20GB2_CC_PL30', 'VoIP']) with ordinality t(o, n))
  = 'V-REG-FIBRA V-REG-ESS V-O50-ESS V-O50-SUP V-REG-ULT V-O50-ULT E-REG-ESS E-REG-ULT ∅',
  (select string_agg(coalesce((select codigo from public.config_planos where id = public._plano_da_oferta(o)), '∅'), ' ') from unnest(array['BL_600MB_VAR_AQ_AGO26_110_95_CC_PL30', 'VoIP']) o));

-- três vendas instaladas, montadas direto (o cenário é a conciliação)
set session_replication_role = replica;
update public.vendas set status = '4_ativo_provisorio', nio_pedido = :'p1', nio_os = :'p1', plano_id = :e_ess, segmento = 'NMEI', forma_pagamento = 'boleto',
       credito_resultado = 'aprovado', vendido_em = '2026-12-03 12:00-03', instalado_em = '2026-12-05 17:00-03', ativado_em = '2026-12-05 17:00-03' where id = :'v1';
update public.vendas set status = '4_ativo_provisorio', nio_pedido = :'p2', nio_os = :'p2', cidade = 'Paracatu', uf = 'MG', plano_id = :e_btu, segmento = 'MEI', forma_pagamento = 'boleto',
       credito_resultado = 'aprovado', vendido_em = '2026-12-11 12:00-03', instalado_em = '2026-12-12 09:00-03', ativado_em = '2026-12-12 09:00-03' where id = :'v2';
update public.vendas set status = '4_ativo_provisorio', nio_pedido = :'p3', nio_os = :'p3', plano_id = :e_ult, segmento = 'NMEI', forma_pagamento = 'boleto',
       credito_resultado = 'aprovado', vendido_em = '2026-12-11 12:00-03', instalado_em = '2026-12-15 12:00-03', ativado_em = '2026-12-15 12:00-03' where id = :'v3';
set session_replication_role = origin;
select public.recalcular_comissao(x) from unnest(array[:'v1', :'v2', :'v3']::uuid[]) x;
select public.comissao_sincronizar(x) from unnest(array[:'v1', :'v2', :'v3']::uuid[]) x;
select sim.confere('montagem: previsto 530 · 286 · 680, como no caso real',
  (select string_agg(comissao_prevista::int::text, ' ' order by array_position(array[:'v1', :'v2', :'v3']::uuid[], id)) from public.vendas where id in (:'v1', :'v2', :'v3')) = '530 286 680',
  (select string_agg(comissao_prevista::text, ' ') from public.vendas where id in (:'v1', :'v2', :'v3')));

-- A) o OSAB do dia
select public.osab_importar('X268 a', jsonb_build_array(
  jsonb_build_object('pedido', :'p1', 'situacao', 'Concluído', 'meio_pagamento', 'Boleto Digital', 'dt_ref', '2026-12-15', 'segmento', 'Empresarial',
                     'velocidade', '700MB', 'flg_mei', 'MEI', 'campanha', 'BL_700MB_PME_AQ_AGO26_110_95_10GB_CC_PL30'),
  jsonb_build_object('pedido', :'p2', 'situacao', 'Concluído', 'meio_pagamento', 'Boleto Digital', 'dt_ref', '2026-12-15', 'segmento', 'Varejo',
                     'velocidade', '800MB', 'campanha', 'BL_800MB_VAR_AQ_OUT26_70_10GB_PL30'),
  jsonb_build_object('pedido', :'p3', 'situacao', 'Concluído', 'meio_pagamento', 'Boleto Digital', 'dt_ref', '2026-12-15', 'segmento', 'Empresarial',
                     'velocidade', '1GB', 'flg_mei', 'NMEI', 'campanha', 'BL_1GB_PME_AQ_AGO26_180_165_20GB2_CC_PL30'))) as r \gset
select sim.confere('o OSAB corrige NMEI → MEI: sai o bônus de 150, com evento e na lista de corrigidas',
  (select segmento = 'MEI' and bonus_nmei_previsto = 0 and comissao_prevista = 380 from public.vendas where id = :'v1')
  and exists (select 1 from public.eventos_venda where venda_id = :'v1' and tipo = 'osab_corrigiu' and detalhe ->> 'campo' = 'segmento' and detalhe ->> 'de' = 'NMEI')
  and (:'r'::jsonb #>> '{conciliacao,corrigidas}')::int >= 1,
  (select segmento || ' ' || comissao_prevista from public.vendas where id = :'v1'));
select sim.confere('plano diferente vira divergência e NÃO troca sozinho; o que bate não vira',
  (select count(*) = 1 and bool_and(venda_id = :'v2') from public.osab_conciliacao where tipo = 'plano' and resolvida_em is null and pedido in (:'p1', :'p2', :'p3'))
  and (select plano_id = :e_btu from public.vendas where id = :'v2'),
  (select string_agg(texto, ' | ') from public.osab_conciliacao where tipo = 'plano' and resolvida_em is null));

-- B) as portas
select sim.como('vendedor');
select sim.confere('vendedor não usa as portas novas',
  sim.recusa(format('select public.venda_plano_da_nio(%L)', :'v2')) like 'Só admin%'
  and sim.recusa(format('select public.venda_adicional_definir(%L, %L)', :'v1', 'FIXO')) like 'Só admin%', '');
select sim.como('backoffice');
select public.venda_plano_da_nio(:'v2') as a1 \gset
select sim.confere('"Usar o plano da Nio": Varejo 800, pessoa física, 338 + 23, evento, e a divergência fecha',
  (select plano_id = :v_ess and segmento = 'PF' and comissao_prevista = 361 from public.vendas where id = :'v2')
  and exists (select 1 from public.eventos_venda where venda_id = :'v2' and tipo = 'plano_trocado' and criado_por is not null)
  and not exists (select 1 from public.osab_conciliacao where tipo = 'plano' and pedido = :'p2' and resolvida_em is null), :'a1');
select sim.confere('de novo: nada muda', not (public.venda_plano_da_nio(:'v2') ->> 'mudou')::boolean, '');

-- C) o extrato 1QDEZ26, arquivo do dia 15/12 (sem a venda instalada no próprio dia 15)
select format($j${"PEDIDO": [{"CICLO": "1QDEZ26", "DOCUMENTO DE COMPRAS": "4500000268", "ITEM": "10", "VALOR": 778}],
  "LINHA_A_LINHA": [
   {"ANO": 2026, "MES": "DEZ", "QUINZENA": "1Q", "EVENTO": "COMISSAO", "SUB_EVENTO": "COMISSAO_ATIVACAO", "FAMILIA": "NOVA FIBRA", "PRODUTO": "Essencial 700MB  + 10GB", "OFERTA": "BL_700MB_PME_AQ_AGO26_110_95_10GB_CC_PL30", "CONTRATO": "1", "NUM_OS_PEDIDO_SIEBEL": "%1$s", "DATA_ATV": "46361", "COMISSAO": 350},
   {"ANO": 2026, "MES": "DEZ", "QUINZENA": "1Q", "EVENTO": "BONUS", "SUB_EVENTO": "TRANSICAO", "FAMILIA": "NOVA FIBRA", "PRODUTO": "Essencial 700MB  + 10GB", "OFERTA": "BL_700MB_PME_AQ_AGO26_110_95_10GB_CC_PL30", "CONTRATO": "1", "NUM_OS_PEDIDO_SIEBEL": "%1$s", "DATA_ATV": "46361", "COMISSAO": 30},
   {"ANO": 2026, "MES": "DEZ", "QUINZENA": "1Q", "EVENTO": "COMISSAO", "SUB_EVENTO": "COMISSAO_ATIVACAO", "FAMILIA": "SVA", "PRODUTO": "Fixo Nova Fibra", "OFERTA": "VoIP", "CONTRATO": "1", "NUM_OS_PEDIDO_SIEBEL": "%1$s", "DATA_ATV": "46361", "COMISSAO": 30},
   {"ANO": 2026, "MES": "DEZ", "QUINZENA": "1Q", "EVENTO": "COMISSAO", "SUB_EVENTO": "COMISSAO_ATIVACAO", "FAMILIA": "NOVA FIBRA", "PRODUTO": "Essencial 800MB  + 10GB", "OFERTA": "BL_800MB_VAR_AQ_OUT26_70_10GB_PL30", "CONTRATO": "2", "NUM_OS_PEDIDO_SIEBEL": "%2$s", "DATA_ATV": "46368", "COMISSAO": 338},
   {"ANO": 2026, "MES": "DEZ", "QUINZENA": "1Q", "EVENTO": "BONUS", "SUB_EVENTO": "TRANSICAO", "FAMILIA": "NOVA FIBRA", "PRODUTO": "Essencial 800MB  + 10GB", "OFERTA": "BL_800MB_VAR_AQ_OUT26_70_10GB_PL30", "CONTRATO": "2", "NUM_OS_PEDIDO_SIEBEL": "%2$s", "DATA_ATV": "46368", "COMISSAO": 30}]}$j$, :'p1', :'p2') as j1 \gset
select public.extrato_importar('202612_1Q_PEDIDOS_X_LINHA_A_LINHA_15122026_V0_X268.xlsx', :'j1'::jsonb);
select sim.confere('o fixo que só a Nio mostra aparece como adicional a incluir; o plano já aceito não aparece',
  (select adicionais_nio #>> '{0,codigo}' = 'FIXO' and plano_nio is null from public.v_conciliacao where venda_id = :'v1')
  and (select plano_nio is null and adicionais_nio is null from public.v_conciliacao where venda_id = :'v2'),
  (select string_agg(coalesce(plano_nio, '∅') || ' ' || coalesce(adicionais_nio::text, '∅'), ' | ') from public.v_conciliacao where venda_id in (:'v1', :'v2')));
select public.venda_adicional_definir(:'v1', 'FIXO');
select sim.confere('incluído o fixo, a venda bate: 410 × 410, com evento',
  (select prevista = 410 and paga = 410 and adicionais_nio is null from public.v_conciliacao where venda_id = :'v1')
  and exists (select 1 from public.eventos_venda where venda_id = :'v1' and tipo = 'adicional_mudou'),
  (select prevista || ' × ' || paga from public.v_conciliacao where venda_id = :'v1'));
select sim.confere('instalada no dia do arquivo: esperada na quinzena seguinte, uma linha só, e nada dela na 1ª',
  (select count(*) = 1 and bool_and(ciclo = '2026-12-2Q' and ciclo_ativacao = '2026-12-1Q' and prevista = 680 and paga is null) from public.v_conciliacao where venda_id = :'v3'),
  (select string_agg(ciclo || ' ' || coalesce(paga::text, '∅'), ' | ') from public.v_conciliacao where venda_id = :'v3'));

-- D) a 2ª quinzena: sem a venda → falta lá; com a venda → bate lá, sem extra
select public.extrato_importar('202612_2Q_PEDIDOS_X_LINHA_A_LINHA_04012027_V0_X268.xlsx',
  '{"PEDIDO": [{"CICLO": "2QDEZ26", "DOCUMENTO DE COMPRAS": "4500000269", "VALOR": 10}], "LINHA_A_LINHA": [{"ANO": 2026, "MES": "DEZ", "QUINZENA": "2Q", "EVENTO": "COMISSAO", "SUB_EVENTO": "COMISSAO_ATIVACAO", "CONTRATO": "9", "NUM_OS_PEDIDO_SIEBEL": "X268OUTRA", "DATA_ATV": "46375", "COMISSAO": 10}]}'::jsonb);
select sim.confere('a Nio não pagou na seguinte: continua lá, sem pago (falta), e não é empurrada outra vez',
  (select count(*) = 1 and bool_and(ciclo = '2026-12-2Q' and paga is null) from public.v_conciliacao where venda_id = :'v3'),
  (select string_agg(ciclo, ' | ') from public.v_conciliacao where venda_id = :'v3'));
select public.extrato_importar('202612_2Q_PEDIDOS_X_LINHA_A_LINHA_04012027_V1_X268.xlsx',
  format('{"PEDIDO": [{"CICLO": "2QDEZ26", "DOCUMENTO DE COMPRAS": "4500000269", "VALOR": 680}], "LINHA_A_LINHA": [{"ANO": 2026, "MES": "DEZ", "QUINZENA": "2Q", "EVENTO": "COMISSAO", "SUB_EVENTO": "COMISSAO_ATIVACAO", "OFERTA": "BL_1GB_PME_AQ_AGO26_180_165_20GB2_CC_PL30", "CONTRATO": "3", "NUM_OS_PEDIDO_SIEBEL": "%s", "DATA_ATV": "46371", "COMISSAO": 680}]}', :'p3')::jsonb);
select sim.confere('paga na seguinte: uma linha só, 680 × 680, sem "extra"',
  (select count(*) = 1 and bool_and(ciclo = '2026-12-2Q' and prevista = 680 and paga = 680) from public.v_conciliacao where venda_id = :'v3'),
  (select string_agg(ciclo || ' ' || coalesce(prevista::text, '∅') || ' × ' || coalesce(paga::text, '∅'), ' | ') from public.v_conciliacao where venda_id = :'v3'));
-- arquivo depois do fim da quinzena (o normal): nada é empurrado
select public.extrato_importar('202612_1Q_PEDIDOS_X_LINHA_A_LINHA_17122026_V1_X268.xlsx', :'j1'::jsonb);
delete from public.comissao_lancamentos where origem = 'extrato' and ciclo = '2026-12-2Q';
select sim.confere('arquivo que saiu depois do dia 15: a venda do dia 15 que não veio é falta na própria quinzena',
  (select count(*) = 1 and bool_and(ciclo = '2026-12-1Q' and paga is null) from public.v_conciliacao where venda_id = :'v3'),
  (select string_agg(ciclo, ' | ') from public.v_conciliacao where venda_id = :'v3'));
select sim.confere('a quinzena seguinte vira o ano: 2Q de dezembro → 1Q de janeiro', public._ciclo_seguinte('2026-12-2Q') = '2027-01-1Q', public._ciclo_seguinte('2026-12-2Q'));
