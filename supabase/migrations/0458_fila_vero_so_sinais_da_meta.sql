-- NIOGEN | supabase/migrations/0458_fila_vero_so_sinais_da_meta.sql | 01/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 01/12 (a guarda pausou o disparo às 12h07 com "Não tenho interesse" do dia em 17,5 %): "Mas o 'Não tenho interesse' é um
-- dos botões do template? Para a Meta não passa como interação normal do cliente?" → "Pode religar hoje com 250. E é importante
-- que para os clientes que clicam no botão 'Não tenho interesse' sejam marcados como 'Cliente pediu para parar' e que sejam
-- marcados assim no banco para não dispararmos novas mensagens. O que precisamos administrar é a qualidade Green de acordo com
-- as regras da Meta. Ajuste as nossas regras pra isso."
--
-- O botão é uma resposta rápida (QUICK_REPLY) do template, não o descadastro de marketing da Meta: o toque chega como resposta do
-- cliente. A qualidade do número cai com bloqueio e denúncia, que o botão evita. Então o disparo passa a se guiar só pelo que a
-- Meta mede e devolve:
--   PAUSA NA HORA (guarda, de hora em hora — sem mudança): número YELLOW/RED (fila_vero_pausa_qualidade) ou fora de CONNECTED;
--     todos os templates nio_fv_* rebaixados ou fora de APPROVED.
--   RAMPA (+100 a cada 2 dias até 500, sem mudança no resto): GREEN o tempo todo na janela, zero 131050 (o cliente parou o
--     marketing da empresa pelo próprio WhatsApp), nenhum template rebaixado, abaixo do teto do tier.
--   SAI: a pausa por "Não tenho interesse" do dia > 15 % (0267, guarda item 3) e a trava da rampa por "Não tenho interesse"
--     ≥ 10 % (max_optout). A taxa continua medida e mostrada (rampa.optout), só não trava mais.
-- Quem toca "Não tenho interesse" (ou escreve SAIR/PARAR…) já era opt_out — status final (fila_vero_mudar recusa sair dele) e a
-- rodada só escolhe apto/enviado, telefone único na tabela: nunca mais recebe. Muda o motivo gravado, que passa a dizer
-- "Cliente pediu para parar: <o que ele tocou/escreveu>", e as 76 linhas opt_out de antes ganham o mesmo começo.
-- Fica como está: a faixa B sair do disparo quando rende 2x mais opt-out que a A (escolha de lista, não pausa).
--
-- Regra 20: (1) não cria estado de lead; (2) a pausa por qualidade continua com saída (religar pelo admin); (3) status só por
-- fila_vero_mudar e fila_vero_ligar; (4) a fonte da qualidade é a leitura da Meta; (5) a conferência da Fila Vero não muda.
-- Remendo no lugar (pg_get_functiondef + troca conferida), como a 0286 ensinou: se o texto da produção mudou, a migration para.

begin;

do $mig$
declare d text; n text;
begin
  -- 1) guarda: sai o item 3 (pausa por "Não tenho interesse" do dia)
  d := pg_get_functiondef('public.fila_vero_guarda(jsonb)'::regprocedure);
  n := regexp_replace(d,
         '  -- 3\) "Não tenho interesse" do dia acima do limite → pausa\r?\n.*?(  perform public\.fila_vero_escolher_vencedor\(\);)',
         E'  -- 3) 0458: "Não tenho interesse" não pausa — é resposta do cliente ao template, não sinal da Meta\n\\1');
  if n = d then raise exception '0458: fila_vero_guarda não tem o item 3 esperado — conferir a produção'; end if;
  execute n;

  -- 2) rampa: sai a trava do "Não tenho interesse" (max_optout)
  d := pg_get_functiondef('public.fila_vero_rampa()'::regprocedure);
  n := regexp_replace(d,
         '  elsif coalesce\(v_tx, 0\) >= coalesce\(\(rp ->> ''max_optout''\)::numeric, 0\.10\) then\r?\n.*?(  elsif v_ritmo >= v_teto then)',
         '\1');
  if n = d then raise exception '0458: fila_vero_rampa não tem a trava max_optout esperada — conferir a produção'; end if;
  execute n;

  -- 3) webhook: o motivo do opt-out pelo cliente vira "Cliente pediu para parar: …"
  d := pg_get_functiondef('public.fila_vero_webhook(jsonb)'::regprocedure);
  n := replace(d, $q$left('cliente: ' || txt, 200)$q$, $q$left('Cliente pediu para parar: ' || txt, 200)$q$);
  if n = d then raise exception '0458: fila_vero_webhook sem o motivo "cliente: " esperado — conferir a produção'; end if;
  execute n;
end $mig$;

-- config da rampa: saem as chaves das travas de "Não tenho interesse"
update public.config_regras
   set valor = (valor - 'max_optout' - 'pausa_optout_dia' - 'min_entregues_dia')
               || jsonb_build_object('regras', 'só sinais da Meta (0458): pausa = número YELLOW/RED ou fora do ar, ou todos os templates rebaixados; sobe = GREEN, zero 131050, template ok'),
       atualizado_em = now()
 where chave = 'fila_vero_rampa';

-- as linhas que já saíram pelo cliente ganham o mesmo motivo (o histórico em fila_vero_eventos fica como estava)
update public.fila_vero
   set motivo = 'Cliente pediu para parar: ' || substr(motivo, length('cliente: ') + 1)
 where status = 'opt_out' and motivo like 'cliente: %';

commit;
