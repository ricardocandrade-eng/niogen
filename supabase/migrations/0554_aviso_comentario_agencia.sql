-- NIOGEN | supabase/migrations/0554_aviso_comentario_agencia.sql | 16/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 16/12: "Preciso receber notificação quando a agência faz algum comentário, para eu poder retornar" · "E o Pedro precisa
-- receber notificação também quando eu respondo o comentário dele."
--   1) push_pendentes: 'agencia_comentou' (só admin) quando a agência comenta e ainda não há réplica; 'dharma_respondeu' (só os
--      logins daquela agência) quando o admin escreve. Um aviso por comentário e por aparelho, nunca de novo no dia seguinte.
--      Só comentário das últimas 12 h: ligar o aviso hoje não dispara conversa antiga.
--   2) A agência pode ligar os avisos no aparelho dela (push_inscrever, push_testar) e ler a chave pública (push_chave). Ela recebe
--      só 'dharma_respondeu': os avisos da Live continuam só para admin e backoffice.
--   3) Conserto: push_envios não aceitava 'regua_prazo' (0541). Com um lead de agência no marco de 10 ou 20 min, o insert falhava e
--      nenhum aviso daquela rodada saía, de tipo nenhum. Entra na lista, junto com os dois tipos novos.
--   4) Vigia da agência: as funções que passam a atender a agência entram na lista das conferidas.
-- Regra 20: (1) não cria estado de lead. (2) o comentário vira aviso em até 2 min e, sem réplica em 24 h, o item da conferência que
-- já existe. (3) nada muda de estado aqui. (4) fonte única: agencia_feedback. (5) conferência: segue agencia_feedback_sem_replica.
-- Cenário X273. Guia do backoffice: sem impacto.

begin;
set local lock_timeout = '8s';

-- ───────────────────────── 1. tipos de aviso aceitos ─────────────────────────
alter table public.push_envios drop constraint if exists push_envios_gatilho_check;
alter table public.push_envios add constraint push_envios_gatilho_check check (gatilho = any (array['venda_ativar', 'venda_ativar_parada',
  'campanha_nova', 'janela_24h', 'objecao', 'docs_vencendo', 'fatura_d5', 'm10_risco', 'mari_parada', 'teste', 'handoff_sem_resposta',
  'msg_falhou', 'mari_sem_credito', 'regua_prazo', 'agencia_comentou', 'dharma_respondeu']));

-- ───────────────────────── 2. o que avisar ─────────────────────────
create or replace function public._feedback_avisos()
returns table (gatilho text, chave text, conversa_id uuid, agencia_id text, titulo text, corpo text, url text)
language sql stable security definer set search_path = public as $$
  select case when f.de = 'agencia' then 'agencia_comentou' else 'dharma_respondeu' end, f.id::text, f.conversa_id, f.agencia_id,
         case when f.de = 'agencia' then '💬 ' || coalesce(a.nome, 'Agência') || ' comentou o atendimento'
              when exists (select 1 from public.agencia_feedback x where x.conversa_id = f.conversa_id and x.de = 'agencia' and x.id < f.id)
                then '💬 A Dharma respondeu seu comentário'
              else '💬 A Dharma comentou um atendimento' end,
         l.lead || ' — ' || left(regexp_replace(btrim(f.texto), '\s+', ' ', 'g'), 150),
         case when f.de = 'agencia' then 'metaads.html?de=push&fb=' || l.lead
              else 'conversas_agencia.html?de=push&fb=' || l.lead || '#' || l.lead end
    from public.agencia_feedback f
    join public.mari_conversas c on c.id = f.conversa_id
    left join public.agencias a on a.id = f.agencia_id
    cross join lateral (select coalesce('L-' || c.lead_numero::text, 'C-' || left(c.id::text, 6)) as lead) l
   where f.criado_em > now() - interval '12 hours'
     -- já respondido antes de o aviso sair: não há o que avisar ao admin
     and (f.de = 'dharma' or not exists (select 1 from public.agencia_feedback r
                                          where r.conversa_id = f.conversa_id and r.de = 'dharma' and r.id > f.id))
     -- a trava da tabela é por dia: sem isto, o comentário das 23h50 avisaria de novo à meia-noite
     and not exists (select 1 from public.push_envios p
                      where p.gatilho = case when f.de = 'agencia' then 'agencia_comentou' else 'dharma_respondeu' end and p.chave = f.id::text)
$$;
revoke all on function public._feedback_avisos() from public, anon, authenticated;
comment on function public._feedback_avisos() is
  'Comentários da agência e réplicas do admin que ainda não viraram aviso no celular (0554). Só a push_pendentes chama.';

