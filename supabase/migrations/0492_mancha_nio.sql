-- NIOGEN | supabase/migrations/0492_mancha_nio.sql | 04/12/2026 — Claude Code / Opus 5.5 (P169)
-- Rogério (Nio, 04/12/2026, WhatsApp): DFV "sem viabilidade" não é descarte — "veja se está na mancha; se estiver, liberar no forms".
-- Decisões do Ricardo (04/12 14h42): Live mantém o layout (só o motivo "mancha" no item do formulário) · semi bloqueada = pendência,
-- sem descarte · mini-mapa na Cobertura e na Ficha. Prompt: docs/Prompt_mancha_nio_viabilidade_041226_1540.md.
--
-- Mancha = polígonos das CÉLULAS da rede da Nio (Time de Performance Canais), CSV público por UF
-- (raw.githubusercontent.com/timercs/kmz/main/csv/<UF>.csv). O importador é o workflow n8n "mancha_nio" (n8n/deploy_mancha_nio.py).
--
-- O que muda:
--   1. nio_mancha_celulas (parceiro_id): uma linha por célula do CSV — status de venda (livre · semi · bloqueada), ocupação, HP,
--      polígono em graus (x = longitude, y = latitude) e em metros (projeção local da própria célula), índice GiST.
--      SEM PostGIS: os tipos geométricos do próprio Postgres (polygon, path, <->, @>) bastam para "o ponto está dentro?" e
--      "a quantos metros da borda?" — e funcionam igual na cópia local do portão, que não tem PostGIS.
--      Carga por UF em lotes (nio_mancha_carga) e troca numa transação só (mancha_fechar). Veio vazia ou faltando → NÃO apaga a
--      carga anterior; a importação fica em importacoes (tipo mancha_nio) com o erro, e a conferência acusa.
--   2. _mancha_ponto(lat, lon): a célula que contém o ponto (a de maior HP, quando o CSV repete o polígono com status diferentes)
--      ou a distância até a mais próxima. Situação: livre · semi · bloqueada · fora · conferir_no_mapa (a < borda_m da borda de uma
--      célula não bloqueada, sem estar dentro de uma livre) · sem_carga (nenhuma célula a 50 km: a mancha não decide).
--   3. cobertura_decidir(portal, dfv, mancha): ordem portal → DFV (fachada) → DFV (200 m) → MANCHA. Valores novos:
--      elegivel_mancha (célula livre ou conferir no mapa → Pedir liberação, o mesmo formulário dos 200 m) e mancha_semi
--      (célula semi bloqueada → pendência "conferir com a Nio", sem descarte). Bloqueada, fora ou sem carga → como antes.
--      A versão de 2 argumentos não muda.
--   4. mari_viab_gravar / _viab_gravar_venda: o n8n (mari_viabilidade) manda a coordenada do endereço em p_saida.geo quando o portal
--      diz "sem viabilidade" (geocodificação por CEP — provável); a decisão sai com a mancha NA MESMA GRAVAÇÃO (a Mari nunca vê um
--      "sem_cobertura" que a mancha desfaria depois). A mancha vai em cobertura_detalhe.mancha e em mancha_consultas.
--   5. mancha_coordenada(conversa, venda, lat, lon, origem): a coordenada colada pelo atendente (confirmada) ou achada pela tela;
--      refaz a decisão da conversa (só quando o portal disse "sem viabilidade" e a decisão é da mancha ou sem cobertura).
--      A tela nunca grava a decisão: chama esta função.
--   6. _funil_calcular: elegivel_mancha e mancha_semi não são Saída (como o elegivel_200m) · v_leads: entram no degrau dos 200 m
--      com status próprio (conferir_mancha · mancha_semi, vez do time, 4 h) · lead_registrar_consulta: rótulos do "desfazer".
--   7. Live 2.0 (layout igual): o item "📝 Aguardando retorno do form" ganha " · motivo: dentro da mancha da Nio".
--   8. Resgate (uma vez, P169 item 9): mancha_resgate_candidatos() (Saída "Fachada não atendida" / sem_cobertura dos últimos 60 dias
--      com CEP e número) → o n8n geocodifica → mancha_resgate_gravar(): célula livre (ou na borda) vira linha em mancha_resgate e
--      tarefa 🔥 no Conferir/Live 2.0 ("Dentro da mancha da Nio"). NÃO reabre: o time decide (mancha_resgate_decidir) ou expira em
--      resgate_dias.
--   9. conferencia_itens: "Mancha da Nio carregada" (UF vendida sem célula ou carga com mais de 8 dias) e "Dentro da mancha sem
--      formulário" (elegivel_mancha há mais de 24 h sem o formulário enviado).
-- Config: config_regras.mancha {ligado, borda_m, importacao_max_dias, form_horas, resgate_dias}. "ligado": false → a mancha não
-- entra na decisão (volta ao portal + DFV), sem deploy.
--
-- Regra 20: (1) elegivel_mancha = vez do backoffice na escada dos 200 m (time_agora); mancha_semi = mesma escada até o time abrir a
-- pendência (Revisar em 2 dias); (2) os dois têm prazo que vira alerta (escada + item da conferência; resgate expira); (3) a decisão
-- só muda por cobertura_decidir, dentro de mari_viab_gravar / mancha_coordenada (autor em mancha_consultas.por); (4) célula = CSV da
-- Nio importado; a viabilidade oficial continua sendo o portal — a mancha só decide se vale pedir liberação, nunca libera venda;
-- (5) dois itens novos na conferência. Regra 15: parceiro_id nas tabelas novas, limites em config_regras, importador isolado
-- testado contra referencia-nio/mancha_amostra.csv. Regra 5: a geocodificação manda só CEP (ou rua + cidade) ao OpenStreetMap —
-- nunca nome, telefone ou CPF. Regra 19: _mancha_ponto lê no máximo 12 células pelo índice GiST (vizinho mais próximo); o mini-mapa
-- (mancha_vizinhas) devolve até 15 polígonos num raio de 700 m — nunca a UF inteira.

begin;

