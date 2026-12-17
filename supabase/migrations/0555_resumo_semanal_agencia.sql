-- NIOGEN | supabase/migrations/0555_resumo_semanal_agencia.sql | 16/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 16/12: "criar um insight, que apareceria para o Pedro na tela dele (…) definir uma periodicidade e a tela abrir
-- automaticamente (um modal) quando ele abrir o Niogen. Ele marcaria como 'Ciente'" → proposta aceita ("Pode construir").
--   1) Toda segunda, 8h05, um rascunho por agência ativa com a semana anterior (segunda a domingo). Números: os do painel dos leads
--      (regua_agencia) e o gasto da Meta. O texto é montado por regra a partir deles; não é texto fixo nem passa por IA.
--   2) O admin ajusta o texto e libera. Sem liberar, a agência não vê nada. Também dá para fazer um na hora (últimos 7 dias).
--   3) A agência vê o mais novo liberado (agencia_resumo_ver) e marca Ciente (agencia_resumo_ciente): grava quem e quando.
--   4) Avisos no celular do admin: rascunho pronto, Ciente, e liberado sem Ciente há mais de 3 dias.
--   Fora do texto, por regra: comissão, custo por venda, comparação com outra campanha ou agência, nome ou dado de cliente.
-- Regra 15: limites em config_meta_ads_regras (resumo_*). Regra 20: (1) não cria estado de lead; o resumo tem situação, dono e prazo.
-- (2) rascunho novo substitui o velho; liberado sem Ciente vira aviso e item da conferência. (3) situação só muda por função, com
-- autor. (4) números de uma fonte só: regua_agencia e meta_ads_diario. (5) item agencia_resumo_parado.
-- Cenário X274. Guia do backoffice: sem impacto (tela só do admin e da agência).

begin;
set local lock_timeout = '8s';

-- ───────────────────────── 0. config ─────────────────────────
insert into public.config_meta_ads_regras (parceiro_id, chave, valor, descricao) values
  ('dharma', 'resumo_dia_semana', 1, 'Resumo da agência (0555): dia em que o rascunho nasce (1 = segunda … 7 = domingo; 0 desliga)'),
  ('dharma', 'resumo_min_conversas', 5, 'Resumo da agência (0555): menos conversas que isto na semana, não faz resumo'),
  ('dharma', 'resumo_ja_nio_pct', 20, 'Resumo da agência (0555): % das conversas que já eram da Nio para virar sugestão'),
  ('dharma', 'resumo_cobertura_pct', 15, 'Resumo da agência (0555): % das conversas sem cobertura ou fora da área para virar sugestão'),
  ('dharma', 'resumo_ciente_dias', 3, 'Resumo da agência (0555): dias sem Ciente para avisar o admin')
on conflict (parceiro_id, chave) do nothing;

-- ───────────────────────── 1. tabela ─────────────────────────
create table if not exists public.agencia_resumos (
  id           bigint generated always as identity primary key,
  parceiro_id  text not null default 'dharma',
  agencia_id   text not null references public.agencias (id) on delete cascade,
  de           date not null,
  ate          date not null check (ate >= de),
  situacao     text not null default 'rascunho' check (situacao in ('rascunho', 'liberado', 'ciente', 'descartado', 'substituido')),
  numeros      jsonb not null,
  texto        text not null check (length(btrim(texto)) between 10 and 4000),
  criado_em    timestamptz not null default now(),
  criado_por   uuid,
  alterado_em  timestamptz,
  alterado_por uuid,
  liberado_em  timestamptz,
  liberado_por uuid,
  ciente_em    timestamptz,
  ciente_por   uuid
);
create unique index if not exists agencia_resumos_periodo_uq on public.agencia_resumos (agencia_id, de, ate)
  where situacao in ('rascunho', 'liberado', 'ciente');
create index if not exists agencia_resumos_agencia on public.agencia_resumos (agencia_id, criado_em desc);
alter table public.agencia_resumos enable row level security;   -- sem policy: só pelas funções abaixo
revoke all on public.agencia_resumos from anon, authenticated;
comment on table public.agencia_resumos is
  'Resumo do período para a agência (0555): rascunho → liberado pelo admin → ciente da agência. Só pelas funções agencia_resumo_*.';

