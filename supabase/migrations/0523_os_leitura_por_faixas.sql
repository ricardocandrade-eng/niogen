-- NIOGEN | supabase/migrations/0523_os_leitura_por_faixas.sql | 11/12/2026 — Claude Code (Fable 5.2)
-- Ricardo, 11/12 (tela Instalações): "Precisamos definir uma periodicidade das instalações serem atualizadas automaticamente,
-- sem que eu precise ficar atualizando a todo momento" e "dá um gargalo quando eu clico para Atualizar tudo" → "Sim, por faixas" [P200].
--
-- O que foi medido antes (11/12): a rotina os_leitura já lia as OS de HOJE a cada 15 min, mas todas as abertas só às 8h, 13h e
-- 18h; a coluna "Lido na Nio" mostra quando a OS MUDOU (leitura igual não grava nada — 0168, regra 19), então a tela parecia
-- parada com a OS lida havia 10 minutos; e a varredura pedida pelo botão terminava sem ler quando o robô estava numa consulta de
-- viabilidade ou crédito (0 de 11 em 03/12, 1 de 8 em 05/12) e ainda travava o botão por 15 min.
--
-- O que muda aqui (o n8n os_leitura e a tela mudam no mesmo passo — n8n/deploy_os_leitura.py e docs/operacoes.html):
--   1. os_fila ganha a faixa 'proximas': OS aberta que instala hoje ou amanhã, com a data vencida, sem data, ou com pendência /
--      exceção. As faixas ficam uma dentro da outra: hoje ⊂ proximas ⊂ abertas. O n8n lê: hoje a cada 15 min · proximas a cada
--      30 min · abertas de hora em hora (7h30 e 8h–20h) · instaladas às 7h, como já era.
--   2. os_rotina (tabela nova, uma linha por parceiro × faixa): quando terminou a última volta de cada faixa e quando foi a última
--      volta COMPLETA (o portal respondeu por todas as OS da fila). UMA gravação por volta — nunca por OS (regra 19; lição da
--      0161: o "lido há" vem de um carimbo por rodada, não de regravar cada linha). Quem grava é os_varredura_fechar, que o n8n
--      já chama no fim de toda volta (agendada ou pedida).
--   3. os_varredura_estado devolve 'rotina' (a tela mostra "Conferido na Nio: as de hoje às…, todas às…") e a trava do
--      intervalo passa a contar só a varredura que LEU alguma OS: a que terminou sem ler nada (robô ocupado) não segura o botão.
--   4. conferencia_itens ganha 'os_rotina' (regra 20.5): há OS aberta e nenhuma volta completa de todas há mais de 14 h.
--
-- As cinco regras (regra 20): 1 — não cria estado de lead. 2 — rotina parada vira alerta: o topo da tela fica âmbar depois de
-- os_rotina_atraso_min (120) em horário de rotina e o item da conferência acusa no dia seguinte. 3 — só funções do banco gravam
-- (os_varredura_fechar); a tela não grava nada. 4 — a fonte da OS continua a Nio (operador e OSAB); aqui só se anota QUANDO se
-- leu. 5 — item 'os_rotina' na conferência. Regra 15: parceiro_id na tabela nova; prazos em config_regras.
-- Desempenho: os_varredura_estado ganha uma leitura numa tabela de até 4 linhas; os_fila só muda o filtro. Medido na cópia (ver
-- o registro da semana). Cenário: X245.

begin;

-- ───────────────────────── 1. a tabela: uma linha por faixa ─────────────────────────
create table if not exists public.os_rotina (
  parceiro_id  text not null default 'dharma',
  tipo         text not null check (tipo in ('hoje', 'proximas', 'abertas', 'instaladas')),
  volta_em     timestamptz not null default now(),   -- fim da última volta desta faixa (completa ou não)
  na_fila      int,
  lidas        int,
  ocupado      int,                                  -- OS que o robô recusou (ocupado ou limite por hora) depois das tentativas
  erros        int,
  completa_em  timestamptz,                          -- fim da última volta em que o portal respondeu por TODAS as OS da fila
  primary key (parceiro_id, tipo)
);
comment on table public.os_rotina is 'Leitura automática das OS (n8n os_leitura): a última volta e a última volta completa de cada faixa. Uma gravação por volta, feita por os_varredura_fechar. 0523.';

