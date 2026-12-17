-- NIOGEN | supabase/migrations/0558_codigo_sa_no_pocket_e_leitura_rapida.sql | 17/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 17/12: "Todas as vendas que ativo do Parceiro PAP, eles pedem o código SA" · "gravar esse número na ficha e principalmente
-- no Pocket, na aba vendas do vendedor" · "na tela Instalações incluir isso no botão Copiar".
-- O SA é o número do agendamento na Nio (numeroBA na Consulta OS; NR BA no OSAB). O Operador de OS já o grava em
-- os_andamento.numero_ba desde a 0168; só não aparecia em tela nenhuma.
-- O que muda:
--   1. _pocket_os devolve 'sa' — só quando o pedido lido É a OS da venda (pedido antigo, refeito, tem outro SA).
--   2. os_fila: OS gravada há menos de 6 h e ainda sem SA entra na volta de 15 min (faixas 'hoje' e 'proximas'); lida com SA, sai.
--      Antes, OS marcada para depois de amanhã esperava a volta de hora em hora (16/12: 57 min).
-- Regra 20: nenhum estado novo; fonte continua a Nio; OS sem leitura já é cobrada pela conferência 'os_rotina', sem item novo.
-- Regra 19: _pocket_os já lia a linha inteira; os_fila ganha um teste na mesma linha. Cenários: X245 (faixas) e X277 (SA).
begin;

do $m$
declare
  d   text := replace(pg_get_functiondef('public._pocket_os(uuid,text)'::regprocedure), E'\r', '');
  t1  text := $a$'os', v.nio_os,$a$;
begin
  if position($a$'sa', $a$ in d) > 0 then return; end if;   -- já aplicada
  if (length(d) - length(replace(d, t1, ''))) / length(t1) <> 1 then
    raise exception '0558: _pocket_os mudou — o trecho da OS não aparece exatamente 1 vez';
  end if;
  execute replace(d, t1, t1 || $a$
    'sa', case when regexp_replace(o.pedido, '\D', '', 'g') = regexp_replace(v.nio_os, '\D', '', 'g') then nullif(btrim(o.numero_ba), '') end,   -- 0558$a$);
end $m$;

-- Corpo da versão no ar (0523) + sa_falta.
create or replace function public.os_fila(p_tipo text default 'abertas', p_parceiro text default 'dharma')
returns table (pedido text, cpf text, venda_id uuid, criada_em date, tipo text)
language plpgsql stable security definer set search_path = public as $$
declare
  hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  if session_user = 'authenticator'
     and coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role', '') <> 'service_role' then
    raise exception 'Só o operador lê a fila de OS.' using errcode = '42501';
  end if;
  return query
  select x.ped, x.doc, x.id, x.criada, p_tipo
    from (
      select coalesce(nullif(btrim(v.nio_os), ''), nullif(btrim(v.nio_pedido), '')) as ped,
             regexp_replace(coalesce(v.cliente_cpf_cnpj, ''), '\D', '', 'g') as doc,
             v.id, coalesce(v.nio_os_em, v.nio_pedido_em, v.vendido_em, v.criado_em)::date as criada,
             v.status, v.instalacao_agendada_para, v.instalado_em,
             coalesce(btrim(v.nio_os), '') <> '' and v.nio_os_em > now() - interval '6 hours' as os_nova
        from public.vendas v
    ) x
    left join public.os_andamento a on a.parceiro_id = p_parceiro and a.pedido = x.ped
   where x.ped ~ '^\d{8}$' and length(x.doc) in (11, 14)
     and case p_tipo
           when 'hoje' then x.status in ('1_vendido', '2_aguardando_instalacao')
                            and (hoje in ((x.instalacao_agendada_para at time zone 'America/Sao_Paulo')::date, a.agendamento_data)
                                 -- 0558: OS recém-gravada e ainda sem o código SA — o vendedor pede na hora
                                 or (x.os_nova and nullif(btrim(a.numero_ba), '') is null))
           -- 0523: o que pode mudar nas próximas horas — instala hoje ou amanhã, data vencida, sem data, pendência ou exceção
           when 'proximas' then x.status in ('1_vendido', '2_aguardando_instalacao')
                            and (hoje in ((x.instalacao_agendada_para at time zone 'America/Sao_Paulo')::date, a.agendamento_data)
                                 or (x.os_nova and nullif(btrim(a.numero_ba), '') is null)   -- 0558
                                 or coalesce(a.agendamento_data, (x.instalacao_agendada_para at time zone 'America/Sao_Paulo')::date) is null
                                 or coalesce(a.agendamento_data, (x.instalacao_agendada_para at time zone 'America/Sao_Paulo')::date) <= hoje + 1
                                 or coalesce(a.excecao, false)
                                 or coalesce(a.estado, '') like 'pendencia%'
                                 or nullif(btrim(a.pendencia), '') is not null)
           when 'abertas' then x.status in ('1_vendido', '2_aguardando_instalacao')
           when 'instaladas' then x.status in ('3_instalado', '4_ativo_provisorio') and x.instalado_em > now() - interval '30 days'
           else false end
   order by x.instalacao_agendada_para nulls last, x.criada;
end;
$$;
revoke all on function public.os_fila(text, text) from public, anon, authenticated;
grant execute on function public.os_fila(text, text) to service_role;

commit;
