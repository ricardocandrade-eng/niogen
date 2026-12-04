-- NIOGEN | supabase/migrations/0485_mari_vez_do_time_travas_e_alarme.sql | 04/12/2026 — Claude Code / Opus 5.5
-- Prompt: docs/Prompt_mari_pos_venda_1_travas_e_alarme_do_time_041226_1126.md (Drive) · pacote Mari pós-venda 1/4 · P167.
-- Ricardo, 04/12: cliente "no vácuo esperando o time ver a mensagem do cliente" · receio: "os dois falarem ao mesmo tempo" ·
-- prazo do alarme: "Pode ser sua sugestão" (15 min das 9h às 21h; o que chega à noite vence às 9h15) · "Roda o prompt 1".
-- Medido antes (14 dias até 04/12): 460 rajadas respondidas pelo time, 36 passaram de 1 h de dia; 50 sem resposta em 72 h.
-- Nenhuma fala da Mari muda aqui. O que entra:
--   1. _mari_pode_recepcionar(conversa): o "sinal verde" para a Mari atender na vez do time (vez do time + nenhuma fala humana no
--      episódio + ninguém atribuído + não resolvida + sem "não contatar" + não silenciada). Nasce sem uso: quem liga é o prompt 2.
--   2. Trava "humano falou" antes de enviar: mari_conferir_envio(conversa, 1º turno respondido) é lido pelo nó 7b do mari_principal
--      no lugar da leitura dos pendentes; devolve os pendentes novos (como antes) e, se uma pessoa do time falou depois da mensagem
--      que a Mari está respondendo, ou alguém foi atribuído no Chatwoot, uma linha 'humano_falou'. O 7c descarta a resposta.
--      mari_abortar ganha p_motivo (opcional; o n8n antigo segue funcionando) e grava o descarte em mari_descartes.
--   3. Alarme da vez do time: v_time_sem_resposta (cliente escreveu, ninguém respondeu — nem a Mari conversando nem uma pessoa;
--      fala fixa e aviso automático não contam) e mari_alarme_proximos passa a mandar também esses, pelo mesmo template e destino
--      do alarme de silêncio (0081), com "é com o TIME" no nome. Chaves alarme_time_* em config_regras; alarme_time_ligado desliga.
--   4. conferencia_itens: item "Cliente esperando o time" (episódios das últimas 24 h, vencidos sem resposta).
-- Cinco regras (20): 1) a conversa na vez do time passa a ter prazo (15 min) e dono cobrado (o time, pelo aviso ao Ricardo);
-- 2) a saída automática do "parado em silêncio" é o alarme; 3) nenhum status novo — o episódio do alarme é registro com motivo,
-- gravado pela função do banco; 4) conversa → mari_turnos/chatwoot_acoes, atribuição → Chatwoot (chatwoot_agente);
-- 5) item novo em conferencia_itens(). Tela Live: não muda. Cenários X200, X201, X202.

begin;
set local lock_timeout = '8s';

insert into public.config_regras (chave, valor, descricao) values
  ('alarme_time_ligado', 'true', 'Alarme da vez do time (0485): cliente escreveu e ninguém respondeu no prazo. false desliga sem mexer no n8n'),
  ('alarme_time_limite_min', '15', 'Alarme da vez do time: minutos sem resposta, dentro da janela de atendimento'),
  ('alarme_time_lembrete_min', '30', 'Alarme da vez do time: um lembrete estes minutos depois do 1º aviso (uma vez só)'),
  ('alarme_time_janela', '"09:00-21:00"', 'Alarme da vez do time: janela de atendimento (America/Sao_Paulo). Fora dela, o prazo conta a partir do início da janela seguinte')
on conflict (chave) do nothing;

-- ───────────────────────── 1. sinal verde para a Mari atender na vez do time ─────────────────────────
create or replace function public._mari_pode_recepcionar(p_conv public.mari_conversas)
returns boolean
language plpgsql
stable
set search_path to 'public'
as $function$
declare
  v_s text;
  v_vez_time boolean;
  v_ini timestamptz;
