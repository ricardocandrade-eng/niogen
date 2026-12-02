-- id: X190
-- titulo: Ligar a conversa da Mari à venda feita por fora (0474, caso L-918 × L-728): recusa telefone de outra pessoa; liga pela porta, o lead fica um só (a linha solta da venda sai do estado), a viabilidade Viável da conversa vai para a venda, o evento fica na venda; repetir não muda nada; conversa de outra venda é recusada
-- tipo: atual
-- Ricardo, 02/12: "E agora a lead mandou uma mensagem pro telefone da Mari e ela foi 'cadastrada'" → "Sim, ligue".

-- a venda feita por fora: venda sem conversa e sem viabilidade do portal
select sim.lead_com_venda('Cliente X190') as cv \gset
select sim.venda(:'cv') as v \gset
select sim.como('servico');
update public.mari_conversas set venda_id = null where id = :'cv';
update public.vendas set nio_viab_resultado = null, nio_viab_origem = null, nio_viab_em = null where id = :'v';
-- a mesma pessoa numa conversa da Mari, com viabilidade Viável lida pelo robô no mesmo endereço
update public.mari_conversas set nio_viab_resultado = 'viavel', nio_viab_em = now(),
       cep = (select cep from public.vendas where id = :'v'), numero = (select numero from public.vendas where id = :'v'),
       telefone = '55' || right(regexp_replace((select cliente_whatsapp from public.vendas where id = :'v'), '\D', '', 'g'), 11),
       credito_resultado = null
 where id = :'cv';
-- e outra conversa, de outra pessoa
select sim.lead_pronto('Outra X190') as co \gset
select sim.como('backoffice');

select coalesce(sim.recusa(format($q$select public.venda_ligar_conversa(%L, %L)$q$, :'v', :'co')), '') as r0 \gset
select sim.confere('telefone de outra pessoa: recusa', :'r0' ilike '%telefone da conversa não é o WhatsApp da venda%', :'r0');

select coalesce(sim.recusa(format($q$select public.venda_ligar_conversa(%L, %L, 'teste X190')$q$, :'v', :'cv')), '') as r1 \gset
select sim.confere('a mesma pessoa: liga sem recusa', :'r1' = '', :'r1');
select sim.confere('a conversa agora é da venda', (select venda_id = :'v'::uuid from public.mari_conversas where id = :'cv'), null);
select sim.confere('a viabilidade Viável da conversa foi para a venda',
  (select nio_viab_resultado = 'viavel' and nio_viab_origem = 'mari' from public.vendas where id = :'v'), null);
select sim.confere('o evento conversa_ligada ficou na venda',
  exists (select 1 from public.eventos_venda where venda_id = :'v' and tipo = 'conversa_ligada'), null);
select sim.confere('a porta anotou o evento',
  exists (select 1 from public.porta_sombra where evento = 'ligar_conversa' and venda_id = :'v'), null);
select sim.confere('um lead só: uma linha de estado para a venda, já com a conversa',
  (select count(*) = 1 and bool_and(conversa_id = :'cv'::uuid) from public.lead_estado where venda_id = :'v' or conversa_id = :'cv'),
  (select string_agg(lead_id || '·' || coalesce(conversa_id::text, '-'), ', ') from public.lead_estado where venda_id = :'v' or conversa_id = :'cv'));
select sim.confere('na escada o lead aparece uma vez',
  (select count(*) = 1 from public.v_lead_situacao where venda_id = :'v' or conversa_id = :'cv'), null);

select coalesce((public.venda_ligar_conversa(:'v', :'cv') ->> 'repetido'), '') as r2 \gset
select sim.confere('repetir não muda nada', :'r2' = 'true', :'r2');

-- conversa que já é de outra venda
select sim.lead_com_venda('Terceira X190') as c3 \gset
select coalesce(sim.recusa(format($q$select public.venda_ligar_conversa(%L, %L)$q$, :'v', :'c3')), '') as r3 \gset
select sim.confere('conversa de outra venda: recusa', :'r3' <> '', :'r3');
