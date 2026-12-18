-- id: X280
-- titulo: A Nio paga a comissão com o IR de 1,5 % retido (0561, Ricardo 18/12: "o imposto de renda precisa ser deduzido"): o líquido bate com o pedido, outro valor continua acusando, e até R$ 10 de IR não há retenção
-- tipo: atual
delete from public.nfse_emissoes;
delete from public.nio_ciclo_nf;
select sim.como('admin');
select public.extrato_importar('202612_1Q_X280.xlsx', $j${
  "PEDIDO": [{"CICLO": "1QDEZ26", "DOCUMENTO DE COMPRAS": "4500000280", "ITEM": "10", "VALOR": 7226}],
  "LINHA_A_LINHA": [{"ANO": 2026, "MES": "DEZ", "QUINZENA": "1Q", "EVENTO": "COMISSAO", "SUB_EVENTO": "COMISSAO_ATIVACAO",
                     "NUM_OS_PEDIDO_SIEBEL": "X280OS001", "DATA_ATV": "46362", "COMISSAO": 7226}]}$j$::jsonb);
select public.ciclo_nf_registrar('4500000280', '10', '280', current_date - 1, current_date);
select sim.confere('a tela recebe o IR de 108,39 e o líquido de 7.117,61',
  (select (x ->> 'irrf')::numeric = 108.39 and (x ->> 'liquido')::numeric = 7117.61
     from public.v_conciliacao_ciclos c, jsonb_array_elements(c.pedidos) x where x ->> 'documento_compras' = '4500000280'), null);
select public.ciclo_pagamento_registrar('4500000280', '10', current_date, 7117.61) as pg \gset
select sim.confere('o líquido bate com o pedido', (:'pg'::jsonb ->> 'bate')::boolean, :'pg');
select sim.confere('a conferência não acusa o líquido',
  (select x ->> 'nivel' from jsonb_array_elements(public.conferencia_itens()) x where x ->> 'codigo' = 'ciclo_nf_pagamento') <> 'falha',
  (select x::text from jsonb_array_elements(public.conferencia_itens()) x where x ->> 'codigo' = 'ciclo_nf_pagamento'));
select public.ciclo_pagamento_registrar('4500000280', '10', current_date, 7226) as pg2 \gset
select sim.confere('o valor cheio também é aceito', (:'pg2'::jsonb ->> 'bate')::boolean, :'pg2');
select public.ciclo_pagamento_registrar('4500000280', '10', current_date, 7000) as pg3 \gset
select sim.confere('outro valor não bate e a conferência acusa', not (:'pg3'::jsonb ->> 'bate')::boolean
  and (select x ->> 'nivel' from jsonb_array_elements(public.conferencia_itens()) x where x ->> 'codigo' = 'ciclo_nf_pagamento') = 'falha', :'pg3');
select sim.confere('380 não tem retenção (R$ 5,70, até R$ 10)', public._nfse_irrf(380) = 0, public._nfse_irrf(380)::text);
