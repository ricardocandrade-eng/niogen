-- id: X188
-- titulo: Mari (0472, caso L-927): o toque em "Não tenho interesse" cala a Mari mesmo quando a linha da fila não está em "enviado" (já em opt_out pelo webhook, ou recolocada na fila) e em conversa que nasce com essa frase; conversa normal segue igual
-- tipo: atual
-- Ricardo, 02/12: "Quando o lead L-927 clica em 'Não tenho interesse', a Mari não pode seguir a conversa dessa forma".
select sim.como('servico');
update public.config_regras set valor = '{"ligado": true}'::jsonb where chave = 'fila_vero_mari_no_disparo';
insert into public.fila_vero (nome, telefone, segmento, status, toques, codigo, lugar)
values ('Ana X188', '5532988620001', 'instalado', 'opt_out', 0, 'x188a001', 'na Rua das Flores'),
       ('Bia X188', '5532988620002', 'instalado', 'apto', 0, 'x188b002', 'na Rua Halfeld');

-- 1) o caso L-927: a linha já foi para opt_out (o webhook do disparo chegou antes) e a Mari recebe o toque
select (public.mari_entrada('5532988620001', 'Ana', 'Não tenho interesse', 'whatsapp', null, '970001', null) ->> 'silencio') as x188_a \gset
select sim.confere('linha em opt_out: a Mari não responde o "Não tenho interesse"', :'x188_a' = 'true', :'x188_a');
select sim.confere('linha em opt_out: a conversa fica como não contatar',
  (select coalesce(nao_contatar, false) from public.mari_conversas where chatwoot_conversation_id = '970001'), 'não marcou');

-- 2) linha fora do estado esperado (apto, como a recolocada na fila)
select (public.mari_entrada('5532988620002', 'Bia', 'Não tenho interesse', 'whatsapp', null, '970002', null) ->> 'silencio') as x188_b \gset
select sim.confere('linha em apto: a Mari não responde o "Não tenho interesse"', :'x188_b' = 'true', :'x188_b');

-- 3) telefone fora da fila, conversa que nasce com a frase do botão
select (public.mari_entrada('5532988620003', 'Caio', 'Não tenho interesse.', 'whatsapp', null, '970003', null) ->> 'silencio') as x188_c \gset
select sim.confere('conversa que nasce com "Não tenho interesse" não recebe a abertura', :'x188_c' = 'true', :'x188_c');
select sim.confere('nenhuma fala da Mari nas três conversas',
  not exists (select 1 from public.mari_turnos t join public.mari_conversas c on c.id = t.conversa_id
               where c.chatwoot_conversation_id in ('970001', '970002', '970003') and t.papel = 'mari'), 'a Mari falou');

-- 4) o resto segue igual: lead novo que diz "Oi" é atendido; frase longa com "não tenho interesse" no meio não é o botão
select (public.mari_entrada('5532988620004', 'Davi', 'Oi, quero saber da fibra', 'whatsapp', null, '970004', null) ->> 'silencio') as x188_d \gset
select sim.confere('lead novo que diz "Oi" continua sendo atendido', :'x188_d' = 'false', :'x188_d');
select (public.mari_entrada('5532988620005', 'Eva', 'Agora não tenho interesse em trocar, mas quanto custa o de 1 giga?', 'whatsapp', null, '970005', null) ->> 'silencio') as x188_e \gset
select sim.confere('frase longa com "não tenho interesse" no meio não cala pela regra do botão', :'x188_e' = 'false', :'x188_e');
