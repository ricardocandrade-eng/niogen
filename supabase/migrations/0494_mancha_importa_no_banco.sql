-- NIOGEN | supabase/migrations/0494_mancha_importa_no_banco.sql | 04/12/2026 — Claude Code / Opus 5.5 (P169, continuação da 0492)
-- A 1ª carga pelo n8n (workflow mancha_nio, 04/12 22h35) derrubou o n8n por memória ("Workflow did not finish, possible
-- out-of-memory issue") com o CSV de MG (7,4 MB, 7.241 células) — o mesmo n8n da Mari; os agendados das 22h35 se perderam.
-- O CSV de MG chegou inteiro à nio_mancha_carga e foi fechado à mão (mancha_fechar: 6.992 livres · 204 semi · 45 bloqueadas).
-- As 27 UFs somam ~80 MB (PR 11,5 MB, RJ 11 MB, RS 9,9 MB): o arquivo não passa mais pelo n8n.
--
-- O que muda:
--   1. mancha_downloads: um pedido por UF (net.http_get do pg_net, assíncrono) e o resultado do processamento.
--   2. mancha_baixar(ufs, por_vez): pede o CSV das UFs (null = as de carga mais antiga, por_vez da config). Sem pg_net (cópia local
--      do portão) não faz nada.
--   3. mancha_csv_carregar(uf, texto, origem): lê o CSV no próprio banco (cabeçalho pelos nomes das colunas, ";" como separador),
--      manda em lotes de 1.000 ao mancha_lote e fecha com o mancha_fechar (as mesmas regras: vazio, colunas mudadas ou > 10 %
--      recusado → mantém a carga anterior e registra em importacoes).
--   4. mancha_processar(): pega UM pedido respondido por chamada (transação curta) e carrega; sem resposta em 15 min ou HTTP
--      diferente de 200 → registra o erro e mantém a carga anterior.
--   5. pg_cron: mancha_baixar às 3h20 de Brasília (06:20 UTC), mancha_processar a cada 2 min das 06:22 às 07:58 UTC.
--      config_regras.mancha ganha por_noite (6: as 27 UFs giram em ~5 dias) e csv_url.
-- O workflow n8n mancha_nio fica só com o resgate (geocodificação, leve).

begin;

update public.config_regras
   set valor = valor || jsonb_build_object('por_noite', coalesce((valor ->> 'por_noite')::int, 6),
                                           'csv_url', coalesce(valor ->> 'csv_url', 'https://raw.githubusercontent.com/timercs/kmz/main/csv/'))
 where chave = 'mancha';

create table if not exists public.mancha_downloads (
  id            bigserial primary key,
  uf            text not null,
  url           text not null,
  request_id    bigint,
  pedido_em     timestamptz not null default now(),
  processado_em timestamptz,
  resultado     jsonb
);
create index if not exists mancha_downloads_pendentes on public.mancha_downloads (pedido_em) where processado_em is null;
alter table public.mancha_downloads enable row level security;
drop policy if exists mancha_downloads_ler on public.mancha_downloads;
create policy mancha_downloads_ler on public.mancha_downloads for select to authenticated
  using ((select public.meu_perfil()) = 'admin');
revoke all on public.mancha_downloads from anon;
grant select on public.mancha_downloads to authenticated;
comment on table public.mancha_downloads is '0494 (P169): pedidos do CSV da mancha da Nio pelo pg_net (um por UF) e o resultado da carga';

-- ───────────── leitura do CSV no banco ─────────────
create or replace function public.mancha_csv_carregar(p_uf text, p_texto text, p_origem text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_uf    text := upper(btrim(p_uf));
  v_carga uuid := gen_random_uuid();
  cab     text[];
  i_st    int; i_coord int;
  n       int := 0;
  lote    record;
begin
  cab := string_to_array(regexp_replace(rtrim(split_part(coalesce(p_texto, ''), E'\n', 1), E'\r'), '^\ufeff', ''), ';');
  select array_agg(btrim(c) order by o) into cab from unnest(cab) with ordinality u(c, o);
  i_coord := array_position(cab, 'coordinates');
  i_st := coalesce(array_position(cab, 'cell_status_sales'), array_position(cab, 'cell_sales_status'));
  if i_coord is not null and i_st is not null then
    for lote in
      with l as (
        select t.ord, string_to_array(rtrim(t.linha, E'\r'), ';') as p
          from string_to_table(p_texto, E'\n') with ordinality as t(linha, ord)
         where t.ord > 1 and btrim(rtrim(t.linha, E'\r')) <> ''
      )
      select (l.ord - 2) / 1000 as k, count(*) as qtd,
             jsonb_agg(jsonb_build_object(
               'name', l.p[array_position(cab, 'name')], 'uf', l.p[array_position(cab, 'uf')],
               'city', l.p[array_position(cab, 'city')], 'locality', l.p[array_position(cab, 'locality')],
               'station', l.p[array_position(cab, 'station')], 'cell', l.p[array_position(cab, 'cell')],
               'cell_status_sales', l.p[i_st], 'ocup', l.p[array_position(cab, 'ocup')], 'hp', l.p[array_position(cab, 'hp')],
               'hc', l.p[array_position(cab, 'hc')], 'hp_viable', l.p[array_position(cab, 'hp_viable')],
               'coordinates', l.p[i_coord])) as linhas
        from l group by 1 order by 1
    loop
      n := n + lote.qtd;
      perform public.mancha_lote(v_carga, v_uf, lote.linhas, p_origem);
    end loop;
  end if;
  return public.mancha_fechar(v_carga, v_uf, p_origem, n)
         || jsonb_build_object('enviadas', n, 'colunas_ok', i_coord is not null and i_st is not null);
end $$;
revoke all on function public.mancha_csv_carregar(text, text, text) from public, anon, authenticated;
grant execute on function public.mancha_csv_carregar(text, text, text) to service_role;

-- ───────────── pedir os CSVs (pg_net) ─────────────
create or replace function public.mancha_baixar(p_ufs text[] default null, p_por_vez int default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  cfg   jsonb := coalesce((select valor from public.config_regras where chave = 'mancha'), '{}'::jsonb);
  base  text := coalesce(cfg ->> 'csv_url', 'https://raw.githubusercontent.com/timercs/kmz/main/csv/');
  lista text[];
  u     text;
  rid   bigint;
  feitos text[] := '{}';
begin
  if to_regprocedure('net.http_get(text,jsonb,jsonb,integer)') is null then
    return jsonb_build_object('ok', false, 'motivo', 'sem pg_net');
  end if;
  if p_ufs is not null then
    select array_agg(x) into lista
      from (select distinct upper(btrim(v)) x from unnest(p_ufs) v) a
     where x in (select jsonb_array_elements_text(public.mancha_ufs()));
  else
    select array_agg(uf order by ult nulls first, uf) into lista
      from (select f.uf, (select max(i.criado_em) from public.importacoes i
                           where i.tipo = 'mancha_nio' and i.aplicado_em is not null and i.resumo ->> 'uf' = f.uf) as ult
              from jsonb_array_elements_text(public.mancha_ufs()) f(uf)
             order by 2 nulls first, 1
             limit coalesce(p_por_vez, (cfg ->> 'por_noite')::int, 6)) s;
  end if;
  foreach u in array coalesce(lista, '{}') loop
    if exists (select 1 from public.mancha_downloads where uf = u and processado_em is null and pedido_em > now() - interval '15 minutes') then
      continue;   -- já pedido e ainda no prazo
    end if;
    execute 'select net.http_get(url := $1, timeout_milliseconds := 120000)' into rid using base || u || '.csv';
    insert into public.mancha_downloads (uf, url, request_id) values (u, base || u || '.csv', rid);
    feitos := feitos || u;
  end loop;
  return jsonb_build_object('ok', true, 'pedidas', to_jsonb(feitos));
end $$;
revoke all on function public.mancha_baixar(text[], int) from public, anon, authenticated;
grant execute on function public.mancha_baixar(text[], int) to service_role;

-- ───────────── carregar uma resposta por chamada ─────────────
create or replace function public.mancha_processar()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  d   public.mancha_downloads;
  st  int; txt text; err text; tmo boolean;
  r   jsonb;
begin
  if to_regclass('net._http_response') is null then
    return jsonb_build_object('ok', false, 'motivo', 'sem pg_net');
  end if;
  for d in select * from public.mancha_downloads where processado_em is null order by pedido_em for update skip locked loop
    execute 'select status_code, content, error_msg, coalesce(timed_out, false) from net._http_response where id = $1'
       into st, txt, err, tmo using d.request_id;
    if st is null and err is null and not coalesce(tmo, false) then
      if d.pedido_em > now() - interval '15 minutes' then continue; end if;   -- ainda sem resposta
      err := 'sem resposta em 15 min';
    end if;
    if st = 200 then
      r := public.mancha_csv_carregar(d.uf, txt, d.url);
    else
      r := public.mancha_fechar(gen_random_uuid(), d.uf, d.url, 0)
           || jsonb_build_object('erro', coalesce(err, case when tmo then 'tempo esgotado' end, 'HTTP ' || st));
    end if;
    update public.mancha_downloads set processado_em = now(), resultado = r where id = d.id;
    return jsonb_build_object('ok', true, 'uf', d.uf) || r;   -- uma por chamada: transação curta
  end loop;
  return jsonb_build_object('ok', true, 'nada', true);
end $$;
revoke all on function public.mancha_processar() from public, anon, authenticated;
grant execute on function public.mancha_processar() to service_role;

-- ───────────── agenda (a cópia local do portão não tem pg_cron) ─────────────
do $agenda$
begin
  if not exists (select 1 from pg_namespace where nspname = 'cron') then
    raise notice '0494: sem pg_cron (cópia local) — agendamento pulado';
    return;
  end if;
  execute $x$select cron.unschedule(jobname) from cron.job where jobname in ('mancha_baixar', 'mancha_processar')$x$;
  execute $x$select cron.schedule('mancha_baixar', '20 6 * * *', $c$
    select public.mancha_baixar() where coalesce((select (valor ->> 'ligado')::boolean from public.config_regras where chave = 'mancha'), true)
  $c$)$x$;
  execute $x$select cron.schedule('mancha_processar', '*/2 6-7 * * *', $c$
    select public.mancha_processar() where exists (select 1 from public.mancha_downloads where processado_em is null)
  $c$)$x$;
end $agenda$;

commit;