-- ───────────── 0. config ─────────────
insert into public.config_regras (chave, valor, descricao) values
  ('mancha', '{"ligado": true, "borda_m": 100, "importacao_max_dias": 8, "form_horas": 24, "resgate_dias": 7}',
   'Mancha da Nio (0492, P169): ligado (entra na decisão de cobertura) · borda_m (perto da borda = conferir no mapa) · importacao_max_dias (conferência) · form_horas (elegível sem formulário) · resgate_dias (tarefa do resgate expira)')
on conflict (chave) do nothing;

-- ───────────── 1. tabelas ─────────────
create table if not exists public.nio_mancha_celulas (
  id             bigserial primary key,
  parceiro_id    text not null default 'dharma',
  uf             text not null,
  cidade         text,
  localidade     text,
  estacao        text,
  celula         text,
  nome           text,
  status_venda   text not null check (status_venda in ('livre', 'semi', 'bloqueada')),
  status_texto   text,
  ocupacao       numeric,          -- fração (0,084 = 8,4 %)
  hp             int,
  hc             int,
  hp_viavel      int,
  poligono       polygon not null, -- graus: x = longitude, y = latitude
  poligono_m     polygon not null, -- metros: x = lon · 111320 · escala_x, y = lat · 110574
  escala_x       double precision not null,
  importado_em   timestamptz not null default now(),
  origem_arquivo text
);
create index if not exists nio_mancha_celulas_geo on public.nio_mancha_celulas using gist (poligono);
create index if not exists nio_mancha_celulas_uf on public.nio_mancha_celulas (uf);
alter table public.nio_mancha_celulas enable row level security;
drop policy if exists nio_mancha_celulas_ler on public.nio_mancha_celulas;
create policy nio_mancha_celulas_ler on public.nio_mancha_celulas for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
revoke all on public.nio_mancha_celulas from anon;
grant select on public.nio_mancha_celulas to authenticated;
comment on table public.nio_mancha_celulas is '0492 (P169): células da rede da Nio (mancha), do CSV público do Time de Performance Canais — só o importador grava';

create table if not exists public.nio_mancha_carga (   -- lotes de uma importação em andamento (some no mancha_fechar)
  carga          uuid not null,
  criado_em      timestamptz not null default now(),
  parceiro_id    text not null default 'dharma',
  uf             text not null,
  cidade         text, localidade text, estacao text, celula text, nome text,
  status_venda   text not null,
  status_texto   text,
  ocupacao       numeric, hp int, hc int, hp_viavel int,
  poligono       polygon not null,
  poligono_m     polygon not null,
  escala_x       double precision not null,
  origem_arquivo text
);
create index if not exists nio_mancha_carga_carga on public.nio_mancha_carga (carga);
alter table public.nio_mancha_carga enable row level security;
revoke all on public.nio_mancha_carga from anon, authenticated;

create table if not exists public.mancha_consultas (
  id           bigserial primary key,
  parceiro_id  text not null default 'dharma',
  criado_em    timestamptz not null default now(),
  conversa_id  uuid references public.mari_conversas(id) on delete set null,
  venda_id     uuid references public.vendas(id) on delete set null,
  lat          double precision,
  lon          double precision,
  origem       text not null check (origem in ('atendente', 'dfv', 'cep', 'rua', 'tela', 'resgate')),
  precisao     text not null check (precisao in ('confirmada', 'provavel')),
  situacao     text,
  resultado    jsonb,
  decisao_antes  text,
  decisao_depois text,
  por          uuid default auth.uid()
);
create index if not exists mancha_consultas_conversa on public.mancha_consultas (conversa_id, criado_em desc);
create index if not exists mancha_consultas_venda on public.mancha_consultas (venda_id, criado_em desc);
alter table public.mancha_consultas enable row level security;
drop policy if exists mancha_consultas_ler on public.mancha_consultas;
create policy mancha_consultas_ler on public.mancha_consultas for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
revoke all on public.mancha_consultas from anon;
grant select on public.mancha_consultas to authenticated;
comment on table public.mancha_consultas is '0492 (P169): toda leitura da mancha num endereço (robô, tela, resgate) — coordenada, origem, célula e a decisão antes/depois';

create table if not exists public.mancha_resgate (
  id           bigserial primary key,
  parceiro_id  text not null default 'dharma',
  criado_em    timestamptz not null default now(),
  conversa_id  uuid references public.mari_conversas(id) on delete cascade,
  venda_id     uuid references public.vendas(id) on delete cascade,
  saida_em     timestamptz,
  celula_id    bigint,
  celula_nome  text,
  situacao     text not null,
  estado       text not null default 'aberto' check (estado in ('aberto', 'reaberto', 'descartado')),
  decidido_em  timestamptz,
  decidido_por uuid,
  nota         text,
  constraint mancha_resgate_um_lead check (conversa_id is not null or venda_id is not null)
);
create unique index if not exists mancha_resgate_conversa on public.mancha_resgate (conversa_id) where conversa_id is not null;
create unique index if not exists mancha_resgate_venda on public.mancha_resgate (venda_id) where venda_id is not null and conversa_id is null;
alter table public.mancha_resgate enable row level security;
drop policy if exists mancha_resgate_ler on public.mancha_resgate;
create policy mancha_resgate_ler on public.mancha_resgate for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
revoke all on public.mancha_resgate from anon;
grant select on public.mancha_resgate to authenticated;
comment on table public.mancha_resgate is '0492 (P169): Saída por cobertura dos últimos 60 dias com o endereço dentro da mancha — tarefa 🔥 no Conferir; o time decide';

-- importacoes aceita o tipo novo (se houver lista fechada)
do $$
declare d text;
begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conrelid = 'public.importacoes'::regclass and conname = 'importacoes_tipo_check';
  if d is not null and position('mancha_nio' in d) = 0 then
    execute 'alter table public.importacoes drop constraint importacoes_tipo_check';
    execute 'alter table public.importacoes add constraint importacoes_tipo_check ' || regexp_replace(d, 'ARRAY\[', 'ARRAY[''mancha_nio''::text, ');
  end if;
end $$;

-- a decisão aceita os valores novos
alter table public.mari_conversas drop constraint if exists mari_conversas_cobertura_decisao_check;
alter table public.mari_conversas add constraint mari_conversas_cobertura_decisao_check
  check (cobertura_decisao is null or cobertura_decisao in ('viavel', 'elegivel_200m', 'sem_cobertura', 'unidade_fora_lista', 'indefinida',
                                                            'elegivel_mancha', 'mancha_semi'));

