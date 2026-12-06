-- id: X227
-- titulo: 0505 (P013, NÃO aplicada): o FPD do e-mail entra por fpd_importar — fatura PAGA e em aberto ficam em nio_fpd_faturas (1 linha por fatura), casam com a venda pelo contrato e depois pelo pedido, o arquivo seguinte atualiza a mesma fatura (aberta → paga) sem duplicar, o resumo da Planilha1 é conferido contra as linhas sem barrar, lista vazia ou sem chave é recusada inteira, nada muda na venda e a conferência ganha o item "FPD do e-mail"
-- tipo: atual
select sim.como('servico');

-- duas vendas com OS: uma casa pelo pedido, a outra pelo contrato (dado fictício; o contrato é gravado só nesta cópia)
select id as v1, btrim(nio_pedido) as os1, status as st1 from public.vendas where coalesce(btrim(nio_pedido), '') <> '' order by criado_em desc limit 1 \gset
select id as v2 from public.vendas where coalesce(btrim(nio_pedido), '') <> '' and id <> :'v1' order by criado_em desc limit 1 \gset
update public.vendas set nio_contrato = 'CTX227' where id = :'v2';
select count(*) as acoes_antes from public.chatwoot_acoes \gset

-- 1º arquivo: uma paga (casa pelo pedido), uma em aberto há 20 dias (casa pelo contrato), uma de pedido que o NIOGEN não conhece
select public.fpd_importar('FPD teste X227 (1)', jsonb_build_array(
  jsonb_build_object('nr_fatura', 'FX227A', 'id_contrato', 'C-NAO-EXISTE', 'nr_ordem', :'os1', 'indicador', 'FPD', 'mes_emissao', '202611',
    'ref_vencto', '202611', 'dt_vencimento', '2026-11-10', 'mes_pgto', '202611', 'dt_pagamento', '2026-11-08', 'dias_atraso', 0,
    'status_fatura', 'Paga_aguardando_repasse', 'situacao', 'em_aberto', 'flg_fpd', 0, 'faixa', '0 A 15 DIAS', 'bruto', jsonb_build_object('NR_FATURA', 'FX227A')),
  jsonb_build_object('nr_fatura', 'FX227B', 'id_contrato', 'CTX227', 'nr_ordem', '99X227', 'indicador', 'FPD', 'mes_emissao', '202611',
    'ref_vencto', '202611', 'dt_vencimento', '2026-11-10', 'dias_atraso', 20, 'status_fatura', 'Aguardando_arrecadacao', 'flg_fpd', 1, 'faixa', '15 A 30 DIAS'),
  jsonb_build_object('nr_fatura', 'FX227C', 'nr_ordem', '98X227', 'indicador', 'SPD', 'mes_emissao', '202611', 'ref_vencto', '202611',
    'dt_vencimento', '2026-11-10', 'mes_pgto', '202611', 'dt_pagamento', '2026-11-10', 'dias_atraso', 0, 'status_fatura', 'Paga', 'flg_fpd', 0)),
  '{"mes": "202611", "total": 3, "pagas": 2, "pct_aberto": 33.33, "faixas": {"10 a 15": 0, "15 a 30": 1, ">= 61": 0}}'::jsonb) as r1 \gset
select sim.confere('as 3 faturas entram: 2 pagas, 1 em aberto, 2 casam com venda e a do pedido desconhecido fica na lista',
  (:'r1'::jsonb ->> 'linhas')::int = 3 and (:'r1'::jsonb ->> 'novas')::int = 3 and (:'r1'::jsonb ->> 'pagas')::int = 2
  and (:'r1'::jsonb ->> 'em_aberto')::int = 1 and (:'r1'::jsonb ->> 'casaram')::int = 2 and (:'r1'::jsonb -> 'sem_venda') ? '98X227', :'r1');
select sim.confere('o resumo da Planilha1 bate com as linhas (total, pagas, % aberto, faixas)',
  (:'r1'::jsonb -> 'conferencia' ->> 'ok')::boolean and jsonb_array_length(:'r1'::jsonb -> 'conferencia' -> 'itens') = 6, (:'r1'::jsonb -> 'conferencia')::text);
select sim.confere('a paga casa pelo pedido (o contrato do arquivo não existe na venda)',
  exists (select 1 from public.nio_fpd_faturas where nr_fatura = 'FX227A' and venda_id = :'v1' and venda_por = 'pedido'
             and dt_pagamento = date '2026-11-08' and paga_vista_em is not null and parceiro_id = 'dharma'), '');
select sim.confere('quem decide a situação é o banco, pelo status da Nio (o "em_aberto" mandado junto não vale)',
  (select situacao from public.nio_fpd_faturas where nr_fatura = 'FX227A') = 'paga', (select situacao from public.nio_fpd_faturas where nr_fatura = 'FX227A'));
select sim.confere('a em aberto casa pelo contrato, antes do pedido',
  exists (select 1 from public.nio_fpd_faturas where nr_fatura = 'FX227B' and venda_id = :'v2' and venda_por = 'contrato'
             and situacao = 'em_aberto' and paga_vista_em is null and flg_fpd = 1), '');

