-- NIOGEN | supabase/migrations/0453_dfv_cobertura_nacional.sql | 30/11/2026 — Claude Code (Opus 5.5)
-- Pedido (sessão da campanha nacional, 30/11): o levantamento de cobertura do DFV de 30/11 (docs/PLANO_campanha_nacional_regular_dez26_
-- 301126_1800.md, seção 4) vira peça fixa do NIOGEN, atualizada sozinha todo mês.
-- Resultado que persegue (regra 18): anúncio só onde a Nio tem porta livre — a C3 perdia 19 % das conversas por "rua sem rede";
-- a mira por prefixo de CEP teria tirado 20 dos 39 "sem viabilidade" e mantido 41 de 45 viáveis. Medir em 7 dias: % de conversas
-- de anúncio com destino "sem cobertura" na NIO_BR_REG_dez26 (meta < 10 %).
-- O que faz:
--   1. dfv_cobertura_cidade (já existia, 0149: 35 cidades da C2, lida pelo retrato do Agente de Tráfego) ganha a cobertura de TODAS
--      as cidades de config_area: area_id, cluster, portas, portas_livres, ja_nio, domicilios_ibge_2022, cobertura, classe
--      (A ≥ 80 % · B 30–80 % · C < 30 % · sem_dado · distrito), municipio_dfv, fonte, tentado_em, erro. A data da base do DFV
--      continua na coluna `particao` (a particao_dfv). O retrato do Agente de Tráfego passa a ler só as linhas da C2 (conjunto não
--      nulo), para continuar igual.
--   2. dfv_cobertura_prefixo: prefixo de CEP (5 dígitos) × cidade com porta livre (portas_livres, ceps_com_rede, ocupacao_ja_nio =
--      média por CEP de já Nio ÷ portas, particao_dfv). A lista da Meta soma os prefixos das cidades A e B do cluster pedido.
--   3. Funções: dfv_cobertura_fila / dfv_cobertura_gravar (a edge function dfv-cobertura, service role) · dfv_cobertura_painel e
--      dfv_prefixos_meta (tela Meta Ads, SÓ ADMIN — a agência não vê: dado da Nio, depende do OK escrito do Rogério).
--   4. Agenda: pg_cron 'dfv_cobertura' a cada 5 min das 3h às 6h59 UTC (0h–3h59 de Brasília). Cada rodada pega até `lote` cidades
--      vencidas (sem medida ou medida há mais de dias_refazer = 28 dias); com tudo em dia, a rodada não chama o DFV.
--   5. config_area: as 4 linhas "conurbada de Brasília" com UF DF de cidades de GO (Águas Lindas de Goiás, Novo Gama, Cidade
--      Ocidental, Santo Antônio do Descoberto) são apagadas — cada uma já existe como GDP com UF GO (e o area_gdp.py passa a pular).
--   6. conferencia_itens ganha o item 'dfv_cobertura': cidade da área sem mapa ou com mapa de mais de 35 dias (atenção); mapa
--      inteiro parado há mais de 35 dias (falha); cidade com erro na última tentativa (atenção).
-- Carga inicial (o estudo de 30/11): FORA desta migration — o dado é da Nio e o repo é público. Vai pelo CLI, chamando
--   dfv_cobertura_gravar com fonte 'estudo_301126' (scratchpad da sessão; registro no Diário).
-- Regra 20: (1)–(3) nenhum estado de lead: a cobertura é referência para a mira do anúncio; a tabela só muda pela função
--   dfv_cobertura_gravar; a área apagada é configuração (cada linha em area_ativa_hist). (4) Fonte única: o DFV da Nio pela API
--   do Power BI (regra 5, só leitura) e o Censo 2022 do IBGE. (5) Item 'dfv_cobertura' na conferência.
-- Regra 15: parceiro_id nas duas tabelas; limites e regiões em config_regras.dfv_cobertura; a API do DFV, a mesma da dfv-consulta.
-- Regra 19: nada na abertura da tela Meta Ads — o bloco carrega quando a rolagem chega nele (1 chamada, tabela de ~350 linhas).
-- Cenário X173.
begin;

