-- NIOGEN | supabase/migrations/0482_live_remarcar_cliente_na_nio.sql | 03/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 03/12/2026 ("Sim, troca"): o cartão da Live do "Preciso remarcar" dizia "reagendar no portal e gravar" — como se o
-- time remarcasse. Com a regra de 03/12 (remarcar/cancelar só pelo cliente, pela Nio; 0480 já orienta o cliente), o cartão passa
-- a dizer "cliente remarca na Nio · confirmar e gravar". O botão segue "reagendar" (gravar a nova data).
-- Só o texto, na view v_jornada como está no ar (remendo por pg_get_viewdef, padrão da 0462); nada mais muda. A view não tem
-- opções (reloptions nulo), então o create or replace não perde nada; mesmas colunas, mesmos tipos.
-- Regra 20: nenhuma situação, vez ou prazo novo. Desempenho: só um literal trocado. Cenário X197.
begin;
do $m$
declare
  v_def   text := pg_get_viewdef('public.v_jornada'::regclass, true);
  v_alvo  text := 'Cliente pediu para remarcar a instalação · reagendar no portal e gravar';
  v_novo  text := 'Cliente pediu para remarcar a instalação · cliente remarca na Nio · confirmar e gravar';
begin
  if position(v_novo in v_def) > 0 then return; end if;   -- já aplicada
  if (length(v_def) - length(replace(v_def, v_alvo, ''))) / length(v_alvo) <> 1 then
    raise exception '0482: v_jornada não tem exatamente um "%"', v_alvo;
  end if;
  execute 'create or replace view public.v_jornada as ' || replace(v_def, v_alvo, v_novo);
end $m$;
commit;
