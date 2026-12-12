-- id: X251
-- titulo: 0529 (L-1237, 11/12): o pedido à Nio fecha como liberado quando a venda chega à conversa já com o viável do portal; viável de antes do envio não fecha
-- tipo: atual
select sim.lead_com_venda('Ana X251') as a \gset
select sim.lead_com_venda('Bia X251') as b \gset
select sim._servico();
select sim.venda(:'a')::text as va \gset
select sim.venda(:'b')::text as vb \gset
update public.mari_conversas set venda_id = null where id in (:'a', :'b');
select ((now() at time zone 'America/Sao_Paulo')::date + 2)::text as ate \gset
select sim.como('backoffice');
select public.backoffice_conversa_espera(:'a', :'ate'::date, 'Aguardando retorno do form (cadastro da unidade)')::text as r \gset
select public.backoffice_conversa_espera(:'b', :'ate'::date, 'Aguardando retorno do form (cadastro da unidade)')::text as r \gset
select sim._servico();
update public.vendas set nio_viab_resultado = 'viavel', nio_viab_em = clock_timestamp() + interval '1 minute' where id = :'va';
update public.vendas set nio_viab_resultado = 'viavel', nio_viab_em = now() - interval '3 days' where id = :'vb';
select sim.confere('premissa: os dois pedidos estão abertos antes de a venda chegar',
  (select count(*) = 2 from public.nio_pedidos where conversa_id in (:'a', :'b') and resposta is null));
update public.mari_conversas set venda_id = :'va' where id = :'a';
update public.mari_conversas set venda_id = :'vb' where id = :'b';
select sim.confere('a venda chegou com o viável depois do envio: o pedido fecha como liberado',
  (select resposta = 'liberou' and venda_id = :'va' from public.nio_pedidos where conversa_id = :'a'),
  (select coalesce(resposta, 'aberto') from public.nio_pedidos where conversa_id = :'a'));
select sim.confere('viável de antes do envio não fecha o pedido',
  (select resposta is null and venda_id = :'vb' from public.nio_pedidos where conversa_id = :'b'));
