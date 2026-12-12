-- NIOGEN | supabase/migrations/0528_origem_com_agencia.sql | 11/12/2026 — Claude Code (Opus 5.5)
-- Pedido do Ricardo, 11/12: "quando a origem da venda for Meta Ads, coloque ao lado se é da agência" e "em todos os lugares que
-- aparecem a origem". A tela passa a escrever "Meta Ads · <de quem é a campanha>": o nome da agência ou Dharma.
-- O que muda: função nova meta_origem_agencias(), só leitura. Devolve { nome: [ids] } — os ids das conversas e das vendas que vieram
-- de anúncio com campanha classificada. Sem parâmetro = todas (listas); com a conversa ou a venda = só ela (ficha).
-- A agência sai de onde já saía nos Relatórios e no Canais: conversa → anúncio (v_mari_conversa_anuncio) → campanha → dono
-- (meta_ads_campanhas_dono, 0507). Lead sem anúncio identificado ou campanha sem dono fica de fora: a tela mostra só "Meta Ads".
-- Quem lê: admin, backoffice e vendedor. O login de agência recebe nulo (uma agência não pode saber da outra).
-- Regra 20: (1)–(3) não toca estado, só leitura · (4) fonte única: o dono da campanha (Configurações › Agência); trocar o dono
-- troca o rótulo em toda tela · (5) sem número novo. Regra 15: o nome vem da tabela agencias, nada fixo na tela.
-- Regra 19: ~10 ms e 0,5 MB de plano com 728 conversas (explain analyze em produção, 11/12). Cenário X250.
begin;
set local lock_timeout = '8s';

create or replace function public.meta_origem_agencias(p_conversa uuid default null, p_venda uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice', 'vendedor') then
    return null;
  end if;
  return (
    with a as (
      select x.conversa_id, x.venda_id, case d.dono when 'dharma' then 'Dharma' else g.nome end as nome
        from public.v_mari_conversa_anuncio x
        join public.meta_ads_campanhas_dono d on d.campanha_id = x.campanha_id and d.dono is not null
        left join public.agencias g on g.id = d.agencia_id
       where (p_conversa is null or x.conversa_id = p_conversa)
         and (p_venda is null or x.venda_id = p_venda)
    ), i as (
      select nome, conversa_id as id from a where nome is not null
      union
      select nome, venda_id from a where nome is not null and venda_id is not null
    )
    select coalesce(jsonb_object_agg(n.nome, n.ids), '{}'::jsonb)
      from (select i.nome, jsonb_agg(i.id) as ids from i group by i.nome) n);
end $$;
comment on function public.meta_origem_agencias(uuid, uuid) is '0528: de quem é a campanha (agência ou Dharma) de cada conversa e venda de anúncio da Meta — o "Meta Ads · <nome>" das telas. Só leitura.';
revoke all on function public.meta_origem_agencias(uuid, uuid) from public, anon;
grant execute on function public.meta_origem_agencias(uuid, uuid) to authenticated;

notify pgrst, 'reload schema';

commit;
