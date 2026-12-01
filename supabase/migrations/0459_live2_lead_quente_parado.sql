-- NIOGEN | supabase/migrations/0459_live2_lead_quente_parado.sql | 01/12/2026 — Claude Code (Fable 5.2)
-- Ricardo, 01/12 (casos L-641 e L-666): "são leads quentes e nossas regras precisam jogá-los na Live como prioridade. Crie regras
-- pra identificar isso". Os dois estavam com o time, o time falou por último e o cliente, que respondia em segundos, calou.
-- Pelas regras no ar a vez era do cliente: o L-666 só voltaria à fila na cutucada das 3 h (0349) e o L-641 (crédito aprovado,
-- plano e forma escolhidos, biometria enviada) só na cobrança das 24 h (0394). Lead quente ficava horas calado, fora da fila.
-- A regra nova — LEAD QUENTE PARADO (só na Live 2.0; a Live antiga não muda):
--   quem é quente: conversa com o time (humano_atribuido), viva, fora de "Em espera" e de Não contatar, e
--     · fechando: tem venda aberta ainda sem OS (status 0_qualificado), ou
--     · engajado: sem venda, com endereço viável, crédito aprovado ou etapa do funil de viável em diante;
--   quando está parado: o time falou por último, há `parado_min` minutos ou mais (padrão 20), e a última fala do cliente tem
--     menos de `janela_horas` (padrão 4) — passou disso, valem as regras de antes (cutucada, cobrança);
--   o que acontece: entra na fila como linha "Ligar", texto "🔥 Lead quente parado · …", com urgência no nível de "cliente
--     esperando" (peso próprio, `peso`, padrão 4) — com o peso da etapa, sobe acima das respostas comuns;
--   como sai: o time escreve de novo (o relógio recomeça), o cliente responde (vira "Responder"), "Já chamei ✓" (baixa de
--     `baixa_horas`, padrão 2 — volta antes se o cliente escrever), Adiar ou Saída. Só no horário do time (hora_ini–hora_fim).
-- Tudo em config_regras.live2_quente; "ligado": false desliga sem deploy.
-- O que NÃO muda: conversa com a Mari (a cadência dela e o Reforço já cobrem), venda em risco (segue em 1º), recusa do cliente
-- (segue virando "Decidir"), a situação gravada e a vez (nenhum estado novo).
-- Regra 20: (1) vez e prazo: não muda a situação; a linha é um alerta por cima da vez do cliente; (2) ninguém parado: é o
-- motivo da regra; (3) nada grava estado — a baixa é a live2_baixa de sempre; (4) fonte única: mari_turnos e a venda;
-- (5) conferência: sem item novo (não cria estado, tabela nem número). Regras de ouro 2 e 10: nenhum evento novo na porta.
-- Regra 15: prazos e peso em config. Regra 19: um ramo a mais na fila, sobre poucas conversas (filtro por humano_atribuido e
-- última fala recente) com uma busca por índice em mari_turnos; medir a live2_fila antes e depois. Cenário X178.
begin;

insert into public.config_regras (chave, valor, descricao)
select 'live2_quente',
       jsonb_build_object('ligado', true, 'parado_min', 20, 'janela_horas', 4, 'peso', 4, 'baixa_horas', 2),
       'Live 2.0 · lead quente parado (0459): com o time, o time falou por último há parado_min e o cliente falou há menos de janela_horas → volta à fila com peso próprio; "Já chamei" dá baixa de baixa_horas'
 where not exists (select 1 from public.config_regras where chave = 'live2_quente');

do $mig$
declare
  d  text := pg_get_functiondef('public.live2_fila()'::regprocedure);
  p1 text := E'(\\n\\s*v_res\\s+jsonb;)';
  p2 text := E'(and t\\.papel = ''lead''\\)\\r?\\n)(\\s*\\),\\r?\\n\\s*-- o lead de cada chave)';
  p3 text := E'case p\\.urg when 5 then v_risco';
