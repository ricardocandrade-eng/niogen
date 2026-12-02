-- NIOGEN | supabase/migrations/0467_conversa_numero_da_caixa.sql | 02/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 02/12/2026: "Eu consigo identificar com qual número o lead está falando, 1265 ou 0150?" → "Sim, coloca o número na
-- conversa e nas listas". Desde a 0466 a Mari atende em duas caixas do Chatwoot: 153431 (Mari 31 2888-1265) e 162399 (Disparo
-- 32 2888-0150). O NIOGEN não guardava a caixa de cada conversa.
-- O que muda:
--   1. conversa_caixa: uma linha por conversa do Chatwoot com a caixa dela (inbox_id). Tabela à parte de propósito: gravar em
--      mari_conversas dispara os gatilhos de funil, porta e CAPI a cada evento — aqui não dispara nada.
--   2. mari_chatwoot_sync(…, p_msg): o 2 · Entrada passa a mandar p_msg.caixa (a caixa do evento, já validada); a função grava/
--      atualiza conversa_caixa. Sem p_msg.caixa (n8n antigo) nada muda. A de 5 argumentos não muda.
--   3. Carga inicial: as conversas que já existem. Na 162399 havia 3 (478, 482, 483, lidas da API do Chatwoot em 02/12); as
--      demais com conversa no Chatwoot são da 153431 (a 162399 nasceu em 02/12). Evento novo corrige qualquer uma.
-- Regra 15: parceiro_id. Regra 20: sem estado de lead; fonte = o Chatwoot; a tela só lê.

begin;

create table if not exists public.conversa_caixa (
  chatwoot_conversation_id text primary key,
  inbox_id                 text not null,
  atualizado_em            timestamptz not null default now(),
  parceiro_id              text not null default 'dharma'
);
comment on table public.conversa_caixa is 'Caixa do Chatwoot de cada conversa (0467): 153431 = 31 2888-1265 (Mari), 162399 = 32 2888-0150 (disparo).';
alter table public.conversa_caixa enable row level security;
drop policy if exists conversa_caixa_ler on public.conversa_caixa;
create policy conversa_caixa_ler on public.conversa_caixa for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
revoke all on public.conversa_caixa from anon, authenticated;
grant select on public.conversa_caixa to authenticated;

insert into public.conversa_caixa (chatwoot_conversation_id, inbox_id)
select distinct btrim(chatwoot_conversation_id),
       case when btrim(chatwoot_conversation_id) in ('478', '482', '483') then '162399' else '153431' end
  from public.mari_conversas
 where canal = 'whatsapp' and coalesce(btrim(chatwoot_conversation_id), '') <> ''
on conflict (chatwoot_conversation_id) do nothing;

create or replace function public.mari_chatwoot_sync(p_chatwoot_conversation_id text, p_status text, p_agente text, p_time text,
                                                     p_etiquetas text[], p_msg jsonb)
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  n   integer := public.mari_chatwoot_sync(p_chatwoot_conversation_id, p_status, p_agente, p_time, p_etiquetas);
  id  bigint := nullif(p_msg ->> 'id', '')::bigint;
  st  text := lower(coalesce(p_msg ->> 'status', ''));
  ord int;
  cid uuid;
  cx  text := nullif(btrim(coalesce(p_msg ->> 'caixa', '')), '');
begin
  -- 0467: a caixa do Chatwoot desta conversa (o número em que o cliente fala)
  if cx in ('153431', '162399') and coalesce(btrim(p_chatwoot_conversation_id), '') <> '' then
    insert into public.conversa_caixa (chatwoot_conversation_id, inbox_id) values (btrim(p_chatwoot_conversation_id), cx)
    on conflict (chatwoot_conversation_id) do update set inbox_id = excluded.inbox_id, atualizado_em = now()
     where conversa_caixa.inbox_id is distinct from excluded.inbox_id;
  end if;
  if id is null or coalesce(btrim(p_chatwoot_conversation_id), '') = '' then return n; end if;
  st := case st when 'sent' then 'enviada' when 'delivered' then 'entregue' when 'read' then 'lida' when 'failed' then 'falhou' else null end;
  ord := case st when 'enviada' then 1 when 'entregue' then 2 when 'lida' then 3 when 'falhou' then 4 else 0 end;
  select c.id into cid from public.mari_conversas c
   where c.chatwoot_conversation_id = btrim(p_chatwoot_conversation_id) and c.canal = 'whatsapp' order by c.created_at desc limit 1;
  insert into public.mari_msg_cw (cw_msg_id, conversa_id, chatwoot_conversation_id, wamid, direcao, status, texto, criado_em, atualizado_em)
  values (id, cid, btrim(p_chatwoot_conversation_id), nullif(p_msg ->> 'wamid', ''),
          case p_msg ->> 'dir' when 'in' then 'in' when 'out' then 'out' end, st, left(p_msg ->> 'texto', 300),
          coalesce(case when p_msg ->> 'em' ~ '^\d+(\.\d+)?$' then to_timestamp((p_msg ->> 'em')::double precision)
                        when nullif(p_msg ->> 'em', '') is not null then (p_msg ->> 'em')::timestamptz end, now()), now())
  on conflict (cw_msg_id) do update
     set wamid = coalesce(excluded.wamid, mari_msg_cw.wamid),
         direcao = coalesce(mari_msg_cw.direcao, excluded.direcao),
         texto = coalesce(nullif(excluded.texto, ''), mari_msg_cw.texto),
         conversa_id = coalesce(mari_msg_cw.conversa_id, excluded.conversa_id),
         status = case when excluded.status is null then mari_msg_cw.status
                       when mari_msg_cw.status = 'falhou' then mari_msg_cw.status
                       when (case excluded.status when 'enviada' then 1 when 'entregue' then 2 when 'lida' then 3 when 'falhou' then 4 else 0 end)
                            >= (case mari_msg_cw.status when 'enviada' then 1 when 'entregue' then 2 when 'lida' then 3 when 'falhou' then 4 else 0 end)
                       then excluded.status else mari_msg_cw.status end,
         atualizado_em = now();
  return n;
exception when others then
  insert into public.mari_erros (no_n8n, mensagem, payload) values ('0334 · mari_msg_cw', sqlerrm, p_msg);
  return n;
end $function$;

revoke all on function public.mari_chatwoot_sync(text, text, text, text, text[], jsonb) from public, anon, authenticated;
grant execute on function public.mari_chatwoot_sync(text, text, text, text, text[], jsonb) to service_role;

commit;
