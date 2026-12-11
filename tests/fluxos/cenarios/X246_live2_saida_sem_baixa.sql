-- id: X246
-- titulo: 0524 (Ricardo, 11/12, L-1133 e L-662: "não tenho mais ação e mesmo assim não consigo retirá-los da Live"): (1) "Hora de voltar" tem o botão "Tentei, segue na Saída", que apaga a data de volta pela porta e tira a linha da Live 2.0 — o lead segue na Saída e a Retomada não para; (2) lead que JÁ está em Saída não vira "O cliente recusou · Registrar a Saída": a linha é a "Retomada · ligar", e Pular a fecha
-- tipo: atual

-- ───────── (1) L-1133: Saída "Sem resposta" com data de volta; a data chegou ─────────
select sim.lead_com_venda('Jaque X246') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'assumir');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_responder(:'c', 'Oi! Falta só a biometria para fechar o seu pedido.');
select sim.fila_rodar();
select sim.passa(:'c', '2 days');
select sim.como('backoffice');
select public.lead_sair(:'c', sim.venda(:'c'), 'sem_resposta', null, ((now() at time zone 'America/Sao_Paulo')::date + 2), null, false)::text as r \gset
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('premissa: a Saída gravou a data de volta e ligou a Retomada',
  (select saida_volta_em is not null and retomada_desde is not null and retomada_fim_em is null from public.mari_conversas where id = :'c'), :'r');
-- premissa: a data combinada chegou hoje
update public.mari_conversas set saida_volta_em = (now() at time zone 'America/Sao_Paulo')::date where id = :'c';
update public.vendas set interesse_futuro_em = (now() at time zone 'America/Sao_Paulo')::date where id = sim.venda(:'c') and interesse_futuro_em is not null;

