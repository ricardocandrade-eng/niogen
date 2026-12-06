-- id: X225
-- titulo: 0503 (Ricardo, 05/12, caso L-957: "faz o NIOGEN avisar quando a mensagem falhar" → "Celular + faixa" · "Quem mandou"): mensagem recusada pelo WhatsApp vira push no celular de quem mandou, uma vez por sequência; a recusa de mensagem automática (sem autor) vai para admin e backoffice; depois de uma entregue, a sequência é outra
-- tipo: atual
select sim.lead_novo('Ana X225') as c \gset
select sim.cliente_escreve(:'c', 'oi, quero saber da internet');
select sim.fila_rodar();
select sim._conv(:'c') as cw \gset

-- celulares cadastrados: um admin e um backoffice
select sim.como('servico');
insert into public.push_subscriptions (perfil, endpoint, keys, ativo)
select id, 'https://push.invalid/X225-' || perfil, '{"p256dh":"x","auth":"y"}'::jsonb, true
  from (select distinct on (perfil) id, perfil from public.usuarios where perfil in ('admin', 'backoffice') and ativo order by perfil, id) u;

-- o 2 · Entrada manda o espelho do Chatwoot junto com a mensagem (aqui, o sim.cw como está)
-- 1) o backoffice responde pela conversa e o WhatsApp recusa
select sim.como('backoffice');
select public.backoffice_responder(:'c', 'Oi, Ana! Tudo certo por aí?', false, null) ->> 'ok' as r1 \gset
select sim.fila_rodar();
select sim.como('servico');
select extract(epoch from max(feita_em)) as em1 from public.chatwoot_acoes where conversa_id = :'c' and tipo = 'mensagem' and status = 'feita' \gset
select sim.confere('a resposta do backoffice saiu da fila', :'r1' = 'true' and :'em1' <> '', :'r1');
select public.mari_chatwoot_sync(w.conv, w.status, w.agente, w.time_nome, w.etiquetas,
  jsonb_build_object('id', 990225001, 'dir', 'out', 'status', 'failed', 'em', :'em1'::numeric)) as s1 from sim.cw w where w.conv = :'cw' \gset
select sim.confere('a recusa ficou gravada na mensagem', (select status from public.mari_msg_cw where cw_msg_id = 990225001) = 'falhou', null);

select public.push_pendentes(null)::text as p1 \gset
select sim.confere('push só no celular de quem mandou (o backoffice), com o L-n e o que fazer',
  (select count(*) from jsonb_array_elements(:'p1'::jsonb) x where x -> 'payload' ->> 'gatilho' = 'msg_falhou') = 1
  and exists (select 1 from jsonb_array_elements(:'p1'::jsonb) x
               where x -> 'payload' ->> 'tag' = 'msg_falhou:' || :'c' || ':990225001'
                 and x ->> 'endpoint' = 'https://push.invalid/X225-backoffice'
                 and x -> 'payload' ->> 'corpo' like '%L-%Ligue antes de mandar outra.%'
                 and x -> 'payload' ->> 'url' = 'conversas.html?de=push#c=' || :'c'),
  :'p1');

select public.push_pendentes(null)::text as p2 \gset
select sim.confere('não repete a mesma sequência',
  not exists (select 1 from jsonb_array_elements(:'p2'::jsonb) x where x -> 'payload' ->> 'gatilho' = 'msg_falhou'), :'p2');

-- 2) uma mensagem é entregue depois: a sequência acabou
select public.mari_chatwoot_sync(w.conv, w.status, w.agente, w.time_nome, w.etiquetas,
  jsonb_build_object('id', 990225002, 'dir', 'out', 'status', 'delivered', 'em', :'em1'::numeric + 300)) as s2 from sim.cw w where w.conv = :'cw' \gset
select sim.confere('entregue depois da recusa: nada a avisar',
  not exists (select 1 from public._msg_falhou_ativas() f where f.conversa_id = :'c'), null);

-- 3) recusa de mensagem automática (ninguém do time mandou): admin e backoffice
select public.mari_chatwoot_sync(w.conv, w.status, w.agente, w.time_nome, w.etiquetas,
  jsonb_build_object('id', 990225003, 'dir', 'out', 'status', 'failed', 'em', :'em1'::numeric + 600)) as s3 from sim.cw w where w.conv = :'cw' \gset
select public.push_pendentes(null)::text as p3 \gset
select sim.confere('sequência nova, sem autor: vai para admin e backoffice',
  (select count(*) from jsonb_array_elements(:'p3'::jsonb) x
    where x -> 'payload' ->> 'tag' = 'msg_falhou:' || :'c' || ':990225003'
      and x ->> 'endpoint' in ('https://push.invalid/X225-admin', 'https://push.invalid/X225-backoffice')) = 2,
  :'p3');

-- 4) o cliente escreve depois da recusa: some
select public.mari_chatwoot_sync(w.conv, w.status, w.agente, w.time_nome, w.etiquetas,
  jsonb_build_object('id', 990225004, 'dir', 'in', 'status', 'sent', 'em', :'em1'::numeric + 900)) as s4 from sim.cw w where w.conv = :'cw' \gset
select sim.confere('o cliente escreveu: nada a avisar',
  not exists (select 1 from public._msg_falhou_ativas() f where f.conversa_id = :'c'), null);
