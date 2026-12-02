-- id: X182
-- titulo: Fila Vero (0466): a Mari atende no número do disparo — quem recebeu a oferta e toca em "Quero ver a oferta" vira conversa da Mari ligada à linha da fila; "Não tenho interesse" cala; sem link nem resposta avulsa; teste A2 x A3
-- tipo: atual
-- Ricardo, 02/12: "Vamos fazer as fases 2 e 4 de uma vez e só religar os disparos após isso" (desenho de 01/12: a conversa continua no número do disparo).
select sim.como('servico');
update public.config_regras set valor = '{"ligado": true}'::jsonb where chave = 'fila_vero_mari_no_disparo';
insert into public.fila_vero (nome, telefone, segmento, status, template, template1, wamid, codigo, lugar, toques, ultimo_toque_em, primeiro_toque_em)
values ('Ana X182', '5532999820001', 'instalado', 'enviado', 'nio_fv_a3', 'nio_fv_a3', 'wamid.X182A', 'x182a001', 'na Rua das Flores', 1, now() - interval '2 hours', now() - interval '2 hours'),
       ('Bia X182', '5532999820002', 'instalado', 'enviado', 'nio_fv_a3', 'nio_fv_a3', 'wamid.X182B', 'x182b002', 'na Rua Halfeld', 1, now() - interval '2 hours', now() - interval '2 hours'),
       ('Caio X182', '5532999820003', 'instalado', 'enviado', 'nio_fv_a2', 'nio_fv_a2', 'wamid.X182C', 'x182c003', 'na Rua Direita', 1, now() - interval '20 days', now() - interval '20 days');

-- o NIOGEN recebe a cópia do toque no botão: com a Mari no número, não agenda link nem resposta avulsa
select public.fila_vero_webhook(jsonb_build_object('metadata', jsonb_build_object('phone_number_id', '1124589070738034'),
  'messages', jsonb_build_array(
    jsonb_build_object('from', '5532999820001', 'type', 'button', 'context', jsonb_build_object('id', 'wamid.X182A'),
                       'button', jsonb_build_object('text', 'Quero ver a oferta')),
    jsonb_build_object('from', '5532999820099', 'type', 'text', 'text', jsonb_build_object('body', 'Oi, quem é?')))));
select sim.confere('com a Mari no número, quem toca em "Quero ver a oferta" não recebe o texto com o link para o número dela',
  not exists (select 1 from public.fila_vero_auto_respostas() a where a.telefone = '5532999820001'),
  (select string_agg(telefone, ', ') from public.fila_vero_auto_respostas()));
select sim.confere('com a Mari no número, quem está fora da lista não recebe a resposta avulsa',
  not exists (select 1 from public.fila_vero_avulsos where telefone = '5532999820099'), (select string_agg(telefone, ', ') from public.fila_vero_avulsos));
select sim.confere('a rodada não monta nenhum texto automático',
  not exists (select 1 from jsonb_array_elements(public.fila_vero_rodada(10) -> 'itens') x where x ->> 'tipo' = 'texto'), 'montou texto');

-- a mesma mensagem chega à Mari pela caixa 162399 do Chatwoot
select (public.mari_entrada('5532999820001', 'Ana', 'Quero ver a oferta', 'whatsapp', null, '990001', null) ->> 'silencio') as x182_silencio_a \gset
select sim.confere('a Mari responde quem tocou em "Quero ver a oferta"', :'x182_silencio_a' = 'false', :'x182_silencio_a');
select sim.confere('a linha da fila fica ligada à conversa, como "respondeu"',
  (select status = 'respondeu' and conversa_id is not null and respondeu_em is not null from public.fila_vero where telefone = '5532999820001'),
  (select status || ' conversa=' || coalesce(conversa_id::text, '-') from public.fila_vero where telefone = '5532999820001'));
select sim.confere('a conversa nasce com origem fila_vero e a Mari recebe a rua da base num turno de sistema',
  (select c.origem = 'fila_vero' from public.mari_conversas c join public.fila_vero f on f.conversa_id = c.id where f.telefone = '5532999820001')
  and exists (select 1 from public.mari_turnos t join public.fila_vero f on f.conversa_id = t.conversa_id
               where f.telefone = '5532999820001' and t.papel = 'sistema' and t.texto like '[Fila Vero:%na Rua das Flores%'),
  (select c.origem from public.mari_conversas c where c.telefone = '5532999820001'));
select sim.confere('a fala do cliente fica pendente para a Mari, depois do contexto',
  (select papel from public.mari_turnos t join public.fila_vero f on f.conversa_id = t.conversa_id
    where f.telefone = '5532999820001' order by t.created_at desc, t.id desc limit 1) = 'lead'
  and exists (select 1 from public.mari_turnos t join public.fila_vero f on f.conversa_id = t.conversa_id
               where f.telefone = '5532999820001' and t.papel = 'lead' and t.pendente), 'sem turno pendente');

-- "Não tenho interesse" pela caixa da Mari: cala e marca Não contatar; a linha da fila sai pelo webhook (opt_out)
select (public.mari_entrada('5532999820002', 'Bia', 'Não tenho interesse', 'whatsapp', null, '990002', null) ->> 'silencio') as x182_silencio_b \gset
select sim.confere('"Não tenho interesse" deixa a Mari calada e a conversa em Não contatar',
  :'x182_silencio_b' = 'true' and (select nao_contatar from public.mari_conversas where telefone = '5532999820002' order by created_at desc limit 1),
  :'x182_silencio_b');
select sim.confere('"Não tenho interesse" tira da fila (Não contatar → opt_out) e não liga a conversa como resposta',
  (select status = 'opt_out' and conversa_id is null and respondeu_em is null from public.fila_vero where telefone = '5532999820002'),
  (select status from public.fila_vero where telefone = '5532999820002'));

-- quem recebeu a oferta há mais de 7 dias e escreve é conversa comum (não liga)
select public.mari_entrada('5532999820003', 'Caio', 'Oi, tem internet?', 'whatsapp', null, '990003', null);
select sim.confere('oferta de mais de 7 dias não liga a conversa',
  (select conversa_id is null and status = 'enviado' from public.fila_vero where telefone = '5532999820003'), 'ligou');

-- teste A2 x A3: 50/50 no 1º toque dos "instalado"; 2º toque do A3 vai no A1
update public.config_regras set valor = jsonb_build_object('ligado', true, 'desde', now() - interval '1 day', 'min_envios', 200, 'vencedor', null)
 where chave = 'fila_vero_ab_a3';
select sim.confere('com o teste ligado, o 1º toque sai no A2 ou no A3',
  public._fv_template('instalado', 1, null) in ('nio_fv_a2', 'nio_fv_a3'), public._fv_template('instalado', 1, null));
select sim.confere('2º toque de quem recebeu o A3 vai no A1', public._fv_template('instalado', 2, 'nio_fv_a3') = 'nio_fv_a1',
  public._fv_template('instalado', 2, 'nio_fv_a3'));
select sim.confere('quem não é "instalado" continua no B1', public._fv_template('nao_instalou', 1, null) = 'nio_fv_b1',
  public._fv_template('nao_instalou', 1, null));
update public.config_regras set valor = valor || '{"vencedor": "nio_fv_a3"}'::jsonb where chave = 'fila_vero_ab_a3';
select sim.confere('com vencedor, o 1º toque fica nele', public._fv_template('instalado', 1, null) = 'nio_fv_a3',
  public._fv_template('instalado', 1, null));
