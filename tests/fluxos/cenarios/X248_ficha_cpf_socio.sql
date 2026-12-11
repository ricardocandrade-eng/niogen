-- id: X248
-- titulo: 0526 (Ricardo 11/12, "Sim, na ficha"): a ficha_venda devolve o CPF do sócio da empresa; sem CPF a chave vem vazia (a ficha mostra "falta" e o Editar não apaga o que não leu)
-- tipo: atual

select sim.como('servico');
select id as v from public.vendas order by criado_em desc limit 1 \gset
update public.vendas set cliente_cpf_socio = '52998224725' where id = :'v';
select sim.confere('a ficha recebe o CPF do sócio gravado', (public.ficha_venda(:'v') -> 'extra' ->> 'cliente_cpf_socio') = '52998224725', '');
update public.vendas set cliente_cpf_socio = null where id = :'v';
select sim.confere('sem CPF do sócio, a chave vem com valor vazio', (public.ficha_venda(:'v') -> 'extra') ? 'cliente_cpf_socio'
  and (public.ficha_venda(:'v') -> 'extra' ->> 'cliente_cpf_socio') is null, '');
select sim.confere('o resto da leitura continua (referência e origem do crédito)', (public.ficha_venda(:'v') -> 'extra') ?& array['ponto_referencia', 'credito_origem'], '');
