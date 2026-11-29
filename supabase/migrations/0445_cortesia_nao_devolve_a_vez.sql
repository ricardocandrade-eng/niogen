-- NIOGEN | supabase/migrations/0445_cortesia_nao_devolve_a_vez.sql | 28/11/2026 — Claude Code (Fable 5.2)
-- Ricardo, 28/11 (caso Maurício): o cliente disse "me aguarda até a semana que vem", o time respondeu "Combinado então! … ótimo
-- final de semana" e o cliente fechou com "Vc tb🥰". A Live 2.0 abriu "Cliente escreveu · responder". Debate: opção A —
-- "A, mas separada dos outros dois".
-- Causa (lida nas regras no ar): a vez é do time sempre que a ÚLTIMA fala é do cliente (v_leads). A cutucada (_cutucada) e a
-- volta sozinha para a Mari (_conversas_volta_mari) só valem quando o TIME falou por último. Com uma cortesia no fim, a conversa
-- ficava com o time, "sua vez", sem prazo, até alguém agir — e o "Nada a responder" só tira o aviso, não muda a vez.
-- A regra nova: DESPEDIDA DE CORTESIA NÃO DEVOLVE A VEZ. Se depois da última fala do time (sem "?" em nenhuma das falas dessa
-- resposta) o cliente só mandou cortesia (_fala_de_cortesia: "ok", "obrigado", "vc tb", emoji…), vale a fala do TIME como última:
--   (1) _ult_papel_efetivo(conversa): quem falou por último, sem contar a cortesia de despedida — a fonte única da regra;
--   (2) v_leads: a vez usa _ult_papel_efetivo (2 pontos) → "esperando o cliente", fora da fila da Live;
--   (3) _cutucada: nesse caso não há cutucada (ele se despediu); o prazo é o fechamento da janela de 24 h;
--   (4) _conversas_volta_mari: janela fechada → volta para a Mari, como quando o time falou por último (0322);
--   (5) v_conversas: não é "cliente esperando" (a conferência de cobertura da Live 2.0 não acusa furo) e v_jornada_base: o
--       alarme "Cliente escreveu · responder" não dispara;
--   (6) a lista de cortesias ganha "vc tb / você também / igualmente / bom fim de semana / até mais / tchau" (config).
-- O que NÃO muda: "ok" em RESPOSTA a uma pergunta do time continua devolvendo a vez; fala que não é cortesia também; conversa da
-- Mari (sem fala do time) segue igual; a janela de 24 h conta da última mensagem dele, cortesia incluída (é a regra do WhatsApp).
-- Regra 20: (1) vez e prazo: a conversa tem vez (cliente) e prazo (fechamento da janela); (2) ninguém parado: fechou a janela,
-- volta para a Mari e segue a cadência dela — retorno marcado e Em espera continuam valendo; (3) nenhum estado novo, nenhum
-- evento novo: a situação muda pela porta como hoje (time_agora ↔ time_esperando); (4) fonte única: _ult_papel_efetivo, sobre
-- mari_turnos; (5) conferência: sem item novo — atendimento_leitura já contava "cliente_encerrou" (0400) com a mesma lista.
-- Regra 15: a lista é config_regras.atendimento_cortesia. Regras de ouro 2 e 10: nada novo na porta. Cenário X167.
-- Desempenho: uma função com 3 buscas por índice (mari_turnos(conversa_id, created_at)) no lugar da subconsulta que já existia
-- em v_leads; em v_conversas ela só roda quando o cliente falou por último (fim da condição). Medir a live2_fila antes e depois.
begin;

