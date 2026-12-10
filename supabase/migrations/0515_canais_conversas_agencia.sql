-- NIOGEN | supabase/migrations/0515_canais_conversas_agencia.sql | 10/12/2026 — Claude Code (Opus 5.5)
-- Pedido do Ricardo, 10/12: na tela Canais, a agência precisa ver "o retorno de cada conversa que veio do tráfego deles" — CEP e
-- número quando a Mari coletou, o resultado da viabilidade, o resultado do crédito e o status do lead/venda no NIOGEN, "para que não
-- restem dúvidas de que não há problema do lado de cá". Depois: "O status também se o cliente parou de responder" · "cada lead
-- precisa ter a situação exata do momento" · "mostrar a etapa em que o lead está dentro da jornada".
--
-- DECISÃO DO RICARDO SOBRE DADO DE CLIENTE (10/12/2026, pergunta com as opções): até aqui a agência via só contagem (0361: "nenhum
-- dado de cliente passa por aqui"). Perguntado se o CEP ia só com o prefixo, ele escolheu "CEP completo e número"; o crédito vai
-- "sem identificar". O contrato com a Nio (Dharma = operadora de dados, proibido compartilhar) foi mostrado antes da escolha: o
-- risco é assumido por ele e está no registro da semana. A linha NUNCA leva nome, telefone, CPF, e-mail, rua ou complemento.
--
-- O que muda: função nova meta_ads_conversas(p_de, p_ate, p_agencia, p_agencia_id) — uma linha por conversa de anúncio que chegou
-- no período, com: nº do lead (L-…), quando chegou, anúncio e campanha · CEP e número coletados · cidade/UF · viabilidade (decisão
-- de cobertura, resultado do portal da Nio e área) · crédito (o da venda quando existe; senão o da conversa) · etapa da escada
-- (funil_etapa) e destino · a situação GRAVADA do lead (lead_estado, a mesma do NIOGEN), de quem é a vez e o prazo · venda (status,
-- OS, instalação) · 1ª resposta e quem falou por último (o cliente parou de responder: desde quando e quantos toques sem resposta).
-- Mesmo recorte das outras funções de tela: a agência lê só as conversas das campanhas DELA (agencia_campanhas, 0507); admin e
-- backoffice leem todas (e a prévia "Ver como" com p_agencia_id). Teto de 500 linhas, as mais novas primeiro (avisa "truncado").
--
-- Regra 20: (1) não cria estado — mostra o que já existe (situação, vez e prazo de lead_estado) · (2) nada novo parado: só leitura
-- · (3) não grava nada · (4) cada fato da sua fonte: conversa → mari_conversas/mari_turnos; situação → lead_estado; venda, OS e
-- instalação → vendas (que espelha a Nio); nada recalculado aqui · (5) sem item novo na conferência: não há número novo — a lista é
-- a mesma população de meta_ads_atendimento (mesmo filtro), e a separação por agência já é vigiada (agencia_leituras_indevidas).
-- Regra 15: parceiro_id herdado das tabelas lidas; nada fixo novo. Regra 19: lida quando a rolagem chega na seção; medida no registro.
-- Cenário X237.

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
        'situacao', e.situacao, 'situacao_nome', s.nome, 'vez', e.vez, 'prazo_em', e.prazo_em, 'situacao_desde', e.em,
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
comment on function public.meta_ads_conversas(date, date, boolean, text) is
  '0515 (Ricardo 10/12): uma linha por conversa de anúncio — CEP e número (decisão do Ricardo), viabilidade, crédito, etapa, situação gravada, vez e se o cliente parou de responder. Sem nome, telefone nem CPF. A agência lê só as campanhas dela.';
revoke all on function public.meta_ads_conversas(date, date, boolean, text) from public, anon;
grant execute on function public.meta_ads_conversas(date, date, boolean, text) to authenticated;

-- a vigia da porta da agência (agencia_leituras_indevidas): a função nova atende a agência (só as campanhas dela) e entra na lista
-- das conferidas — mesmo remendo da 0454 e da 0501. Sem isso a conferência acusa "atende a agência e não foi conferida".
do $$
declare d text := pg_get_functiondef('public.agencia_leituras_indevidas'::regproc);
begin
  if position('''meta_ads_conversas''' in d) > 0 then return; end if;
  if regexp_count(d, 'funcoes_ok text\[\] := array\[') <> 1 then
    raise exception '0515: agencia_leituras_indevidas mudou — refazer a lista das funções conferidas a partir da versão no ar';
  end if;
  d := regexp_replace(d, 'funcoes_ok text\[\] := array\[',
                      'funcoes_ok text[] := array[''meta_ads_conversas'', ');   -- 0515
  execute d;
end $$;

notify pgrst, 'reload schema';

commit;
