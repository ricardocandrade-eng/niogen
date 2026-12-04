-- id: X207
-- titulo: Venda manual completa (0490, caso L-1004): a gaveta registra a venda pela porta (viabilidade e crédito que faltam, OS e agenda, dia do portal); a venda que passou da OS sem crédito aceita o crédito uma vez só; o dia da venda no portal não aceita futuro
-- tipo: atual
-- Ricardo, 04/12: "Tentei editar pela ficha, mas o crédito não passa" · "Registrar venda ... falta o nº do pedido (OS) do portal. Mesmo eu tendo colocado o número da OS".

-- ── A. a gaveta: venda sem conversa, sem viabilidade do portal e sem crédito ──
select sim.lead_com_venda('Patricia X207') as c \gset
select sim.venda(:'c') as v \gset
select sim.como('servico');
update public.mari_conversas set venda_id = null where id = :'c';
update public.vendas set nio_viab_resultado = null, nio_viab_origem = null, nio_viab_em = null, credito_resultado = null,
       nio_pedido = '9207' || sim._conv(:'c'), biometria_status = 'validada'
 where id = :'v';
select sim.como('backoffice');
select coalesce(sim.recusa(format($q$select public.venda_manual_registrar(%L, %L, %L::date, '08:00', 'boleto', %L::date)$q$,
  :'v', '9207' || sim._conv(:'c'), ((now() at time zone 'America/Sao_Paulo')::date + 2)::text,
  ((now() at time zone 'America/Sao_Paulo')::date - 1)::text)), '') as r1 \gset
select sim.confere('Registrar venda da gaveta passa pela porta', :'r1' = '', :'r1');
select sim.confere('virou venda aguardando instalação, com OS = pedido, viabilidade e crédito gravados',
  (select status = '2_aguardando_instalacao' and nio_os = nio_pedido and nio_viab_resultado = 'viavel' and credito_resultado = 'aprovado'
          and instalacao_turno = 'manha'
     from public.vendas where id = :'v'),
  (select concat_ws(' · ', status, nio_os, nio_viab_resultado, credito_resultado) from public.vendas where id = :'v'));
select sim.confere('a venda conta no dia do portal (ontem), com evento',
  (select (vendido_em at time zone 'America/Sao_Paulo')::date = (now() at time zone 'America/Sao_Paulo')::date - 1 from public.vendas where id = :'v')
  and exists (select 1 from public.eventos_venda where venda_id = :'v' and tipo = 'vendido_em_portal'),
  (select vendido_em::text from public.vendas where id = :'v'));
select sim.confere('na situação de aguardando instalação',
  coalesce((select situacao from public.v_lead_situacao where venda_id = :'v'), '?') = 'instalacao_aguardando',
  (select situacao from public.v_lead_situacao where venda_id = :'v'));

-- ── B. a venda do L-1004: passou da OS sem crédito ──
select sim.como('servico');
update public.vendas set credito_resultado = null where id = :'v';
select sim.como('backoffice');
select sim.confere('o botão do crédito aparece com o crédito vazio depois da OS',
  coalesce((public.porta_botoes(null, :'v') -> 'eventos' -> 'momento:credito:aprovado' ->> 'ok')::boolean, false),
  (public.porta_botoes(null, :'v') -> 'eventos' -> 'momento:credito:aprovado')::text);
select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'credito', '{"resultado":"aprovado"}'::jsonb)$q$, :'v')), '') as r2 \gset
select sim.confere('o crédito que faltou é aceito e a venda fica onde está', :'r2' = ''
  and (select credito_resultado = 'aprovado' and status = '2_aguardando_instalacao' from public.vendas where id = :'v'), :'r2');
select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'credito', '{"resultado":"aprovado"}'::jsonb)$q$, :'v')), '') as r3 \gset
select sim.confere('gravado, o crédito volta a ser recusado depois da OS', :'r3' ilike '%já foi aprovado%', :'r3');
select sim.confere('e o botão some',
  not coalesce((public.porta_botoes(null, :'v') -> 'eventos' -> 'momento:credito:aprovado' ->> 'ok')::boolean, true), null);
select coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'credito', '{"resultado":"negado"}'::jsonb)$q$, :'v')), '') as r4 \gset
select sim.confere('negado depois da OS continua recusado', :'r4' ilike '%já foi aprovado%', :'r4');

-- ── C. o dia da venda no portal ──
select coalesce(sim.recusa(format($q$select public.venda_data_portal(%L, %L::date)$q$, :'v',
  ((now() at time zone 'America/Sao_Paulo')::date + 1)::text)), '') as r5 \gset
select sim.confere('dia do portal no futuro é recusado', :'r5' ilike '%futuro%', :'r5');
select sim.como('vendedor');
select coalesce(sim.recusa(format($q$select public.venda_data_portal(%L, %L::date)$q$, :'v',
  ((now() at time zone 'America/Sao_Paulo')::date - 2)::text)), '') as r6 \gset
select sim.confere('vendedor não muda o dia da venda', :'r6' ilike '%admin ou backoffice%', :'r6');
