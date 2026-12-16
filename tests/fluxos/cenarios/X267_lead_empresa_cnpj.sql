-- id: X267
-- titulo: 0548: no lead sem venda, "Corrigir dados" e a extensão gravam CNPJ (dígito conferido), CPF do sócio e MEI; a venda nasce no CNPJ, com o sócio e sem esperar biometria
-- tipo: atual
select sim.lead_pronto('Lead Empresa X267') as a \gset
select public._so_digitos(dados ->> 'cpf') as cpfa from public.mari_conversas where id = :'a' \gset
select sim.como('backoffice');
select sim.confere('CNPJ de dígito errado é recusado',
  coalesce(sim.recusa(format('select public.lead_corrigir(%L, %L)', :'a', '{"cpf":"11222333000180"}')), '') ~ 'inválido', '');
select public.lead_corrigir(:'a', '{"cpf":"11.222.333/0001-81","mei":false}')::text as r \gset
select sim.confere('lead virou empresa; o CPF anterior é o do sócio',
  (select segmento = 'empresas' and mei is false and dados ->> 'cpf' = '11222333000181' and dados ->> 'cpf_socio' = :'cpfa' from public.mari_conversas where id = :'a'), :'r');
select sim.como('servico');
select sim.mari_handoff(:'a', 'dados_completos', '{}'::jsonb);
select sim.fila_rodar();
select sim.confere('a venda nasce no CNPJ, NMEI, com o sócio',
  (select cliente_cpf_cnpj = '11222333000181' and cliente_cpf_socio = :'cpfa' and segmento = 'NMEI' and trava_cpf_valido from public.vendas where id = sim.venda(:'a')),
  (select row_to_json(v)::text from (select cliente_cpf_cnpj, cliente_cpf_socio, segmento, trava_cpf_valido from public.vendas where id = sim.venda(:'a')) v));
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'credito', '{"resultado":"so_cartao"}');
select sim.confere('só cartão também dispensa a biometria', (select biometria_status = 'validada' from public.vendas where id = sim.venda(:'a')), '');
select sim.como('servico');
select sim.fila_rodar();

-- a Mari coletou o CPF de quem fala e o CNPJ à parte
select sim.lead_pronto('Lead Dois Docs X267') as b \gset
select sim._servico();
update public.mari_conversas set segmento = 'empresas', mei = true, plano_escolhido = 'E-REG-FIBRA', dados = dados || '{"cnpj":"11444777000161"}' where id = :'b';
select public._so_digitos(dados ->> 'cpf') as cpfb from public.mari_conversas where id = :'b' \gset
select sim.mari_handoff(:'b', 'dados_completos', '{}'::jsonb);
select sim.fila_rodar();
select sim.confere('CNPJ é o titular e o CPF é o do sócio', (select cliente_cpf_cnpj = '11444777000161' and cliente_cpf_socio = :'cpfb' and segmento = 'MEI' from public.vendas where id = sim.venda(:'b')),
  (select cliente_cpf_cnpj || ' ' || coalesce(cliente_cpf_socio, '—') || ' ' || segmento from public.vendas where id = sim.venda(:'b')));
