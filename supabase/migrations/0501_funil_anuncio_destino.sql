-- 0501 — Destino das conversas de anúncio (Ricardo, 05/12/2026, sobre o estudo "estamos pagando a Meta para achar quem conversa,
-- não quem pode comprar": "Pensei em colocar esse funil no Niogen. O link pode ficar na tela Canais e também na tela Funil").
--
-- O que muda: só leitura. funil_anuncio_destino(de, até, agência) devolve, numa chamada (regra 19), os leads de anúncio que CHEGARAM
-- no período contados por campanha × cidade × grupo de destino × se viraram OS, o gasto da Meta por campanha no mesmo período e o
-- nome das campanhas. A tela docs/funil_anuncio.html monta o funil:
--   conversas de anúncio → não dava para vender (endereço sem cobertura · cidade fora da área · já é cliente Nio)
--   → já tinha pedido na Nio ou crédito negado → sobraram para vender → viraram OS.
-- Grupos (pelo motivo de Saída já gravado no lead — nada novo é gravado):
--   sem_cobertura = fachada_nao_atendida · fora_area = cidade_nao_atendida · ja_cliente = ja_cliente_nio
--   pedido_credito = credito_negado, pedido_nio_cpf, pedido_nio_endereco · sem_resposta · recusou · andamento · instalada
--   outra_saida = os demais motivos de Saída.
-- "Viraram OS" = o lead tem venda com OS da Nio (vendas.nio_os), qualquer que seja o destino hoje.
-- Campanha = a do anúncio da conversa (v_mari_conversa_anuncio, a indicação mais recente); nula = o WhatsApp não disse o anúncio.
--
-- Sistema fechado (regra 20): 1–3 não se aplicam (não cria estado nem muda lead); 4: destino e motivo vêm do NIOGEN (conversa), a OS
-- vem da Nio (operador/OSAB), o gasto vem da Meta; 5: nenhum número novo guardado — soma o que já existe; a conferência dos destinos
-- e das vendas já está em conferencia_itens().
-- Perfis: admin e backoffice; a agência vê só as campanhas liberadas para ela (mesmo recorte de meta_ads_motivos_saida).
-- Dado de cliente: nenhum (só contagens e cidade).

begin;

create or replace function public.funil_anuncio_destino(p_de date default null, p_ate date default null, p_agencia boolean default false)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_ag boolean;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') and not public.sou_agencia() then
    return null;
  end if;
  v_ag := public._agencia_recorte(p_agencia);
  with l as materialized (
    select x.cidade, x.destino, x.saida_motivo, x.venda_id, a.campanha_id
      from (select * from public.v_leads offset 0) x
      left join lateral (
        select ca.campanha_id from public.v_mari_conversa_anuncio ca
         where ca.conversa_id = x.conversa_id and ca.ad_id is not null
         order by ca.referral_em desc nulls last limit 1
      ) a on true
     where x.origem = 'meta_ads' and coalesce(x.destino, '') <> 'teste_duplicada'
       and (p_de is null or (x.criado_em at time zone 'America/Sao_Paulo')::date >= p_de)
       and (p_ate is null or (x.criado_em at time zone 'America/Sao_Paulo')::date <= p_ate)
  ), g as (
    select l.campanha_id, nullif(trim(l.cidade), '') as cidade,
           case when l.destino = 'saida' and l.saida_motivo = 'fachada_nao_atendida' then 'sem_cobertura'
                when l.destino = 'saida' and l.saida_motivo = 'cidade_nao_atendida' then 'fora_area'
                when l.destino = 'saida' and l.saida_motivo = 'ja_cliente_nio' then 'ja_cliente'
                when l.destino = 'saida' and l.saida_motivo in ('credito_negado', 'pedido_nio_cpf', 'pedido_nio_endereco') then 'pedido_credito'
                when l.destino = 'saida' and l.saida_motivo = 'sem_resposta' then 'sem_resposta'
                when l.destino = 'saida' and l.saida_motivo = 'recusou' then 'recusou'
                when l.destino = 'instalada' then 'instalada'
                when l.destino = 'saida' then 'outra_saida'
                else 'andamento' end as grupo,
           exists (select 1 from public.vendas v where v.id = l.venda_id and coalesce(v.nio_os, '') <> '') as com_os
      from l
     where not v_ag or l.campanha_id in (select public.agencia_campanhas())
  )
  select jsonb_build_object(
    'linhas', coalesce((select jsonb_agg(y) from (
        select campanha_id, cidade, grupo, com_os as os, count(*)::int as n from g group by 1, 2, 3, 4) y), '[]'::jsonb),
    'gasto', coalesce((select jsonb_agg(y) from (
        select m.campanha_id, round(sum(m.gasto), 2) as gasto
          from public.meta_ads_diario m
         where (p_de is null or m.dia >= p_de) and (p_ate is null or m.dia <= p_ate)
           and (not v_ag or m.campanha_id in (select public.agencia_campanhas()))
         group by 1) y), '[]'::jsonb),
    'campanhas', coalesce((select jsonb_agg(y) from (
        select distinct on (campanha_id) campanha_id, campanha_nome as nome
          from public.meta_ads_anuncios where campanha_id is not null
         order by campanha_id, atualizado_em desc nulls last) y), '[]'::jsonb)
  ) into r;
  return r;
end $$;
revoke all on function public.funil_anuncio_destino(date, date, boolean) from public, anon;
grant execute on function public.funil_anuncio_destino(date, date, boolean) to authenticated;

-- a vigia da porta da agência (agencia_leituras_indevidas): a função nova atende a agência (só as campanhas liberadas, só contagens)
-- e entra na lista das conferidas — mesmo remendo da 0454. Sem isso a conferência acusa "atende a agência e não foi conferida".
do $$
declare d text := pg_get_functiondef('public.agencia_leituras_indevidas'::regproc);
begin
  if position('''funil_anuncio_destino''' in d) > 0 then return; end if;
  if regexp_count(d, 'funcoes_ok text\[\] := array\[') <> 1 then
    raise exception '0501: agencia_leituras_indevidas mudou — refazer a lista das funções conferidas a partir da versão no ar';
  end if;
  d := regexp_replace(d, 'funcoes_ok text\[\] := array\[',
                      'funcoes_ok text[] := array[''funil_anuncio_destino'', ');   -- 0501
  execute d;
end $$;

commit;
