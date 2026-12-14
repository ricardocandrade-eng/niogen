-- NIOGEN | supabase/migrations/0530_cadencia_sem_trabalho_repetido.sql | 11/12/2026 — Claude Code (Opus 5.5)
-- P022 (Ricardo, 11/12: "Sim, preparar"). A cadência de todas as conversas (v_mari_cadencia) levava ~6,5 s e o topo da tela Mari
-- (mari_ao_vivo) ~6 s, com limite de 8 s no banco. Só velocidade: nenhum resultado muda.
-- O que muda:
--  (1) mari_proximo_horario: hora vazia devolve vazio na entrada. Antes procurava 21 dias seguidos para devolver o mesmo vazio
--      (é o caso do F4 desligado e das cutucadas pausadas): 1.500 das 1.900 leituras da janela eram isso.
--  (2) mari_janela_toque: com "todos os dias" ligado, não calcula mais a janela por dia da semana e feriado, que era descartada.
--  (3) mari_ao_vivo: "em negociação" lê a v_mari_quadro_jornada (as mesmas linhas e colunas, sem a cadência). O próximo toque segue
--      na v_mari_quadro, que é quem tem a cadência.
-- Prova na cópia (670 conversas): mari_cadencia_avaliar em 8 instantes (dia, madrugada, domingo, Natal) = 4.663 linhas iguais;
-- janela dos dois modos em 426 dias × 4 cidades igual; mari_ao_vivo igual. Regra 19: 4,4 → 1,2 s e 5,0 → 1,4 s (perfil admin).
-- Regra 20: (1)–(3) não toca estado nem envio, só o custo da conta · (4) mesmas fontes: config_regras.mari_horario_toques, time_horario
-- e config_feriados · (5) sem número novo. Cenário X252.
begin;
set local lock_timeout = '8s';

do $m$
declare
  d text := pg_get_functiondef('public.mari_proximo_horario(timestamptz,text)'::regprocedure);
  p text := E'(\\r?\\nbegin\\r?\\n)(  for i in 0\\.\\.20 loop)';
begin
  if d ~ 'if p_ts is null then return null' then return; end if;
  if regexp_count(d, p) <> 1 then raise exception '0530: mari_proximo_horario não é a esperada'; end if;
  execute regexp_replace(d, p, E'\\1  if p_ts is null then return null; end if;   -- 0530\n\\2');
end $m$;

create or replace function public.mari_janela_toque(p_dia date, p_cidade text default null::text, out abre timestamp without time zone, out fecha timestamp without time zone)
returns record language sql stable set search_path to 'public' as $function$
  -- 0530: a janela do dia (feriado, dia da semana) só é calculada quando "todos os dias" está desligado
  select case when coalesce((h.v ->> 'todos_os_dias')::boolean, false) then p_dia + coalesce((h.v ->> 'abre')::interval, interval '6 hours')
              else (select j.abre from public.mari_janela_dia(p_dia, p_cidade) j) end,
         case when coalesce((h.v ->> 'todos_os_dias')::boolean, false) then p_dia + coalesce((h.v ->> 'fecha')::interval, interval '24 hours')
              else (select j.fecha from public.mari_janela_dia(p_dia, p_cidade) j) end
    from (select (select valor from public.config_regras where chave = 'mari_horario_toques') as v) h
$function$;

do $m$
declare
  d text := pg_get_functiondef('public.mari_ao_vivo()'::regprocedure);
  p text := E'(into v_neg\\r?\\n    from public\\.v_mari_quadro) q(\\r?\\n)';
begin
  if d ~ E'into v_neg\\r?\\n    from public\\.v_mari_quadro_jornada q' then return; end if;
  if regexp_count(d, p) <> 1 then raise exception '0530: mari_ao_vivo não é a esperada'; end if;
  execute regexp_replace(d, p, E'\\1_jornada q\\2');
end $m$;

commit;
