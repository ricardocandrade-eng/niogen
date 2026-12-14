-- NIOGEN | supabase/migrations/0540_biometrias_pendentes_sem_link.sql | 14/12/2026 — Claude Code
-- Ricardo, 14/12: "Sim, incluir" — a aba Biometrias pendentes (0539) traz também a venda com o crédito aprovado (todas as formas ou só
-- cartão) em que o link da biometria ainda não saiu: com o sistema da Nio fora do ar o link pode nem ser enviado.
--   nio_biometrias_pendentes(): mesma função, com a condição a mais e os campos `sem_link` e `credito_em`. As sem link vêm no fim.
-- Regra 20: (1)–(3) só leitura, nenhum estado novo; (4) mesmas fontes da 0539; (5) sem número novo — X259 prova. Regra 15: sem tabela.
-- Regra 19: a mesma consulta, sem leitura a mais.
begin;
set local lock_timeout = '8s';

create or replace function public.nio_biometrias_pendentes()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce((select public.meu_perfil()), '') not in ('admin', 'backoffice') then
    raise exception 'As biometrias pendentes são do admin e do backoffice.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'queda', (select jsonb_build_object('inicio', q.inicio, 'confirmada', q.confirmada_em is not null)
                from public.biometria_quedas q where q.fim is null order by q.inicio desc limit 1),
    'itens', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.sem_link, x.enviado_em nulls last, x.credito_em)
        from (
          select v.id as venda_id, v.lead_numero, coalesce(nullif(btrim(v.cliente_nome), ''), 'Cliente') as nome, v.cidade, v.uf,
                 coalesce(p.nome_curto, p.nome) as plano, v.forma_pagamento, nullif(btrim(v.nio_os), '') as nio_os,
                 coalesce(b.data_envio, v.biometria_link_enviado_em) as enviado_em, b.resultado as ged_resultado, b.ultima_leitura as ged_lido_em,
                 v.credito_em, coalesce(v.biometria_status, 'nao_enviada') = 'nao_enviada' and v.biometria_link_enviado_em is null as sem_link
            from public.vendas v
            left join public.config_planos p on p.id = v.plano_id
            left join lateral (select n.resultado, n.data_envio, n.ultima_leitura from public.nio_biometria n
                                where n.venda_id = v.id order by n.data_envio desc nulls last, n.id desc limit 1) b on true
           where v.status in ('0_qualificado', '1_vendido', '2_aguardando_instalacao')
             and v.biometria_dispensada_em is null
             and (v.biometria_status = 'pendente'
                  or (coalesce(v.biometria_status, 'nao_enviada') = 'nao_enviada'
                      and (v.biometria_link_enviado_em is not null or v.credito_resultado in ('aprovado', 'so_cartao'))))   -- 0540
             and coalesce(v.credito_resultado, '') <> 'negado'
        ) x), '[]'::jsonb));
end $$;
revoke all on function public.nio_biometrias_pendentes() from public, anon;
grant execute on function public.nio_biometrias_pendentes() to authenticated;

commit;
