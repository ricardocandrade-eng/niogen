-- NIOGEN | supabase/migrations/0475_os_pedido_enviado_com_erros.sql | 03/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 03/12/2026: "hoje deu erro ao gravar duas OS, que ficaram com esse status: Pedido Enviado com Erros. O Niogen deu uma
-- mensagem para avisar o Ricardo pelo status desconhecido. Apurei com o Rogério e ele disse que esse erro costuma sair em 2 horas
-- ou caso contrário precisa acionar o TI da Nio para abrir um chamado." OS 12436137 (lida 02/12 22h39) e 12436621 (03/12 00h19).
--
-- O que muda:
--   1. config_os_estados ganha PRAZO: prazo_horas + acao_prazo (nada fixo no código — regra 15). Estado com prazo que dura mais
--      que isso, sem a Nio mudar o status, vira exceção (vez do time) com a acao_prazo.
--   2. "Pedido Enviado com Erros" (status da ordem) traduzido: OS aberta (agendada, se tem data), vez da Nio, SEM exceção nas
--      primeiras 2 h — a Nio costuma corrigir sozinha. Passou de 2 h → exceção: atualizar a OS e, se continuar, chamado no TI da Nio.
--   3. os_prazo_vencer(p_agora): roda a cada 5 min (pg_cron "os_prazo"). Conta o tempo pelo histórico os_leituras (desde a
--      primeira leitura deste status, depois da última leitura com outro status). Só OS de venda em andamento (1_vendido,
--      2_aguardando_instalacao), a mesma regra do os_registrar_leitura. A próxima leitura da Nio com outro status desfaz sozinha
--      (o os_registrar_leitura retraduz); a mesma leitura repetida não grava nada e a exceção fica.
--   As duas OS de hoje ficaram com o estado vazio (texto sem tradução). Não se mexe nelas aqui: o os_registrar_leitura relê
--   e retraduz leitura igual enquanto o texto estava sem tradução (0345, v_ainda) — o "⟳ Atualizar" ou a rotina resolvem.
--
-- Sistema fechado (regra 20): (1) a OS tem estado, vez e ação nas duas fases; (2) ninguém parado em silêncio: a espera da Nio tem
-- prazo (2 h) que vira exceção na Live com dono (o time); (3) quem muda o os_andamento é a função do banco, e a ação diz o motivo;
-- (4) a fonte do status continua a Nio (operador/OSAB); (5) conferência: não precisa de item novo — a OS vencida entra na Live como
-- as outras exceções de OS, e o texto sem tradução sai do item "textos da Nio sem tradução".
-- Regra 15: prazo e textos em config_os_estados (por parceiro). Tela Live: sem mudança de tela, só o texto da ação.
-- Desempenho (regra 19): sem impacto em tela; a rotina lê só as OS cujo status tem prazo (hoje, só este), a cada 5 min.

begin;

-- 1. Prazo na tradução ------------------------------------------------------------------------------------------------------------
alter table public.config_os_estados
  add column if not exists prazo_horas numeric check (prazo_horas is null or prazo_horas > 0),
  add column if not exists acao_prazo  text;
comment on column public.config_os_estados.prazo_horas is
  '0475: horas que a OS pode ficar neste status antes de virar exceção (vez do time, com acao_prazo). Nulo = sem prazo.';
comment on column public.config_os_estados.acao_prazo is '0475: a ação quando o prazo vence.';

-- 2. A tradução ---------------------------------------------------------------------------------------------------------------------
insert into public.config_os_estados (campo, texto, prefixo, estado, vez, acao, excecao, origem, observacao, prazo_horas, acao_prazo)
values ('status_ordem', 'Pedido Enviado com Erros', false, 'aberta', 'nio',
        'Pedido enviado com erro na Nio: em geral a Nio corrige sozinha em até 2 h → aguardar', false, 'admin',
        '0475: Rogério/Nio via Ricardo, 03/12/2026 — costuma sair em 2 h; senão, chamado no TI da Nio',
        2, 'Mais de 2 h em "Pedido Enviado com Erros" → clicar ⟳ Atualizar; se continuar, abrir chamado no TI da Nio com o nº da OS')
on conflict (parceiro_id, campo, texto_norm) do update
  set estado = excluded.estado, vez = excluded.vez, acao = excluded.acao, excecao = excluded.excecao, origem = 'admin',
      observacao = excluded.observacao, prazo_horas = excluded.prazo_horas, acao_prazo = excluded.acao_prazo;

-- 3. O prazo vence ------------------------------------------------------------------------------------------------------------------
create or replace function public.os_prazo_vencer(p_agora timestamptz default now())
returns int language plpgsql security definer set search_path = public as $$
declare
  r   record;
  n   int := 0;
begin
  for r in
    select a.parceiro_id, a.pedido, c.prazo_horas, c.acao_prazo, a.status_ordem
      from public.os_andamento a
      join public.vendas v on v.id = a.venda_id and v.status in ('1_vendido', '2_aguardando_instalacao')
      cross join lateral public._os_traduzir(a.parceiro_id, 'status_ordem', a.status_ordem) c
     where not a.excecao
       and a.status_ordem is not null
       and c.prazo_horas is not null
       and coalesce(
             (select min(l.referencia_em) from public.os_leituras l
               where l.parceiro_id = a.parceiro_id and l.pedido = a.pedido
                 and lower(btrim(l.status_ordem)) = lower(btrim(a.status_ordem))
                 and l.referencia_em > coalesce(
                       (select max(l2.referencia_em) from public.os_leituras l2
                         where l2.parceiro_id = a.parceiro_id and l2.pedido = a.pedido
                           and l2.status_ordem is not null
                           and lower(btrim(l2.status_ordem)) <> lower(btrim(a.status_ordem))), '-infinity'::timestamptz)),
             a.primeira_leitura_em) + make_interval(secs => (c.prazo_horas * 3600)::double precision) <= p_agora
  loop
    update public.os_andamento
       set excecao = true, excecao_desde = p_agora, vez = 'time',
           acao = coalesce(r.acao_prazo, 'Passou do prazo neste status da Nio → conferir a OS')
     where parceiro_id = r.parceiro_id and pedido = r.pedido and not excecao;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.os_prazo_vencer(timestamptz) from public, anon, authenticated;
grant execute on function public.os_prazo_vencer(timestamptz) to service_role;
comment on function public.os_prazo_vencer(timestamptz) is
  '0475: OS parada além do prazo_horas do status (config_os_estados) vira exceção do time com a acao_prazo. pg_cron "os_prazo", 5 min.';

-- 4. Agenda ---------------------------------------------------------------------------------------------------------------------------
do $agenda$
begin
  if not exists (select 1 from pg_namespace where nspname = 'cron') then
    raise notice '0475: sem pg_cron (cópia local) — agendamento pulado';
    return;
  end if;
  execute $x$select cron.unschedule('os_prazo') where exists (select 1 from cron.job where jobname = 'os_prazo')$x$;
  execute $x$select cron.schedule('os_prazo', '*/5 * * * *', $cron$select public.os_prazo_vencer();$cron$)$x$;
end $agenda$;

-- 5. Conferência final ----------------------------------------------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from public.config_os_estados
              where campo = 'status_ordem' and texto_norm = 'pedido enviado com erros'
                and (estado is distinct from 'aberta' or prazo_horas is distinct from 2::numeric)) then
    raise exception '0475: "Pedido Enviado com Erros" sem tradução ou sem prazo';
  end if;
end $$;

commit;