-- 1. Configuração -------------------------------------------------------------------------------------------------------------
insert into public.config_regras (chave, valor, descricao, parceiro_id)
values ('dfv_cobertura',
        '{"ligado": true, "classe_a": 0.8, "classe_b": 0.3, "dias_refazer": 28, "dias_alerta": 35, "lote": 12, "pausa_ms": 1500,
          "orcamento_s": 110, "janela": 30000, "limite_meta": 50000,
          "regiao_por_uf": {"RJ": "SUDESTE", "ES": "SUDESTE", "MG": "SUDESTE", "SP": "SP", "PR": "SUL", "SC": "SUL", "RS": "SUL",
                            "DF": "CO", "GO": "CO", "MT": "CO", "MS": "CO", "TO": "CO", "RO": "CO", "AC": "CO",
                            "BA": "NN", "SE": "NN", "PE": "NN", "AL": "NN", "PB": "NN", "RN": "NN", "CE": "NN", "PI": "NN",
                            "MA": "NN", "PA": "NN", "AP": "NN", "AM": "NN", "RR": "NN"}}'::jsonb,
        '0453: mapa de cobertura do DFV por cidade e prefixo de CEP. ligado · classe_a/classe_b (portas ÷ domicílios) · dias_refazer '
        || '(idade que faz a cidade ser medida de novo) · dias_alerta (conferência) · lote (cidades por rodada) · pausa_ms entre chamadas '
        || '· orcamento_s por rodada · janela (linhas por chamada) · limite_meta (prefixos por conjunto) · regiao_por_uf (modelo do DFV).',
        'dharma')
on conflict (chave) do nothing;

-- 2. config_area: as 4 duplicatas DF de cidades de GO -------------------------------------------------------------------------
with alvo as (
  select d.id, d.uf, d.cidade, d.ativo
    from public.config_area d
   where d.uf = 'DF' and d.origem = 'conurbada' and d.bairro is null
     and d.municipio_gdp in ('AGUAS LINDAS DE GOIAS', 'NOVO GAMA', 'CIDADE OCIDENTAL', 'SANTO ANTONIO DO DESCOBERTO')
     and exists (select 1 from public.config_area g
                  where g.uf = 'GO' and g.municipio_gdp = d.municipio_gdp and g.bairro is null)),
hist as (
  insert into public.area_ativa_hist (area_id, uf, cidade, de, para, motivo, autor)
  select id, uf, cidade, ativo, false,
         '0453: linha "conurbada de Brasília" com UF DF de uma cidade de GO — duplicata da linha GDP com UF GO, apagada', 'migration 0453'
    from alvo
  returning 1)
delete from public.config_area a using alvo where a.id = alvo.id;

do $$
begin
  if exists (select 1 from public.config_area where uf = 'DF'
              and municipio_gdp in ('AGUAS LINDAS DE GOIAS', 'NOVO GAMA', 'CIDADE OCIDENTAL', 'SANTO ANTONIO DO DESCOBERTO')) then
    raise exception '0453: ainda há cidade de GO com UF DF em config_area';
  end if;
end $$;

-- 3. Tabela das cidades: colunas novas ------------------------------------------------------------------------------------------
alter table public.dfv_cobertura_cidade
  add column if not exists area_id              bigint,
  add column if not exists cluster              text,
  add column if not exists cod_ibge             integer,
  add column if not exists municipio_dfv        text,
  add column if not exists portas               integer,
  add column if not exists portas_livres        integer,
  add column if not exists ja_nio               integer,
  add column if not exists domicilios_ibge_2022 integer,
  add column if not exists cobertura            numeric(7, 3),
  add column if not exists classe               text,
  add column if not exists fonte                text,
  add column if not exists tentado_em           timestamptz,
  add column if not exists erro                 text;
alter table public.dfv_cobertura_cidade alter column atualizado_em drop not null;
alter table public.dfv_cobertura_cidade drop constraint if exists dfv_cobertura_cidade_classe_chk;
alter table public.dfv_cobertura_cidade add constraint dfv_cobertura_cidade_classe_chk
  check (classe is null or classe in ('A', 'B', 'C', 'sem_dado', 'distrito'));
