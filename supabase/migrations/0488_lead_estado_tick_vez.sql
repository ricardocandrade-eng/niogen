-- NIOGEN | supabase/migrations/0488_lead_estado_tick_vez.sql | 04/12/2026 — Claude Code / Opus 5.5
-- Continuação da 0487 (Ricardo, 04/12: "Sim, consertar" os presos da Live 2.0). Depois da 0487 o Bruno (L-18cd) ficou com a
-- situação certa calculada — em espera, vez da Nio, prazo na visita de 11/12 — mas a GRAVADA seguiu "em espera, vez do time,
-- prazo 03/12", e a Live 2.0 (que lê lead_estado: "a vez é do time na situação gravada") o manteve na fila.
-- Causa: o recálculo periódico (_lead_estado_tick, a cada minuto pelo _porta_prazos) só regrava quando a SITUAÇÃO diverge
-- (v_lead_estado_divergencias); quando só a vez muda e a situação não, ninguém regrava até o próximo evento do lead. Na
-- produção, hoje: 2 leads assim (Bruno e Maurício, os dois em espera).
-- Conserto: o tick passa a regravar também "mesma situação, vez diferente" — na MESMA consulta (uma leitura da v_lead_situacao
-- por rodada, como antes; continua com teto de 100). Evento 'prazo:vez'. A view v_lead_estado_divergencias (conferência e R14)
-- não muda.
-- Cinco regras (20): 1) a vez gravada volta a ser a de agora; 2) sem estado novo; 3) a gravação segue pela _lead_estado_gravar;
-- 4) fonte: a mesma v_lead_situacao; 5) sem número novo — a divergência de situação segue conferida; a de vez agora se corrige
-- sozinha em até 1 min. Cenário X205.
-- Desempenho: mesma leitura da v_lead_situacao (a condição ganha um OR); o tick roda como antes.

begin;

CREATE OR REPLACE FUNCTION public._lead_estado_tick(p_agora timestamp with time zone DEFAULT now())
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d record; n int := 0;
begin
  -- 0488: além da situação divergente (v_lead_estado_divergencias), a vez divergente com a mesma situação — numa consulta só
  for d in select l.conversa_id, l.venda_id, e.situacao as gravada, l.situacao as calculada,
                  (e.lead_id is not null and e.situacao is not distinct from l.situacao) as so_vez
             from public.v_lead_situacao l
             left join public.lead_estado e on e.lead_id = l.lead_id
            where e.lead_id is null or e.situacao is distinct from l.situacao
               or (l.situacao is not null and e.vez is distinct from l.vez)
            limit 100 loop
    perform public._lead_estado_marcar(d.conversa_id, d.venda_id,
      case when d.so_vez then 'prazo:vez'
           when d.gravada = 'em_espera' then 'prazo:espera_venceu'
           when d.gravada is null then 'prazo:sem_gravacao'
           when d.gravada = 'time_esperando' and d.calculada = 'time_agora' then 'prazo:cutucar'   -- 0349
           else 'prazo:tempo' end,
      '_porta_prazos');
    n := n + 1;
  end loop;
  return n;
end $function$;

-- os de hoje (Bruno e Maurício) já são regravados agora
select public._lead_estado_tick(now());

commit;
