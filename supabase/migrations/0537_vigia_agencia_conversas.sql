-- NIOGEN | supabase/migrations/0537_vigia_agencia_conversas.sql | 14/12/2026 — Claude Code (Opus 5.5)
-- A 0536 criou duas funções que atendem a agência (agencia_conversas_lista e agencia_conversa) e não as pôs na lista das conferidas
-- da vigia (agencia_leituras_indevidas): a conferência diária acusaria "atende a agência e não foi conferida". Não havia vazamento:
-- o recorte por agência, a máscara e a recusa das conversas de outra agência estão provados no cenário X257.
-- Achado pela rodada completa do portão (X87, X88, X135, X173 e X229). Mesmo remendo da 0454, 0501 e 0515.

begin;
set local lock_timeout = '8s';

do $$
declare d text := pg_get_functiondef('public.agencia_leituras_indevidas'::regproc);
begin
  if position('''agencia_conversas_lista''' in d) > 0 then return; end if;
  if regexp_count(d, 'funcoes_ok text\[\] := array\[') <> 1 then
    raise exception '0537: agencia_leituras_indevidas mudou — refazer a lista das funções conferidas a partir da versão no ar';
  end if;
  d := regexp_replace(d, 'funcoes_ok text\[\] := array\[',
                      'funcoes_ok text[] := array[''agencia_conversas_lista'', ''agencia_conversa'', ');   -- 0537
  execute d;
end $$;

commit;