create unique index if not exists dfv_cobertura_cidade_area on public.dfv_cobertura_cidade (parceiro_id, area_id) where area_id is not null;
comment on column public.dfv_cobertura_cidade.particao is 'Data da base do DFV (particao_dfv) da última medida.';
comment on column public.dfv_cobertura_cidade.atualizado_em is '0453: quando a cidade foi medida pela última vez (null = ainda não medida).';
comment on column public.dfv_cobertura_cidade.portas is '0453: portas (HP_TOT) da Nio na cidade, somadas no DFV.';
comment on column public.dfv_cobertura_cidade.portas_livres is '0453: portas livres (HP_LIVRE) — casas onde a Nio passa e ainda não tem cliente.';
comment on column public.dfv_cobertura_cidade.ja_nio is '0453: portas ocupadas (HC_TOT) — casas que já são Nio.';
comment on column public.dfv_cobertura_cidade.cobertura is '0453: portas ÷ domicílios do Censo 2022 (IBGE SIDRA 4712, variável 381).';
comment on column public.dfv_cobertura_cidade.classe is '0453: A ≥ classe_a · B ≥ classe_b · C abaixo · sem_dado (DFV sem nada) · distrito (conurbada com cidade-polo, já dentro dela).';

-- 4. Tabela dos prefixos ---------------------------------------------------------------------------------------------------------
create table if not exists public.dfv_cobertura_prefixo (
  parceiro_id     text not null default 'dharma',
  uf              text not null,
  municipio       text not null,                 -- mesma chave de dfv_cobertura_cidade
  prefixo         text not null check (prefixo ~ '^[0-9]{5}$'),
  cidade          text not null,
  portas_livres   integer not null,
  ceps_com_rede   integer not null,              -- CEPs do prefixo, nesta cidade, com porta livre
  ocupacao_ja_nio numeric(5, 3),                 -- média, por CEP com rede, de já Nio ÷ portas
  particao_dfv    date,
  atualizado_em   timestamptz not null default now(),
  primary key (parceiro_id, uf, municipio, prefixo)
);
create index if not exists dfv_cobertura_prefixo_prefixo on public.dfv_cobertura_prefixo (parceiro_id, prefixo);
comment on table public.dfv_cobertura_prefixo is
  '0453: prefixos de CEP (5 dígitos) com porta livre no DFV, por cidade. Só admin. Grava só dfv_cobertura_gravar (edge function dfv-cobertura).';

-- 5. RLS: só admin lê (a agência e o backoffice, não — dado da Nio) --------------------------------------------------------------
alter table public.dfv_cobertura_prefixo enable row level security;
drop policy if exists dfv_cobertura_cidade_ler on public.dfv_cobertura_cidade;
create policy dfv_cobertura_cidade_ler on public.dfv_cobertura_cidade for select to authenticated
  using ((select public.meu_perfil()) = 'admin');
drop policy if exists dfv_cobertura_prefixo_ler on public.dfv_cobertura_prefixo;
create policy dfv_cobertura_prefixo_ler on public.dfv_cobertura_prefixo for select to authenticated
  using ((select public.meu_perfil()) = 'admin');
revoke all on public.dfv_cobertura_prefixo from anon, authenticated;
grant select on public.dfv_cobertura_prefixo to authenticated;

-- 6. Funções de apoio -------------------------------------------------------------------------------------------------------------
-- Prefixo de CEP dentro da faixa da UF (os Correios). Barra lixo da base, como o CEP 00069900 em Rio Branco.
create or replace function public._cep_na_uf(p_prefixo text, p_uf text)
returns boolean language sql immutable parallel safe set search_path to '' as $$
  select case upper(p_uf)
    when 'SP' then p_prefixo between '01000' and '19999'
    when 'RJ' then p_prefixo between '20000' and '28999'
    when 'ES' then p_prefixo between '29000' and '29999'
    when 'MG' then p_prefixo between '30000' and '39999'
    when 'BA' then p_prefixo between '40000' and '48999'
    when 'SE' then p_prefixo between '49000' and '49999'
    when 'PE' then p_prefixo between '50000' and '56999'
    when 'AL' then p_prefixo between '57000' and '57999'
    when 'PB' then p_prefixo between '58000' and '58999'
    when 'RN' then p_prefixo between '59000' and '59999'
    when 'CE' then p_prefixo between '60000' and '63999'
    when 'PI' then p_prefixo between '64000' and '64999'
    when 'MA' then p_prefixo between '65000' and '65999'
    when 'PA' then p_prefixo between '66000' and '68899'
    when 'AP' then p_prefixo between '68900' and '68999'
    when 'AM' then p_prefixo between '69000' and '69299' or p_prefixo between '69400' and '69899'
    when 'RR' then p_prefixo between '69300' and '69399'
    when 'AC' then p_prefixo between '69900' and '69999'
    when 'DF' then p_prefixo between '70000' and '72799' or p_prefixo between '73000' and '73699'
    when 'GO' then p_prefixo between '72800' and '72999' or p_prefixo between '73700' and '76799'
    when 'RO' then p_prefixo between '76800' and '76999'
    when 'TO' then p_prefixo between '77000' and '77999'
    when 'MT' then p_prefixo between '78000' and '78899'
    when 'MS' then p_prefixo between '79000' and '79999'
    when 'PR' then p_prefixo between '80000' and '87999'
    when 'SC' then p_prefixo between '88000' and '89999'
    when 'RS' then p_prefixo between '90000' and '99999'
    else false end
