-- NIOGEN | supabase/migrations/0529_pedido_nio_viavel_na_venda.sql | 11/12/2026 — Claude Code
-- Correção da 0527 (tela Pedidos à Nio), achada ao conferir no site: o L-1237 aparecia "Aguardando a Nio" com o portal já viável.
-- Causa: o viável foi gravado na VENDA (11/12 16h34); a carga da 0527 só olhou a conversa. O gatilho tinha o mesmo furo: venda que
-- já chega viável quando é ligada à conversa não passava por nenhum dos dois gatilhos.
--   1. _nio_pedido_conversa: ao ligar a venda, se ela já tem o viável do portal depois do envio, o pedido fecha como liberado.
--   2. acerto: os pedidos abertos cuja venda já tem o viável do portal depois do envio (hoje, só o L-1237).
-- Regra 20: só o registro do pedido muda; etapa, vez, prazo e status do lead não mudam. Cenário: X251.
begin;
set local lock_timeout = '8s';

create or replace function public._nio_pedido_conversa()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if new.espera_motivo is distinct from old.espera_motivo and new.espera_motivo ~* '(liberação da Nio|retorno do form)' and new.espera_ate is not null then
    perform public._nio_pedido_abrir(new.id, new.venda_id, public._nio_pedido_tipo(new.espera_motivo),
                                     (new.espera_ate at time zone 'America/Sao_Paulo')::date, coalesce(new.espera_por, auth.uid()));
    return null;
  end if;
  v_id := public._nio_pedido_aberto(new.id, new.venda_id);
  if v_id is null then return null; end if;
  if new.venda_id is not null then   -- o lead virou venda: o pedido vai junto
    update public.nio_pedidos set venda_id = new.venda_id where id = v_id and venda_id is distinct from new.venda_id;
  end if;
  if (new.nio_viab_resultado = 'viavel' and (old.nio_viab_resultado is distinct from 'viavel' or new.nio_viab_em is distinct from old.nio_viab_em))
     or (new.venda_id is distinct from old.venda_id   -- 0529: a venda já chegou com o viável do portal
         and exists (select 1 from public.vendas v join public.nio_pedidos p on p.id = v_id
                      where v.id = new.venda_id and v.nio_viab_resultado = 'viavel' and v.nio_viab_em > p.enviado_em)) then
    perform public._nio_pedido_fechar(v_id, 'liberou', 'o portal da Nio deu viável', auth.uid());
  elsif coalesce(new.funil_destino, 'em_andamento') <> 'em_andamento' and coalesce(old.funil_destino, 'em_andamento') = 'em_andamento' then
    perform public._nio_pedido_fechar(v_id, case when new.saida_motivo = 'fachada_nao_atendida' then 'recusou' else 'saida' end,
                                      'o lead foi para a Saída', auth.uid());
  end if;
  return null;
end $$;
revoke all on function public._nio_pedido_conversa() from public, anon, authenticated;

update public.nio_pedidos p
   set resposta = 'liberou', respondido_em = v.nio_viab_em, nota = 'o portal da Nio deu viável (acerto da 0529)'
  from public.vendas v
 where v.id = p.venda_id and p.resposta is null and v.nio_viab_resultado = 'viavel' and v.nio_viab_em > p.enviado_em;

commit;