begin
  if p_conv.id is null or coalesce(p_conv.canal, '') <> 'whatsapp' then return false; end if;
  if coalesce(p_conv.nao_contatar, false) or coalesce(p_conv.quadro_encerrada_motivo, '') = 'suporte_nio'
     or coalesce(p_conv.funil_destino, '') in ('ja_cliente_nio', 'teste_duplicada') then return false; end if;
  if p_conv.chatwoot_agente is not null or coalesce(p_conv.humano_atribuido, false) then return false; end if;
  if coalesce(p_conv.chatwoot_status, 'open') = 'resolved' then return false; end if;
  -- a vez é do time: a mesma leitura do motor (handoff, venda instalada, ou ativa na OS/instalação — 0383)
  v_s := public._porta_situacao(p_conv.id, null::uuid);
  v_vez_time := p_conv.status = 'handoff_realizado'
             or coalesce(p_conv.funil_destino, '') = 'instalada'
             or (p_conv.status = 'ativo' and v_s in ('qualificado_os', 'instalacao_agendar', 'instalacao_aguardando', 'instalacao_pendencia'));
  if not v_vez_time then return false; end if;
  -- episódio: desde o último handoff, a última troca de destino (instalou, Saída…) ou o último ciclo encerrado no Chatwoot
  v_ini := greatest(coalesce(p_conv.handoff_em, '-infinity'), coalesce(p_conv.funil_destino_em, '-infinity'),
                    coalesce((p_conv.ciclo_anterior ->> 'encerrado_em')::timestamptz, '-infinity'));
  return not exists (select 1 from public.mari_turnos t
                      where t.conversa_id = p_conv.id and t.papel = 'humano' and t.created_at > v_ini)
     and not exists (select 1 from public.chatwoot_acoes a
                      where a.conversa_id = p_conv.id and a.tipo = 'mensagem' and a.payload ->> 'como' = 'humano'
                        and a.status in ('pendente', 'executando', 'feita') and a.criada_em > v_ini);
end;
$function$;
revoke all on function public._mari_pode_recepcionar(public.mari_conversas) from public, anon, authenticated;
grant execute on function public._mari_pode_recepcionar(public.mari_conversas) to service_role;
comment on function public._mari_pode_recepcionar(public.mari_conversas) is
  '0485: a Mari pode atender na vez do time (nenhuma fala humana no episódio, ninguém atribuído). Ligada no prompt 2 do pós-venda.';

-- ───────────────────────── 2. trava "humano falou" antes de enviar ─────────────────────────
create table if not exists public.mari_descartes (
  id          bigserial primary key,
  conversa_id uuid not null references public.mari_conversas(id) on delete cascade,
  motivo      text not null,
  turno_ids   bigint[],
  criado_em   timestamptz not null default now(),
  parceiro_id text not null default 'dharma'
);
create index if not exists mari_descartes_conversa on public.mari_descartes (conversa_id, criado_em desc);
alter table public.mari_descartes enable row level security;
drop policy if exists mari_descartes_le on public.mari_descartes;
create policy mari_descartes_le on public.mari_descartes for select to authenticated
  using (coalesce(public.meu_perfil(), '') in ('admin', 'backoffice'));
comment on table public.mari_descartes is '0485: resposta da Mari descartada antes do envio (humano_falou: uma pessoa do time falou ou assumiu no meio-tempo).';