do $do$
declare
  d text := pg_get_functiondef('public.push_pendentes(text)'::regprocedure);
  m1 constant text := E'\n  ), alvo as (';
  n1 constant text := $novo$
    union all
    -- 0554: a agência comentou o atendimento de um lead e ninguém respondeu ainda (Ricardo, 16/12). Só o admin, que é quem responde.
    select fa.gatilho, fa.chave, fa.conversa_id, null::uuid, fa.titulo, fa.corpo, fa.url, true
      from public._feedback_avisos() fa where fa.gatilho = 'agencia_comentou'
  ), alvo as ($novo$;
  m2 constant text := E'\n  ), campanha_avisada as (';
  n2 constant text := $novo$
  ), replica_novos as (
    -- 0554: o admin escreveu no comentário: avisa os aparelhos dos logins daquela agência, e só deles (Ricardo, 16/12)
    insert into public.push_envios (subscription_id, perfil, gatilho, chave, conversa_id, venda_id, titulo, corpo, url)
    select s.id, s.perfil, fa.gatilho, fa.chave, fa.conversa_id, null, left(fa.titulo, 80), left(fa.corpo, 180), fa.url
      from public._feedback_avisos() fa
      join public.usuarios u on u.perfil = 'agencia' and u.ativo and u.agencia_id = fa.agencia_id
      join public.push_subscriptions s on s.perfil = u.id and s.ativo
     where fa.gatilho = 'dharma_respondeu'
    on conflict (subscription_id, gatilho, chave, dia) do nothing
    returning id, subscription_id, gatilho, chave, titulo, corpo, url
  ), campanha_avisada as ($novo$;
  m3 constant text := 'union all select * from falhou_novos union all';
  m4 constant text := 'when ''regua_prazo'' then 0';
  m text;
begin
  if position('replica_novos' in d) > 0 then return; end if;
  foreach m in array array[m1, m2, m3, m4] loop
    if (length(d) - length(replace(d, m, ''))) / length(m) <> 1 then
      raise exception '0554: push_pendentes mudou — não achei uma vez só: %', m;
    end if;
  end loop;
  d := replace(d, m1, n1);
  d := replace(d, m2, n2);
  d := replace(d, m3, 'union all select * from falhou_novos union all select * from replica_novos union all');
  d := replace(d, m4, 'when ''regua_prazo'' then 0 when ''agencia_comentou'' then 0');
  execute d;
end;
$do$;

-- ───────────────────────── 3. a agência liga os avisos no aparelho dela ─────────────────────────
create or replace function public.push_chave()
returns text language sql stable security definer set search_path = public as $$
  select case when coalesce(public.meu_perfil(), '') in ('admin', 'backoffice') or public.sou_agencia()
              then (select r.valor ->> 'vapid_publica' from public.config_regras r
                     where r.chave = 'push' and coalesce((r.valor ->> 'ligado')::boolean, true)) end
$$;
revoke all on function public.push_chave() from public, anon;
grant execute on function public.push_chave() to authenticated;
comment on function public.push_chave() is
  'Chave pública do Web Push para o navegador se inscrever (0554): a agência não lê config_regras.';

create or replace function public.push_inscrever(p_endpoint text, p_keys jsonb, p_user_agent text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_ag boolean := public.sou_agencia();
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') and not v_ag then
    raise exception 'Este login não recebe avisos no aparelho.' using errcode = '42501';
  end if;
  if coalesce(btrim(p_endpoint), '') !~ '^https://' or p_keys ->> 'p256dh' is null or p_keys ->> 'auth' is null then
    raise exception 'Inscrição inválida (endpoint ou chaves do aparelho).' using errcode = '22023';
  end if;
  insert into public.push_subscriptions (perfil, endpoint, keys, user_agent)
  values (auth.uid(), btrim(p_endpoint), jsonb_build_object('p256dh', p_keys ->> 'p256dh', 'auth', p_keys ->> 'auth'), left(p_user_agent, 300))
  on conflict (endpoint) do update
     set perfil = excluded.perfil, keys = excluded.keys, user_agent = excluded.user_agent, atualizado_em = now(),
         ativo = true, desligado_em = null, desligado_motivo = null, falhas = 0
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id,
    'resumo', case when v_ag then 'Avisos ligados neste aparelho' else 'Avisos do Live ligados neste aparelho' end);
end $$;

create or replace function public.push_testar()
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int; v_ag boolean := public.sou_agencia();
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') and not v_ag then
    raise exception 'Este login não recebe avisos no aparelho.' using errcode = '42501';
  end if;
  insert into public.push_envios (subscription_id, perfil, gatilho, chave, titulo, corpo, url)
  select s.id, s.perfil, 'teste', 'teste-' || to_char(now(), 'HH24MI'), 'NIOGEN · teste',
         case when v_ag then 'As respostas da Dharma aos seus comentários chegam neste aparelho.' else 'Os avisos do Live chegam neste aparelho.' end,
         case when v_ag then 'conversas_agencia.html' else 'fila.html' end
    from public.push_subscriptions s where s.perfil = auth.uid() and s.ativo
  on conflict do nothing;
  get diagnostics n = row_count;
  return jsonb_build_object('ok', n > 0, 'aparelhos', n,
    'resumo', case when n > 0 then 'Teste na fila: chega em até 2 min' else 'Nenhum aparelho seu com avisos ligados' end);
end $$;

-- ───────────────────────── 4. vigia da agência ─────────────────────────
do $$
declare d text := pg_get_functiondef('public.agencia_leituras_indevidas'::regproc);
begin
  if position('''push_chave''' in d) > 0 then return; end if;
  if regexp_count(d, 'funcoes_ok text\[\] := array\[') <> 1 then
    raise exception '0554: agencia_leituras_indevidas mudou — refazer a lista das funções conferidas a partir da versão no ar';
  end if;
  d := regexp_replace(d, 'funcoes_ok text\[\] := array\[',
                      'funcoes_ok text[] := array[''push_chave'', ''push_inscrever'', ''push_testar'', ');   -- 0554
  execute d;
end $$;

commit;
