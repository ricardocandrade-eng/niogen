-- id: X170
-- titulo: 0449 (Ricardo 30/11, caso L-82): depois da OS, trocar o titular continua recusado com a OS viva (D16); com a OS em Draft o admin troca na mesma venda (titular anterior, contato, evento com a OS morta) e o botão aparece só para ele
-- tipo: atual

select sim.venda_pronta('Lia X170') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '170' || sim._conv(:'c'), 'dia', (current_date + 4)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();

-- A) OS viva: nem o admin troca, e o botão não vale
select sim.como('admin');
select coalesce(sim.recusa(format('select public.venda_trocar_titular(%L, %L, %L, %L, %L)', sim.venda(:'c'), 'Outro Titular Simulado',
  sim.cpf(770000 + sim._conv(:'c')::int % 1000), 'filho', 'teste')), '') as rec \gset
select sim.confere('OS viva: o admin também não troca o titular', :'rec' <> '', coalesce(nullif(:'rec', ''), 'aceitou'));
select sim.confere('OS viva: o botão Trocar o titular não vale nem para o admin',
  (public.porta_botoes(null, sim.venda(:'c')) #>> '{eventos,trocar_titular,ok}') = 'false',
  public.porta_botoes(null, sim.venda(:'c')) #>> '{eventos,trocar_titular}');

-- B) A Nio deixa a OS em Draft (cartão não pago): o backoffice continua sem o botão, o admin troca
reset role;
insert into public.os_andamento (venda_id, pedido, estado, status_ordem, mudou_em)
values (sim.venda(:'c'), '170' || sim._conv(:'c'), 'rascunho', 'Draft', now());
select sim.como('backoffice');
select sim.confere('OS em Draft: o backoffice não vê o botão',
  (public.porta_botoes(null, sim.venda(:'c')) #>> '{eventos,trocar_titular,ok}') = 'false',
  public.porta_botoes(null, sim.venda(:'c')) #>> '{eventos,trocar_titular}');
select coalesce(sim.recusa(format('select public.venda_trocar_titular(%L, %L, %L, %L, %L)', sim.venda(:'c'), 'Outro Titular Simulado',
  sim.cpf(770000 + sim._conv(:'c')::int % 1000), 'filho', 'teste')), '') as rec_bo \gset
select sim.confere('OS em Draft: o backoffice continua recusado', :'rec_bo' <> '', coalesce(nullif(:'rec_bo', ''), 'aceitou'));

select sim.como('admin');
select sim.confere('OS em Draft: o admin vê o botão',
  (public.porta_botoes(null, sim.venda(:'c')) #>> '{eventos,trocar_titular,ok}') = 'true',
  public.porta_botoes(null, sim.venda(:'c')) #>> '{eventos,trocar_titular}');
select coalesce(sim.recusa(format('select public.venda_trocar_titular(%L, %L, %L, %L, %L, %L)', sim.venda(:'c'), 'Outro Titular Simulado',
  sim.cpf(770000 + sim._conv(:'c')::int % 1000), 'filho', 'OS em Draft', 'so_cartao')), '') as rec_ad \gset
select sim.confere('OS em Draft: o admin troca o titular', :'rec_ad' = '', :'rec_ad');
select sim.confere('a venda guarda o titular anterior e quem conversa vira contato',
  exists (select 1 from public.vendas v where v.id = sim.venda(:'c') and upper(v.cliente_nome) = 'OUTRO TITULAR SIMULADO'
           and v.titular_anterior is not null and v.contato_nome is not null and v.contato_relacao = 'filho'
           and v.status = '2_aguardando_instalacao'),
  (select concat_ws(' · ', cliente_nome, contato_nome, contato_relacao, status) from public.vendas where id = sim.venda(:'c')));
select sim.confere('o evento titular_trocado guarda a OS morta',
  exists (select 1 from public.eventos_venda e where e.venda_id = sim.venda(:'c') and e.tipo = 'titular_trocado'
           and e.detalhe ->> 'os_morta' = '170' || sim._conv(:'c')),
  (select string_agg(detalhe::text, ' | ') from public.eventos_venda where venda_id = sim.venda(:'c') and tipo = 'titular_trocado'));

-- C) 0450: OS nova reemitida (sem leitura ainda) — a leitura Draft da OS antiga não vale mais: o botão some de novo
select sim.como('admin');
select public.backoffice_momento(sim.venda(:'c'), 'os', jsonb_build_object('os', '1700' || sim._conv(:'c'), 'forma', 'cartao', 'motivo', 'reemitido'));
select sim.confere('OS reemitida: a leitura Draft da OS antiga não abre a troca de novo',
  (public.porta_botoes(null, sim.venda(:'c')) #>> '{eventos,trocar_titular,ok}') = 'false',
  concat_ws(' · ', (select nio_os from public.vendas where id = sim.venda(:'c')), public.porta_botoes(null, sim.venda(:'c')) #>> '{eventos,trocar_titular}'));
reset role;