begin
  if position('0459' in d) > 0 then
    raise notice '0459: live2_fila já tem o lead quente parado';
    return;
  end if;
  if regexp_count(d, p1) <> 1 or regexp_count(d, p2) <> 1 or regexp_count(d, p3) <> 1 then
    raise exception '0459: não achei os pontos de encaixe em live2_fila (% % %)', regexp_count(d, p1), regexp_count(d, p2), regexp_count(d, p3);
  end if;
  d := regexp_replace(d, p1, E'\\1\n  v_q     jsonb := coalesce((select valor from public.config_regras where chave = ''live2_quente''), ''{}''::jsonb);   -- 0459');
  d := regexp_replace(d, p2, E'\\1' ||
$ins$    union all
    -- (7) 0459: lead quente parado — com o time, o time falou por último e o cliente, que estava respondendo, calou
    select coalesce(c.venda_id::text, 'c:' || c.id::text), c.id, c.venda_id, 'ligar', 'quente',
           case when qv.id is not null then 'fechando' else 'engajado' end, null::text, null::text,
           format('🔥 Lead quente parado · %s e o cliente está calado há %s min, desde a última mensagem do time (%s) · chamar de novo ou ligar',
                  case when qv.id is not null then 'venda em fechamento' else 'estava respondendo' end,
                  floor(extract(epoch from now() - qt.ult_time) / 60)::int,
                  to_char(qt.ult_time at time zone 'America/Sao_Paulo', 'HH24:MI')),
           qt.ult_time, null::timestamptz, 4,
           jsonb_build_object('baixa_h', coalesce((v_q ->> 'baixa_horas')::int, 2)), 0
      from public.mari_conversas c
      left join public.vendas qv on qv.id = c.venda_id
      cross join lateral (select max(t.created_at) filter (where t.papel = 'humano') as ult_time,
                                 max(t.created_at) filter (where t.papel = 'lead') as ult_lead
                            from public.mari_turnos t
                           where t.conversa_id = c.id and t.papel in ('humano', 'lead')
                             and t.created_at > now() - make_interval(hours => coalesce((v_q ->> 'janela_horas')::int, 4))
                           offset 0) qt
     where coalesce((v_q ->> 'ligado')::boolean, true)
       and coalesce(c.humano_atribuido, false)
       and coalesce(c.funil_destino, 'em_andamento') = 'em_andamento'
       and not coalesce(c.nao_contatar, false)
       and (c.espera_ate is null or c.espera_ate <= now())
       and c.ultima_msg_lead_at > now() - make_interval(hours => coalesce((v_q ->> 'janela_horas')::int, 4))
       and ((qv.id is not null and qv.status = '0_qualificado')
            or (c.venda_id is null and (c.nio_viab_resultado = 'viavel' or c.credito_resultado like 'aprovado%'
                                        or c.funil_etapa in ('viavel', 'viu_planos', 'qualificada', 'biometria', 'agendada'))))
       and qt.ult_lead is not null and qt.ult_time > qt.ult_lead
       and qt.ult_time <= now() - make_interval(mins => coalesce((v_q ->> 'parado_min')::int, 20))
       and extract(hour from now() at time zone 'America/Sao_Paulo') >= coalesce((v_p ->> 'hora_ini')::int, 9)
       and extract(hour from now() at time zone 'America/Sao_Paulo') < coalesce((v_p ->> 'hora_fim')::int, 21)
$ins$ || E'\\2');
  d := regexp_replace(d, p3,
    E'case case when p.fonte = ''quente'' then 6 else p.urg end when 6 then coalesce((v_q ->> ''peso'')::numeric, 4) /* 0459 */ when 5 then v_risco');
  execute d;
end $mig$;

-- os botões da linha: falar, ligar e "Já chamei ✓" (baixa curta, a mesma live2_baixa)
do $mig$
declare
  d text := pg_get_functiondef('public._live2_acoes(text,text,text,uuid,uuid,text,text,text,jsonb)'::regprocedure);
  p text := E'(\\n)(\\s*-- 0426: Fila Vero)';
begin
  if position('0459' in d) > 0 then
    raise notice '0459: _live2_acoes já tem os botões do lead quente';
    return;
  end if;
  if regexp_count(d, p) <> 1 then
    raise exception '0459: não achei o ponto de encaixe em _live2_acoes';
  end if;
  d := regexp_replace(d, p, E'\\1' ||
$ins$  -- 0459: lead quente parado — falar de novo, ligar ou registrar que já chamou
  if p_fonte = 'quente' then
    a := a || jsonb_build_object('a', 'abrir', 'rotulo', 'Falar com o cliente', 'principal', true);
    if tel <> '' then
      a := a || jsonb_build_object('a', 'tel', 'rotulo', 'Ligar', 'tel', case when length(tel) <= 11 then '55' || tel else tel end);
    end if;
    a := a || jsonb_build_object('a', 'rpc', 'fn', 'live2_baixa', 'rotulo', 'Já chamei ✓', 'leve', true,
               'args', jsonb_build_object('p_k', coalesce(p_venda::text, 'c:' || p_conversa::text), 'p_como', 'cobrei',
                                          'p_horas', coalesce((p_extra ->> 'baixa_h')::int, 2)));
    return a;
  end if;

$ins$ || E'\\2');
  execute d;
end $mig$;

commit;
