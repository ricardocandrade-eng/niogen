-- NIOGEN | supabase/migrations/0539_biometrias_pendentes_lista.sql | 14/12/2026 — Claude Code
-- Ricardo, 14/12: "Na tela Pedidos à Nio … vamos incluir também o recurso de Biometrias pendentes. Toda venda que está aguardando o
-- cliente fazer a biometria deve aparecer na mesma tela. Assim, quando der algum problema na biometria da Nio, eu vou nessa tela e
-- ativo a venda sem a biometria".
--   nio_biometrias_pendentes(): a aba nova da tela Pedidos à Nio, numa chamada. Traz (1) as vendas abertas com o link da biometria
--   enviado e não validado — a MESMA regra do grupo "aguardando" da extensão (0508): pendente, ou link enviado sem status; com ou sem
--   OS — com a última leitura do GED360 (link enviado, expirado…); (2) a queda do sistema de biometria, se houver uma aberta (0196).
-- O botão "Ativar sem biometria" NÃO é função nova: é o momento biometria/dispensada de sempre (0196), pela porta — só admin (0275).
-- Regra 20: (1)–(3) só leitura, nenhum estado novo, e a ação já tem porta, motivo e autor; (4) biometria → GED360 (nio_biometria) e a
-- venda; (5) sem número nem estado novo: nada a conferir — X259 prova quem entra e quem sai. Regra 15: sem tabela nova.
-- Regra 19: lê `vendas` (129 linhas) e nio_biometria pelo índice da venda.
begin;
set local lock_timeout = '8s';

create function public.nio_biometrias_pendentes()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce((select public.meu_perfil()), '') not in ('admin', 'backoffice') then
    raise exception 'As biometrias pendentes são do admin e do backoffice.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'queda', (select jsonb_build_object('inicio', q.inicio, 'confirmada', q.confirmada_em is not null)
                from public.biometria_quedas q where q.fim is null order by q.inicio desc limit 1),
    'itens', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.enviado_em nulls last)
        from (
          select v.id as venda_id, v.lead_numero, coalesce(nullif(btrim(v.cliente_nome), ''), 'Cliente') as nome, v.cidade, v.uf,
                 coalesce(p.nome_curto, p.nome) as plano, v.forma_pagamento, nullif(btrim(v.nio_os), '') as nio_os,
                 coalesce(b.data_envio, v.biometria_link_enviado_em) as enviado_em, b.resultado as ged_resultado, b.ultima_leitura as ged_lido_em
            from public.vendas v
            left join public.config_planos p on p.id = v.plano_id
            left join lateral (select n.resultado, n.data_envio, n.ultima_leitura from public.nio_biometria n
                                where n.venda_id = v.id order by n.data_envio desc nulls last, n.id desc limit 1) b on true
           where v.status in ('0_qualificado', '1_vendido', '2_aguardando_instalacao')
             and v.biometria_dispensada_em is null
             and (v.biometria_status = 'pendente'
                  or (v.biometria_link_enviado_em is not null and coalesce(v.biometria_status, 'nao_enviada') = 'nao_enviada'))
             and coalesce(v.credito_resultado, '') <> 'negado'
        ) x), '[]'::jsonb));
end $$;
comment on function public.nio_biometrias_pendentes() is
  '0539: vendas esperando o cliente fazer a biometria + queda aberta do sistema da Nio, para a aba da tela Pedidos à Nio. Só leitura.';
revoke all on function public.nio_biometrias_pendentes() from public, anon;
grant execute on function public.nio_biometrias_pendentes() to authenticated;

commit;