-- ───────────────────────── 2. números e texto ─────────────────────────
create or replace function public._agencia_resumo_numeros(p_agencia text, p_de date, p_ate date)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare v_antes text := current_setting('request.jwt.claims', true); v_ok boolean := false; v_adm uuid; v_regua jsonb; r jsonb;
begin
  -- os números são os do painel dos leads: a mesma função, lida como admin (na rodada automática não há ninguém logado)
  if nullif(v_antes, '') is not null then v_ok := coalesce(public.meu_perfil(), '') = 'admin'; end if;
  if not v_ok then
    select u.id into v_adm from public.usuarios u where u.perfil = 'admin' and u.ativo order by u.id limit 1;
    if v_adm is null then raise exception 'Resumo da agência: nenhum admin ativo.'; end if;
    perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', v_adm)::text, true);
  end if;
  v_regua := public.regua_agencia(p_de, p_ate, p_agencia);
  perform set_config('request.jwt.claims', coalesce(nullif(v_antes, ''), '{}'), true);   -- '{}' = ninguém logado
  with l as materialized (
    select x ->> 'conta' as conta, x ->> 'ad_nome' as ad, x ->> 'prazo_status' as ps, x ->> 'instalado_em' is not null as inst,
           x ->> 'credito_ok_em' is not null as cred, coalesce(x ->> 'destino', 'em_andamento') as destino,
           -- sem cobertura, fachada recusada ou fora da área; crédito negado e biometria reprovada são outra conta
           coalesce(x ->> 'destino', '') in ('sem_cobertura', 'fora_area')
             or coalesce(x ->> 'saida_motivo', '') in ('fachada_nao_atendida', 'sem_cobertura', 'cidade_nao_atendida', 'fora_area') as sem_cob
      from jsonb_array_elements(v_regua -> 'linhas') x
  ), ad as (
    select ad, count(*)::int as n, (count(*) filter (where conta = 'ja_nio'))::int as ja from l where ad is not null
     group by ad having count(*) >= 5 and count(*) filter (where conta = 'ja_nio') >= 3
     order by (count(*) filter (where conta = 'ja_nio'))::numeric / count(*) desc, count(*) desc limit 1
  )
  select jsonb_build_object(
           'conversas', count(*), 'vendas', count(*) filter (where conta = 'venda'), 'instaladas', count(*) filter (where inst),
           'aprovados', count(*) filter (where cred and conta <> 'venda' and destino = 'em_andamento'),
           'ja_nio', count(*) filter (where conta = 'ja_nio'),
           'sem_cobertura', count(*) filter (where sem_cob and conta not in ('venda', 'ja_nio')),
           'credito_negado', count(*) filter (where destino = 'credito_negado' and conta not in ('venda', 'ja_nio') and not sem_cob),
           'no_prazo', count(*) filter (where ps = 'no_prazo'), 'fora_prazo', count(*) filter (where ps in ('atrasou', 'vencido')),
           'prazo_min', coalesce((v_regua ->> 'prazo_min')::numeric, 30),
           'gasto', (select coalesce(sum(m.gasto), 0) from public.meta_ads_diario m
                      where m.dia between p_de and p_ate
                        and m.campanha_id in (select d.campanha_id from public.meta_ads_campanhas_dono d where d.dono = 'agencia' and d.agencia_id = p_agencia)),
           'anuncio_ja_nio', (select jsonb_build_object('ad', ad.ad, 'n', ad.n, 'ja', ad.ja) from ad)) into r
    from l;
  return r;
end $$;
revoke all on function public._agencia_resumo_numeros(text, date, date) from public, anon, authenticated;