-- ───────────── 2. leitura do CSV (texto da Nio → valores) ─────────────
create or replace function public._mancha_status(p text) returns text language sql immutable as $$
  select case when p ~* 'sem\s+restri' then 'livre'
              when p ~* 'semi' then 'semi'
              when p ~* 'bloque' then 'bloqueada' end
$$;
create or replace function public._mancha_num(p text) returns numeric language sql immutable as $$
  select case when btrim(coalesce(p, '')) ~ '^-?[0-9]+([.,][0-9]+)?([eE][-+]?[0-9]+)?$' then replace(btrim(p), ',', '.')::numeric end
$$;
-- "lon,lat,0 lon,lat,0 …" → o polígono em graus e em metros (projeção equiretangular na latitude média da própria célula)
create or replace function public._mancha_geo(p text)
returns table (poligono polygon, poligono_m polygon, escala double precision) language sql immutable as $$
  with pts as (
    select s.ord, split_part(s.pt, ',', 1)::float8 as lon, split_part(s.pt, ',', 2)::float8 as lat
      from regexp_split_to_table(btrim(coalesce(p, '')), '\s+') with ordinality as s(pt, ord)
     where s.pt ~ '^-?[0-9]+(\.[0-9]+)?,-?[0-9]+(\.[0-9]+)?(,.*)?$'
  ), e as (select cos(radians(avg(lat))) as k, count(*) as n from pts)
  select ('(' || string_agg(format('(%s,%s)', pts.lon, pts.lat), ',' order by pts.ord) || ')')::polygon,
         ('(' || string_agg(format('(%s,%s)', pts.lon * 111320 * e.k, pts.lat * 110574), ',' order by pts.ord) || ')')::polygon,
         e.k
    from pts cross join e
   where e.n >= 3
   group by e.k
$$;

-- ───────────── 3. importação (o n8n manda lotes; o fechar troca a UF numa transação) ─────────────
create or replace function public.mancha_ufs() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(uf order by uf), '[]'::jsonb)
    from (select distinct upper(btrim(uf)) as uf from public.config_area where ativo and coalesce(btrim(uf), '') ~ '^[A-Za-z]{2}$') x
$$;
revoke all on function public.mancha_ufs() from public, anon, authenticated;
grant execute on function public.mancha_ufs() to service_role;

