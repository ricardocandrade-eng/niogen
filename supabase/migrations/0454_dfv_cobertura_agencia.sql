-- NIOGEN | supabase/migrations/0454_dfv_cobertura_agencia.sql | 30/11/2026 — Claude Code (Opus 5.5)
-- Pedido do Ricardo (30/11/2026): "Pode liberar para agência" — o mapa de cobertura do DFV (0453) passa a ser lido também pelo perfil
-- `agencia`, que anuncia na mesma conta e precisa da mesma mira. Sem registro escrito do Rogério (dado da Nio): liberado pelo Ricardo,
-- risco assumido por ele (registro S49).
-- O que muda:
--   1. dfv_cobertura_painel e dfv_prefixos_meta aceitam admin OU agência (sou_agencia()). Backoffice e vendedor continuam fora.
--      A agência lê só o que essas duas funções devolvem (números por cidade e a lista de prefixos): as tabelas seguem só do admin
--      (nenhuma policy nova) e o erro da última tentativa não vai para ela.
--   2. agencia_leituras_indevidas (a vigia da porta da agência, item da conferência) ganha as duas funções na lista das conferidas.
-- Regra 20: só leitura, nenhum estado novo; a conferência da porta da agência continua valendo. Regra 19: as mesmas duas chamadas
-- (0,3–0,6 s), só quando a gaveta abre. Cenário X173 (agência passa, backoffice não).
begin;

create or replace function public.dfv_cobertura_painel(p_cluster text default 'regular')
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  cfg jsonb := coalesce((select valor from public.config_regras where chave = 'dfv_cobertura'), '{}'::jsonb);
  v_admin boolean := coalesce((select public.meu_perfil()) = 'admin', false);
begin
  if not (v_admin or public.sou_agencia()) then
    raise exception 'O mapa de cobertura do DFV é só do admin e da agência.' using errcode = '42501';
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
      'com_erro', case when v_admin then count(*) filter (where c.erro is not null) else 0 end,
      'classes', (select coalesce(jsonb_object_agg(coalesce(x.classe, 'sem_medida'), x.n), '{}'::jsonb)
                    from (select classe, count(*) as n from cid group by classe) x),
      'cidades', coalesce(jsonb_agg(jsonb_build_object('uf', c.uf, 'cidade', c.cidade, 'cluster', c.cluster, 'polo', c.cidade_polo,
                   'classe', c.classe, 'cobertura', c.cobertura, 'portas', c.portas, 'livres', c.portas_livres, 'ja_nio', c.ja_nio,
                   'domicilios', c.domicilios, 'bairros', c.bairros, 'prefixos', coalesce(p.n, 0), 'medido_em', c.atualizado_em,
                   'erro', case when v_admin then c.erro end)
                 order by case c.classe when 'A' then 1 when 'B' then 2 when 'C' then 3 when 'sem_dado' then 4 when 'distrito' then 5 else 6 end,
                          c.portas_livres desc nulls last, c.uf, c.cidade), '[]'::jsonb))
      from cid c left join pre p on p.id = c.id);
end $$;

create or replace function public.dfv_prefixos_meta(p_cluster text default 'regular', p_classes text[] default array['A', 'B'])
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  cfg jsonb := coalesce((select valor from public.config_regras where chave = 'dfv_cobertura'), '{}'::jsonb);
  v_lim int := coalesce((cfg ->> 'limite_meta')::int, 50000);
begin
  if not (coalesce((select public.meu_perfil()) = 'admin', false) or public.sou_agencia()) then
    raise exception 'O mapa de cobertura do DFV é só do admin e da agência.' using errcode = '42501';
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

-- a vigia da porta da agência: as duas funções entram na lista das conferidas
do $$
declare d text := pg_get_functiondef('public.agencia_leituras_indevidas'::regproc);
begin
  if position('''dfv_cobertura_painel''' in d) > 0 then return; end if;
  if regexp_count(d, 'funcoes_ok text\[\] := array\[') <> 1 then
    raise exception '0454: agencia_leituras_indevidas mudou — refazer a lista das funções conferidas a partir da versão no ar';
  end if;
  d := regexp_replace(d, 'funcoes_ok text\[\] := array\[',
                      'funcoes_ok text[] := array[''dfv_cobertura_painel'', ''dfv_prefixos_meta'', ');   -- 0454
  execute d;
end $$;

commit;
