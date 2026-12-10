-- NIOGEN | supabase/migrations/0517_canais_prazo_vencido_so_admin.sql | 10/12/2026 — Claude Code (Opus 5.5)
-- Pedido do Ricardo, 10/12 (depois da 0515): "Mostra o prazo vencido só para o admin, não para a agência."
-- O que muda: meta_ads_conversas() devolve prazo_em NULO quando o prazo da situação já venceu e o pedido tem o recorte da agência
-- (login de agência, ou a prévia "Ver como a agência" do admin/backoffice — que mostra o que a agência vê). Prazo ainda no futuro
-- continua indo. Sem o recorte (admin e backoffice), nada muda: a tela marca o vencido em vermelho. É no banco, e não só na tela,
-- porque a agência pode ler a resposta da função pelo navegador.
-- Regra 20: (1)–(3) não toca estado; só leitura · (4) a fonte do prazo segue lead_estado · (5) sem número novo. Regra 19: sem
-- impacto (uma expressão a mais por linha). Cenário X239.

begin;
set local lock_timeout = '8s';

create or replace function public.meta_ads_conversas(p_de date default null, p_ate date default null,
                                                     p_agencia boolean default false, p_agencia_id text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_ag boolean; v_lim int := 500;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') and not public.sou_agencia() then
    return null;
  end if;
  v_ag := public._agencia_recorte(p_agencia);
  with atrib as (
    select a.conversa_id, a.ad_id, a.campanha_id from public.v_mari_conversa_anuncio a
     where a.ad_id is not null and (not v_ag or a.campanha_id in (select public.agencia_campanhas(p_agencia_id)))
  ), c as materialized (
    select c.*, a.ad_id as a_ad_id, a.campanha_id as a_campanha_id
      from public.mari_conversas c left join atrib a on a.conversa_id = c.id
     where c.origem = 'meta_ads' and c.canal = 'whatsapp' and coalesce(c.telefone, '') not like '5500000000%'
       and (not v_ag or a.conversa_id is not null)
       and (p_de is null or (c.created_at at time zone 'America/Sao_Paulo')::date >= p_de)
       and (p_ate is null or (c.created_at at time zone 'America/Sao_Paulo')::date <= p_ate)
     order by c.created_at desc
     limit v_lim + 1
  ), t as (
    select c.id, x.l1, x.lu, x.ru,
           (select min(t.created_at) from public.mari_turnos t where t.conversa_id = c.id and t.papel in ('mari', 'humano') and t.created_at >= x.l1) as r1,
           (select count(*) from public.mari_turnos t where t.conversa_id = c.id and t.papel in ('mari', 'humano') and t.created_at >= coalesce(x.lu, '-infinity'))::int as toques_sem_resposta,
           (select t.papel from public.mari_turnos t where t.conversa_id = c.id and t.papel in ('lead', 'mari', 'humano') order by t.created_at desc limit 1) as ultima_quem
      from c cross join lateral (
        select min(t.created_at) filter (where t.papel = 'lead') as l1, max(t.created_at) filter (where t.papel = 'lead') as lu,
               max(t.created_at) filter (where t.papel in ('mari', 'humano')) as ru
          from public.mari_turnos t where t.conversa_id = c.id) x
  )
  select jsonb_build_object(
    'linhas', coalesce(jsonb_agg(jsonb_build_object(
        'lead', coalesce('L-' || c.lead_numero::text, 'C-' || left(c.id::text, 6)),
        'chegou_em', c.created_at,
        'ad_id', c.a_ad_id, 'ad_nome', an.ad_nome, 'campanha_nome', d.campanha_nome,
        'cep', c.cep, 'numero', c.numero, 'cidade', c.cidade, 'uf', c.uf,
        'dentro_area', c.dentro_area, 'cobertura', c.cobertura_decisao, 'viab_nio', c.nio_viab_resultado,
        'viab_em', coalesce(c.cobertura_em, c.nio_viab_em),
        'credito', coalesce(v.credito_resultado, c.credito_resultado), 'credito_em', coalesce(v.credito_em, c.credito_em),
        'etapa', c.funil_etapa, 'destino', coalesce(c.funil_destino, 'em_andamento'), 'saida_motivo', coalesce(v.saida_motivo, c.saida_motivo),
        'situacao', e.situacao, 'situacao_nome', s.nome, 'vez', e.vez,
        -- 0517: prazo que já venceu só para admin e backoffice; a agência (e a prévia "Ver como") recebe nulo
        'prazo_em', case when v_ag and e.prazo_em < now() then null else e.prazo_em end, 'situacao_desde', e.em,
        'venda_status', v.status, 'os_em', v.nio_os_em, 'instalacao_para', v.instalacao_agendada_para, 'instalado_em', v.instalado_em,
        'resp1_s', round(extract(epoch from t.r1 - t.l1)::numeric, 0),
        'cliente_escreveu', t.l1 is not null,
        'ultima_quem', case t.ultima_quem when 'lead' then 'cliente' when 'mari' then 'Mari' when 'humano' then 'time' end,
        'ultima_cliente_em', t.lu,
        'sem_resposta_desde', case when t.ultima_quem in ('mari', 'humano') and t.l1 is not null then t.ru end,
        'toques_sem_resposta', case when t.ultima_quem in ('mari', 'humano') and t.l1 is not null then t.toques_sem_resposta else 0 end
      ) order by c.created_at desc) filter (where c.rn <= v_lim), '[]'::jsonb),
    'truncado', count(*) > v_lim,
    'limite', v_lim,
    'recorte', v_ag
  ) into r
  from (select c.*, row_number() over (order by c.created_at desc) as rn from c) c
  join t on t.id = c.id
  left join public.meta_ads_anuncios an on an.ad_id = c.a_ad_id
  left join public.meta_ads_campanhas_dono d on d.campanha_id = c.a_campanha_id
  left join public.vendas v on v.id = c.venda_id
  left join lateral (select le.situacao, le.vez, le.prazo_em, le.em from public.lead_estado le
                      where le.conversa_id = c.id order by le.em desc nulls last limit 1) e on true
  left join public.config_situacao s on s.codigo = e.situacao;
  return r;
end $$;
revoke all on function public.meta_ads_conversas(date, date, boolean, text) from public, anon;
grant execute on function public.meta_ads_conversas(date, date, boolean, text) to authenticated;

notify pgrst, 'reload schema';

commit;