create or replace function public.mancha_lote(p_carga uuid, p_uf text, p_linhas jsonb, p_origem text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int; t int;
begin
  delete from public.nio_mancha_carga where criado_em < now() - interval '1 day';   -- carga abandonada
  t := coalesce(jsonb_array_length(p_linhas), 0);
  insert into public.nio_mancha_carga (carga, uf, cidade, localidade, estacao, celula, nome, status_venda, status_texto,
                                       ocupacao, hp, hc, hp_viavel, poligono, poligono_m, escala_x, origem_arquivo)
  select p_carga, upper(p_uf), nullif(btrim(x ->> 'city'), ''), nullif(btrim(x ->> 'locality'), ''), nullif(btrim(x ->> 'station'), ''),
         nullif(btrim(x ->> 'cell'), ''), nullif(btrim(x ->> 'name'), ''), st.s, nullif(btrim(x ->> 'cell_status_sales'), ''),
         public._mancha_num(x ->> 'ocup'), round(public._mancha_num(x ->> 'hp'))::int, round(public._mancha_num(x ->> 'hc'))::int,
         round(public._mancha_num(x ->> 'hp_viable'))::int, g.poligono, g.poligono_m, g.escala, p_origem
    from jsonb_array_elements(coalesce(p_linhas, '[]'::jsonb)) x
    cross join lateral (select public._mancha_status(coalesce(x ->> 'cell_status_sales', x ->> 'cell_sales_status')) as s) st
    cross join lateral public._mancha_geo(x ->> 'coordinates') g
   where st.s is not null
     and upper(coalesce(nullif(btrim(x ->> 'uf'), ''), p_uf)) = upper(p_uf);
  get diagnostics n = row_count;
  return jsonb_build_object('ok', true, 'recebidas', t, 'aceitas', n, 'ignoradas', t - n);
end $$;
revoke all on function public.mancha_lote(uuid, text, jsonb, text) from public, anon, authenticated;
grant execute on function public.mancha_lote(uuid, text, jsonb, text) to service_role;

create or replace function public.mancha_fechar(p_carga uuid, p_uf text, p_origem text, p_enviadas int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int; r jsonb; v_uf text := upper(p_uf); v_ant int;
begin
  select count(*) into n from public.nio_mancha_carga where carga = p_carga and uf = v_uf;
  select count(*) into v_ant from public.nio_mancha_celulas where uf = v_uf;
  -- vazia, ou mais de 10 % das linhas recusadas → algo mudou no arquivo: mantém a carga anterior e avisa (conferência)
  if n = 0 or n < 0.9 * coalesce(p_enviadas, n) then
    delete from public.nio_mancha_carga where carga = p_carga;
    insert into public.importacoes (tipo, arquivo_nome, dt_ref, linhas, aplicadas, ignoradas, resumo)
    values ('mancha_nio', p_origem, (now() at time zone 'America/Sao_Paulo')::date, coalesce(p_enviadas, 0), 0, coalesce(p_enviadas, 0),
            jsonb_build_object('uf', v_uf, 'erro', case when n = 0 then 'arquivo vazio ou ilegível' else format('só %s de %s linhas aceitas', n, p_enviadas) end,
                               'manteve_carga_anterior', v_ant));
    return jsonb_build_object('ok', false, 'uf', v_uf, 'aceitas', n, 'enviadas', p_enviadas, 'manteve', v_ant);
  end if;
  delete from public.nio_mancha_celulas where uf = v_uf;
  insert into public.nio_mancha_celulas (parceiro_id, uf, cidade, localidade, estacao, celula, nome, status_venda, status_texto,
                                         ocupacao, hp, hc, hp_viavel, poligono, poligono_m, escala_x, importado_em, origem_arquivo)
  select parceiro_id, uf, cidade, localidade, estacao, celula, nome, status_venda, status_texto,
         ocupacao, hp, hc, hp_viavel, poligono, poligono_m, escala_x, now(), coalesce(origem_arquivo, p_origem)
    from public.nio_mancha_carga where carga = p_carga and uf = v_uf;
  delete from public.nio_mancha_carga where carga = p_carga;
  select jsonb_build_object('uf', v_uf, 'celulas', count(*), 'cidades', count(distinct cidade),
                            'livre', count(*) filter (where status_venda = 'livre'), 'semi', count(*) filter (where status_venda = 'semi'),
                            'bloqueada', count(*) filter (where status_venda = 'bloqueada'), 'antes', v_ant)
    into r from public.nio_mancha_celulas where uf = v_uf;
  insert into public.importacoes (tipo, arquivo_nome, dt_ref, linhas, aplicadas, ignoradas, resumo, aplicado_em)
  values ('mancha_nio', p_origem, (now() at time zone 'America/Sao_Paulo')::date, coalesce(p_enviadas, n), n,
          greatest(coalesce(p_enviadas, n) - n, 0), r, now());
  return jsonb_build_object('ok', true) || r;
end $$;
revoke all on function public.mancha_fechar(uuid, text, text, int) from public, anon, authenticated;
grant execute on function public.mancha_fechar(uuid, text, text, int) to service_role;

-- ───────────── 4. o ponto na mancha ─────────────
create or replace function public._mancha_ponto(p_lat double precision, p_lon double precision)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_cfg   jsonb := coalesce((select valor from public.config_regras where chave = 'mancha'), '{}'::jsonb);
  v_borda numeric := coalesce((v_cfg ->> 'borda_m')::numeric, 100);
  pt      point;
  v_den   jsonb; v_prox jsonb; v_livre_m numeric; v_n int; v_sit text;
begin
  if p_lat is null or p_lon is null or abs(p_lat) > 90 or abs(p_lon) > 180 or (p_lat = 0 and p_lon = 0) then
    return jsonb_build_object('situacao', 'sem_ponto');
  end if;
  pt := point(p_lon, p_lat);
  with cand as materialized (
    select c.id, c.uf, c.cidade, c.localidade, c.celula, c.nome, c.status_venda as status, c.status_texto, c.ocupacao, c.hp, c.importado_em,
           c.poligono @> pt as contem,
           round((point(p_lon * 111320 * c.escala_x, p_lat * 110574) <-> path(c.poligono_m))::numeric) as borda_m
      from public.nio_mancha_celulas c
     order by c.poligono <-> pt
     limit 12
  )
  select (select to_jsonb(x) from (select * from cand where contem order by hp desc nulls last, id limit 1) x),
         (select to_jsonb(x) from (select * from cand where not contem order by borda_m, id limit 1) x),
         (select min(borda_m) from cand where not contem and status <> 'bloqueada'),
         (select count(*) from cand)
    into v_den, v_prox, v_livre_m, v_n;
  if v_n = 0 or (v_den is null and (v_prox ->> 'borda_m')::numeric > 50000) then
    return jsonb_build_object('situacao', 'sem_carga', 'distancia_m', (v_prox ->> 'borda_m')::numeric);
  end if;
  v_sit := case
    when v_den ->> 'status' = 'livre' then 'livre'
    when v_den ->> 'status' = 'semi' then 'semi'
    when v_livre_m < v_borda then 'conferir_no_mapa'   -- dentro de bloqueada ou fora, mas a < borda_m de uma célula que vende
    when v_den is not null then 'bloqueada'
    else 'fora' end;
  return jsonb_strip_nulls(jsonb_build_object(
    'situacao', v_sit,
    'dentro', v_den is not null,
    'perto_borda', case when v_den is not null then (v_den ->> 'borda_m')::numeric < v_borda end,
    'borda_m', (v_den ->> 'borda_m')::numeric,
    'distancia_m', case when v_den is null then (v_prox ->> 'borda_m')::numeric end,
    'livre_perto_m', case when v_sit = 'conferir_no_mapa' then v_livre_m end,
    'celula', case when v_den is not null then v_den - 'contem' - 'borda_m' end,
    'proxima', case when v_den is null then v_prox - 'contem' end));
end $$;
revoke all on function public._mancha_ponto(double precision, double precision) from public, anon, authenticated;
grant execute on function public._mancha_ponto(double precision, double precision) to service_role;

create or replace function public.mancha_ponto(p_lat double precision, p_lon double precision)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then raise exception 'Só admin ou backoffice.' using errcode = '42501'; end if;
  return public._mancha_ponto(p_lat, p_lon);
end $$;
revoke all on function public.mancha_ponto(double precision, double precision) from public, anon;
grant execute on function public.mancha_ponto(double precision, double precision) to authenticated;

-- mini-mapa: a célula e as vizinhas num raio (nunca a UF inteira)
create or replace function public.mancha_vizinhas(p_lat double precision, p_lon double precision, p_raio_m int default 700)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare pt point; r jsonb;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then raise exception 'Só admin ou backoffice.' using errcode = '42501'; end if;
  if p_lat is null or p_lon is null then return '[]'::jsonb; end if;
  pt := point(p_lon, p_lat);
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'nome', c.nome, 'status', c.status_venda, 'ocupacao', c.ocupacao,
                                               'contem', c.poligono @> pt,
                                               'pontos', (select jsonb_agg(jsonb_build_array(m[1]::float8, m[2]::float8))
                                                            from regexp_matches(c.poligono::text, '\(([-0-9.eE+]+),([-0-9.eE+]+)\)', 'g') m))
                            order by c.d), '[]'::jsonb)
    into r
    from (select x.*, x.poligono <-> pt as d from public.nio_mancha_celulas x
           order by x.poligono <-> pt limit 15) c
   where c.d <= least(greatest(coalesce(p_raio_m, 700), 100), 3000) / 111000.0;
  return r;
end $$;
revoke all on function public.mancha_vizinhas(double precision, double precision, int) from public, anon;
grant execute on function public.mancha_vizinhas(double precision, double precision, int) to authenticated;