$$;

create or replace function public._dfv_classe(p_portas integer, p_dom integer, p_origem text, p_polo text, p_cfg jsonb)
returns text language sql immutable parallel safe set search_path to '' as $$
  select case
    when coalesce(p_portas, 0) = 0 then case when p_origem = 'conurbada' and p_polo is not null then 'distrito' else 'sem_dado' end
    when coalesce(p_dom, 0) = 0 then null
    when p_portas::numeric / p_dom >= coalesce((p_cfg ->> 'classe_a')::numeric, 0.8) then 'A'
    when p_portas::numeric / p_dom >= coalesce((p_cfg ->> 'classe_b')::numeric, 0.3) then 'B'
    else 'C' end
$$;

-- 7. Fila da edge function: as cidades vencidas, marcadas como tentadas agora ----------------------------------------------------
create or replace function public.dfv_cobertura_fila(p_lote integer default null, p_area_ids bigint[] default null,
                                                     p_forcar boolean default false)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  cfg     jsonb := coalesce((select valor from public.config_regras where chave = 'dfv_cobertura'), '{}'::jsonb);
  v_serv  boolean := public.sou_service_role();
  v_admin boolean := coalesce((select public.meu_perfil()) = 'admin', false);
  v_lote  int := least(greatest(coalesce(p_lote, (cfg ->> 'lote')::int, 12), 1), 60);
  v_dias  int := coalesce((cfg ->> 'dias_refazer')::int, 28);
  v_forcar boolean := coalesce(p_forcar, false) and p_area_ids is not null and (v_serv or v_admin);
  lista   jsonb;
begin
  if not (v_serv or v_admin) then
    raise exception 'Só o robô do mapa de cobertura ou o admin.' using errcode = '42501';
  end if;
  if not coalesce((cfg ->> 'ligado')::boolean, true) and not v_forcar then
    return jsonb_build_object('cidades', '[]'::jsonb, 'desligado', true);
  end if;
  with alvo as (
    select a.id, upper(a.uf) as uf, a.cidade, a.cluster, a.cod_ibge, a.origem, a.cidade_polo,
           coalesce(a.municipio_gdp, public.area_norm(a.cidade)) as municipio, k.domicilios_ibge_2022 as domicilios
      from public.config_area a
      left join public.dfv_cobertura_cidade k on k.parceiro_id = 'dharma' and k.area_id = a.id
     where a.bairro is null
       and (p_area_ids is null or a.id = any (p_area_ids))
       and (v_forcar
            or ((k.atualizado_em is null or k.atualizado_em < now() - make_interval(days => v_dias))
                and (k.tentado_em is null or k.tentado_em < now() - interval '20 hours')))
     order by k.atualizado_em nulls first, k.tentado_em nulls first, a.uf, a.cidade
     limit v_lote),
  marca as (
    insert into public.dfv_cobertura_cidade (parceiro_id, uf, municipio, cidade, area_id, cluster, cod_ibge, tentado_em, atualizado_em)
    select 'dharma', uf, municipio, cidade, id, cluster, cod_ibge, now(), null from alvo
    on conflict (parceiro_id, uf, municipio) do update
      set tentado_em = now(), area_id = excluded.area_id, cluster = excluded.cluster, cod_ibge = excluded.cod_ibge
    returning 1)
  select coalesce(jsonb_agg(jsonb_build_object('area_id', id, 'uf', uf, 'cidade', cidade, 'municipio', municipio,
                                               'cod_ibge', cod_ibge, 'domicilios', domicilios) order by uf, cidade), '[]'::jsonb)
    into lista
    from alvo;   -- o insert do "marca" roda sempre (CTE que grava é executada mesmo sem ser lida)
  return jsonb_build_object('cidades', lista,
    'cfg', jsonb_build_object('pausa_ms', coalesce((cfg ->> 'pausa_ms')::int, 1500), 'janela', coalesce((cfg ->> 'janela')::int, 30000),
                              'orcamento_s', coalesce((cfg ->> 'orcamento_s')::int, 110), 'regiao_por_uf', cfg -> 'regiao_por_uf'));
