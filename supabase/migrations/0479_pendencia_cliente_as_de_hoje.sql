-- NIOGEN | supabase/migrations/0479_pendencia_cliente_as_de_hoje.sql | 03/12/2026 — Claude Code (Opus 5.5)
-- Complemento da 0478: o gatilho os_andamento_pendencia_cliente só age quando a OS muda, e a leitura repetida da Consulta OS não
-- grava nada. As OS que JÁ estavam em "Pendência Cliente" antes da 0478 (hoje: L-644 · OS 12415506 · 7065 e L-946 · OS 12436072 ·
-- 7029) ficariam sem a marca na venda e sem a orientação ao cliente. Aqui elas passam uma vez pelo gatilho (UPDATE OF pendencia
-- dispara mesmo sem mudar o valor): a venda ganha a pendência, o lead vai para "Pendência da Nio" e a Mari orienta (código
-- conhecido), respeitando as 9h–21h e a janela de 24 h (fora dela, template; sem template aprovado, a mensagem fica bloqueada e
-- aparece em Live › Conferir para o time mandar à mão).
-- Só vendas em andamento (o próprio gatilho confere: 1_vendido, 2_aguardando_instalacao). Regra 20: mesmas notas da 0478.
-- Cenário: X194 (o gatilho); esta migration não cria regra.
begin;
update public.os_andamento
   set pendencia = pendencia
 where estado = 'pendencia_cliente' and venda_id is not null and nullif(btrim(coalesce(pendencia, '')), '') is not null;
commit;