-- a mancha só entra quando o portal disse "sem viabilidade" e há coordenada; devolve o resultado com a origem do ponto
create or replace function public._mancha_avaliar(p_portal text, p_geo jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_lat float8; v_lon float8; v_o text;
begin
  if p_portal is distinct from 'sem_viabilidade' or p_geo is null or jsonb_typeof(p_geo) <> 'object' then return null; end if;
  if not coalesce((select (valor ->> 'ligado')::boolean from public.config_regras where chave = 'mancha'), true) then return null; end if;
  begin v_lat := (p_geo ->> 'lat')::float8; v_lon := (p_geo ->> 'lon')::float8; exception when others then return null; end;
  if v_lat is null or v_lon is null then return null; end if;
  v_o := coalesce(nullif(p_geo ->> 'origem', ''), 'cep');
  if v_o not in ('atendente', 'dfv', 'cep', 'rua', 'tela', 'resgate') then v_o := 'cep'; end if;
  return public._mancha_ponto(v_lat, v_lon)
         || jsonb_build_object('origem', v_o, 'precisao', case when v_o in ('atendente', 'dfv') then 'confirmada' else 'provavel' end,
                               'lat', round(v_lat::numeric, 7), 'lon', round(v_lon::numeric, 7), 'em', now());
end $$;
revoke all on function public._mancha_avaliar(text, jsonb) from public, anon, authenticated;

-- ───────────── 5. a decisão: portal → DFV → 200 m → mancha ─────────────
create or replace function public.cobertura_decidir(p_portal text, p_dfv text, p_mancha text) returns text language sql immutable as $$
  select case
    when b.d in ('sem_cobertura', 'indefinida') and p_portal = 'sem_viabilidade' and p_mancha in ('livre', 'conferir_no_mapa') then 'elegivel_mancha'
    when b.d in ('sem_cobertura', 'indefinida') and p_portal = 'sem_viabilidade' and p_mancha = 'semi' then 'mancha_semi'
    else b.d end
    from (select public.cobertura_decidir(p_portal, p_dfv) as d) b
$$;

-- remendo de função: troca um trecho que tem de existir uma vez só (texto exato) — falha alto se a função mudou
create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text, p_vezes int default 1)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> p_vezes then
    raise exception '0492: % mudou — o trecho "%" não foi achado % vez(es)', p_fn, left(p_velho, 80), p_vezes;
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0492: o remendo não entrou em %', p_fn; end if;
end $r$;

-- 5a. conversa (robô do portal → Mari)
select pg_temp._remendar('public.mari_viab_gravar(uuid,jsonb,jsonb,text)'::regprocedure, 'v_m jsonb;   -- 0492',
  'c record; v_conf text;', 'c record; v_conf text; v_m jsonb;   -- 0492');
select pg_temp._remendar('public.mari_viab_gravar(uuid,jsonb,jsonb,text)'::regprocedure, '_mancha_avaliar(v_op',
  'v_dec := public.cobertura_decidir(v_op, v_dfv);',
  $v$v_m := public._mancha_avaliar(v_op, p_saida -> 'geo');   -- 0492 (P169): portal "sem viabilidade" → a mancha da Nio no ponto do endereço
  v_dec := public.cobertura_decidir(v_op, v_dfv, v_m ->> 'situacao');$v$);
select pg_temp._remendar('public.mari_viab_gravar(uuid,jsonb,jsonb,text)'::regprocedure, '''mancha'', v_m))',
  $v$'conferir_rua', v_conf))$v$, $v$'conferir_rua', v_conf, 'mancha', v_m))$v$);
select pg_temp._remendar('public.mari_viab_gravar(uuid,jsonb,jsonb,text)'::regprocedure, 'insert into public.mancha_consultas',
  'insert into public.nio_viab_log (origem, conversa_id,',
  $v$if v_m is not null then   -- 0492
    insert into public.mancha_consultas (conversa_id, venda_id, lat, lon, origem, precisao, situacao, resultado, decisao_depois, por)
    values (p_conversa, c.venda_id, (v_m ->> 'lat')::float8, (v_m ->> 'lon')::float8, v_m ->> 'origem', v_m ->> 'precisao',
            v_m ->> 'situacao', v_m, v_dec, null);
  end if;
  insert into public.nio_viab_log (origem, conversa_id,$v$);
select pg_temp._remendar('public.mari_viab_gravar(uuid,jsonb,jsonb,text)'::regprocedure, '''mancha'', v_m ->> ''situacao'')',
  $v$'unidade_cliente', v_bateu);$v$, $v$'unidade_cliente', v_bateu, 'mancha', v_m ->> 'situacao');$v$);

-- 5b. venda sem conversa (gaveta Nova venda na fila do robô, 0473)
select pg_temp._remendar('public._viab_gravar_venda(uuid,jsonb,jsonb,text)'::regprocedure, 'v_m jsonb;   -- 0492',
  $v$v_uac jsonb := p_saida -> 'unidade_a_confirmar';$v$, $v$v_uac jsonb := p_saida -> 'unidade_a_confirmar'; v_m jsonb;   -- 0492$v$);
select pg_temp._remendar('public._viab_gravar_venda(uuid,jsonb,jsonb,text)'::regprocedure, '_mancha_avaliar(v_op',
  'v_dec := public.cobertura_decidir(v_op, v_dfv);',
  $v$v_m := public._mancha_avaliar(v_op, p_saida -> 'geo');   -- 0492 (P169)
  v_dec := public.cobertura_decidir(v_op, v_dfv, v_m ->> 'situacao');
  if v_m is not null then
    insert into public.mancha_consultas (venda_id, lat, lon, origem, precisao, situacao, resultado, decisao_depois, por)
    values (v.id, (v_m ->> 'lat')::float8, (v_m ->> 'lon')::float8, v_m ->> 'origem', v_m ->> 'precisao', v_m ->> 'situacao', v_m, v_dec, null);
  end if;$v$);
select pg_temp._remendar('public._viab_gravar_venda(uuid,jsonb,jsonb,text)'::regprocedure, '''mancha'', v_m)',
  $v$'dfv_veredito', v_dfv)$v$, $v$'dfv_veredito', v_dfv, 'mancha', v_m)$v$);
select pg_temp._remendar('public._viab_gravar_venda(uuid,jsonb,jsonb,text)'::regprocedure, '''mancha'', v_m ->> ''situacao'')',
  $v$'decisao', v_dec);$v$, $v$'decisao', v_dec, 'mancha', v_m ->> 'situacao');$v$);

