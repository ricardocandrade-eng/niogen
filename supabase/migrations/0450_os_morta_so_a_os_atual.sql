-- NIOGEN | supabase/migrations/0450_os_morta_so_a_os_atual.sql | 30/11/2026 — Claude Code (Opus 5.5)
-- Furo da 0449 (minha), visto no próprio L-82 logo depois de aplicar: _os_morta pegava a leitura mais recente da OS "pela venda OU
-- pelo nº". Depois do Reemitir (OS nova 12378295, nio_situacao limpa), a única leitura ligada à venda era a da OS ANTIGA (Draft) — a
-- OS nova, viva, contava como morta e o admin poderia trocar o titular de uma OS que vale.
-- Agora: só a leitura da OS ATUAL (os_andamento.pedido = vendas.nio_os); sem leitura dela, vale vendas.nio_situacao; sem OS, falso.
-- Regra 20: nenhuma mudança de estado, situação ou evento — só a condição da exceção da 0449. Cenário X170 (parte C: OS reemitida).

begin;
set local lock_timeout = '8s';

create or replace function public._os_morta(p_venda uuid)
returns boolean language sql stable security definer set search_path = public as $$
  with v as (select btrim(coalesce(nio_os, '')) as os, btrim(coalesce(nio_situacao, '')) as sit from public.vendas where id = p_venda),
  ult as (
    select o.estado, btrim(coalesce(o.status_ordem, '')) as st
      from public.os_andamento o, v
     where v.os <> '' and o.pedido = v.os
     order by o.mudou_em desc nulls last
     limit 1)
  select case
           when not exists (select 1 from v where v.os <> '') then false
           when exists (select 1 from ult) then
             (select u.estado in ('aguardando_pagamento', 'rascunho', 'cancelada') or u.st ~* '^(draft|aguardando pagamento|cancelad)' from ult u)
           else coalesce((select v.sit ~* '^(draft|aguardando pagamento|cancelad)' from v), false)
         end
$$;
revoke all on function public._os_morta(uuid) from public, anon;
grant execute on function public._os_morta(uuid) to authenticated;

commit;