-- (6) a lista de cortesias, agora em config (antes só o padrão dentro da função)
insert into public.config_regras (chave, valor, descricao)
select 'atendimento_cortesia',
       jsonb_build_object('regex', '^[^[:alnum:]]*((ok+|okay|okey|t[aá]|tudo (bem|certo|[oó]timo)|blz|beleza|certo|certinho|combinado|fechado|perfeito|[oó]timo|show|massa|joia|j[oó]ia|entendi|entendido|obrigad[oa]s?|obg|brigad[oa]|muito obrigad[oa]|vlw|valeu|agrade[cç]o|aguardo|fico no aguardo|vou aguardar|ent[aã]o t[aá]|bom|bem|tmj|abs|abra[cç]os?|am[eé]m|deus aben[cç]oe|(pra |para |a )?(vc|vcs|voc[eê]s?|tu|ti) (tb|tbm|tamb[eé]m)|igualmente|(um )?(bom|[oó]timo) (fim|final) de semana|(um )?(bom|[oó]timo) descanso|at[eé] (mais|logo|breve)|tchau|fica com deus)[^[:alnum:]]*)+$|^[^[:alnum:]]+$'),
       'Falas do cliente que são só cortesia de encerramento (0400, 0445): não contam como espera nem devolvem a vez ao time'
 where not exists (select 1 from public.config_regras where chave = 'atendimento_cortesia');

-- (1) quem falou por último, sem contar a cortesia de despedida
create or replace function public._ult_papel_efetivo(p_conversa uuid) returns text
language sql stable security definer set search_path to 'public' as $$
  select case
           when u.papel = 'lead' and n.papel = 'humano'
                -- depois da fala do time, o cliente só mandou cortesia
                and not exists (select 1 from public.mari_turnos t
                                 where t.conversa_id = p_conversa and t.papel = 'lead' and t.created_at > n.created_at
                                   and not public._fala_de_cortesia(t.texto))
                -- e nenhuma fala nossa dessa resposta (desde a fala anterior do cliente) fazia pergunta
                and not exists (select 1 from public.mari_turnos t
                                 where t.conversa_id = p_conversa and t.papel in ('mari', 'humano') and t.created_at <= n.created_at
                                   and t.created_at > coalesce((select max(t0.created_at) from public.mari_turnos t0
                                                                 where t0.conversa_id = p_conversa and t0.papel = 'lead'
                                                                   and t0.created_at < n.created_at), '-infinity')
                                   and t.texto ~ '\?')
           then 'humano' else u.papel end
    from (select t.papel from public.mari_turnos t
           where t.conversa_id = p_conversa and t.papel in ('lead', 'mari', 'humano') order by t.created_at desc limit 1) u
    left join lateral (select t.papel, t.created_at from public.mari_turnos t
                        where t.conversa_id = p_conversa and t.papel in ('mari', 'humano') order by t.created_at desc limit 1) n on true
$$;
comment on function public._ult_papel_efetivo(uuid) is
  '0445: papel de quem falou por último na conversa, sem contar a cortesia de despedida do cliente depois de uma fala do time sem pergunta (nesse caso devolve ''humano''). Fonte única da regra "cortesia não devolve a vez".';
revoke all on function public._ult_papel_efetivo(uuid) from public, anon;
grant execute on function public._ult_papel_efetivo(uuid) to authenticated, service_role;

-- (2) v_leads e (5) v_conversas: remendo da definição no ar, mantendo as opções da view (padrão da 0432)
do $mig$
declare
  d   text;
  opt text;
  p   text := E'\\(\\( SELECT t\\.papel\\s+FROM mari_turnos t\\s+WHERE t\\.conversa_id = c\\.id AND \\(t\\.papel = ANY \\(ARRAY\\[''lead''::text, ''mari''::text, ''humano''::text\\]\\)\\)\\s+ORDER BY t\\.created_at DESC\\s+LIMIT 1\\)\\) = ''humano''::text';
  a   text := 'cliente_confirmou_desde(c.id, l.ult_resp) IS NULL AS cliente_esperando';
  a2  text := 'cliente_confirmou_desde(cv.id, cv.ult_resp) IS NULL THEN';
