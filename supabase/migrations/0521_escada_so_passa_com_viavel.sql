-- NIOGEN | supabase/migrations/0521_escada_so_passa_com_viavel.sql | 10/12/2026 — Claude Code (Fable 5.2)
-- Ricardo, 10/12 (Ficha, L-1308): "a Escada e a Jornada da Venda não conversam entre si… na escada ele está com a etapa
-- Viabilidade verde e parado em Pré Qualificado em amarelo. E na jornada ele está parado na viabilidade… As duas precisam estar
-- alinhadas, inclusive com cores." Decisão: "Banco e Ficha".
-- Achado (produção, 128 leads em andamento): a etapa da v_leads sobe para Pré-qualificado quando o cliente "viu os planos"
-- (funil_etapa), sem olhar a resposta do portal. 13 leads estavam em Pré-qualificado com o portal em "sem viabilidade",
-- "indisponível" ou "não encontrado" (L-1308, L-1309, L-1290…); e 7 no inverso: portal viável, parados em Viabilidade porque
-- ainda não viram os planos (L-1307, L-1278…). A Jornada da Ficha lê o fato (nio_viab_resultado) e contava outra história.
-- Agora, na v_leads:
--   · Pré-qualificado sem "viável" do portal (conversa ou venda)  → a etapa é Viabilidade;
--   · Atendimento ou Viabilidade com "viável" do portal           → a etapa é Pré-qualificado.
--   · Qualificado: como era (só os 200 m/mancha descem para Viabilidade, com "conferir") — live_conferir lê essa etapa.
-- SÓ A POSIÇÃO muda (etapa, etapa_nome, etapa_ordem, etapa_parou). O status, a vez, o prazo e a situação continuam calculados
-- pela etapa de antes (coluna interna etapa_st): a Live, a porta e a cadência não mudam. O texto dos dois degraus acompanha.
-- Regra 20: (1) etapa, status, vez e prazo continuam em todo lead; (2) nenhum estado novo — quem cobrava continua cobrando;
--   (3) nada é gravado: a etapa é leitura da view; (4) a viabilidade tem uma fonte só, o portal (nio_viab_resultado);
--   (5) sem estado, tabela ou número novo — não pede item na conferência. X243 confere.
-- Regra 19: uma comparação a mais por lead na mesma view; plano medido no X153/X154 (orçamento de 20 MB).

begin;
set local lock_timeout = '8s';

do $m$
declare
  d      text := pg_get_viewdef('public.v_leads'::regclass, true);
  v_opt  text := (select array_to_string(reloptions, ', ') from pg_class where oid = 'public.v_leads'::regclass);
  v_f    text := $v$AS so_200m,$v$;
  v_when text := $v$WHEN (e0.etapa = ANY (ARRAY['pre_qualificado'::text, 'qualificado'::text])) AND NOT f.tem_os AND NOT f.instalada AND (f.fora_cob OR e0.etapa = 'qualificado'::text AND f.so_200m) THEN 'viabilidade'::text$v$;
  v_ini  text := $v$CROSS JOIN LATERAL ( SELECT x.status,$v$;
  v_fim  text := E'OFFSET 0) s\n';
  p1 int; p2 int; seg text; seg2 text; d2 text;
begin
  if position('etapa_st' in d) > 0 then return; end if;   -- já aplicada
  if (length(d) - length(replace(d, v_f, ''))) / length(v_f) <> 1
     or (length(d) - length(replace(d, v_when, ''))) / length(v_when) <> 1
     or (length(d) - length(replace(d, v_ini, ''))) / length(v_ini) <> 1 then
    raise exception '0521: v_leads mudou — so_200m, a regra da etapa ou o bloco do status não foi achado uma vez só';
  end if;

  -- 1. o fato: o portal disse "viável" (na conversa ou na venda)
  d2 := replace(d, v_f, v_f || $v$
            COALESCE(c.nio_viab_resultado, ''::text) = 'viavel'::text OR COALESCE(v.nio_viab_resultado, ''::text) = 'viavel'::text AS viab_ok,$v$);

  -- 2. a etapa nova, e a de antes guardada em etapa_st (é ela que decide o status)
  d2 := replace(d2, v_when, '@@0521@@');
  d2 := regexp_replace(d2, '@@0521@@(\s+ELSE e0\.etapa\s+END) AS etapa,',
    v_when || $v$
                    WHEN e0.etapa = 'pre_qualificado'::text AND NOT f.viab_ok THEN 'viabilidade'::text
                    WHEN (e0.etapa = ANY (ARRAY['atendimento'::text, 'viabilidade'::text])) AND f.viab_ok AND NOT f.fora_cob THEN 'pre_qualificado'::text
                    ELSE e0.etapa
                END AS etapa,
                CASE
                    $v$ || v_when || $v$
                    ELSE e0.etapa
                END AS etapa_st,$v$);
  if position('@@0521@@' in d2) > 0 or position('AS etapa_st,' in d2) = 0 then
    raise exception '0521: o fim da regra da etapa (ELSE e0.etapa END AS etapa) não foi achado';
  end if;

  -- 3. o status e a base do prazo continuam pela etapa de antes
  p1 := position(v_ini in d2);
  p2 := position(v_fim in substr(d2, p1));
  if p2 = 0 then raise exception '0521: o fim do bloco do status (OFFSET 0) s) não foi achado'; end if;
  seg := substr(d2, p1, p2);
  seg2 := regexp_replace(seg, '\me\.etapa\M', 'e.etapa_st', 'g');
  if (length(seg2) - length(seg)) <> 5 * length('_st') then
    raise exception '0521: esperava 5 usos de e.etapa no bloco do status, achei %', (length(seg2) - length(seg)) / length('_st');
  end if;
  d2 := substr(d2, 1, p1 - 1) || seg2 || substr(d2, p1 + p2);

  execute 'create or replace view public.v_leads' || coalesce(' with (' || v_opt || ')', '') || ' as ' || d2;

  d := pg_get_viewdef('public.v_leads'::regclass, true);
  if position('viab_ok' in d) = 0 or position('etapa_st' in d) = 0 then raise exception '0521: o remendo não entrou'; end if;
end $m$;

-- 4. o texto dos dois degraus (dica da Escada na Ficha e no Funil)
update public.config_lead set ajuda = 'Temos o CEP e estamos vendo se a Nio atende a cidade e a fachada. O lead só sai daqui com o "viável" do portal da Nio — mesmo que já tenha visto os planos.'
 where tipo = 'etapa' and codigo = 'viabilidade';
update public.config_lead set ajuda = 'O portal da Nio disse "viável" para o endereço. Falta o cliente ver os planos, escolher e mandar os dados.'
 where tipo = 'etapa' and codigo = 'pre_qualificado';

commit;