create or replace function public._agencia_resumo_texto(p_nome text, p_de date, p_ate date, n jsonb)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  tot int := (n ->> 'conversas')::int; ven int := (n ->> 'vendas')::int; ins int := (n ->> 'instaladas')::int; apr int := (n ->> 'aprovados')::int;
  ja int := (n ->> 'ja_nio')::int; cob int := (n ->> 'sem_cobertura')::int; cre int := (n ->> 'credito_negado')::int;
  ok int := (n ->> 'no_prazo')::int; fora int := (n ->> 'fora_prazo')::int; ad jsonb := nullif(n -> 'anuncio_ja_nio', 'null'::jsonb);
  p_ja numeric; p_cob numeric; t text; s text[] := '{}'; nl constant text := E'\n';
begin
  select coalesce(max(valor) filter (where chave = 'resumo_ja_nio_pct'), 20), coalesce(max(valor) filter (where chave = 'resumo_cobertura_pct'), 15)
    into p_ja, p_cob from public.config_meta_ads_regras where parceiro_id = 'dharma' and chave like 'resumo\_%';
  t := format('Oi, %s! Cruzei a sua campanha, de %s a %s, com os nossos atendimentos.', p_nome, to_char(p_de, 'DD/MM'), to_char(p_ate, 'DD/MM'));
  t := t || nl || nl || format('*Resultado:* R$ %s investidos, %s %s e %s.', replace(to_char(round((n ->> 'gasto')::numeric), 'FM999,999,990'), ',', '.'),
         tot, case when tot = 1 then 'conversa' else 'conversas' end,
         case when ven = 0 then 'nenhuma venda até agora'
              else ven || case when ven = 1 then ' venda' else ' vendas' end
                || case when ins = 0 then '' when ins = ven then case when ven = 1 then ', já instalada' else ', todas já instaladas' end
                        else ' (' || ins || case when ins = 1 then ' já instalada)' else ' já instaladas)' end end end);
  if apr > 0 then
    t := t || ' ' || case when apr = 1 then 'Mais 1 cliente já tem o crédito aprovado e está fechando o pedido.'
                          else 'Mais ' || apr || ' clientes já têm o crédito aprovado e estão fechando o pedido.' end;
  end if;
  if ja + cob + cre > 0 then
    t := t || nl || nl || format('*Onde estamos perdendo:* %s das %s conversas eram de pessoas que não podiam contratar:', ja + cob + cre, tot);
    if ja > 0 then t := t || nl || '• ' || ja || case when ja = 1 then ' já era cliente ou tinha pedido aberto na Nio' else ' já eram clientes ou tinham pedido aberto na Nio' end; end if;
    if cob > 0 then t := t || nl || '• ' || cob || case when cob = 1 then ' estava' else ' estavam' end || ' em endereço sem cobertura ou fora da área'; end if;
    if cre > 0 then t := t || nl || '• ' || cre || case when cre = 1 then ' teve' else ' tiveram' end || ' o crédito negado'; end if;
  end if;
  if ok + fora > 0 then
    t := t || nl || nl || format('*Do nosso lado:* %s com endereço viável e interesse, ',
           case when ok + fora = 1 then 'houve 1 lead' else 'dos ' || (ok + fora) || ' leads' end);
    t := t || case when ok + fora = 1 and ok = 1 then format('atendido em até %s min.', (n ->> 'prazo_min')::int)
                   when ok + fora = 1 then format('e passamos dos %s min para atender. Vamos melhorar esse tempo.', (n ->> 'prazo_min')::int)
                   when fora = 0 then format('atendemos todos em até %s min.', (n ->> 'prazo_min')::int)
                   else format('atendemos %s em até %s min. %s, e vamos melhorar esse tempo.', ok, (n ->> 'prazo_min')::int,
                               case when fora = 1 then 'O outro passou disso' else 'Os outros ' || fora || ' passaram disso' end) end;
  end if;
  if cob >= 3 and cob * 100.0 / greatest(tot, 1) >= p_cob then
    s := s || 'Rever a localização da campanha: os CEPs que a Nio atende estão em Canais › Cobertura.'::text;
  end if;
  if ja >= 3 and ja * 100.0 / greatest(tot, 1) >= p_ja then
    s := s || ('Incluir no anúncio algo como "para quem ainda não é cliente Nio".'
               || case when ad is not null then format(' No "%s", %s das %s conversas já eram da Nio.', ad ->> 'ad', ad ->> 'ja', ad ->> 'n') else '' end);
  end if;
  if cardinality(s) > 0 then
    t := t || nl || nl || case when cardinality(s) = 1 then '*Minha sugestão:*' else '*Minhas sugestões:*' end;
    for i in 1 .. cardinality(s) loop t := t || nl || i || '. ' || s[i]; end loop;
    t := t || nl || nl || 'O que acha?';
  else
    t := t || nl || nl || 'Por aqui, nada a mudar na campanha esta semana.';
  end if;
  return t;
