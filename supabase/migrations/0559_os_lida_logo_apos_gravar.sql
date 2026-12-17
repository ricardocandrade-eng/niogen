-- NIOGEN | supabase/migrations/0559_os_lida_logo_apos_gravar.sql | 17/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 17/12: "tem como esse número aparecer logo em seguida a gravação da OS?" (o código SA, 0558).
-- O n8n os_leitura já pergunta ao banco, de minuto em minuto (24 h), se há varredura pedida. O que muda: sem varredura pedida,
-- os_varredura_proxima procura OS gravada há menos de 6 h e nunca lida; havendo, responde tipo 'novas' e o robô lê só essas
-- (faixa nova da os_fila). Até 4 tentativas por OS, de 3 em 3 min; depois segue na volta de 15 min (0558). OS lida sai na hora.
-- Tabela os_busca_nova: uma linha por OS, só as tentativas (parceiro_id, regra 15); some sozinha depois de 2 dias.
-- Regra 20: nenhum estado de lead; a Nio segue a fonte; quem cobra OS sem leitura é a volta geral ('os_rotina' na conferência).
-- Regra 19: por minuto, uma consulta curta em vendas (poucas centenas de linhas); só grava quando há OS nova. Regra 5: mesma leitura, mesma
-- lista branca, crédito e viabilidade na frente. Cenário: X278.
begin;

create table if not exists public.os_busca_nova (
  parceiro_id text not null default 'dharma',
  pedido      text not null,
  tentativas  int not null default 1,
  ultima_em   timestamptz not null default now(),
  primary key (parceiro_id, pedido)
);
comment on table public.os_busca_nova is 'OS recém-gravada que o robô foi buscar na Nio logo em seguida: quantas vezes tentou e quando. Só a os_varredura_proxima grava. 0559.';
alter table public.os_busca_nova enable row level security;   -- sem política: ninguém logado lê ou grava
revoke all on public.os_busca_nova from anon, authenticated;

-- Corpo da versão no ar (0558) + a faixa 'novas'.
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
           -- 0559: gravada agora e nunca lida — só as que a os_varredura_proxima acabou de escolher (no máximo 4 tentativas)
           when 'novas' then x.status in ('1_vendido', '2_aguardando_instalacao') and x.os_nova and a.pedido is null
                            and exists (select 1 from public.os_busca_nova b where b.parceiro_id = p_parceiro and b.pedido = x.ped
                                           and b.ultima_em > now() - interval '2 minutes')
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

-- Corpo da versão no ar (0173) + a busca das OS novas quando não há varredura pedida.
create or replace function public.os_varredura_proxima(p_parceiro text default 'dharma')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_id bigint;
  n    int;
begin
  if not public._os_pode_gravar() then raise exception 'Só a rotina do operador.' using errcode = '42501'; end if;
  select id into v_id from public.os_varreduras
   where parceiro_id = p_parceiro and estado = 'pedida' and pedida_em > now() - interval '20 minutes'
   order by pedida_em limit 1 for update skip locked;
  if v_id is not null then
    update public.os_varreduras set estado = 'rodando', iniciada_em = now() where id = v_id;
    return jsonb_build_object('id', v_id);
  end if;
  insert into public.os_busca_nova as b (parceiro_id, pedido)
  select distinct p_parceiro, btrim(v.nio_os)
    from public.vendas v
   where v.nio_os_em > now() - interval '6 hours' and btrim(v.nio_os) ~ '^\d{8}$'
     and v.status in ('1_vendido', '2_aguardando_instalacao')
     and length(regexp_replace(coalesce(v.cliente_cpf_cnpj, ''), '\D', '', 'g')) in (11, 14)
     and not exists (select 1 from public.os_andamento a where a.parceiro_id = p_parceiro and a.pedido = btrim(v.nio_os))
  on conflict (parceiro_id, pedido) do update set tentativas = b.tentativas + 1, ultima_em = now()
   where b.tentativas < 4 and b.ultima_em < now() - interval '3 minutes';
  get diagnostics n = row_count;
  if n = 0 then return jsonb_build_object('id', null); end if;
  delete from public.os_busca_nova where ultima_em < now() - interval '2 days';
  return jsonb_build_object('id', null, 'tipo', 'novas', 'n', n);
end;
$$;
revoke all on function public.os_varredura_proxima(text) from public, anon, authenticated;
grant execute on function public.os_varredura_proxima(text) to service_role;

commit;