alter table public.os_rotina enable row level security;
drop policy if exists os_rotina_ler on public.os_rotina;
create policy os_rotina_ler on public.os_rotina for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
revoke all on public.os_rotina from anon, authenticated;
grant select on public.os_rotina to authenticated;

insert into public.config_regras (chave, valor, descricao) values
  ('os_rotina_atraso_min', '120'::jsonb,
   'Instalações › leitura automática das OS: minutos sem uma volta completa de todas as OS abertas, das 8h às 21h, para o aviso do topo da tela ficar âmbar (a volta é de hora em hora). 0523.')
on conflict (chave) do nothing;

-- ───────────────────────── 2. os_fila: a faixa 'proximas' ─────────────────────────
-- Corpo da versão no ar (0168) + a faixa nova. hoje ⊂ proximas ⊂ abertas.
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
             v.status, v.instalacao_agendada_para, v.instalado_em
        from public.vendas v
    ) x
    left join public.os_andamento a on a.parceiro_id = p_parceiro and a.pedido = x.ped
   where x.ped ~ '^\d{8}$' and length(x.doc) in (11, 14)
     and case p_tipo
           when 'hoje' then x.status in ('1_vendido', '2_aguardando_instalacao')
                            and hoje in ((x.instalacao_agendada_para at time zone 'America/Sao_Paulo')::date, a.agendamento_data)
           -- 0523: o que pode mudar nas próximas horas — instala hoje ou amanhã, data vencida, sem data, pendência ou exceção
           when 'proximas' then x.status in ('1_vendido', '2_aguardando_instalacao')
                            and (hoje in ((x.instalacao_agendada_para at time zone 'America/Sao_Paulo')::date, a.agendamento_data)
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

-- ───────────────────────── 3. fim da volta: anota a faixa (uma gravação por volta) ─────────────────────────
-- Corpo da versão no ar (0173) + o carimbo da rotina. p_id nulo = volta agendada: antes não fazia nada, agora anota a faixa.
create or replace function public.os_varredura_fechar(p_id bigint, p_resumo jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v       public.os_varreduras%rowtype;
  v_tipo  text := p_resumo ->> 'tipo';
  v_parc  text := coalesce(nullif(p_resumo ->> 'parceiro', ''), 'dharma');
  v_ocup  int  := coalesce((p_resumo ->> 'ocupado')::int, 0) + coalesce((p_resumo ->> 'limite')::int, 0);
  v_comp  boolean;
begin
  if not public._os_pode_gravar() then raise exception 'Só a rotina do operador.' using errcode = '42501'; end if;
  if p_id is not null then
    select * into v from public.os_varreduras where id = p_id for update;
    if not found then return jsonb_build_object('ok', false); end if;
    v_parc := v.parceiro_id;
  end if;
  -- 0523: completa = o portal respondeu por todas as OS da fila (nenhuma recusada, com erro ou deixada de fora pelo teto da volta)
  v_comp := v_ocup = 0 and coalesce((p_resumo ->> 'erros')::int, 0) = 0 and coalesce((p_resumo ->> 'fora')::int, 0) = 0
            and not coalesce((p_resumo ->> 'falha')::boolean, false);
  if v_tipo in ('hoje', 'proximas', 'abertas', 'instaladas') then
    insert into public.os_rotina as r (parceiro_id, tipo, volta_em, na_fila, lidas, ocupado, erros, completa_em)
    values (v_parc, v_tipo, now(), (p_resumo ->> 'na_fila')::int, (p_resumo ->> 'lidas')::int, v_ocup, (p_resumo ->> 'erros')::int,
            case when v_comp then now() end)
    on conflict (parceiro_id, tipo) do update
      set volta_em = excluded.volta_em, na_fila = excluded.na_fila, lidas = excluded.lidas, ocupado = excluded.ocupado,
          erros = excluded.erros, completa_em = coalesce(excluded.completa_em, r.completa_em);
  end if;
  if p_id is null then return jsonb_build_object('ok', true, 'varredura', false, 'completa', v_comp); end if;
  update public.os_varreduras set
    estado = case when coalesce((p_resumo ->> 'falha')::boolean, false) then 'falhou' else 'terminada' end,
    terminada_em = now(),
    na_fila = (p_resumo ->> 'na_fila')::int, lidas = (p_resumo ->> 'lidas')::int, erros = (p_resumo ->> 'erros')::int,
    mudaram = (select count(distinct l.pedido) from public.os_leituras l
                where l.parceiro_id = v.parceiro_id and l.origem = 'operador' and l.lido_em >= coalesce(v.iniciada_em, v.pedida_em)),
    resumo = p_resumo
  where id = p_id;
  return jsonb_build_object('ok', true, 'varredura', true, 'completa', v_comp);
end;
$$;
revoke all on function public.os_varredura_fechar(bigint, jsonb) from public, anon, authenticated;
grant execute on function public.os_varredura_fechar(bigint, jsonb) to service_role;

-- ───────────────────────── 4. estado do botão + o carimbo da rotina ─────────────────────────
-- Corpo da versão no ar (0173) + (a) a trava do intervalo conta só a varredura que está na fila/rodando ou que LEU alguma OS;
-- (b) 'rotina': quando cada faixa foi conferida por inteiro (a faixa maior confere as menores) e a última volta que não completou.
create or replace function public.os_varredura_estado(p_parceiro text default 'dharma')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_int  int := greatest(coalesce((select (valor #>> '{}')::int from public.config_regras where chave = 'os_varredura_intervalo_min'), 15), 1);
  v_atr  int := greatest(coalesce((select (valor #>> '{}')::int from public.config_regras where chave = 'os_rotina_atraso_min'), 120), 15);
  a      public.os_varreduras%rowtype;     -- em andamento
  u      public.os_varreduras%rowtype;     -- a última que terminou (ou falhou)
  v_n    int := public._os_abertas_n();
  v_lib  timestamptz;
  v_hoje timestamptz; v_prox timestamptz; v_todas timestamptz;
  i      public.os_rotina%rowtype;         -- a última volta que NÃO completou (se for a mais recente da faixa dela)
  v_hora int := extract(hour from now() at time zone 'America/Sao_Paulo')::int;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    return jsonb_build_object('pode', false, 'motivo', 'perfil');
  end if;
  select * into a from public.os_varreduras
   where parceiro_id = p_parceiro and estado in ('pedida', 'rodando') and pedida_em > now() - interval '20 minutes'
   order by pedida_em desc limit 1;
  select * into u from public.os_varreduras
   where parceiro_id = p_parceiro and estado in ('terminada', 'falhou')
   order by coalesce(terminada_em, pedida_em) desc limit 1;
  -- 0523: varredura que terminou sem ler nenhuma OS (robô ocupado) ou que falhou não segura o botão
  v_lib := (select max(pedida_em) from public.os_varreduras
             where parceiro_id = p_parceiro and (estado in ('pedida', 'rodando') or coalesce(lidas, 0) > 0)) + make_interval(mins => v_int);
  select max(completa_em), max(completa_em) filter (where tipo in ('proximas', 'abertas')), max(completa_em) filter (where tipo = 'abertas')
    into v_hoje, v_prox, v_todas
    from public.os_rotina where parceiro_id = p_parceiro and tipo in ('hoje', 'proximas', 'abertas');
  select * into i from public.os_rotina
   where parceiro_id = p_parceiro and tipo in ('hoje', 'proximas', 'abertas') and (completa_em is null or completa_em < volta_em)
   order by volta_em desc limit 1;
  -- a faixa maior já conferiu depois dessa volta incompleta: não há o que avisar
  if i.tipo is not null and i.volta_em <= coalesce(case i.tipo when 'hoje' then v_hoje when 'proximas' then v_prox else v_todas end, '-infinity') then
    i := null;
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'pode', a.id is null and v_n > 0 and (v_lib is null or v_lib <= now()),
    'motivo', case when a.id is not null then 'em_andamento' when v_n = 0 then 'sem_os' when v_lib > now() then 'intervalo' end,
    'abertas', v_n, 'intervalo_min', v_int,
    'libera_em', case when a.id is null and v_lib > now() then v_lib end,
    'andamento', case when a.id is not null then jsonb_build_object('id', a.id, 'estado', a.estado, 'pedida_em', a.pedida_em, 'iniciada_em', a.iniciada_em,
                        'por', (select split_part(nome, ' ', 1) from public.usuarios where id = a.pedida_por)) end,
    'ultima', case when u.id is not null then jsonb_build_object('id', u.id, 'estado', u.estado, 'terminada_em', coalesce(u.terminada_em, u.pedida_em),
                     'na_fila', u.na_fila, 'lidas', u.lidas, 'erros', u.erros, 'mudaram', u.mudaram,
                     'por', (select split_part(nome, ' ', 1) from public.usuarios where id = u.pedida_por)) end,
    'rotina', jsonb_build_object('hoje', v_hoje, 'proximas', v_prox, 'abertas', v_todas,
                'atrasada', v_n > 0 and v_hora between 8 and 20 and (v_todas is null or v_todas < now() - make_interval(mins => v_atr)),
                'incompleta', case when i.tipo is not null then jsonb_build_object('tipo', i.tipo, 'volta_em', i.volta_em, 'na_fila', i.na_fila,
                                'lidas', i.lidas, 'ocupado', i.ocupado, 'erros', i.erros) end)));
end;
$$;
revoke all on function public.os_varredura_estado(text) from public, anon;
grant execute on function public.os_varredura_estado(text) to authenticated;

-- ───────────────────────── 5. conferência diária (regra 20.5) ─────────────────────────
do $$
declare d text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  marca text := $m$'codigo', 'os_rotina'$m$;
  bloco text := $b$
  -- 0523 — Instalações: a rotina os_leitura lê todas as OS abertas de hora em hora (7h30 e 8h–20h). Às 7h10 a última volta
  -- completa é a das 20h da véspera (11 h); mais de 14 h sem volta completa, com OS aberta, é rotina parada.
  select case when not exists (select 1 from public.vendas v where v.status in ('1_vendido', '2_aguardando_instalacao')
                                  and coalesce(nullif(btrim(v.nio_os), ''), nullif(btrim(v.nio_pedido), '')) ~ '^[0-9]{8}$') then 0
              else coalesce((extract(epoch from now() - (select max(r.completa_em) from public.os_rotina r
                                                          where r.parceiro_id = 'dharma' and r.tipo = 'abertas')) / 3600)::int, 99999) end into n;
  it := it || jsonb_build_object('codigo', 'os_rotina', 'nome', 'Instalações: leitura automática das OS',
    'nivel', case when n > 14 then 'atencao' else 'ok' end, 'n', case when n > 14 then 1 else 0 end,
    'texto', case when n >= 99999 then 'a rotina ainda não completou nenhuma volta de todas as OS abertas'
                  when n > 14 then format('a rotina não lê todas as OS abertas há %s h (deveria ler de hora em hora, até as 20h)', n)
                  else 'todas as OS abertas foram lidas na Nio nas últimas horas' end,
    'fazer', case when n > 14 then 'Instalações › Atualizar todas na Nio. Se não ler, ver o pulso do Operador de OS (n8n os_leitura) e a saúde do robô do portal.' end);

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0523: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', bloco);
  execute d;
  if position(marca in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0523: o item da rotina das OS não entrou na conferencia_itens';
  end if;
end $$;

commit;