-- 5c. o funil: dentro da mancha não é Saída (como os 200 m)
select pg_temp._remendar('public._funil_calcular(public.mari_conversas)'::regprocedure, 'elegivel_mancha',
  $v$'elegivel_200m')$v$, $v$'elegivel_200m', 'elegivel_mancha', 'mancha_semi')$v$, 2);

-- 5d. o "desfazer viável" da ficha diz o nome certo
select pg_temp._remendar('public.lead_registrar_consulta(uuid,text,text)'::regprocedure, 'elegivel_mancha',
  $v$when 'elegivel_200m' then 'portal disse não, casa viável perto'$v$,
  $v$when 'elegivel_200m' then 'portal disse não, casa viável perto'
               when 'elegivel_mancha' then 'portal disse não, endereço dentro da mancha da Nio' when 'mancha_semi' then 'portal disse não, célula semi bloqueada'$v$);

-- 5e. a escada: dentro da mancha entra no mesmo degrau dos 200 m (vez do time, 4 h), com o texto próprio:
--     conferir_mancha "Sem viabilidade no portal: conferir mancha" · mancha_semi "Célula semi bloqueada: conferir com a Nio"
insert into public.config_lead (tipo, codigo, nome, ordem, etapa, vez, prazo_horas, volta, etiqueta, ajuda) values
  ('status', 'conferir_mancha', 'Sem viabilidade no portal: conferir mancha', 3, null, 'time', 4, null, null,
   'O portal da Nio disse "sem viabilidade", o mapa (DFV) não tem casa viável a 200 m, mas o endereço cai numa célula LIVRE da mancha da Nio. Ainda NÃO é qualificado. A vez é sua: abra a ficha › Viabilidade, confira o ponto no mapa (cole a coordenada do Maps), peça a liberação pelo formulário (motivo "dentro da mancha") e toque "Enviei o pedido à Nio" — o lead fica em espera. Liberou → consulte o portal de novo.'),
  ('status', 'mancha_semi', 'Célula semi bloqueada: conferir com a Nio', 3, null, 'time', 4, null, null,
   'O portal da Nio disse "sem viabilidade" e o endereço cai numa célula SEMI bloqueada da mancha da Nio. Não descarte: abra a pendência "célula semi bloqueada" (Revisar em 2 dias) para conferir com a Nio e avise o cliente uma vez que estamos confirmando.')
on conflict (parceiro_id, tipo, codigo) do update
  set nome = excluded.nome, ordem = excluded.ordem, etapa = excluded.etapa, vez = excluded.vez, prazo_horas = excluded.prazo_horas,
      volta = excluded.volta, etiqueta = excluded.etiqueta, ajuda = excluded.ajuda;

do $m$
declare d text := pg_get_viewdef('public.v_leads'::regclass, true);
  velho text := $v$c.cobertura_decisao = 'elegivel_200m'::text$v$;
  novo text := $v$(c.cobertura_decisao = ANY (ARRAY['elegivel_200m'::text, 'elegivel_mancha'::text, 'mancha_semi'::text]))$v$;
  velho2 text := $v$WHEN e.conferir_200m THEN 'conferir_200m'::text$v$;
  novo2 text := $v$WHEN e.conferir_200m THEN
                            CASE c.cobertura_decisao
                                WHEN 'elegivel_mancha'::text THEN 'conferir_mancha'::text
                                WHEN 'mancha_semi'::text THEN 'mancha_semi'::text
                                ELSE 'conferir_200m'::text
                            END$v$;
begin
  if position('elegivel_mancha' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, velho, ''))) / length(velho) <> 1
     or (length(d) - length(replace(d, velho2, ''))) / length(velho2) <> 1 then
    raise exception '0492: v_leads mudou — a expressão do so_200m ou o status conferir_200m não foi achado uma vez só';
  end if;
  execute 'create or replace view public.v_leads with (security_invoker = true) as ' || replace(replace(d, velho, novo), velho2, novo2);
end $m$;
select pg_temp._remendar('public.lead_situacao(text,text,text,boolean,text,boolean)'::regprocedure, 'conferir_mancha',
  $v$when p_status in ('conferir_200m', 'antifraude_conferir') then 'time_agora'$v$,
  $v$when p_status in ('conferir_200m', 'conferir_mancha', 'mancha_semi', 'antifraude_conferir') then 'time_agora'$v$);

-- ───────────── 6. a coordenada da tela (atendente colou do Maps, ou a tela achou pelo CEP) ─────────────
create or replace function public.mancha_coordenada(p_conversa uuid, p_venda uuid, p_lat double precision, p_lon double precision, p_origem text default 'atendente')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_o text := coalesce(nullif(p_origem, ''), 'atendente');
  m jsonb; c public.mari_conversas; v_nova text; v_mud boolean := false; v_conf_ant boolean;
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
  insert into public.mancha_consultas (conversa_id, venda_id, lat, lon, origem, precisao, situacao, resultado, decisao_antes, decisao_depois)
  values (p_conversa, coalesce(p_venda, c.venda_id), p_lat, p_lon, v_o, m ->> 'precisao', m ->> 'situacao', m,
          c.cobertura_decisao, coalesce(v_nova, c.cobertura_decisao));
  return jsonb_build_object('ok', true, 'mancha', m, 'decisao', coalesce(v_nova, c.cobertura_decisao), 'antes', c.cobertura_decisao, 'mudou', v_mud);
end $$;
revoke all on function public.mancha_coordenada(uuid, uuid, double precision, double precision, text) from public, anon;
grant execute on function public.mancha_coordenada(uuid, uuid, double precision, double precision, text) to authenticated;

-- ───────────── 7. Live 2.0: só o motivo no item que já existe (layout igual) ─────────────
do $m$
declare d text := pg_get_functiondef('public.live2_fila()'::regprocedure);
  p1 text := $r$\(CEP e número\) · enviado %s · conferir a resposta da Nio',(\s+)to_char\(coalesce\(c\.espera_em$r$;
  p2 text := $r$\(CEP e número\) · enviado %s · conferir a resposta da Nio',(\s+)to_char\(vp\.aberta_em$r$;
