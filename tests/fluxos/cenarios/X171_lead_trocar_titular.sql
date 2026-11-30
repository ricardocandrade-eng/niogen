-- id: X171
-- titulo: 0451 (Ricardo 30/11, caso L-596): lead sem venda com crédito negado e outro CPF aprovado — "Trocar o titular" na ficha do lead vira venda e troca num passo só (titular anterior, contato, eventos); sem crédito aprovado no CPF novo recusa sem abrir venda; lead que já é venda manda para a ficha da venda
-- tipo: atual

select sim.lead_pronto('Rosa X171') as c \gset
select sim.como('backoffice');
select public.lead_registrar_consulta(:'c', 'credito', 'negado');
select sim.fila_rodar();
select sim.confere('o lead segue sem venda, com o crédito negado', sim.venda(:'c') is null
  and (select credito_resultado from public.mari_conversas where id = :'c') = 'negado',
  (select concat_ws(' · ', credito_resultado, funil_destino, venda_id::text) from public.mari_conversas where id = :'c'));

select sim.como('backoffice');
select sim.confere('o botão Trocar o titular vale no lead',
  (public.porta_botoes(:'c', null) #>> '{eventos,trocar_titular,ok}') is distinct from 'false',
  public.porta_botoes(:'c', null) #>> '{eventos,trocar_titular}');

-- sem crédito aprovado no CPF novo: recusa e não abre venda
select coalesce(sim.recusa(format('select public.lead_trocar_titular(%L, %L, %L, %L, %L, %L)', :'c', 'Nova Titular Simulada',
  sim.cpf(771000 + sim._conv(:'c')::int % 1000), 'filha', 'teste', null)), '') as rec \gset
select sim.confere('sem o crédito do CPF novo: recusa', :'rec' <> '', coalesce(nullif(:'rec', ''), 'aceitou'));
select sim.confere('a recusa não abriu venda', sim.venda(:'c') is null, null);

-- com o crédito aprovado: vira venda e troca
select coalesce(sim.recusa(format('select public.lead_trocar_titular(%L, %L, %L, %L, %L, %L)', :'c', 'Nova Titular Simulada',
  sim.cpf(771000 + sim._conv(:'c')::int % 1000), 'filha', 'crédito negado no CPF da mãe', 'aprovado')), '') as rec_ok \gset
select sim.confere('com o crédito aprovado: vira venda e troca', :'rec_ok' = '', :'rec_ok');
select sim.fila_rodar();
select sim.confere('a venda nasceu com o titular novo e quem conversa como contato',
  exists (select 1 from public.vendas v where v.id = sim.venda(:'c') and upper(v.cliente_nome) = 'NOVA TITULAR SIMULADA'
           and v.titular_anterior is not null and v.contato_nome is not null and v.contato_relacao = 'filha'
           and v.credito_resultado = 'aprovado' and v.status = '0_qualificado'),
  (select concat_ws(' · ', cliente_nome, contato_nome, contato_relacao, credito_resultado, status) from public.vendas where id = sim.venda(:'c')));
select sim.confere('os eventos da venda: virou venda e titular trocado',
  (select count(distinct tipo) from public.eventos_venda where venda_id = sim.venda(:'c') and tipo in ('virou_venda_niogen', 'titular_trocado')) = 2,
  (select string_agg(tipo, ', ') from public.eventos_venda where venda_id = sim.venda(:'c')));
select sim.confere('o lead tem a vez do time, em andamento', sim.lead_de(:'c') ->> 'destino' = 'em_andamento', sim.lead_de(:'c')::text);

-- de novo, no lead que já é venda: recusa
select sim.como('backoffice');
select coalesce(sim.recusa(format('select public.lead_trocar_titular(%L, %L, %L, %L, %L, %L)', :'c', 'Outra Pessoa Simulada',
  sim.cpf(772000 + sim._conv(:'c')::int % 1000), 'filho', 'teste', 'aprovado')), '') as rec2 \gset
select sim.confere('lead que já é venda: recusa e manda para a ficha da venda', :'rec2' like '%ficha da venda%', coalesce(nullif(:'rec2', ''), 'aceitou'));
reset role;
