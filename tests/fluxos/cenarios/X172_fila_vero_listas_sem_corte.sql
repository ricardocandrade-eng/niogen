-- id: X172
-- titulo: 0452 (Ricardo, 30/11: "vamos precisar colocar em lista os dois blocos … Adicione filtros de data"): o painel da Fila Vero devolve as duas listas sem o corte de 50 e 30 e com os cliques de 60 dias; clique antigo vem com o contato por fora e o destino, para a tela não mandar chamar de novo
-- tipo: regra_nova
select sim.como('servico');
insert into sim.cw (conv, telefone, nome) values ('997201', '5531999720001', 'Ana X172');
insert into public.fila_vero (nome, telefone, segmento, status, template, wamid, codigo)
values ('Ana X172', '5531999720001', 'instalado', 'enviado', 'nio_fv_a1', 'wamid.X172A', 'x172a001'),
       ('Bia X172', '5531999720002', 'instalado', 'enviado', 'nio_fv_a1', 'wamid.X172B', 'x172b002'),
       ('Caio X172', '5531999720003', 'instalado', 'enviado', 'nio_fv_a1', 'wamid.X172C', 'x172c003');

-- Ana: clicou agora, a Mari abriu a conversa e ela não escreveu; 1 h depois o time chamou por fora
update public.fila_vero set clicou_em = now() where codigo = 'x172a001';
select (public.fila_vero_clique_resultado((select id from public.fila_vero where codigo = 'x172a001'), true, '997201') ->> 'conversa_id') as a \gset
select sim.fila_rodar();
select sim.passa(:'a', interval '61 minutes');
select sim.como('backoffice');
select (public.fila_vero_fora_enviei(:'a') ->> 'ok') as ok \gset
select sim.como('servico');
-- Bia: clicou há 10 dias e nunca falou (antes ficava fora da lista: só 7 dias) · Caio: clicou há 70 dias (fora dos 60)
update public.fila_vero set clicou_em = now() - interval '10 days' where codigo = 'x172b002';
update public.fila_vero set clicou_em = now() - interval '70 days' where codigo = 'x172c003';
-- 60 pessoas que falaram com a Mari (antes a lista parava em 50)
insert into public.fila_vero (nome, telefone, segmento, status, template, wamid, codigo, conversa_id, respondeu_em)
select 'Resp ' || g, '55319997209' || lpad(g::text, 2, '0'), 'instalado', 'respondeu', 'nio_fv_a1', 'wamid.X172R' || g, 'x172r' || lpad(g::text, 3, '0'),
       (:'a')::uuid, now() - make_interval(hours => g)
  from generate_series(1, 60) g;

select sim.como('backoffice');
select public.fila_vero_painel()::text as p \gset
select sim.confere('o painel diz o teto das listas (500) e a janela dos cliques (60 dias)',
  ((:'p')::jsonb ->> 'lista_teto')::int = 500 and ((:'p')::jsonb ->> 'clicou_dias')::int = 60,
  coalesce((:'p')::jsonb ->> 'lista_teto', 'sem') || ' · ' || coalesce((:'p')::jsonb ->> 'clicou_dias', 'sem'));
select sim.confere('"Falaram com a Mari" traz as 60, não só as 50 mais recentes',
  (select count(*) from jsonb_array_elements((:'p')::jsonb -> 'na_mari_lista') x where x ->> 'conversa_id' = :'a') = 60,
  (select count(*)::text from jsonb_array_elements((:'p')::jsonb -> 'na_mari_lista') x where x ->> 'conversa_id' = :'a'));
select sim.confere('clique de 10 dias atrás aparece em "Clicou e não falou"',
  exists (select 1 from jsonb_array_elements((:'p')::jsonb -> 'clicou_sem_mari') x where x ->> 'telefone' = '5531999720002'), 'Bia fora da lista');
select sim.confere('clique de 70 dias atrás fica de fora',
  not exists (select 1 from jsonb_array_elements((:'p')::jsonb -> 'clicou_sem_mari') x where x ->> 'telefone' = '5531999720003'), 'Caio na lista');
select sim.confere('quem já foi chamado por fora vem com fora_em e com o destino da conversa',
  (select x ->> 'fora_em' is not null and x ? 'destino' from jsonb_array_elements((:'p')::jsonb -> 'clicou_sem_mari') x where x ->> 'telefone' = '5531999720001'),
  (select left(x::text, 400) from jsonb_array_elements((:'p')::jsonb -> 'clicou_sem_mari') x where x ->> 'telefone' = '5531999720001'));