-- Lido pelo nó 7b (GET /rpc/mari_conferir_envio): os pendentes novos (o 7c aborta e a execução mais nova responde, como antes) e,
-- se uma pessoa falou depois da 1ª mensagem que está sendo respondida ou alguém assumiu no Chatwoot, uma linha 'humano_falou'.
create or replace function public.mari_conferir_envio(p_conversa uuid, p_desde_turno bigint default null)
returns table (id bigint, papel text)
language sql
stable
set search_path to 'public'
as $function$
  select t.id, 'lead'::text from public.mari_turnos t where t.conversa_id = p_conversa and t.pendente
  union all
  select 0::bigint, 'humano_falou'::text
   where p_desde_turno is not null
     and (exists (select 1 from public.mari_turnos h where h.conversa_id = p_conversa and h.papel = 'humano' and h.id > p_desde_turno)
          or exists (select 1 from public.mari_conversas c where c.id = p_conversa and (c.chatwoot_agente is not null or coalesce(c.humano_atribuido, false))));
$function$;
revoke all on function public.mari_conferir_envio(uuid, bigint) from public, anon, authenticated;
grant execute on function public.mari_conferir_envio(uuid, bigint) to service_role;

create or replace function public.mari_abortar(p_conversa uuid, p_turno_ids bigint[], p_motivo text default null)
returns jsonb
language plpgsql
set search_path to 'public'
as $function$
begin
  if p_motivo is null then
    -- mensagem nova do cliente no meio-tempo: os turnos voltam para a fila e a execução mais nova responde tudo junto
    update public.mari_turnos set pendente = true
     where conversa_id = p_conversa and id = any (coalesce(p_turno_ids, '{}'));
  else
    -- 0485: uma pessoa do time falou ou assumiu — a resposta da Mari morre aqui e as mensagens não voltam para a fila
    insert into public.mari_descartes (conversa_id, motivo, turno_ids) values (p_conversa, left(p_motivo, 40), p_turno_ids);
  end if;
  update public.mari_conversas set processando_ate = null where id = p_conversa;
  return jsonb_build_object('ok', true, 'motivo', p_motivo);
end;
$function$;
drop function if exists public.mari_abortar(uuid, bigint[]);
revoke all on function public.mari_abortar(uuid, bigint[], text) from public, anon, authenticated;
grant execute on function public.mari_abortar(uuid, bigint[], text) to service_role;

