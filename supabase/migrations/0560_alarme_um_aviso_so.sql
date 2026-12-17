-- NIOGEN | supabase/migrations/0560_alarme_um_aviso_so.sql | 17/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 17/12: "Pode deixar apenas o alerta de 15 min" (avisos que chegam no WhatsApp dele pelo número da Mari).
-- Antes: Mari parada = aviso aos 3 min + lembrete aos 15; vez do time = aviso aos 15 min + lembrete 30 min depois.
-- Agora (config_regras.alarme_um_aviso_so = true): UM WhatsApp por episódio, aos 15 min, nos dois. false volta ao de antes.
-- O que NÃO muda: a Mari parada continua detectada aos 3 min — o episódio abre e avisado_em é gravado na mesma hora, porque o
--   push do NIOGEN (push_pendentes) e o pulso da operação leem esse campo. Só o WhatsApp espera. Por isso não se mexeu em
--   alarme_silencio_limite_min (atrasaria as telas e o push).
-- Campos: Mari → avisado_em = detectado (3 min), lembrado_em = WhatsApp enviado (15 min). Time → avisado_em = WhatsApp (15 min).
-- Regra 20: nenhum estado novo; o item "cliente_esperando_time" da conferência segue igual. Regra 19: mesma leitura, sem impacto.
-- Cenário: X279.
begin;

insert into public.config_regras (chave, valor, descricao) values
  ('alarme_um_aviso_so', 'true', 'Alarmes no WhatsApp do Ricardo: um aviso só por episódio, aos 15 min (Mari: alarme_silencio_lembrete_min; time: alarme_time_limite_min). false volta a mandar aviso + lembrete')
on conflict (chave) do nothing;

create or replace function public.mari_alarme_proximos()
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_lembrete numeric := coalesce((select (valor #>> '{}')::numeric from public.config_regras where chave = 'alarme_silencio_lembrete_min'), 15);
  v_lembrete_t numeric := coalesce((select (valor #>> '{}')::numeric from public.config_regras where chave = 'alarme_time_lembrete_min'), 30);
  v_um boolean := coalesce((select (valor #>> '{}')::boolean from public.config_regras where chave = 'alarme_um_aviso_so'), true);   -- 0560
  v_destino text := (select valor #>> '{}' from public.config_regras where chave = 'resumo_destino_whatsapp');
  v_saida jsonb := '[]'::jsonb;
  v_no_prazo boolean;
  r record;
begin
  create temp table if not exists _alarme_fila (id uuid, tipo text, desde timestamptz, chatwoot_conversation_id text, nome text,
                                                ultima_fala text, vez_do_time boolean) on commit drop;
  truncate _alarme_fila;
  insert into _alarme_fila
  select s.id, 'mari', s.desde, s.chatwoot_conversation_id, s.nome, s.ultima_fala, s.vez_do_time from public.v_mari_sem_resposta s;
  insert into _alarme_fila
  select s.id, 'time', s.desde, s.chatwoot_conversation_id, s.nome, s.ultima_fala, true from public.v_time_sem_resposta s
   where not exists (select 1 from _alarme_fila f where f.id = s.id);

  -- 1. episódio resolvido: a conversa saiu da lista do seu tipo (alguém respondeu, foi dispensada, encerrada…)
  update public.mari_alarmes a set resolvido_em = now()
   where a.resolvido_em is null and not exists (select 1 from _alarme_fila f where f.id = a.conversa_id and f.tipo = a.tipo);
  -- 2. episódios novos (um aberto por conversa)
  insert into public.mari_alarmes (conversa_id, episodio_inicio, tipo)
  select f.id, f.desde, f.tipo from _alarme_fila f
   where not exists (select 1 from public.mari_alarmes a where a.conversa_id = f.id and a.resolvido_em is null);
  -- 3. o que mandar agora: 1º aviso e o lembrete (Mari: quando o episódio chega a v_lembrete min; time: v_lembrete_t depois do aviso)
  for r in
    select a.id, a.tipo, a.episodio_inicio, f.chatwoot_conversation_id, f.nome, f.ultima_fala, f.vez_do_time,
           floor(extract(epoch from (now() - a.episodio_inicio)) / 60)::int as minutos,
           case when a.avisado_em is null then 'aviso' else 'lembrete' end as envio
      from public.mari_alarmes a join _alarme_fila f on f.id = a.conversa_id and f.tipo = a.tipo
     where a.resolvido_em is null
       and (a.avisado_em is null
            or (a.lembrado_em is null and a.tipo = 'mari' and a.episodio_inicio <= now() - make_interval(secs => v_lembrete * 60))
            or (not v_um and a.lembrado_em is null and a.tipo = 'time' and a.avisado_em <= now() - make_interval(secs => v_lembrete_t * 60)))
     order by a.episodio_inicio
     limit 20
  loop
    if r.envio = 'aviso' then update public.mari_alarmes set avisado_em = now() where id = r.id;
    else update public.mari_alarmes set lembrado_em = now() where id = r.id; end if;
    -- 0560: um aviso só. Mari antes dos 15 min: fica registrado (push e pulso leem), o WhatsApp espera. Já passou: este é o único.
    if v_um and r.tipo = 'mari' and r.envio = 'aviso' then
      v_no_prazo := r.episodio_inicio <= now() - make_interval(secs => v_lembrete * 60);
      if not v_no_prazo then continue; end if;
      update public.mari_alarmes set lembrado_em = now() where id = r.id;
    end if;
    v_saida := v_saida || jsonb_build_object(
      'id', r.id, 'tipo', r.envio, 'alarme', r.tipo, 'destino', v_destino, 'template', 'alerta_mari_silencio', 'idioma', 'pt_BR',
      'params', jsonb_build_array(r.minutos::text, coalesce(r.chatwoot_conversation_id, '—'),
                                  coalesce(nullif(r.nome, ''), 'Contato')
                                    || case when r.tipo = 'time' then ' — é com o TIME (cliente esperando resposta)'
                                            -- 0420: a Mari cala por regra (0383) e o cliente ouviu "já chamei o time"
                                            when r.vez_do_time then ' — é com o TIME (Saída: a Mari cala por regra)' else '' end,
                                  coalesce(nullif(r.ultima_fala, ''), '(mídia ou botão)')));
  end loop;
  if v_destino is null or v_destino = '' then
    return '[]'::jsonb;   -- sem destino configurado não manda nada (os episódios ficam registrados)
  end if;
  return v_saida;
end $function$;

commit;