end $$;
revoke all on function public._agencia_resumo_texto(text, date, date, jsonb) from public, anon, authenticated;

-- ───────────────────────── 3. criar (rotina e botão) ─────────────────────────
create or replace function public._agencia_resumo_criar(p_agencia text, p_de date, p_ate date, p_min int, p_por uuid)
returns bigint language plpgsql volatile security definer set search_path = public as $$
declare v_nome text; n jsonb; v_id bigint;
begin
  select a.nome into v_nome from public.agencias a where a.id = p_agencia and a.ativo;
  if v_nome is null then return null; end if;
  if exists (select 1 from public.agencia_resumos r where r.agencia_id = p_agencia and r.de = p_de and r.ate = p_ate and r.situacao in ('rascunho', 'liberado', 'ciente')) then return null; end if;
  n := public._agencia_resumo_numeros(p_agencia, p_de, p_ate);
  if coalesce((n ->> 'conversas')::int, 0) < greatest(p_min, 1) then return null; end if;
  -- rascunho que ninguém liberou não fica para trás: o novo toma o lugar dele
  update public.agencia_resumos set situacao = 'substituido', alterado_em = now(), alterado_por = p_por
   where agencia_id = p_agencia and situacao = 'rascunho';
  insert into public.agencia_resumos (agencia_id, de, ate, numeros, texto, criado_por)
  values (p_agencia, p_de, p_ate, n, public._agencia_resumo_texto(v_nome, p_de, p_ate, n), p_por) returning id into v_id;
  return v_id;
end $$;
revoke all on function public._agencia_resumo_criar(text, date, date, int, uuid) from public, anon, authenticated;

create or replace function public._agencia_resumo_rodar(p_hoje date default null)
returns int language plpgsql volatile security definer set search_path = public as $$
declare v_dia int; v_min int; h date := coalesce(p_hoje, (now() at time zone 'America/Sao_Paulo')::date); v_seg date; a record; n int := 0;
begin
  select coalesce(max(valor) filter (where chave = 'resumo_dia_semana'), 1), coalesce(max(valor) filter (where chave = 'resumo_min_conversas'), 5)
    into v_dia, v_min from public.config_meta_ads_regras where parceiro_id = 'dharma' and chave like 'resumo\_%';
  -- roda todo dia: se falhar no dia marcado, os dois dias seguintes ainda pegam a semana
  if v_dia not between 1 and 7 or (extract(isodow from h)::int - v_dia + 7) % 7 > 2 then return 0; end if;
  v_seg := date_trunc('week', (h - (extract(isodow from h)::int - v_dia + 7) % 7)::timestamp)::date - 7;
  for a in select g.id from public.agencias g where g.ativo order by g.id loop
    begin
      -- descartado pelo admin não volta sozinho
      if not exists (select 1 from public.agencia_resumos r where r.agencia_id = a.id and r.de = v_seg and r.ate = v_seg + 6)
         and public._agencia_resumo_criar(a.id, v_seg, v_seg + 6, v_min, null) is not null then n := n + 1; end if;
    exception when others then raise warning 'resumo da agência %: %', a.id, sqlerrm;
    end;
  end loop;
  return n;
end $$;
revoke all on function public._agencia_resumo_rodar(date) from public, anon, authenticated;