-- ───────────────────────── 3. alarme da vez do time ─────────────────────────
-- Prazo: mensagem dentro da janela → + limite; fora dela → início da janela seguinte + limite.
create or replace function public._alarme_time_vence(p_desde timestamptz)
returns timestamptz
language sql
stable
set search_path to 'public'
as $function$
  with cfg as (
    select coalesce((select (valor #>> '{}')::numeric from public.config_regras where chave = 'alarme_time_limite_min'), 15) as lim,
           coalesce(nullif(split_part((select valor #>> '{}' from public.config_regras where chave = 'alarme_time_janela'), '-', 1), ''), '09:00')::time as ini,
           coalesce(nullif(split_part((select valor #>> '{}' from public.config_regras where chave = 'alarme_time_janela'), '-', 2), ''), '21:00')::time as fim
  ), l as (select (p_desde at time zone 'America/Sao_Paulo') as t, cfg.* from cfg)
  select case
           when l.t::time >= l.ini and l.t::time < l.fim then p_desde
           when l.t::time < l.ini then (l.t::date + l.ini) at time zone 'America/Sao_Paulo'
           else ((l.t::date + 1) + l.ini) at time zone 'America/Sao_Paulo'
         end + make_interval(secs => l.lim * 60)
    from l;
$function$;

-- Cliente escreveu e ninguém respondeu: resposta = fala de uma pessoa (turno humano ou mensagem do time pelo NIOGEN) ou fala da Mari
-- conversando (sem tags.backoffice — a fala fixa "já chamei o time" e os avisos automáticos não contam). Só entra o que NÃO está no
-- alarme da Mari (v_mari_sem_resposta): o mesmo cliente nunca gera dois avisos. "Ok/obrigado" sozinho não cobra ninguém; "não"
-- sozinho só não cobra em Saída. Fora: cliente Nio silenciado, não contatar, dispensada, teste. Só as últimas 72 h.
create or replace view public.v_time_sem_resposta with (security_invoker = true) as
with cfg as (
  select coalesce((select (valor #>> '{}')::boolean from public.config_regras where chave = 'alarme_time_ligado'), true) as ligado
), base as (
  select c.id, c.chatwoot_conversation_id, c.nome_contato, c.dispensada_em,
         coalesce(c.funil_destino, 'em_andamento') not in ('em_andamento', 'instalada') as em_saida,
         greatest(
           (select max(t.created_at) from public.mari_turnos t
             where t.conversa_id = c.id and (t.papel = 'humano' or (t.papel = 'mari' and coalesce(t.tags ->> 'backoffice', '') = ''))),
           (select max(a.criada_em) from public.chatwoot_acoes a
             where a.conversa_id = c.id and a.tipo = 'mensagem' and a.payload ->> 'como' = 'humano'
               and a.status in ('pendente', 'executando', 'feita'))) as ult_resp
    from public.mari_conversas c
   where c.ultima_msg_lead_at > now() - interval '72 hours'
     and coalesce(c.canal, '') = 'whatsapp' and c.telefone not like '5500000000%'
     and coalesce(c.quadro_encerrada_motivo, '') <> 'suporte_nio'
     and not coalesce(c.nao_contatar, false)
     and coalesce(c.funil_destino, '') not in ('ja_cliente_nio', 'teste_duplicada')
), pend as (
  select b.*,
         (select min(t.created_at) from public.mari_turnos t
           where t.conversa_id = b.id and t.papel = 'lead' and t.created_at > coalesce(b.ult_resp, '-infinity')) as desde,
         (select t.texto from public.mari_turnos t
           where t.conversa_id = b.id and t.papel = 'lead' order by t.created_at desc, t.id desc limit 1) as ult_fala,
         exists (select 1 from public.mari_turnos t
                  where t.conversa_id = b.id and t.papel = 'lead' and t.created_at > coalesce(b.ult_resp, '-infinity')
                    and (t.midia is not null
                         or not (public._saida_so_confirmacao(t.texto) or public._norm_resposta(t.texto) in ('confirmo', 'tudo certo')
                                 -- agradecimento curto sem pergunta ("Ok obrigado msm", "Muito obrigada pela atenção"): medido em 04/12
                                 or (length(public._ind_norm(t.texto)) <= 40 and public._ind_norm(t.texto) ~ '(obrigad|agradec|valeu|vlw)'
                                     and coalesce(t.texto, '') !~ '\?')
                                 or (b.em_saida and public._saida_so_negacao(t.texto))))) as tem_assunto
    from base b
)
select p.id, p.chatwoot_conversation_id,
       split_part(btrim(coalesce(nullif(p.nome_contato, ''), 'Contato')), ' ', 1) as nome,
       public.mari_mascarar_fala(p.ult_fala) as ultima_fala,
       p.desde,
       public._alarme_time_vence(p.desde) as vence_em,
       floor(extract(epoch from (now() - p.desde)) / 60)::int as minutos,
       'dharma'::text as parceiro_id
  from pend p, cfg
 where cfg.ligado and p.desde is not null and p.tem_assunto
   and public._alarme_time_vence(p.desde) <= now()
   and not (p.dispensada_em is not null and p.dispensada_em >= p.desde)
   and not exists (select 1 from public.v_mari_sem_resposta m where m.id = p.id);
comment on view public.v_time_sem_resposta is
  '0485: cliente esperando o time — escreveu, ninguém respondeu (pessoa ou Mari conversando) e o prazo (15 min na janela 9h–21h) venceu.';
revoke all on public.v_time_sem_resposta from anon;
grant select on public.v_time_sem_resposta to authenticated, service_role;

alter table public.mari_alarmes add column if not exists tipo text not null default 'mari';
comment on column public.mari_alarmes.tipo is '0485: mari (silêncio da Mari, v_mari_sem_resposta) | time (vez do time, v_time_sem_resposta)';

create or replace function public.mari_alarme_proximos()
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_lembrete numeric := coalesce((select (valor #>> '{}')::numeric from public.config_regras where chave = 'alarme_silencio_lembrete_min'), 15);
  v_lembrete_t numeric := coalesce((select (valor #>> '{}')::numeric from public.config_regras where chave = 'alarme_time_lembrete_min'), 30);
  v_destino text := (select valor #>> '{}' from public.config_regras where chave = 'resumo_destino_whatsapp');
  v_saida jsonb := '[]'::jsonb;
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
    select a.id, a.tipo, f.chatwoot_conversation_id, f.nome, f.ultima_fala, f.vez_do_time,
           floor(extract(epoch from (now() - a.episodio_inicio)) / 60)::int as minutos,
           case when a.avisado_em is null then 'aviso' else 'lembrete' end as envio
      from public.mari_alarmes a join _alarme_fila f on f.id = a.conversa_id and f.tipo = a.tipo
     where a.resolvido_em is null
       and (a.avisado_em is null
            or (a.lembrado_em is null and a.tipo = 'mari' and a.episodio_inicio <= now() - make_interval(secs => v_lembrete * 60))
            or (a.lembrado_em is null and a.tipo = 'time' and a.avisado_em <= now() - make_interval(secs => v_lembrete_t * 60)))
     order by a.episodio_inicio
     limit 20
  loop
    if r.envio = 'aviso' then update public.mari_alarmes set avisado_em = now() where id = r.id;
    else update public.mari_alarmes set lembrado_em = now() where id = r.id; end if;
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
revoke all on function public.mari_alarme_proximos() from public, anon, authenticated;
grant execute on function public.mari_alarme_proximos() to service_role;

-- ───────────────────────── 4. conferência diária ─────────────────────────
do $$
declare d text := pg_get_functiondef('public.conferencia_itens'::regproc);
  marca text := $m$'codigo', 'cliente_esperando_time'$m$;
  bloco text := $b$
  -- 0485 — cliente esperando o time: episódios do alarme da vez do time nas últimas 24 h e os que seguem sem resposta
  select count(*), string_agg(coalesce(nullif(btrim(c.nome_contato), ''), 'Contato') || ' #' || coalesce(c.chatwoot_conversation_id, '?'), ', ')
           filter (where a.resolvido_em is null)
    into n, ex
    from public.mari_alarmes a join public.mari_conversas c on c.id = a.conversa_id
   where a.tipo = 'time' and a.episodio_inicio > now() - interval '24 hours';
  select count(*) into n2 from public.mari_alarmes a where a.tipo = 'time' and a.resolvido_em is null and a.episodio_inicio > now() - interval '24 hours';
  it := it || jsonb_build_object('codigo', 'cliente_esperando_time', 'nome', 'Cliente esperando o time',
    'nivel', case when n2 = 0 then 'ok' else 'atencao' end, 'n', n2,
    'texto', case when n = 0 then 'nenhum cliente esperou o time além do prazo nas últimas 24 h'
                  when n2 = 0 then format('%s cliente(s) esperaram o time além do prazo nas últimas 24 h; todos já responderam', n)
                  else format('%s de %s cliente(s) seguem sem resposta: %s', n2, n, left(coalesce(ex, ''), 120)) end,
    'fazer', case when n2 = 0 then null else 'Responder no Chatwoot (ou dispensar a conversa no NIOGEN, se não pede resposta).' end);

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0485: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  if position('n2 ' in d) = 0 then
    raise exception '0485: conferencia_itens sem a variável n2 — refazer o item a partir da versão no ar';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', bloco);
  execute d;
  if position(marca in pg_get_functiondef('public.conferencia_itens'::regproc)) = 0 then
    raise exception '0485: o item "Cliente esperando o time" não entrou na conferencia_itens';
  end if;
end $$;

notify pgrst, 'reload schema';

commit;
