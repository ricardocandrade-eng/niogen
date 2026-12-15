-- id: X264
-- titulo: 0545 (L-1249, Ricardo 15/12): "Mensagem não saiu" sai da Live quando o mesmo texto é enviado depois, e a linha tem "Já mandei" e "Descartar"; outra mensagem do time não apaga o aviso
-- tipo: atual
select sim.lead_novo('Ana X264') as c \gset
select sim.como('servico');
insert into public.chatwoot_acoes (grupo, ordem, momento, conversa_id, chatwoot_conversation_id, tipo, status, erro, payload)
select gen_random_uuid(), 2, 'instalacao', id, chatwoot_conversation_id, 'mensagem', 'bloqueada', 'janela de 24 h fechada',
       '{"content":"Texto do remarcar","rotulo":"preciso remarcar","texto_chave":"bo_instalacao_remarcar"}' from public.mari_conversas where id = :'c'
returning id as b1 \gset
select sim.como('backoffice');
select x -> 'acoes' as ac from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'c' and x ->> 'sub' = 'manual' \gset
select sim.confere('a linha tem Já mandei e Descartar, com o id da mensagem',
  (select count(*) from jsonb_array_elements(:'ac'::jsonb) a where a ->> 'fn' = 'backoffice_acao_manual' and a -> 'args' ->> 'p_id' = :'b1' and a ->> 'rotulo' in ('Já mandei', 'Descartar')) = 2, :'ac');

-- outra mensagem do time não apaga
select sim.como('servico');
insert into public.chatwoot_acoes (grupo, ordem, momento, conversa_id, chatwoot_conversation_id, tipo, payload)
select gen_random_uuid(), 2, 'responder', id, chatwoot_conversation_id, 'mensagem', '{"content":"Bom dia!","como":"humano"}' from public.mari_conversas where id = :'c' returning id as m1 \gset
update public.chatwoot_acoes set status = 'feita', feita_em = now() where id = :m1;
select sim.confere('outra fala do time não apaga o aviso', (select status from public.chatwoot_acoes where id = :b1) = 'bloqueada', 'apagou');

-- o mesmo texto saiu: apaga sozinho
insert into public.chatwoot_acoes (grupo, ordem, momento, conversa_id, chatwoot_conversation_id, tipo, payload)
select gen_random_uuid(), 2, 'instalacao', id, chatwoot_conversation_id, 'mensagem', '{"content":"Texto do remarcar, versão nova","texto_chave":"bo_instalacao_remarcar"}' from public.mari_conversas where id = :'c' returning id as m2 \gset
select sim.confere('enquanto não sai, o aviso fica', (select status from public.chatwoot_acoes where id = :b1) = 'bloqueada', 'apagou cedo');
update public.chatwoot_acoes set status = 'feita', feita_em = now() where id = :m2;
select sim.confere('o mesmo texto saiu: a bloqueada foi substituída',
  (select status = 'cancelada' and erro like '%0545%' from public.chatwoot_acoes where id = :b1), (select status from public.chatwoot_acoes where id = :b1));
select sim.como('backoffice');
select sim.confere('a linha saiu da fila', not exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'c' and x ->> 'sub' = 'manual'), 'continua');

-- Descartar pela Live
select sim.como('servico');
insert into public.chatwoot_acoes (grupo, ordem, momento, conversa_id, chatwoot_conversation_id, tipo, status, erro, payload)
select gen_random_uuid(), 2, 'instalacao', id, chatwoot_conversation_id, 'mensagem', 'bloqueada', 'janela de 24 h fechada', '{"content":"Outro texto","rotulo":"outro aviso"}' from public.mari_conversas where id = :'c' returning id as b2 \gset
select sim.como('backoffice');
select public.backoffice_acao_manual(:b2, false);
select sim.confere('Descartar tira a linha e não registra contato',
  not exists (select 1 from jsonb_array_elements(public.live2_fila() -> 'fila') x where x ->> 'conversa_id' = :'c' and x ->> 'sub' = 'manual')
  and not exists (select 1 from public.contatos_cliente where conversa_id = :'c' and resumo like 'enviado à mão%'), 'ficou ou contou contato');
