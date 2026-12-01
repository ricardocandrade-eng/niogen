-- NIOGEN | supabase/migrations/0460_radar_alerta_mes_anterior.sql | 01/12/2026 — Claude Code (Fable 5.2)
-- Achado ao consertar o cenário X140 na virada do mês: o item 39 da conferência (Radar Nio, 0413) só olhava o mês corrente. Uma venda
-- não reconhecida (VI), um cadastro errado (VE) ou uma recompra de novembro que a Nio lança no começo de dezembro não acendia nada —
-- justo na janela em que ainda dá para falar com o Rogério antes do fechamento. Ricardo, 01/12: "Faz o alerta do Radar olhar também
-- o mês anterior".
-- O que muda: só o item 39 de conferencia_itens. A mesma chamada a _radar_indicadores passa a pedir do 1º dia do mês anterior até
-- hoje, e conta o indicador de alarme que tem QUALQUER mês da série acima de zero (antes: só o último ponto, que é o mês corrente).
-- O texto passa a dizer "neste mês ou no anterior". Tela do Radar, tabelas e n8n ficam iguais.
-- Regra 20: (1)–(4) não se aplicam (nenhum lead, estado ou fonte muda); (5) é a própria conferência que fica mais larga. Cenário X179.
-- Desempenho: sem impacto (continua 1 chamada a _radar_indicadores no item). Guia do backoffice: atualizado.
-- Medir em 7 dias: o item acende em dezembro se a Nio lançar VI/VE/recompra de novembro.
begin;

do $$
declare d text := pg_get_functiondef('public.conferencia_itens'::regproc);
  a1 text := $a$public._radar_indicadores(date_trunc('month', now() at time zone 'America/Sao_Paulo')::date, $a$;
  n1 text := $a$public._radar_indicadores((date_trunc('month', now() at time zone 'America/Sao_Paulo') - interval '1 month')::date, $a$;
  a2 text := $a$where (i ->> 'alarme')::boolean and coalesce((i ->> 'valor')::numeric, 0) > 0) z;$a$;
  n2 text := $a$where (i ->> 'alarme')::boolean and exists (select 1 from jsonb_array_elements(case when jsonb_typeof(i -> 'serie') = 'array' then i -> 'serie' else '[]'::jsonb end) s where coalesce((s ->> 'v')::numeric, 0) > 0)) z;$a$;
  a3 text := $a$acima de zero no mês (VI, VE ou recompra)$a$;
  n3 text := $a$acima de zero neste mês ou no anterior (VI, VE ou recompra)$a$;
  a4 text := $a$acima de zero no mês?$a$;
  n4 text := $a$acima de zero neste mês ou no anterior? (0460)$a$;
begin
  if position(n1 in d) > 0 then return; end if;   -- já aplicada
  if (length(d) - length(replace(d, a1, ''))) / length(a1) <> 1 or (length(d) - length(replace(d, a2, ''))) / length(a2) <> 1
     or (length(d) - length(replace(d, a3, ''))) / length(a3) <> 1 or (length(d) - length(replace(d, a4, ''))) / length(a4) <> 1 then
    raise exception '0460: conferencia_itens mudou — refazer o item do Radar a partir da versão no ar';
  end if;
  d := replace(replace(replace(replace(d, a1, n1), a2, n2), a3, n3), a4, n4);
  execute d;
  d := pg_get_functiondef('public.conferencia_itens'::regproc);
  if position(n1 in d) = 0 or position(n2 in d) = 0 or position(n3 in d) = 0 then
    raise exception '0460: o item do Radar não ficou com o mês anterior.';
  end if;
end $$;

commit;
