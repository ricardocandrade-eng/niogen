-- NIOGEN | supabase/migrations/0544_nada_a_responder_tira_o_alarme.sql | 15/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 15/12 (L-1370): "Está preso na Live e não consigo dar baixa". O cliente escreveu "Eu já sou cliente", a Mari respondeu e
-- encerrou, o Ricardo marcou "Nada a responder" às 7h54 — e a linha "Reclamação ou já cliente Nio · humano agora" continuou.
-- Os alarmes lidos na fala do cliente (golpe, reclamação ou já cliente, desconto, "não pedi") só caíam com uma mensagem de pessoa
-- depois dela: a 0143 fez dispensada_em contar como resposta (ult_resp), mas não nesses alarmes.
-- O que muda: em v_jornada_base o alarme só vale para fala posterior também ao "Nada a responder". Se o cliente escrever de novo
-- algo que acende o alarme, ele volta (menos o já cliente Nio que insiste: esse segue silenciado pela 0261).
-- Regra 20: nenhum estado, evento ou número novo; a baixa passa pela porta (backoffice_conversa_dispensar) como antes; conferência:
-- sem item novo. Regra 19: uma comparação a mais com coluna já lida da mesma linha, plano igual. Remendo pela definição no ar, com
-- as opções da view repostas. Cenário X263.
begin;

do $m$
declare
  v_def  text := replace(pg_get_viewdef('public.v_jornada_base'::regclass, true), E'\r', '');
  v_opt  text := (select array_to_string(reloptions, ', ') from pg_class where oid = 'public.v_jornada_base'::regclass);
  v_alvo text := $a$t.created_at > COALESCE(l.ult_humano, '-infinity'::timestamp with time zone) AND (t.texto ~* $a$;
  v_novo text := $a$t.created_at > COALESCE(GREATEST(l.ult_humano, c_1.dispensada_em), '-infinity'::timestamp with time zone) AND (t.texto ~* $a$;
begin
  if position('GREATEST(l.ult_humano, c_1.dispensada_em)' in v_def) > 0 then return; end if;   -- já aplicada
  if (length(v_def) - length(replace(v_def, v_alvo, ''))) / length(v_alvo) <> 1 then
    raise exception '0544: v_jornada_base não tem exatamente um filtro dos alarmes da fala';
  end if;
  execute 'create or replace view public.v_jornada_base' || coalesce(' with (' || v_opt || ')', '') || ' as ' || replace(v_def, v_alvo, v_novo);
end $m$;

commit;