begin
  if position('dentro da mancha da Nio' in d) > 0 then return; end if;
  if regexp_count(d, p1) <> 1 or regexp_count(d, p2) <> 1 then
    raise exception '0492: live2_fila mudou — o item do formulário não foi achado (% %)', regexp_count(d, p1), regexp_count(d, p2);
  end if;
  d := regexp_replace(d, p1, $r$(CEP e número)%s · enviado %s · conferir a resposta da Nio',\1case when c.cobertura_decisao in ('elegivel_mancha', 'mancha_semi') then ' · motivo: dentro da mancha da Nio' else '' end,\1to_char(coalesce(c.espera_em$r$);
  d := regexp_replace(d, p2, $r$(CEP e número)%s · enviado %s · conferir a resposta da Nio',\1case when coalesce(vp.descricao, '') ~* 'mancha' then ' · motivo: dentro da mancha da Nio' else '' end,\1to_char(vp.aberta_em$r$);
  execute d;
end $m$;

-- ───────────── 8. resgate dos últimos 60 dias (uma vez; o n8n geocodifica) ─────────────
create or replace function public.mancha_resgate_candidatos(p_dias int default 60)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x), '[]'::jsonb) from (
    select c.id as conversa_id, c.venda_id, regexp_replace(c.cep, '\D', '', 'g') as cep, btrim(c.numero) as numero,
           coalesce(nullif(btrim(c.dados ->> 'rua_confirmada'), ''), nullif(btrim(c.endereco_cep ->> 'logradouro'), '')) as rua,
           coalesce(nullif(btrim(c.cidade), ''), c.endereco_cep ->> 'localidade') as cidade, coalesce(nullif(btrim(c.uf), ''), c.endereco_cep ->> 'uf') as uf,
           coalesce(c.saida_em, c.cobertura_em) as saida_em
      from public.mari_conversas c
     where (c.cobertura_decisao = 'sem_cobertura' or c.saida_motivo = 'fachada_nao_atendida' or c.funil_destino = 'sem_cobertura')
       and coalesce(c.saida_em, c.cobertura_em, c.updated_at) > now() - make_interval(days => p_dias)
       and regexp_replace(coalesce(c.cep, ''), '\D', '', 'g') ~ '^\d{8}$' and nullif(btrim(coalesce(c.numero, '')), '') is not null
       and coalesce(c.telefone, '') !~ '^55000000' and coalesce(c.canal, '') <> 'teste'
       and not coalesce(c.nao_contatar, false)
       and not exists (select 1 from public.mancha_resgate r where r.conversa_id = c.id)
    union all
    select null, v.id, regexp_replace(v.cep, '\D', '', 'g'), btrim(v.numero), nullif(btrim(v.logradouro), ''), v.cidade, v.uf, v.criado_em
      from public.vendas v
     where v.status = 'saida' and v.saida_motivo = 'fachada_nao_atendida'
       and v.criado_em > now() - make_interval(days => p_dias)
       and regexp_replace(coalesce(v.cep, ''), '\D', '', 'g') ~ '^\d{8}$' and nullif(btrim(coalesce(v.numero, '')), '') is not null
       and not exists (select 1 from public.mari_conversas c where c.venda_id = v.id)   -- a da conversa já entrou acima
       and not exists (select 1 from public.mancha_resgate r where r.venda_id = v.id)
  ) x
$$;
revoke all on function public.mancha_resgate_candidatos(int) from public, anon, authenticated;
grant execute on function public.mancha_resgate_candidatos(int) to service_role;

