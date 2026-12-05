-- NIOGEN | 0496_mancha_resgate_fecha_pela_coordenada.sql | 05/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 05/12: "Mas os casos que foram parar na Live para conferência e realmente estão fora da mancha".
-- O resgate da 0492 põe a tarefa 🔥 no Conferir/Live 2.0 pela coordenada PROVÁVEL do CEP. Quando o time cola a coordenada
-- certa (Maps) na ficha e ela cai fora da mancha ou numa célula bloqueada, a tarefa ficava aberta até vencer (7 dias):
-- nenhuma tela chamava mancha_resgate_decidir. Agora:
--   1. mancha_coordenada com coordenada CONFIRMADA (atendente/dfv) em 'fora' ou 'bloqueada' fecha o resgate aberto do lead
--      (estado 'descartado', nota "coordenada confirmada: …"), e devolve resgate_fechado = true;
--   2. o Conferir ganha os botões (tela): Abrir na Viabilidade e "Fora da mancha" (mancha_resgate_decidir … 'descartado').
-- Coordenada provável não fecha nada; livre, semi e borda deixam a tarefa como está (o time chama o cliente).

begin;

create or replace function public.mancha_coordenada(p_conversa uuid, p_venda uuid, p_lat double precision, p_lon double precision, p_origem text default 'atendente')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_o text := coalesce(nullif(p_origem, ''), 'atendente');
  m jsonb; c public.mari_conversas; v_nova text; v_mud boolean := false; v_conf_ant boolean;
  v_venda uuid; v_fechou int := 0;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then raise exception 'Só admin ou backoffice.' using errcode = '42501'; end if;
  if v_o not in ('atendente', 'cep', 'rua', 'tela', 'dfv') then raise exception 'Origem da coordenada desconhecida: %', v_o; end if;
  if p_lat is null or p_lon is null or abs(p_lat) > 90 or abs(p_lon) > 180 then raise exception 'Coordenada inválida.'; end if;
  m := public._mancha_ponto(p_lat, p_lon)
       || jsonb_build_object('origem', v_o, 'precisao', case when v_o in ('atendente', 'dfv') then 'confirmada' else 'provavel' end,
                             'lat', round(p_lat::numeric, 7), 'lon', round(p_lon::numeric, 7), 'em', now());
  if p_conversa is not null then
    select * into c from public.mari_conversas where id = p_conversa for update;
    if not found then raise exception 'Conversa não encontrada.'; end if;
    v_conf_ant := coalesce(c.cobertura_detalhe -> 'mancha' ->> 'precisao', '') = 'confirmada';
    -- só refaz a decisão quando o portal disse "sem viabilidade" e ela é da mancha (ou sem cobertura / indefinida);
    -- coordenada provável não passa por cima de uma confirmada; mancha desligada → só mostra;
    -- lead em Saída → só mostra (a mancha não reabre por fora da porta: o time reabre e consulta de novo)
    if c.nio_viab_resultado = 'sem_viabilidade'
       and coalesce(c.funil_destino, 'em_andamento') = 'em_andamento'
       and coalesce(c.cobertura_decisao, 'indefinida') in ('sem_cobertura', 'indefinida', 'elegivel_mancha', 'mancha_semi')
       and not (v_conf_ant and m ->> 'precisao' = 'provavel')
       and coalesce((select (valor ->> 'ligado')::boolean from public.config_regras where chave = 'mancha'), true) then
      v_nova := public.cobertura_decidir('sem_viabilidade', c.cobertura_detalhe ->> 'dfv', m ->> 'situacao');
      update public.mari_conversas
         set cobertura_decisao = v_nova, cobertura_em = now(),
             cobertura_detalhe = coalesce(cobertura_detalhe, '{}'::jsonb) || jsonb_build_object('mancha', m)
       where id = c.id;
      v_mud := v_nova is distinct from c.cobertura_decisao;
    end if;
  end if;
  v_venda := coalesce(p_venda, c.venda_id);
  insert into public.mancha_consultas (conversa_id, venda_id, lat, lon, origem, precisao, situacao, resultado, decisao_antes, decisao_depois)
  values (p_conversa, v_venda, p_lat, p_lon, v_o, m ->> 'precisao', m ->> 'situacao', m,
          c.cobertura_decisao, coalesce(v_nova, c.cobertura_decisao));
  -- 0496: coordenada confirmada fora da mancha (ou em célula bloqueada) fecha a tarefa do resgate deste lead
  if m ->> 'precisao' = 'confirmada' and m ->> 'situacao' in ('fora', 'bloqueada') then
    update public.mancha_resgate r
       set estado = 'descartado', decidido_em = now(), decidido_por = auth.uid(),
           nota = 'coordenada confirmada: ' || case m ->> 'situacao' when 'fora' then 'fora da mancha' else 'célula bloqueada' end
                  || coalesce(' (' || round((m ->> 'distancia_m')::numeric) || ' m)', '')
     where r.estado = 'aberto'
       and ((p_conversa is not null and r.conversa_id = p_conversa) or (v_venda is not null and r.venda_id = v_venda));
    get diagnostics v_fechou = row_count;
  end if;
  return jsonb_build_object('ok', true, 'mancha', m, 'decisao', coalesce(v_nova, c.cobertura_decisao), 'antes', c.cobertura_decisao,
                            'mudou', v_mud, 'resgate_fechado', v_fechou > 0);
end $$;
revoke all on function public.mancha_coordenada(uuid, uuid, double precision, double precision, text) from public, anon;
grant execute on function public.mancha_coordenada(uuid, uuid, double precision, double precision, text) to authenticated;

commit;