select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select coalesce((select x::text from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'), '{}') as l1 \gset
select sim.confere('a data chegou: a Live 2.0 mostra "Hora de voltar"',
  (:'l1')::jsonb -> 'fontes' @> '["conferir:volta_hoje"]', left(:'l1', 500));
select sim.confere('e a linha tem o botão que a fecha sem reabrir: Tentei, segue na Saída',
  exists (select 1 from jsonb_array_elements((:'l1')::jsonb -> 'acoes') y where y ->> 'fn' = 'lead_volta_encerrar'),
  coalesce((:'l1')::jsonb ->> 'acoes', 'sem linha'));

select coalesce(sim.recusa(format('select public.lead_volta_encerrar(%L, %L)', :'c', sim.venda(:'c'))), 'aceitou') as r1 \gset
select sim.confere('o botão é aceito pela porta', :'r1' = 'aceitou', :'r1');
select sim.fila_rodar();
select sim.como('backoffice');
select public.live2_fila()::text as f2 \gset
select sim.confere('a linha saiu da Live 2.0',
  not exists (select 1 from jsonb_array_elements((:'f2')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'),
  (select string_agg((x ->> 'sub') || ' · ' || (x ->> 'oque'), ' | ') from jsonb_array_elements((:'f2')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'));
select sim.como('servico');
select sim.confere('a data de volta foi apagada na conversa e na venda, com nota e autor',
  (select saida_volta_em is null from public.mari_conversas where id = :'c')
  and (select interesse_futuro_em is null from public.vendas where id = sim.venda(:'c'))
  and exists (select 1 from public.mari_turnos t where t.conversa_id = :'c' and t.papel = 'sistema' and t.texto like '[📅 data de volta%encerrada%')
  and exists (select 1 from public.eventos_venda e where e.venda_id = sim.venda(:'c') and e.tipo = 'volta_encerrada' and e.criado_por is not null),
  (select coalesce(saida_volta_em::text, 'sem data') from public.mari_conversas where id = :'c'));
select sim.confere('o lead segue na Saída "Sem resposta" e a Retomada da Mari não parou',
  (select funil_destino = 'sem_resposta' and retomada_desde is not null and retomada_fim_em is null from public.mari_conversas where id = :'c'),
  (select funil_destino || ' · fim da retomada: ' || coalesce(retomada_fim::text, 'não') from public.mari_conversas where id = :'c'));
select coalesce((select coalesce(concorda::text, 'null') || ' · ' || antes || ' → ' || depois from public.porta_sombra
  where evento = 'volta_encerrar' and conversa_id = :'c' order by id desc limit 1), 'sem anotação') as k \gset
select sim.confere('a porta anota o volta_encerrar e concorda (segue em Saída)', :'k' like 'true%', :'k');
select sim.como('backoffice');
select sim.confere('sem data de volta, encerrar de novo é recusado',
  coalesce(sim.recusa(format('select public.lead_volta_encerrar(%L, %L)', :'c', sim.venda(:'c'))), 'aceitou') like '%não tem data de volta%',
  coalesce(sim.recusa(format('select public.lead_volta_encerrar(%L, %L)', :'c', sim.venda(:'c'))), 'aceitou'));

-- lead em andamento: a porta recusa
select sim.lead_novo('Gil X246') as c2 \gset
select sim.como('backoffice');
select sim.confere('lead em andamento: encerrar a volta é recusado',
  coalesce(sim.recusa(format('select public.lead_volta_encerrar(%L, null)', :'c2')), 'aceitou') like '%não está em Saída%',
  coalesce(sim.recusa(format('select public.lead_volta_encerrar(%L, null)', :'c2')), 'aceitou'));

-- ───────── (2) L-662: o cliente recusou, o time deu a Saída "Recusou · desistiu" e a Retomada pede a ligação ─────────
select sim.lead_novo('Ana X246') as a \gset
select sim.como('backoffice');
select public.backoffice_conversa(:'a', 'atribuir', 'eu');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_responder(:'a', 'O que está faltando para a gente fechar o seu pedido?');
select sim.fila_rodar();
select sim.como('servico');
select sim.cliente_escreve(:'a', 'Não quero, não', false);
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_responder(:'a', 'Obrigado pelo retorno! Se mudar de ideia, vai ser um prazer atender.');
select sim.fila_rodar();
select sim.passa(:'a', '2 days');
select sim.como('backoffice');
select public.lead_sair(:'a', null, 'recusou', 'desistiu', null, null, false)::text as ra \gset
select sim.como('servico');
select sim.fila_rodar();
select sim.passa(:'a', '2 days');
select sim.fila_rodar();
select public._retomada_tick(sim.meio_dia());
select sim.fila_rodar();
select sim.confere('premissa: a Saída "Recusou · desistiu" ligou a Retomada e o D3 saiu',
  (select retomada_passo = 'D3' and funil_destino = 'recusou' from public.mari_conversas where id = :'a'),
  (select coalesce(retomada_passo, 'sem passo') || ' · ' || coalesce(funil_destino, '?') from public.mari_conversas where id = :'a') || ' · ' || :'ra');
select sim.passa(:'a', '1 day 13 hours');

select sim.como('backoffice');
select public.live2_fila()::text as g \gset
select coalesce((select x::text from jsonb_array_elements((:'g')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'), '{}') as l2 \gset
select sim.confere('1 dia sem resposta ao D3: a linha da Live 2.0 é a "Retomada · ligar"',
  (:'l2')::jsonb ->> 'sub' = 'retomada_ligar' and (:'l2')::jsonb ->> 'oque' like 'Retomada:%', left(:'l2', 400));
select sim.confere('quem já está em Saída não vira "O cliente recusou": sem recusa e sem o botão Registrar a Saída',
  not coalesce(((:'l2')::jsonb ->> 'recusa')::boolean, true)
  and not exists (select 1 from jsonb_array_elements((:'l2')::jsonb -> 'acoes') y where y ->> 'a' = 'saida'),
  coalesce((:'l2')::jsonb ->> 'oque', 'sem linha') || ' · ' || coalesce((:'l2')::jsonb ->> 'acoes', ''));
select sim.confere('os botões são os da ligação: Atendeu, Não atendeu e Pular',
  (select count(distinct y -> 'args' ->> 'p_resultado') from jsonb_array_elements((:'l2')::jsonb -> 'acoes') y where y ->> 'fn' = 'retomada_ligacao') = 3,
  coalesce((:'l2')::jsonb ->> 'acoes', 'sem linha'));
select public.retomada_ligacao(:'a', 'pular', 'Não vale ligar') ->> 'resumo' as rp \gset
select sim.fila_rodar();
select sim.como('backoffice');
select public.live2_fila()::text as g2 \gset
select sim.confere('Pular: a linha saiu da Live 2.0',
  not exists (select 1 from jsonb_array_elements((:'g2')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'),
  (select string_agg((x ->> 'sub') || ' · ' || (x ->> 'oque'), ' | ') from jsonb_array_elements((:'g2')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a') || ' · ' || :'rp');
select sim._servico();
