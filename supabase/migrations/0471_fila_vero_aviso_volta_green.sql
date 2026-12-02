-- NIOGEN | supabase/migrations/0471_fila_vero_aviso_volta_green.sql | 02/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 02/12/2026, depois do alerta "Fila Vero: disparo pausado — qualidade do número YELLOW": "Sim, mantém pausado e me
-- avisa quando voltar a verde". A guarda (de hora em hora, :07) pausava e avisava ao sair do GREEN, mas não avisava na volta.
-- O que muda: fila_vero_guarda devolve um alerta na leitura em que a qualidade passa de YELLOW/RED para GREEN (o mesmo canal
-- do alerta de pausa). Não religa nada. Resto da função igual à produção de 02/12.
-- Regra 20: sem estado de lead; fonte = a Meta.

begin;

CREATE OR REPLACE FUNCTION public.fila_vero_guarda(p_leitura jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_rating text := p_leitura ->> 'quality_rating'; v_status text := p_leitura ->> 'status'; v_alerta text; rp jsonb; v_hora int;
        q_ant jsonb := coalesce(public._fv_cfg('fila_vero_qualidade'), '{}'::jsonb);
        nt_ant jsonb := coalesce(public._fv_cfg('fila_vero_templates_nota'), '{}'::jsonb);
        nt jsonb := '{}'::jsonb; t jsonb; v_nome text; v_score text; v_st text; v_novos text; v_ok int; v_ent int; v_opt int; v_lim numeric;
        v_ativo boolean := coalesce((public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, false);
        v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  if not public._os_pode_gravar() then raise exception 'Só serviço.' using errcode = '42501'; end if;
  perform public._fv_cfg_set('fila_vero_qualidade', jsonb_build_object('rating', v_rating, 'status', v_status,
    'tier', coalesce(p_leitura ->> 'whatsapp_business_manager_messaging_limit', p_leitura ->> 'messaging_limit_tier'),
    'nome', p_leitura ->> 'verified_name', 'nome_status', p_leitura ->> 'name_status', 'em', now(),
    'ultimo_nao_green_em', case when v_rating is not null and v_rating <> 'GREEN' then to_jsonb(now())
                                else q_ant -> 'ultimo_nao_green_em' end));
  -- 1) número YELLOW/RED ou fora do ar → pausa na hora (sem mudança)
  if (v_rating is not null and public._fv_cfg('fila_vero_pausa_qualidade') ? v_rating) or coalesce(v_status, 'CONNECTED') not in ('CONNECTED') then
    if v_ativo then
      v_alerta := format('disparo pausado — qualidade do número %s, status %s', coalesce(v_rating, '?'), coalesce(v_status, '?'));
      perform public.fila_vero_ligar(false, v_alerta); v_ativo := false;
    end if;
  end if;
  -- 0471 (Ricardo, 02/12: "mantém pausado e me avisa quando voltar a verde"): a qualidade voltou a GREEN depois de
  -- YELLOW/RED → avisa (uma vez, na leitura da virada). Não religa: religar é decisão do Ricardo.
  if v_rating = 'GREEN' and coalesce(q_ant ->> 'rating', '') in ('YELLOW', 'RED') then
    v_alerta := concat_ws(' · ', v_alerta, format('qualidade do número voltou a GREEN (estava %s)%s', q_ant ->> 'rating',
      case when v_ativo then '' else ' — o disparo continua pausado; religar é com você' end));
  end if;
  -- 2) nota dos templates nio_fv_* (só quando a leitura veio)
  if jsonb_typeof(p_leitura -> 'templates') = 'array' then
    for t in select * from jsonb_array_elements(p_leitura -> 'templates') loop
      v_nome := t ->> 'name';
      continue when v_nome is null or v_nome not like 'nio\_fv\_%';
      v_score := coalesce(t #>> '{quality_score,score}', 'UNKNOWN'); v_st := coalesce(t ->> 'status', '?');
      nt := nt || jsonb_build_object(v_nome, jsonb_build_object('score', v_score, 'status', v_st, 'em', now()));
      if (v_score in ('YELLOW', 'RED') or v_st <> 'APPROVED')
         and not (coalesce(nt_ant -> v_nome ->> 'score', '') in ('YELLOW', 'RED')
                  or coalesce(nt_ant -> v_nome ->> 'status', 'APPROVED') <> 'APPROVED') then
        v_novos := concat_ws(', ', v_novos, format('%s (%s, %s)', v_nome, v_score, v_st));
      end if;
    end loop;
    if nt <> '{}'::jsonb then
      perform public._fv_cfg_set('fila_vero_templates_nota', nt);
      if v_novos is not null then
        perform public._fv_cfg_set('fila_vero_rampa', public._fv_cfg('fila_vero_rampa') || jsonb_build_object('rebaixado_em', now()));
        select count(*) into v_ok from jsonb_each(nt) x(k, v) where v ->> 'score' not in ('YELLOW', 'RED') and v ->> 'status' = 'APPROVED';
        if v_ok = 0 and v_ativo then
          v_alerta := concat_ws(' · ', v_alerta, 'disparo pausado — todos os templates rebaixados: ' || v_novos);
          perform public.fila_vero_ligar(false, 'todos os templates rebaixados pela Meta'); v_ativo := false;
        else
          v_alerta := concat_ws(' · ', v_alerta, 'template saiu do disparo (rebaixado pela Meta): ' || v_novos);
        end if;
      end if;
    end if;
  end if;
  -- 3) 0458: "Não tenho interesse" não pausa — é resposta do cliente ao template, não sinal da Meta
  perform public.fila_vero_escolher_vencedor();
  v_hora := extract(hour from now() at time zone 'America/Sao_Paulo');
  if v_hora = 8 then   -- rampa e faixa B: 1x por dia, antes da janela abrir
    rp := public.fila_vero_rampa();
    v_alerta := coalesce(v_alerta, rp ->> 'alerta');
  end if;
  return jsonb_build_object('alerta', v_alerta, 'rating', v_rating);
end $function$;

commit;