-- a conferência diária: fatura sem venda e fatura em aberto há mais de 15 dias viram "atenção"
select i as item1 from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'fpd_email' \gset
select sim.confere('conferência tem o item "FPD do e-mail" em atenção (1 sem venda + 1 venda com fatura > 15 dias)',
  (:'item1'::jsonb ->> 'nivel') = 'atencao' and (:'item1'::jsonb ->> 'n')::int = 2, :'item1');

-- 2º arquivo: a mesma fatura B agora paga, com o resumo ERRADO de propósito (diz 5 no total)
select public.fpd_importar('FPD teste X227 (2)', jsonb_build_array(
  jsonb_build_object('nr_fatura', 'FX227B', 'id_contrato', 'CTX227', 'nr_ordem', '99X227', 'indicador', 'FPD', 'mes_emissao', '202611',
    'ref_vencto', '202611', 'dt_vencimento', '2026-11-10', 'mes_pgto', '202612', 'dt_pagamento', '2026-12-01', 'dias_atraso', 21,
    'status_fatura', 'Paga', 'flg_fpd', 1, 'faixa', '15 A 30 DIAS')),
  '{"mes": "202611", "total": 5, "pagas": 1, "pct_aberto": 0}'::jsonb) as r2 \gset
select sim.confere('a fatura que já existia é atualizada, não duplicada',
  (:'r2'::jsonb ->> 'novas')::int = 0 and (:'r2'::jsonb ->> 'atualizadas')::int = 1
  and (select count(*) from public.nio_fpd_faturas where nr_fatura like 'FX227%') = 3, :'r2');
select sim.confere('aberta → paga: fica a data do pagamento, o FLG_FPD da Nio e a hora em que vimos paga',
  exists (select 1 from public.nio_fpd_faturas where nr_fatura = 'FX227B' and situacao = 'paga' and dt_pagamento = date '2026-12-01'
             and flg_fpd = 1 and paga_vista_em is not null and primeira_importacao_id <> importacao_id), '');
select sim.confere('as faturas que não vieram no 2º arquivo continuam na tabela',
  exists (select 1 from public.nio_fpd_faturas where nr_fatura = 'FX227A') and exists (select 1 from public.nio_fpd_faturas where nr_fatura = 'FX227C'), '');
select sim.confere('resumo que não bate não barra a importação, mas fica marcado',
  (:'r2'::jsonb -> 'conferencia' ->> 'ok') = 'false'
  and exists (select 1 from public.importacoes where id = (:'r2'::jsonb ->> 'importacao_id')::uuid and tipo = 'fpd' and (resumo -> 'conferencia' ->> 'ok') = 'false'), (:'r2'::jsonb -> 'conferencia')::text);
select i as item2 from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'fpd_email' \gset
select sim.confere('a conferência diária acusa o resumo que não bate',
  (:'item2'::jsonb ->> 'nivel') = 'atencao' and (:'item2'::jsonb ->> 'texto') like '%resumo do último arquivo não bate%', :'item2');

-- recusas: tudo ou nada
select sim.confere('lista vazia é recusada', sim.recusa($q$select public.fpd_importar('vazio', '[]'::jsonb)$q$) is not null, '');
select sim.confere('linha sem número de fatura é recusada e nada da lista entra',
  sim.recusa($q$select public.fpd_importar('sem chave', '[{"nr_fatura": "FX227Z", "nr_ordem": "1"}, {"nr_ordem": "2"}]'::jsonb)$q$) is not null
  and not exists (select 1 from public.nio_fpd_faturas where nr_fatura = 'FX227Z'), '');
select sim.confere('fatura sem contrato e sem ordem é recusada', sim.recusa($q$select public.fpd_importar('sem venda', '[{"nr_fatura": "FX227Y"}]'::jsonb)$q$) is not null, '');
select sim.confere('data inválida derruba a importação inteira',
  sim.recusa($q$select public.fpd_importar('data ruim', '[{"nr_fatura": "FX227W", "nr_ordem": "1"}, {"nr_fatura": "FX227X", "nr_ordem": "1", "dt_pagamento": "31/31/2026"}]'::jsonb)$q$) is not null
  and not exists (select 1 from public.nio_fpd_faturas where nr_fatura = 'FX227W'), '');
select sim.confere('a mesma fatura duas vezes na lista é recusada',
  sim.recusa($q$select public.fpd_importar('repetida', '[{"nr_fatura": "FX227V", "nr_ordem": "1"}, {"nr_fatura": "FX227V", "nr_ordem": "1"}]'::jsonb)$q$) is not null, '');

-- nada muda na venda, nada vai ao cliente
select sim.confere('a venda não muda de status e nenhuma ordem ao Chatwoot nasce (inadimplência não mexe em venda nem em comissão)',
  (select status from public.vendas where id = :'v1') = :'st1' and (select count(*) from public.chatwoot_acoes) = :acoes_antes, '');

-- Quem pode importar (admin, backoffice ou a chave de serviço) é a trava _os_pode_gravar(), a mesma do OSAB. Na cópia local toda
-- sessão é "CLI" (session_user = postgres) e a trava deixa passar: o bloqueio do vendedor só se prova na produção, pela API.