begin
  d := pg_get_viewdef('public.v_leads'::regclass, true);
  if position('_ult_papel_efetivo' in d) > 0 then
    raise notice '0445: v_leads já usa _ult_papel_efetivo';
  else
    if regexp_count(d, p) <> 2 then
      raise exception '0445: não achei os 2 pontos de encaixe em v_leads (achei %)', regexp_count(d, p);
    end if;
    d := regexp_replace(d, p, E'_ult_papel_efetivo(c.id) = ''humano''::text', 'g');
    select coalesce(' with (' || array_to_string(c.reloptions, ', ') || ')', '') into opt from pg_class c where c.oid = 'public.v_leads'::regclass;
    execute 'create or replace view public.v_leads' || opt || ' as ' || d;
  end if;

  d := pg_get_viewdef('public.v_conversas'::regclass, true);
  if position('_ult_papel_efetivo' in d) > 0 then
    raise notice '0445: v_conversas já usa _ult_papel_efetivo';
  else
    if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then
      raise exception '0445: não achei o ponto de encaixe em v_conversas';
    end if;
    d := replace(d, a, 'cliente_confirmou_desde(c.id, l.ult_resp) IS NULL AND _ult_papel_efetivo(c.id) IS DISTINCT FROM ''humano''::text AS cliente_esperando');
    select coalesce(' with (' || array_to_string(c.reloptions, ', ') || ')', '') into opt from pg_class c where c.oid = 'public.v_conversas'::regclass;
    execute 'create or replace view public.v_conversas' || opt || ' as ' || d;
  end if;

  -- (5b) v_jornada_base: o alarme "Cliente escreveu · responder" não dispara para a despedida de cortesia
  d := pg_get_viewdef('public.v_jornada_base'::regclass, true);
  if position('_ult_papel_efetivo' in d) > 0 then
    raise notice '0445: v_jornada_base já usa _ult_papel_efetivo';
  else
    if (length(d) - length(replace(d, a2, ''))) / length(a2) <> 1 then
      raise exception '0445: não achei o ponto de encaixe em v_jornada_base';
    end if;
    d := replace(d, a2, 'cliente_confirmou_desde(cv.id, cv.ult_resp) IS NULL AND _ult_papel_efetivo(cv.id) IS DISTINCT FROM ''humano''::text THEN');
    select coalesce(' with (' || array_to_string(c.reloptions, ', ') || ')', '') into opt from pg_class c where c.oid = 'public.v_jornada_base'::regclass;
    execute 'create or replace view public.v_jornada_base' || opt || ' as ' || d;
  end if;
end $mig$;

-- (3) _cutucada: despedida de cortesia → sem cutucada; o prazo é o fechamento da janela
do $mig$
declare
  d text := pg_get_functiondef('public._cutucada(uuid)'::regprocedure);
  a text := $a$if v_ult is distinct from 'humano' then return null; end if;$a$;
begin
  if position('_ult_papel_efetivo' in d) > 0 then
    raise notice '0445: _cutucada já trata a cortesia';
    return;
  end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then
    raise exception '0445: não achei o ponto de encaixe em _cutucada';
  end if;
  d := replace(d, a,
    $b$-- 0445: o cliente só se despediu (cortesia) depois da fala do time → não há cutucada; o prazo é a janela de 24 h dele
  if v_ult = 'lead' and public._ult_papel_efetivo(p_conversa) = 'humano' then
    select max(t.created_at) into v_lead from public.mari_turnos t where t.conversa_id = p_conversa and t.papel = 'lead';
    return jsonb_build_object('resposta_em', null, 'vence', null, 'janela', v_lead + interval '24 hours', 'feita', true,
                              'agora', false, 'prazo', v_lead + interval '24 hours');
  end if;
  $b$ || a);
  execute d;
end $mig$;

-- (4) _conversas_volta_mari: com a janela fechada, a despedida de cortesia conta como "o time falou por último"
do $mig$
declare
  d text := pg_get_functiondef('public._conversas_volta_mari()'::regprocedure);
  a text := $a$and u.papel = 'humano'$a$;
begin
  if position('_ult_papel_efetivo' in d) > 0 then
    raise notice '0445: _conversas_volta_mari já trata a cortesia';
    return;
  end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then
    raise exception '0445: não achei o ponto de encaixe em _conversas_volta_mari';
  end if;
  d := replace(d, a, $b$and (u.papel = 'humano' or public._ult_papel_efetivo(m.id) = 'humano') /* 0445 */$b$);
  execute d;
end $mig$;

commit;
