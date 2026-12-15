-- NIOGEN | supabase/migrations/0546_frio_assumido_fica_na_aba.sql | 15/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 15/12: o lead da aba "Não responderam" que o time assume e chama, e continua calado, voltava à fila principal 3 h depois
-- como "Cutucar o cliente" (0349), misturado com lead quente → "Pode retirar [da] fila principal".
-- O que muda:
--   1. _cutucada(): quem nunca falou depois da 1ª resposta da Mari não gera cutucada — o mesmo caminho que já existe para "não há
--      cutucada": a vez fica com o cliente e o prazo é o fim da janela de 24 h. Quem já conversou, ou a Mari passou ao
--      time (pediu uma pessoa), segue com a cutucada de 3 h.
--   2. _live2_nao_responderam(): a aba traz também esses (time_esperando), com com_time, dono, time_falou_em e volta_mari_em (24 h
--      da última fala do cliente: _conversas_volta_mari, 0322, já devolve). Não somem por Soprar/Assumir/Agora não.
-- Regra 20: (1) etapa, situação, vez e prazo continuam definidos; (2) ninguém parado: aos 24 h volta para a Mari, que segue D3/D7/
-- D15 e atende se ele responder; se a volta falhar, o prazo vencido põe a linha na fila (regra do prazo + 24 h da fala do time);
-- (3) a situação segue gravada pela porta; (4) fonte: mari_turnos; (5) sem item novo na conferência. Regra 19: uma busca a mais por
-- conversa, só quando o time falou por último. Cenário X265; o X75 (cutucada de quem conversou) segue valendo.
begin;

do $m$
declare
  d text; p record;
begin
  d := replace(pg_get_functiondef('public._live2_nao_responderam()'::regprocedure), E'\r', '');
  if position('com_time' in d) = 0 then
    for p in select * from (values
      ($a$e.situacao = 'mari_atendendo'$a$, $b$e.situacao in ('mari_atendendo', 'time_esperando' /* 0546 */)$b$),
      ($a$'escrever_ate', c.ultima_msg_lead_at + interval '23 hours')$a$,
       $b$'escrever_ate', c.ultima_msg_lead_at + interval '23 hours',
           'com_time', e.situacao = 'time_esperando', 'dono', nullif(btrim(c.chatwoot_agente), ''), 'volta_mari_em', c.ultima_msg_lead_at + interval '24 hours',
           'time_falou_em', case when e.situacao = 'time_esperando' then (select max(t.created_at) from public.mari_turnos t where t.conversa_id = c.id and t.papel = 'humano') end)$b$),
      ($a$c.ultima_msg_lead_at > now() - interval '23 hours'$a$,
       $b$c.ultima_msg_lead_at > now() - case when e.situacao = 'time_esperando' then interval '26 hours' else interval '23 hours' end$b$),
      ($a$and not exists (select 1 from public.reforco_log g where g.conversa_id = c.id$a$,
       $b$and not exists (select 1 from public.reforco_log g where g.conversa_id = c.id and e.situacao <> 'time_esperando'$b$)
    ) v(alvo, novo) loop
      if (length(d) - length(replace(d, p.alvo, ''))) / length(p.alvo) <> 1 then raise exception '0546: _live2_nao_responderam mudou: %', p.alvo; end if;
      d := replace(d, p.alvo, p.novo);
    end loop;
    execute d;
  end if;

  d := replace(pg_get_functiondef('public._cutucada(uuid)'::regprocedure), E'\r', '');
  if position('0546' in d) = 0 then
    select $a$  v_vence := public._cutucar_em(v_base, v_jan);$a$ as alvo,
           $b$  v_vence := public._cutucar_em(v_base, v_jan);
  -- 0546: lead frio — nunca falou depois da 1ª resposta da Mari: não há cutucada (fica na aba "Não responderam")
  if exists (select 1 from public.mari_turnos t where t.conversa_id = p_conversa and t.papel = 'mari' and t.created_at >= v_lead)
     and not exists (select 1 from public.mari_turnos t join public.mari_turnos m on m.conversa_id = t.conversa_id and m.papel = 'mari' and m.created_at < t.created_at
                      where t.conversa_id = p_conversa and t.papel = 'lead')
     and not exists (select 1 from public.mari_conversas m where m.id = p_conversa and m.handoff_em is not null) then   -- a Mari passou ao time: não é frio
    v_vence := null;
  end if;$b$ as novo into p;
    if (length(d) - length(replace(d, p.alvo, ''))) / length(p.alvo) <> 1 then raise exception '0546: _cutucada mudou'; end if;
    execute replace(d, p.alvo, p.novo);
  end if;
end $m$;

commit;