end $$;
revoke all on function public.dfv_cobertura_fila(integer, bigint[], boolean) from public, anon;
grant execute on function public.dfv_cobertura_fila(integer, bigint[], boolean) to authenticated, service_role;

-- 8. Gravação: uma cidade por chamada (a única porta das duas tabelas) ------------------------------------------------------------
-- p: {area_id, municipio_dfv, particao (AAAA-MM-DD), bairros, portas, livres, ja_nio, domicilios, prefixos: [{prefixo, livres,
--     ceps, ocup}], fonte, medido_em} — ou {area_id, erro}.
create or replace function public.dfv_cobertura_gravar(p jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  cfg    jsonb := coalesce((select valor from public.config_regras where chave = 'dfv_cobertura'), '{}'::jsonb);
  a      public.config_area%rowtype;
  v_mun  text;
  v_port int;
  v_dom  int;
  v_cls  text;
  v_em   timestamptz := coalesce((p ->> 'medido_em')::timestamptz, now());
  n      int;
begin
  if not (public.sou_service_role() or coalesce((select public.meu_perfil()) = 'admin', false)) then
    raise exception 'Só o robô do mapa de cobertura ou o admin.' using errcode = '42501';
  end if;
  select * into a from public.config_area where id = (p ->> 'area_id')::bigint and bairro is null;
  if not found then raise exception 'dfv_cobertura_gravar: cidade % não está em config_area', p ->> 'area_id'; end if;
  v_mun := coalesce(a.municipio_gdp, public.area_norm(a.cidade));

  if coalesce(p ->> 'erro', '') <> '' then
    insert into public.dfv_cobertura_cidade (parceiro_id, uf, municipio, cidade, area_id, cluster, cod_ibge, tentado_em, atualizado_em, erro)
    values ('dharma', upper(a.uf), v_mun, a.cidade, a.id, a.cluster, a.cod_ibge, now(), null, left(p ->> 'erro', 300))
    on conflict (parceiro_id, uf, municipio) do update
      set tentado_em = now(), erro = excluded.erro, area_id = excluded.area_id, cluster = excluded.cluster, cod_ibge = excluded.cod_ibge;
    return jsonb_build_object('ok', false, 'area_id', a.id, 'erro', left(p ->> 'erro', 300));
  end if;

  v_port := coalesce((p ->> 'portas')::int, 0);
  v_dom := coalesce((p ->> 'domicilios')::int,
                    (select k.domicilios_ibge_2022 from public.dfv_cobertura_cidade k
                      where k.parceiro_id = 'dharma' and k.uf = upper(a.uf) and k.municipio = v_mun));
  v_cls := public._dfv_classe(v_port, v_dom, a.origem, a.cidade_polo, cfg);
  if v_cls is null then
    return public.dfv_cobertura_gravar(jsonb_build_object('area_id', a.id, 'erro', 'DFV com portas, mas sem os domicílios do IBGE'));
  end if;

  insert into public.dfv_cobertura_cidade as k
    (parceiro_id, uf, municipio, cidade, area_id, cluster, cod_ibge, municipio_dfv, bairros, portas, portas_livres, ja_nio,
     domicilios_ibge_2022, cobertura, classe, particao, fonte, tentado_em, atualizado_em, erro)
  values ('dharma', upper(a.uf), v_mun, a.cidade, a.id, a.cluster, a.cod_ibge, nullif(p ->> 'municipio_dfv', ''),
          coalesce((p ->> 'bairros')::int, 0), v_port, coalesce((p ->> 'livres')::int, 0), coalesce((p ->> 'ja_nio')::int, 0),
          v_dom, case when v_port > 0 and v_dom > 0 then round(v_port::numeric / v_dom, 3) end, v_cls,
          (p ->> 'particao')::date, coalesce(p ->> 'fonte', 'api'), now(), v_em, null)
  on conflict (parceiro_id, uf, municipio) do update set
    cidade = excluded.cidade, area_id = excluded.area_id, cluster = excluded.cluster, cod_ibge = excluded.cod_ibge,
    municipio_dfv = excluded.municipio_dfv, bairros = excluded.bairros, portas = excluded.portas,
    portas_livres = excluded.portas_livres, ja_nio = excluded.ja_nio, domicilios_ibge_2022 = excluded.domicilios_ibge_2022,
    cobertura = excluded.cobertura, classe = excluded.classe, particao = coalesce(excluded.particao, k.particao),
    fonte = excluded.fonte, tentado_em = now(), atualizado_em = excluded.atualizado_em, erro = null;

  delete from public.dfv_cobertura_prefixo where parceiro_id = 'dharma' and uf = upper(a.uf) and municipio = v_mun;
  insert into public.dfv_cobertura_prefixo (parceiro_id, uf, municipio, prefixo, cidade, portas_livres, ceps_com_rede,
                                            ocupacao_ja_nio, particao_dfv, atualizado_em)
  select 'dharma', upper(a.uf), v_mun, x.prefixo, a.cidade, x.livres, x.ceps, round(x.ocup, 3), (p ->> 'particao')::date, v_em
    from jsonb_to_recordset(coalesce(p -> 'prefixos', '[]'::jsonb)) as x(prefixo text, livres int, ceps int, ocup numeric)
   where x.prefixo ~ '^[0-9]{5}$' and coalesce(x.livres, 0) > 0 and coalesce(x.ceps, 0) > 0;
  get diagnostics n = row_count;
  return jsonb_build_object('ok', true, 'area_id', a.id, 'classe', v_cls, 'portas', v_port, 'prefixos', n);
end $$;
revoke all on function public.dfv_cobertura_gravar(jsonb) from public, anon;
grant execute on function public.dfv_cobertura_gravar(jsonb) to authenticated, service_role;

-- 9. Tela (só admin) -------------------------------------------------------------------------------------------------------------
create or replace function public.dfv_cobertura_painel(p_cluster text default 'regular')
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  cfg jsonb := coalesce((select valor from public.config_regras where chave = 'dfv_cobertura'), '{}'::jsonb);
begin
  if coalesce((select public.meu_perfil()), '') <> 'admin' then
    raise exception 'O mapa de cobertura do DFV é só do admin.' using errcode = '42501';
  end if;
  return (
    with cid as (
      select a.id, upper(a.uf) as uf, a.cidade, a.cluster, a.cidade_polo, k.classe, k.cobertura, k.portas, k.portas_livres,
             k.ja_nio, k.domicilios_ibge_2022 as domicilios, k.bairros, k.atualizado_em, k.particao, k.erro, k.municipio
        from public.config_area a
        left join public.dfv_cobertura_cidade k on k.parceiro_id = 'dharma' and k.area_id = a.id
       where a.ativo and a.bairro is null and (p_cluster is null or a.cluster = p_cluster)),
    pre as (
      select c.id, count(*) filter (where public._cep_na_uf(x.prefixo, c.uf)) as n
        from cid c join public.dfv_cobertura_prefixo x on x.parceiro_id = 'dharma' and x.uf = c.uf and x.municipio = c.municipio
       group by c.id)
    select jsonb_build_object(
      'cluster', p_cluster,
      'limites', jsonb_build_object('classe_a', coalesce((cfg ->> 'classe_a')::numeric, 0.8), 'classe_b', coalesce((cfg ->> 'classe_b')::numeric, 0.3),
                                    'dias_alerta', coalesce((cfg ->> 'dias_alerta')::int, 35)),
      'medido_de', min(c.atualizado_em), 'medido_ate', max(c.atualizado_em), 'particao', max(c.particao),
      'sem_medida', count(*) filter (where c.atualizado_em is null),
      'com_erro', count(*) filter (where c.erro is not null),
      'classes', (select coalesce(jsonb_object_agg(coalesce(x.classe, 'sem_medida'), x.n), '{}'::jsonb)
                    from (select classe, count(*) as n from cid group by classe) x),
      'cidades', coalesce(jsonb_agg(jsonb_build_object('uf', c.uf, 'cidade', c.cidade, 'cluster', c.cluster, 'polo', c.cidade_polo,
                   'classe', c.classe, 'cobertura', c.cobertura, 'portas', c.portas, 'livres', c.portas_livres, 'ja_nio', c.ja_nio,
                   'domicilios', c.domicilios, 'bairros', c.bairros, 'prefixos', coalesce(p.n, 0), 'medido_em', c.atualizado_em,
                   'erro', c.erro)
                 order by case c.classe when 'A' then 1 when 'B' then 2 when 'C' then 3 when 'sem_dado' then 4 when 'distrito' then 5 else 6 end,
                          c.portas_livres desc nulls last, c.uf, c.cidade), '[]'::jsonb))
      from cid c left join pre p on p.id = c.id);
end $$;
revoke all on function public.dfv_cobertura_painel(text) from public, anon;
grant execute on function public.dfv_cobertura_painel(text) to authenticated;

-- A lista para a Meta: um prefixo por linha, "BR:36010", das cidades ativas do cluster com classe A ou B, por portas livres.
create or replace function public.dfv_prefixos_meta(p_cluster text default 'regular', p_classes text[] default array['A', 'B'])
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  cfg jsonb := coalesce((select valor from public.config_regras where chave = 'dfv_cobertura'), '{}'::jsonb);
  v_lim int := coalesce((cfg ->> 'limite_meta')::int, 50000);
begin
  if coalesce((select public.meu_perfil()), '') <> 'admin' then
    raise exception 'O mapa de cobertura do DFV é só do admin.' using errcode = '42501';
  end if;
  return (
    with base as (
      select x.prefixo, x.uf, x.cidade, x.portas_livres, x.ceps_com_rede, x.ocupacao_ja_nio, x.particao_dfv
        from public.dfv_cobertura_prefixo x
        join public.dfv_cobertura_cidade k on k.parceiro_id = x.parceiro_id and k.uf = x.uf and k.municipio = x.municipio
        join public.config_area a on a.id = k.area_id and a.ativo and a.bairro is null
       where x.parceiro_id = 'dharma' and k.classe = any (p_classes) and (p_cluster is null or a.cluster = p_cluster)),
    ok as (
      select prefixo, sum(portas_livres) as livres, sum(ceps_com_rede) as ceps,
             round(sum(ocupacao_ja_nio * ceps_com_rede) / nullif(sum(ceps_com_rede), 0), 3) as ocup
        from base where public._cep_na_uf(prefixo, uf) group by prefixo),
    lista as (select * from ok order by livres desc, ocup, prefixo limit v_lim)
    select jsonb_build_object(
      'n', (select count(*) from lista),
      'fora_do_limite', greatest((select count(*) from ok) - v_lim, 0),
      'fora_da_uf', (select count(distinct prefixo) from base where not public._cep_na_uf(prefixo, uf)),
      'cidades', (select count(distinct (uf, cidade)) from base),
      'portas_livres', (select sum(livres) from lista),
      'particao', (select max(particao_dfv) from base),
      'texto', (select string_agg('BR:' || prefixo, E'\n' order by livres desc, ocup, prefixo) from lista)));
end $$;
revoke all on function public.dfv_prefixos_meta(text, text[]) from public, anon;
grant execute on function public.dfv_prefixos_meta(text, text[]) to authenticated;

-- 10. Retrato do Agente de Tráfego: continua lendo só as 35 cidades da C2 (as que têm conjunto) --------------------------------
do $$
declare d text := pg_get_functiondef('public._agente_trafego_cobertura'::regproc);
        n1 int; n2 int;
begin
  if position('conjunto is not null' in d) > 0 then return; end if;
  n1 := regexp_count(d, 'from public\.dfv_cobertura_cidade k(\s+)where k\.parceiro_id = ''dharma''');
  n2 := regexp_count(d, 'from public\.dfv_cobertura_cidade where parceiro_id = ''dharma''');
  if n1 <> 2 or n2 <> 2 then
    raise exception '0453: _agente_trafego_cobertura mudou (% / %) — refazer o filtro da C2 a partir da versão no ar', n1, n2;
  end if;
  d := regexp_replace(d, 'from public\.dfv_cobertura_cidade k(\s+)where k\.parceiro_id = ''dharma''',
                      'from public.dfv_cobertura_cidade k\1where k.parceiro_id = ''dharma'' and k.conjunto is not null', 'g');
  d := regexp_replace(d, 'from public\.dfv_cobertura_cidade where parceiro_id = ''dharma''',
                      'from public.dfv_cobertura_cidade where parceiro_id = ''dharma'' and conjunto is not null', 'g');
  execute d;
end $$;

-- 11. Conferência: item 46 ----------------------------------------------------------------------------------------------------
do $$
declare d text := pg_get_functiondef('public.conferencia_itens'::regproc);
begin
  if position('''dfv_cobertura''' in d) > 0 then return; end if;
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0453: conferencia_itens mudou — refazer o item do mapa de cobertura a partir da versão no ar';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', E'
  -- 46. 0453 — Mapa de cobertura do DFV (mira dos anúncios): cidade da área sem mapa, mapa velho ou erro na última tentativa
  it := it || (
    select jsonb_build_object(''codigo'', ''dfv_cobertura'', ''nome'', ''Mapa de cobertura do DFV em dia'',
      ''nivel'', case when r.ultima is null or r.ultima < now() - make_interval(days => r.dias) then ''falha''
                      when r.velhas > 0 or r.erros > 0 then ''atencao'' else ''ok'' end,
      ''n'', r.velhas + r.erros,
      ''texto'', case when r.ultima is null then ''o mapa de cobertura do DFV nunca foi medido''
                      when r.ultima < now() - make_interval(days => r.dias)
                        then format(''nenhuma cidade medida há mais de %s dias (última em %s) — a rotina mensal parou'', r.dias,
                                    to_char(r.ultima at time zone ''America/Sao_Paulo'', ''DD/MM''))
                      when r.velhas > 0 or r.erros > 0
                        then format(''%s cidade(s) sem mapa ou com mapa de mais de %s dias; %s com erro na última tentativa%s'',
                                    r.velhas, r.dias, r.erros, coalesce('': '' || left(r.ex, 200), ''''))
                      else format(''%s cidades medidas; a mais antiga em %s'', r.total,
                                  to_char(r.primeira at time zone ''America/Sao_Paulo'', ''DD/MM'')) end,
      ''fazer'', case when r.ultima is null or r.ultima < now() - make_interval(days => r.dias)
                        then ''Avisar o Claude Code: o agendamento dfv_cobertura (pg_cron → edge function dfv-cobertura) não está gravando.''
                      when r.erros > 0 then ''Ver o erro em dfv_cobertura_cidade (coluna erro); se for nome de cidade, avisar o Claude Code.''
                      when r.velhas > 0 then ''Esperar a rodada da madrugada (0h–4h); se repetir amanhã, avisar o Claude Code.''
                      else null end)
      from (select count(*) filter (where k.atualizado_em is null or k.atualizado_em < now() - make_interval(days => cf.dias))::int as velhas,
                   count(*) filter (where k.erro is not null)::int as erros,
                   count(*)::int as total, max(k.atualizado_em) as ultima, min(k.atualizado_em) as primeira, cf.dias,
                   string_agg(a.cidade || ''/'' || a.uf, '', '' order by a.uf, a.cidade) filter (where k.erro is not null) as ex
              from public.config_area a
              left join public.dfv_cobertura_cidade k on k.parceiro_id = ''dharma'' and k.area_id = a.id
             cross join (select coalesce((select (valor ->> ''dias_alerta'')::int from public.config_regras where chave = ''dfv_cobertura''), 35) as dias) cf
             where a.ativo and a.bairro is null
             group by cf.dias) r);

  return it;
end');
  execute d;
end $$;

-- 12. Agenda: a cada 5 min, 3h–6h59 UTC (0h–3h59 em Brasília) ----------------------------------------------------------------
-- (a cópia local do portão não tem pg_cron: lá o agendamento é pulado)
do $agenda$
begin
  if not exists (select 1 from pg_namespace where nspname = 'cron') then
    raise notice '0453: sem pg_cron (cópia local) — agendamento pulado';
    return;
  end if;
  execute $x$select cron.unschedule('dfv_cobertura') where exists (select 1 from cron.job where jobname = 'dfv_cobertura')$x$;
  execute $x$select cron.schedule('dfv_cobertura', '*/5 3-6 * * *', $cron$
  select net.http_post(
    url := 'https://zlrfwbkblytnokuexjti.supabase.co/functions/v1/dfv-cobertura',
    headers := '{"Content-Type": "application/json"}'::jsonb,
    body := '{}'::jsonb,
    timeout_milliseconds := 150000)
  where coalesce((select (valor ->> 'ligado')::boolean from public.config_regras where chave = 'dfv_cobertura'), true)
    and exists (select 1 from public.config_area a
                  left join public.dfv_cobertura_cidade k on k.parceiro_id = 'dharma' and k.area_id = a.id
                 where a.bairro is null
                   and (k.atualizado_em is null
                        or k.atualizado_em < now() - make_interval(days => coalesce((select (valor ->> 'dias_refazer')::int
                                                                                      from public.config_regras where chave = 'dfv_cobertura'), 28)))
                   and (k.tentado_em is null or k.tentado_em < now() - interval '20 hours'));
$cron$)$x$;
end $agenda$;

commit;
