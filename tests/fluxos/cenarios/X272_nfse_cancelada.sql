-- id: X272
-- titulo: NF cancelada na Receita (0553, Ricardo 16/12: "já cancelei no site da receita. Preciso reemitir"): registrar o cancelamento solta o pedido e a nova NF sai com outro nº de DPS; só admin, com motivo; pedido pago não muda
-- tipo: atual
delete from public.nfse_emissoes;
select sim.como('admin');
select public.extrato_importar('202611_1Q_X272.xlsx', $j${
  "PEDIDO": [{"CICLO": "1QNOV26", "DOCUMENTO DE COMPRAS": "4500000272", "ITEM": "10", "VALOR": 380}],
  "LINHA_A_LINHA": [{"ANO": 2026, "MES": "NOV", "QUINZENA": "1Q", "EVENTO": "COMISSAO", "SUB_EVENTO": "COMISSAO_ATIVACAO",
                     "NUM_OS_PEDIDO_SIEBEL": "X272OS001", "DATA_ATV": "46339", "COMISSAO": 380}]}$j$::jsonb);
update public.config_regras set valor = '{"ambiente": "producao", "serie": 1, "proximo": {"restrita": 2, "producao": 1}}' where chave = 'nfse';
select public.nfse_emissao_pedir('4500000272', '10') as p1 \gset
select sim.confere('nota que ainda não saiu não pode ser cancelada',
  sim.recusa(format($q$ select public.nfse_emissao_cancelar(%L, 'x') $q$, :'p1'::jsonb ->> 'id')) like '%Só nota emitida%', null);
select sim.como('servico');
select public.nfse_emissao_resultado((:'p1'::jsonb ->> 'id')::uuid, jsonb_build_object('situacao', 'enviada', 'chave', 'X272A', 'n_nfse', '7',
  'emitida_em', now() - interval '1 hour', 'email_para', 'nio@teste', 'email_enviado_em', now()));
select sim.como('backoffice');
select sim.confere('backoffice não registra cancelamento',
  sim.recusa(format($q$ select public.nfse_emissao_cancelar(%L, 'x') $q$, :'p1'::jsonb ->> 'id')) like '%Só admin%', null);
select sim.como('admin');
select sim.confere('sem motivo é recusado',
  sim.recusa(format($q$ select public.nfse_emissao_cancelar(%L, ' ') $q$, :'p1'::jsonb ->> 'id')) like '%motivo%', null);
select public.nfse_emissao_cancelar((:'p1'::jsonb ->> 'id')::uuid, 'código errado');
select sim.confere('a nota fica cancelada, com motivo e data',
  (select situacao = 'cancelada' and cancelada_em is not null and cancelada_motivo = 'código errado' from public.nfse_emissoes where n_nfse = '7'), null);
select sim.confere('o pedido volta a ficar sem NF',
  (select nf_numero is null and nf_enviada_em is null from public.nio_ciclo_nf where documento_compras = '4500000272'), null);
select public.nfse_emissao_pedir('4500000272', '10') as p2 \gset
select sim.confere('a reemissão é aceita, com outro nº de DPS (2)', (:'p2'::jsonb ->> 'numero')::int = 2 and :'p2'::jsonb ->> 'id' <> :'p1'::jsonb ->> 'id', :'p2');
select sim.como('servico');
select public.nfse_emissao_resultado((:'p2'::jsonb ->> 'id')::uuid, jsonb_build_object('situacao', 'enviada', 'chave', 'X272B', 'n_nfse', '8',
  'emitida_em', now() - interval '1 minute', 'email_para', 'nio@teste', 'email_enviado_em', now()));
select sim.confere('a nova nota vira a NF do pedido',
  (select nf_numero = '8' and nf_enviada_em is not null from public.nio_ciclo_nf where documento_compras = '4500000272'), null);
update public.nio_ciclo_nf set pago_em = current_date, pago_valor = 380 where documento_compras = '4500000272';
select sim.como('admin');
select sim.confere('pedido já pago: o cancelamento é recusado',
  sim.recusa(format($q$ select public.nfse_emissao_cancelar(%L, 'x') $q$, :'p2'::jsonb ->> 'id')) like '%pagamento registrado%', null);