-- p_itens: [{conversa_id, venda_id, lat, lon, origem, saida_em}] — sem coordenada conta como "sem_ponto"
create or replace function public.mancha_resgate_gravar(p_itens jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare x jsonb; m jsonb; v_sit text; r jsonb := '{}'::jsonb; v_res int := 0; v_conv uuid; v_venda uuid;
begin
  for x in select * from jsonb_array_elements(coalesce(p_itens, '[]'::jsonb)) loop
    v_conv := nullif(x ->> 'conversa_id', '')::uuid;
    v_venda := nullif(x ->> 'venda_id', '')::uuid;
    if (x ->> 'lat') is null or (x ->> 'lon') is null then
      v_sit := 'sem_ponto';
    else
      m := public._mancha_ponto((x ->> 'lat')::float8, (x ->> 'lon')::float8)
           || jsonb_build_object('origem', coalesce(x ->> 'origem', 'cep'), 'precisao', 'provavel', 'resgate', true);
      v_sit := m ->> 'situacao';
      insert into public.mancha_consultas (conversa_id, venda_id, lat, lon, origem, precisao, situacao, resultado, por)
      values (v_conv, v_venda, (x ->> 'lat')::float8, (x ->> 'lon')::float8, 'resgate', 'provavel', v_sit, m, null);
      if v_sit in ('livre', 'conferir_no_mapa') then
        insert into public.mancha_resgate (conversa_id, venda_id, saida_em, celula_id, celula_nome, situacao)
        values (v_conv, case when v_conv is null then v_venda end, nullif(x ->> 'saida_em', '')::timestamptz,
                coalesce((m -> 'celula' ->> 'id')::bigint, (m -> 'proxima' ->> 'id')::bigint),
                coalesce(m -> 'celula' ->> 'nome', m -> 'proxima' ->> 'nome'), v_sit)
        on conflict do nothing;
        if found then v_res := v_res + 1; end if;
      end if;
    end if;
    r := jsonb_set(r, array[v_sit], to_jsonb(coalesce((r ->> v_sit)::int, 0) + 1));
  end loop;
  return jsonb_build_object('ok', true, 'por_situacao', r, 'resgatados', v_res);
end $$;
revoke all on function public.mancha_resgate_gravar(jsonb) from public, anon, authenticated;
grant execute on function public.mancha_resgate_gravar(jsonb) to service_role;

create or replace function public.mancha_resgate_decidir(p_id bigint, p_estado text, p_nota text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then raise exception 'Só admin ou backoffice.' using errcode = '42501'; end if;
  if p_estado not in ('reaberto', 'descartado') then raise exception 'Use reaberto ou descartado.'; end if;
  update public.mancha_resgate set estado = p_estado, decidido_em = now(), decidido_por = auth.uid(), nota = nullif(btrim(coalesce(p_nota, '')), '')
   where id = p_id and estado = 'aberto';
  if not found then raise exception 'Resgate não encontrado ou já decidido.'; end if;
  return jsonb_build_object('ok', true, 'resumo', case p_estado when 'reaberto' then '✓ Resgate marcado: reaberto' else '✓ Resgate descartado' end);
end $$;
revoke all on function public.mancha_resgate_decidir(bigint, text, text) from public, anon;
grant execute on function public.mancha_resgate_decidir(bigint, text, text) to authenticated;

-- o resgate aparece no Conferir (e na Live 2.0, como "ligar") enquanto aberto, o lead segue fora e não passou o prazo
select pg_temp._remendar('public._live2_tipo_conferir(text)'::regprocedure, 'mancha_resgate',
  $v$('janela_fechada', 'retomada_ligar', 'retorno_agora')$v$, $v$('janela_fechada', 'retomada_ligar', 'retorno_agora', 'mancha_resgate')$v$);
select pg_temp._remendar('public.live_conferir()'::regprocedure, 'mancha_resgate',
  '    -- (m) 0210: o robô do GED360',
  $v$    -- (t) 0492 (P169): resgate da mancha — saiu como sem cobertura nos últimos 60 dias e o endereço cai numa célula que vende
    select 'mancha_resgate', mr.id::text, mr.conversa_id, coalesce(mr.venda_id, mc.venda_id),
           coalesce(n.nome, nullif(btrim(vv.cliente_nome), ''), 'Cliente'), mr.criado_em, 2,
           format('🔥 Dentro da mancha da Nio%s — saiu como sem cobertura%s. Chame o cliente e peça a liberação (não reabre sozinho)',
                  coalesce(' (célula ' || mr.celula_nome || ')', ''),
                  coalesce(' em ' || to_char(mr.saida_em at time zone 'America/Sao_Paulo', 'DD/MM'), '')
                  || case when mr.situacao = 'conferir_no_mapa' then ' · perto da borda: confira no mapa' else '' end)
      from public.mancha_resgate mr
      left join public.mari_conversas mc on mc.id = mr.conversa_id
      left join nomes n on n.id = mr.conversa_id
      left join public.vendas vv on vv.id = mr.venda_id
     where mr.estado = 'aberto'
       and mr.criado_em > now() - make_interval(days => coalesce((select (valor ->> 'resgate_dias')::int from public.config_regras where chave = 'mancha'), 7))
       and not coalesce(mc.nao_contatar, false)
       and (mc.id is null or mc.funil_destino = 'sem_cobertura' or mc.saida_motivo = 'fachada_nao_atendida' or mc.cobertura_decisao = 'sem_cobertura')
       and (mr.venda_id is null or vv.status = 'saida')
    union all
    -- (m) 0210: o robô do GED360$v$);

-- ───────────── 9. conferência ─────────────
do $$
declare d text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  marca text := $m$'codigo', 'mancha_carga'$m$;
  bloco text := $b$
  -- 0492 (P169) — mancha da Nio: toda UF em que vendemos tem célula carregada, e a carga tem até importacao_max_dias
  select count(*) filter (where m.ult is null or m.ult < now() - make_interval(days => coalesce((select (valor ->> 'importacao_max_dias')::int from public.config_regras where chave = 'mancha'), 8))),
         string_agg(a.uf || case when m.ult is null then ' (sem carga)' else ' (' || to_char(m.ult at time zone 'America/Sao_Paulo', 'DD/MM') || ')' end, ', ' order by a.uf)
           filter (where m.ult is null or m.ult < now() - make_interval(days => coalesce((select (valor ->> 'importacao_max_dias')::int from public.config_regras where chave = 'mancha'), 8)))
    into n, ex
    from (select distinct upper(btrim(uf)) as uf from public.config_area where ativo and coalesce(btrim(uf), '') ~ '^[A-Za-z]{2}$') a
    left join (select uf, max(importado_em) as ult from public.nio_mancha_celulas group by uf) m on m.uf = a.uf;
  it := it || jsonb_build_object('codigo', 'mancha_carga', 'nome', 'Mancha da Nio carregada',
    'nivel', case when n = 0 then 'ok' else 'atencao' end, 'n', n,
    'texto', case when n = 0 then 'todas as UFs em que vendemos têm a mancha da Nio carregada e em dia'
                  else format('%s UF(s) sem a mancha da Nio ou com carga antiga: %s', n, left(ex, 160)) end,
    'fazer', case when n = 0 then null else 'Rodar o importador da mancha (n8n "mancha_nio": python n8n/deploy_mancha_nio.py rodar) e ver o erro em Importações.' end);

  -- 0492 (P169) — endereço dentro da mancha há mais de form_horas sem o formulário de liberação enviado à Nio
  select count(*), string_agg(coalesce(nullif(btrim(c.dados ->> 'nome'), ''), nullif(btrim(c.nome_contato), ''), 'Contato'), ', ')
    into n, ex
    from public.mari_conversas c
   where c.cobertura_decisao = 'elegivel_mancha'
     and c.cobertura_em < now() - make_interval(hours => coalesce((select (valor ->> 'form_horas')::int from public.config_regras where chave = 'mancha'), 24))
     and c.cobertura_em > now() - interval '30 days'
     and coalesce(c.funil_destino, 'em_andamento') = 'em_andamento'
     and not coalesce(c.nao_contatar, false)
     and coalesce(c.espera_motivo, '') !~* '(liberação da Nio|retorno do form)'
     and not exists (select 1 from public.venda_pendencias vp where vp.venda_id = c.venda_id and vp.motivo = 'viabilidade_confirmar');
  it := it || jsonb_build_object('codigo', 'mancha_sem_form', 'nome', 'Dentro da mancha sem formulário',
    'nivel', case when n = 0 then 'ok' else 'atencao' end, 'n', n,
    'texto', case when n = 0 then 'nenhum endereço dentro da mancha esperando o formulário há mais de 24 h'
                  else format('%s lead(s) dentro da mancha da Nio sem o pedido de liberação: %s', n, left(ex, 160)) end,
    'fazer', case when n = 0 then null else 'Abrir a ficha › Viabilidade: "Pedir liberação (formulário)" e "Enviei o pedido à Nio".' end);

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0492: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', bloco);
  execute d;
  if position(marca in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0492: os itens da mancha não entraram na conferencia_itens';
  end if;
end $$;

commit;