-- ───────────────────────── 4. o admin ─────────────────────────
create or replace function public.agencia_resumos_lista()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then return null; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'nome', a.nome, 'resumos', coalesce(z.l, '[]'::jsonb)) order by a.nome), '[]'::jsonb)
            from public.agencias a
            left join lateral (select jsonb_agg(jsonb_build_object('id', r.id, 'de', r.de, 'ate', r.ate, 'situacao', r.situacao, 'texto', r.texto,
                                        'criado_em', r.criado_em, 'liberado_em', r.liberado_em, 'ciente_em', r.ciente_em, 'ciente_por', u.nome) order by r.id desc) as l
                                 from (select * from public.agencia_resumos q where q.agencia_id = a.id and q.situacao <> 'substituido' order by q.id desc limit 12) r
                                 left join public.usuarios u on u.id = r.ciente_por) z on true
           where a.ativo and (z.l is not null or exists (select 1 from public.meta_ads_campanhas_dono d where d.dono = 'agencia' and d.agencia_id = a.id)));
end $$;

create or replace function public.agencia_resumo_fazer(p_agencia_id text)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare h date := (now() at time zone 'America/Sao_Paulo')::date; v_id bigint;
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then raise exception 'Só o admin faz o resumo da agência.' using errcode = '42501'; end if;
  if exists (select 1 from public.agencia_resumos r where r.agencia_id = p_agencia_id and r.de = h - 7 and r.ate = h - 1 and r.situacao in ('rascunho', 'liberado', 'ciente')) then
    raise exception 'Já existe um resumo desses 7 dias.' using errcode = 'P0001';
  end if;
  v_id := public._agencia_resumo_criar(p_agencia_id, h - 7, h - 1, 1, auth.uid());
  if v_id is null then raise exception 'Nenhuma conversa de anúncio dessa agência nos últimos 7 dias.' using errcode = 'P0001'; end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.agencia_resumo_mudar(p_id bigint, p_acao text, p_texto text default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare r public.agencia_resumos; v_txt text := nullif(btrim(coalesce(p_texto, '')), '');
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then raise exception 'Só o admin muda o resumo da agência.' using errcode = '42501'; end if;
  select * into r from public.agencia_resumos where id = p_id for update;
  if r.id is null then raise exception 'Resumo não encontrado.' using errcode = 'P0001'; end if;
  if p_acao in ('salvar', 'liberar') then
    if r.situacao <> 'rascunho' then raise exception 'Este resumo já saiu do rascunho. Atualize a tela.' using errcode = 'P0001'; end if;
    if length(coalesce(v_txt, r.texto)) not between 10 and 4000 then raise exception 'O texto precisa ter de 10 a 4.000 letras.' using errcode = 'P0001'; end if;
    update public.agencia_resumos set texto = coalesce(v_txt, texto), alterado_em = now(), alterado_por = auth.uid(),
           situacao = case when p_acao = 'liberar' then 'liberado' else situacao end,
           liberado_em = case when p_acao = 'liberar' then now() end, liberado_por = case when p_acao = 'liberar' then auth.uid() end
     where id = p_id;
    -- a agência vê um de cada vez: o liberado antigo que ficou sem Ciente sai de cena
    if p_acao = 'liberar' then
      update public.agencia_resumos set situacao = 'substituido', alterado_em = now(), alterado_por = auth.uid()
       where agencia_id = r.agencia_id and situacao = 'liberado' and id <> p_id;
    end if;
  elsif p_acao = 'descartar' then
    if r.situacao not in ('rascunho', 'liberado') then raise exception 'Este resumo já foi encerrado. Atualize a tela.' using errcode = 'P0001'; end if;
    update public.agencia_resumos set situacao = 'descartado', alterado_em = now(), alterado_por = auth.uid() where id = p_id;
  else raise exception 'Ação desconhecida.' using errcode = '22023';
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ───────────────────────── 5. a agência ─────────────────────────
create or replace function public.agencia_resumo_ver()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.sou_agencia() then return null; end if;
  return (select jsonb_build_object('id', r.id, 'de', r.de, 'ate', r.ate, 'texto', r.texto, 'liberado_em', r.liberado_em, 'ciente_em', r.ciente_em)
            from public.agencia_resumos r
           where r.agencia_id = public.minha_agencia() and r.situacao in ('liberado', 'ciente')
           order by r.liberado_em desc, r.id desc limit 1);
end $$;

create or replace function public.agencia_resumo_ciente(p_id bigint)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare v_em timestamptz;
begin
  if not public.sou_agencia() then raise exception 'Só a agência marca Ciente.' using errcode = '42501'; end if;
  update public.agencia_resumos set situacao = 'ciente', ciente_em = now(), ciente_por = auth.uid()
   where id = p_id and agencia_id = public.minha_agencia() and situacao = 'liberado' returning ciente_em into v_em;
  if v_em is null then   -- outro login da mesma agência já marcou: não é erro
    select r.ciente_em into v_em from public.agencia_resumos r where r.id = p_id and r.agencia_id = public.minha_agencia() and r.situacao = 'ciente';
  end if;
  if v_em is null then raise exception 'Este resumo não está mais disponível.' using errcode = 'P0001'; end if;
  return jsonb_build_object('ok', true, 'ciente_em', v_em);
end $$;

revoke all on function public.agencia_resumos_lista() from public, anon;
revoke all on function public.agencia_resumo_fazer(text) from public, anon;
revoke all on function public.agencia_resumo_mudar(bigint, text, text) from public, anon;
revoke all on function public.agencia_resumo_ver() from public, anon;
revoke all on function public.agencia_resumo_ciente(bigint) from public, anon;
grant execute on function public.agencia_resumos_lista() to authenticated;
grant execute on function public.agencia_resumo_fazer(text) to authenticated;
grant execute on function public.agencia_resumo_mudar(bigint, text, text) to authenticated;
grant execute on function public.agencia_resumo_ver() to authenticated;
grant execute on function public.agencia_resumo_ciente(bigint) to authenticated;

-- ───────────────────────── 6. avisos no celular do admin ─────────────────────────
alter table public.push_envios drop constraint if exists push_envios_gatilho_check;
alter table public.push_envios add constraint push_envios_gatilho_check check (gatilho = any (array['venda_ativar', 'venda_ativar_parada',
  'campanha_nova', 'janela_24h', 'objecao', 'docs_vencendo', 'fatura_d5', 'm10_risco', 'mari_parada', 'teste', 'handoff_sem_resposta',
  'msg_falhou', 'mari_sem_credito', 'regua_prazo', 'agencia_comentou', 'dharma_respondeu', 'resumo_pronto', 'resumo_ciente', 'resumo_sem_ciente']));

create or replace function public._resumo_avisos()
returns table (gatilho text, chave text, titulo text, corpo text, url text)
language sql stable security definer set search_path = public as $$
  with cfg as (select coalesce((select valor from public.config_meta_ads_regras where parceiro_id = 'dharma' and chave = 'resumo_ciente_dias'), 3) as dias)
  select z.g, r.id::text, z.t, 'Período de ' || to_char(r.de, 'DD/MM') || ' a ' || to_char(r.ate, 'DD/MM') || '. ' || z.c, 'metaads.html?de=push&resumo=1'
    from public.agencia_resumos r join public.agencias a on a.id = r.agencia_id cross join cfg
    cross join lateral (
      -- o feito no botão não avisa: quem fez está com a tela aberta
      select 'resumo_pronto' as g, '📋 Resumo para ' || a.nome || ' pronto' as t, 'Leia, ajuste e libere.' as c
       where r.situacao = 'rascunho' and r.criado_por is null and r.criado_em > now() - interval '24 hours'
      union all
      select 'resumo_ciente', '✅ ' || a.nome || ' marcou Ciente', 'A agência leu o resumo.'
       where r.situacao = 'ciente' and r.ciente_em > now() - interval '12 hours'
      union all
      select 'resumo_sem_ciente', '📋 ' || a.nome || ' ainda não marcou Ciente', 'Liberado há mais de ' || cfg.dias::int || ' dias.'
       where r.situacao = 'liberado' and r.liberado_em < now() - make_interval(days => cfg.dias::int)) z
   where r.criado_em > now() - interval '30 days'
     and not exists (select 1 from public.push_envios p where p.gatilho = z.g and p.chave = r.id::text)
$$;
revoke all on function public._resumo_avisos() from public, anon, authenticated;

do $do$
declare
  d text := pg_get_functiondef('public.push_pendentes(text)'::regprocedure);
  m constant text := E'\n  ), alvo as (';
  n constant text := $novo$
    union all
    -- 0555: resumo da agência — pronto para liberar, Ciente, ou liberado sem Ciente. Só o admin.
    select ra.gatilho, ra.chave, null::uuid, null::uuid, ra.titulo, ra.corpo, ra.url, true from public._resumo_avisos() ra
  ), alvo as ($novo$;
begin
  if position('_resumo_avisos' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, m, ''))) / length(m) <> 1 then
    raise exception '0555: push_pendentes mudou — o "), alvo as (" não foi achado uma vez só';
  end if;
  execute replace(d, m, n);
