-- NIOGEN | 0505_live2_toda_linha_tem_baixa.sql | 06/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 06/12: "Não consigo dar saída/baixa nos 32 atendimentos da Live. Não é a primeira vez que reporto isso." →
-- "Pode seguir. ... toda linha que entra na Live 2.0 precisa ter uma forma de dar baixa ... Foi parar na Live? Alguma ação
-- tem que fazer. Fez? Ela sai da Live!"
-- Achado: 29 das 33 linhas eram o resgate da mancha (0492, "🔥 Dentro da mancha da Nio"), de leads que JÁ estão em Saída. A
-- _live2_acoes não tinha ramo para 'mancha_resgate' e caía no "Abrir o cliente" sozinho: nenhum botão fechava a tarefa e dar
-- Saída de novo não muda nada (o lead já está lá). Só saía por coordenada confirmada fora da mancha (0496), reabrindo o lead ou
-- vencendo em 7 dias. A 0496 pôs "Fora da mancha" só na Live 1.0.
-- Agora:
--   1. o resgate ganha três saídas na Live 2.0: "Já chamei ✓" (baixa de 24 h, volta se o cliente não escrever),
--      "Pedi a liberação ✓" (mancha_resgate_decidir … 'reaberto', nota "pedi a liberação à Nio") e "Encerrar o resgate"
--      (motivo da lista → mancha_resgate_decidir … 'descartado'). Reabrir o lead por aqui NÃO: a porta recusa reabrir lead
--      sem cobertura ("refaça a viabilidade") — quando a Nio liberar, o time registra pela ficha, como em toda liberação;
--   2. REGRA GERAL (o furo não volta com a próxima tarefa nova): toda linha da fila que não tem botão que a feche ganha
--      "Feito ✓" (live2_baixa). Não entram: 'responder' (responder é a saída), lead em risco (a baixa não esconde; sai quando o
--      time fala) e estrela ('Tirar a estrela'). Botão que fecha = qualquer um que não seja abrir/assumir/tel/wa/link.
--   3. o cenário X227 cobra os dois: o resgate sai da fila pelos três botões, e nenhuma linha fica só com "abrir".
-- Regra 20: (1) nada muda em etapa/vez/prazo; (2) é ela mesma — toda tarefa da Live tem saída; (3) a baixa grava em
-- live2_baixas com autor; o resgate muda só por função (mancha_resgate_decidir, com decidido_por); o lead não muda;
-- (4) sem fonte nova; (5) sem número novo: o X227 é a conferência (a regra vale no portão, a cada lote).
-- Desempenho: _live2_com_baixa é imutável e percorre só o array de botões da linha (≤ 10) — medir live2_fila antes/depois.

begin;

-- remendo de função: troca um trecho que tem de existir uma vez só (texto exato) — falha alto se a função mudou
create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text, p_vezes int default 1)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> p_vezes then
    raise exception '0505: % mudou — o trecho "%" não foi achado % vez(es)', p_fn, left(p_velho, 80), p_vezes;
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0505: o remendo não entrou em %', p_fn; end if;
end $r$;

-- ───────────── 1. os botões do resgate ─────────────
select pg_temp._remendar('public._live2_acoes(text,text,text,uuid,uuid,text,text,text,jsonb)'::regprocedure, '0505: resgate da mancha',
  $v$  elsif p_sub = 'conferir_rua' then$v$,
  $v$  elsif p_sub = 'mancha_resgate' and p_chave ~ '^[0-9]+$' then   -- 0505: resgate da mancha — já chamei, pedi a liberação ou encerrar
    a := a || jsonb_build_object('a', 'abrir', 'rotulo', 'Abrir o cliente', 'principal', true, 'etapa', 'viab')
           || jsonb_build_object('a', 'rpc', 'fn', 'live2_baixa', 'rotulo', 'Já chamei ✓', 'leve', true,
                                 'args', jsonb_build_object('p_k', coalesce(p_venda::text, 'c:' || p_conversa::text), 'p_como', 'cobrei'))
           || jsonb_build_object('a', 'rpc', 'fn', 'mancha_resgate_decidir', 'rotulo', 'Pedi a liberação ✓',
                                 'confirma', 'O cliente quer e você mandou o pedido de liberação à Nio? A tarefa sai da Live. Quando a Nio liberar, registre na ficha (Viabilidade › A Nio respondeu).',
                                 'args', jsonb_build_object('p_id', p_chave::bigint, 'p_estado', 'reaberto', 'p_nota', 'pedi a liberação à Nio'))
           || jsonb_build_object('a', 'rpc', 'fn', 'mancha_resgate_decidir', 'rotulo', 'Encerrar o resgate', 'leve', true,
                                 'pede', jsonb_build_object('arg', 'p_nota', 'titulo', 'Encerrar o resgate — por quê?',
                                   'opcoes', jsonb_build_array('Não quis', 'Não atendeu 3×', 'Fora da mancha (conferi no mapa)', 'Já é cliente / tem pedido Nio', 'Outro')),
                                 'args', jsonb_build_object('p_id', p_chave::bigint, 'p_estado', 'descartado', 'p_nota', null));
  elsif p_sub = 'conferir_rua' then$v$);

-- ───────────── 2. regra geral: linha sem botão que feche ganha "Feito ✓" ─────────────
create or replace function public._live2_com_baixa(p_acoes jsonb, p_k text, p_tipo text, p_risco boolean, p_fontes jsonb)
returns jsonb language sql immutable as $$
  select case
    when p_k is null or p_k like 'p:%' or p_tipo = 'responder' or coalesce(p_risco, false)
      or exists (select 1 from jsonb_array_elements_text(coalesce(p_fontes, '[]'::jsonb)) f where f like 'estrela%')
      or exists (select 1 from jsonb_array_elements(coalesce(p_acoes, '[]'::jsonb)) b
                  where coalesce(b ->> 'a', '') not in ('abrir', 'assumir', 'tel', 'wa', 'link'))
      then coalesce(p_acoes, '[]'::jsonb)
    else coalesce(p_acoes, '[]'::jsonb) || jsonb_build_object('a', 'rpc', 'fn', 'live2_baixa', 'rotulo', 'Feito ✓', 'leve', true,
                                                                'args', jsonb_build_object('p_k', p_k, 'p_como', 'cobrei'))
  end
$$;
comment on function public._live2_com_baixa(jsonb, text, text, boolean, jsonb) is
  '0505 (Ricardo, 06/12: "Foi parar na Live? Alguma ação tem que fazer. Fez? Ela sai da Live!"): toda linha da Live 2.0 tem um botão que a fecha; sem nenhum, ganha "Feito ✓" (live2_baixa). Cobrado pelo X227.';

select pg_temp._remendar('public.live2_fila()'::regprocedure, '_live2_com_baixa(',
  $v$'acoes', f.acoes, 'pode_adiar'$v$,
  $v$'acoes', public._live2_com_baixa(f.acoes, f.k, f.tipo, f.risco, f.fontes) /* 0505 */, 'pode_adiar'$v$);
-- os botões repetidos dos vários avisos do mesmo lead se juntam por função + argumentos; o estado entra na chave, senão
-- "Pedi a liberação ✓" e "Encerrar o resgate" (mesma função, estados diferentes) viram um botão só
select pg_temp._remendar('public.live2_fila()'::regprocedure, '''p_estado'', '''')',
  $v$coalesce(b0 -> 'args' ->> 'p_venda', '')$v$,
  $v$coalesce(b0 -> 'args' ->> 'p_venda', '') || coalesce(b0 -> 'args' ->> 'p_estado', '')$v$, 2);

commit;