end;
$do$;

-- ───────────────────────── 7. conferência diária e vigia da agência ─────────────────────────
do $do$
declare
  d    text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  fim  constant text := E'return it;\\s*end;\\s*\\$function\\$\\s*$';
  novo constant text := $novo$-- 0555 — resumo da agência parado: rascunho sem decisão há mais de 2 dias, ou liberado sem Ciente além do prazo
  select count(*), string_agg(a.nome || case when r.situacao = 'rascunho' then ' (falta liberar)' else ' (sem Ciente)' end, ', ' order by r.id) into n, ex
    from public.agencia_resumos r join public.agencias a on a.id = r.agencia_id and a.ativo
   where (r.situacao = 'rascunho' and r.criado_em < now() - interval '2 days')
      or (r.situacao = 'liberado' and r.liberado_em < now() - make_interval(days => coalesce((select valor from public.config_meta_ads_regras
                                                                                     where parceiro_id = 'dharma' and chave = 'resumo_ciente_dias'), 3)::int));
  it := it || jsonb_build_object('codigo', 'agencia_resumo_parado', 'nome', 'Agência: resumo do período parado',
    'nivel', case when n = 0 then 'ok' else 'atencao' end, 'n', n,
    'texto', case when n = 0 then 'nenhum resumo parado' else format('%s resumo(s) parado(s): %s', n, left(ex, 160)) end,
    'fazer', case when n = 0 then null else 'Canais › Leads e atendimento › Resumo da agência: liberar, descartar ou falar com a agência.' end);

  return it;
end;
$function$
$novo$;
begin
  if position('agencia_resumo_parado' in d) > 0 then return; end if;
  if d !~ fim then raise exception '0555: conferencia_itens mudou — o "return it;" final não foi achado'; end if;
  execute left(d, length(d) - length(substring(d from fim))) || novo;
  if position('agencia_resumo_parado' in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0555: o item do resumo não entrou na conferencia_itens';
  end if;
end;
$do$;

do $$
declare d text := pg_get_functiondef('public.agencia_leituras_indevidas'::regproc);
begin
  if position('''agencia_resumo_ver''' in d) > 0 then return; end if;
  if regexp_count(d, 'funcoes_ok text\[\] := array\[') <> 1 then
    raise exception '0555: agencia_leituras_indevidas mudou — refazer a lista das funções conferidas a partir da versão no ar';
  end if;
  execute regexp_replace(d, 'funcoes_ok text\[\] := array\[', 'funcoes_ok text[] := array[''agencia_resumo_ver'', ''agencia_resumo_ciente'', ');   -- 0555
end $$;

-- ───────────────────────── 8. agenda: todo dia 8h05 (11h05 UTC); a função decide se é dia ─────────────────────────
do $agenda$
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise notice '0555: sem pg_cron (cópia local), agenda não criada';
    return;
  end if;
  execute $x$select cron.unschedule('agencia_resumo') where exists (select 1 from cron.job where jobname = 'agencia_resumo')$x$;
  execute $x$select cron.schedule('agencia_resumo', '5 11 * * *', $cron$select public._agencia_resumo_rodar();$cron$)$x$;
end $agenda$;

commit;
