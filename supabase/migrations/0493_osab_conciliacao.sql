-- NIOGEN | supabase/migrations/0493_osab_conciliacao.sql | 04/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 04/12 (L-1004 e L-1012 com as OS trocadas entre si): "se houver divergência precisa corrigir o Niogen" · "Ou se as
-- vendas estivessem no Niogen e viesse na Osab? Alertaria?" · "A Osab precisa ser vista como extrato e funcionar como uma
-- conciliação" → "Sim, pode montar".
--
-- Antes: o OSAB já fazia valer a situação, a pendência, a venda válida, o instalado/ativado/cancelado e (pela leitura, 0345) a
-- agenda. NÃO comparava a forma de pagamento nem o dia da venda, e não avisava venda que falta de um lado ou do outro — o pedido
-- sem venda só aparecia como número no resumo da importação.
--
-- O que muda (a cada OSAB aplicado, manual ou do robô):
--   1. Corrige sozinho (a Nio vence): a FORMA DE PAGAMENTO da venda viva (1 a 4). Evento osab_corrigiu {campo, de, para}.
--      Exceção: crédito "só cartão" e a Nio mostra outra forma → não troca, vira divergência (alguém confere no portal).
--   2. Divergência que pede gente (tabela osab_conciliacao, uma linha por tipo e pedido; some sozinha quando o OSAB seguinte
--      já não mostra a diferença; "Ciente" esconde enquanto ela durar):
--        sem_venda    — pedido vivo na Nio (não cancelado) sem venda no NIOGEN (caso 12457189, JF, 03/12);
--        fora_da_osab — venda 1/2 com pedido, vendida dentro da janela do arquivo e há mais de config_regras.osab_fora_dias
--                       (2) dias, que a Nio não mostra;
--        data_venda   — o dia da venda no NIOGEN difere do dia de abertura do pedido na Nio. NÃO corrige sozinho: a Nio vira o
--                       dia por volta das 21h (L-656: vendida 02/12 22h37, aberta 03/12). Por isso só avisa quando a Nio é
--                       ANTERIOR (L-248, L-1012) ou passa de 1 dia depois;
--        pagamento    — crédito "só cartão" e a Nio com outra forma (o item 1 não troca).
--   3. Resumo da importação ganha "conciliacao" {batem, corrigidas, divergencias, abertas[]} (Configurações › Importações).
--   4. conferencia_itens: item "Conciliação OSAB" (atenção com divergência aberta e sem Ciente).
-- O que NÃO dá para conciliar pelo OSAB: o CNPJ (o arquivo não traz) — OS trocada entre clientes só aparece pelos sintomas
-- (agenda, forma, dia). Plano/velocidade e vendedor ficam para depois (o NIOGEN não guarda a matrícula da Nio do vendedor).
-- Regra 20: (1) sem situação de lead nova — a divergência é registro com dono (time) e prazo (o próximo OSAB); (2) nada parado: cada
-- linha some quando a Nio e o NIOGEN batem, ou com o Ciente (autor e hora); (3) a venda só muda pela aplicação do OSAB, com evento;
-- (4) fonte única: o OSAB (Nio); (5) conferência: o item novo na conferencia_itens. Regra 15: parceiro_id na tabela nova, limite em
-- config_regras. Cenário X213.
begin;

insert into public.config_regras (chave, valor, descricao) values
  ('osab_fora_dias', '2', 'Conciliação OSAB (0493): venda vendida há mais destes dias que a Nio não mostra no OSAB vira divergência')
on conflict (chave) do nothing;

-- ── forma de pagamento da Nio → a do NIOGEN ──
create or replace function public._osab_forma(p_meio text) returns text language sql immutable as $$
  select case when p_meio ilike '%boleto%' then 'boleto'
              when p_meio ilike '%cart%' then 'cartao'
              when p_meio ilike '%d_bito%' or p_meio ilike '%conta%' then 'dacc' end
$$;
comment on function public._osab_forma(text) is '0493: meio_pagamento do OSAB (Boleto Digital, Cartão de Crédito, Débito…) → boleto | cartao | dacc';

-- ── as divergências ──
create table if not exists public.osab_conciliacao (
  id             bigserial primary key,
  parceiro_id    text not null default 'dharma',
  tipo           text not null check (tipo in ('sem_venda', 'fora_da_osab', 'data_venda', 'pagamento')),
  pedido         text not null,
  venda_id       uuid references public.vendas(id) on delete set null,
  texto          text not null,
  nio            jsonb,
  niogen         jsonb,
  importacao_id  uuid,
  aberta_em      timestamptz not null default now(),
  visto_em       timestamptz not null default now(),
  resolvida_em   timestamptz,
  ciente_em      timestamptz,
  ciente_por     uuid,
  unique (parceiro_id, tipo, pedido)
);
comment on table public.osab_conciliacao is
  '0493: conciliação OSAB × NIOGEN — divergência que pede gente (uma por tipo e pedido); some quando o OSAB seguinte bate (resolvida_em) ou com o Ciente';
alter table public.osab_conciliacao enable row level security;
drop policy if exists osab_conciliacao_le on public.osab_conciliacao;
create policy osab_conciliacao_le on public.osab_conciliacao for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
grant select on public.osab_conciliacao to authenticated;
grant all on public.osab_conciliacao to service_role;
grant usage, select on sequence public.osab_conciliacao_id_seq to service_role;

create or replace function public._osab_conciliar(p_importacao_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare
  v_ini  date;
  v_ref  date;
  v_dias int := coalesce((select (valor #>> '{}')::int from public.config_regras where chave = 'osab_fora_dias'), 2);
  n_bate int;
  n_div  int;
  ab     jsonb;
begin
  select min((o.data_abertura at time zone 'America/Sao_Paulo')::date), coalesce(max(o.dt_ref), (now() at time zone 'America/Sao_Paulo')::date)
    into v_ini, v_ref
    from public.nio_osab o where o.importacao_id = p_importacao_id;

  create temp table if not exists _osab_div (tipo text, pedido text, venda_id uuid, texto text, nio jsonb, niogen jsonb) on commit drop;
  truncate _osab_div;

  insert into _osab_div
  -- pedido vivo na Nio sem venda no NIOGEN
  select 'sem_venda', o.pedido, null::uuid,
         format('Pedido %s na Nio (%s · aberto em %s · %s · %s) sem venda no NIOGEN — lançar a venda (Leads › Nova venda) ou marcar Ciente se não é nossa',
                o.pedido, coalesce(o.situacao, 'sem situação'), coalesce(to_char(o.data_abertura at time zone 'America/Sao_Paulo', 'DD/MM'), '?'),
                coalesce(initcap(o.localidade), '?'), coalesce(o.meio_pagamento, '?')),
         jsonb_strip_nulls(jsonb_build_object('situacao', o.situacao, 'abertura', (o.data_abertura at time zone 'America/Sao_Paulo')::date,
           'localidade', o.localidade, 'pagamento', o.meio_pagamento, 'matricula', o.matricula_vendedor, 'agenda', o.data_agendamento,
           'janela', o.faixa_agendamento)),
         null::jsonb
    from public.nio_osab o
   where o.importacao_id = p_importacao_id and not public.osab_cancelada(o.situacao)
     and not exists (select 1 from public.vendas v where v.nio_pedido = o.pedido)
  union all
  -- venda viva no NIOGEN que a Nio não mostra
  select 'fora_da_osab', btrim(v.nio_pedido), v.id,
         format('L-%s vendida em %s (pedido %s) e a Nio não mostra o pedido no OSAB de %s — conferir o nº no portal',
                v.lead_numero, to_char(v.vendido_em at time zone 'America/Sao_Paulo', 'DD/MM'), btrim(v.nio_pedido), to_char(v_ref, 'DD/MM')),
         null::jsonb,
         jsonb_build_object('status', v.status, 'vendido', (v.vendido_em at time zone 'America/Sao_Paulo')::date)
    from public.vendas v
   where v.status in ('1_vendido', '2_aguardando_instalacao') and coalesce(btrim(v.nio_pedido), '') <> ''
     and v_ini is not null and v.vendido_em is not null
     and (v.vendido_em at time zone 'America/Sao_Paulo')::date between v_ini and v_ref - v_dias
     and not exists (select 1 from public.nio_osab o where o.importacao_id = p_importacao_id and o.pedido = btrim(v.nio_pedido))
  union all
  -- dia da venda ≠ dia de abertura na Nio (a Nio anterior, ou mais de 1 dia depois)
  select 'data_venda', o.pedido, v.id,
         format('L-%s conta como vendida em %s e o pedido %s foi aberto na Nio em %s — se a Nio está certa, corrija o dia da venda no portal (ficha)',
                v.lead_numero, to_char(v.vendido_em at time zone 'America/Sao_Paulo', 'DD/MM'), o.pedido,
                to_char(o.data_abertura at time zone 'America/Sao_Paulo', 'DD/MM')),
         jsonb_build_object('abertura', (o.data_abertura at time zone 'America/Sao_Paulo')::date),
         jsonb_build_object('vendido', (v.vendido_em at time zone 'America/Sao_Paulo')::date)
    from public.nio_osab o
    join public.vendas v on v.nio_pedido = o.pedido
   where o.importacao_id = p_importacao_id and o.data_abertura is not null and v.vendido_em is not null and v.status <> 'saida'
     and ((o.data_abertura at time zone 'America/Sao_Paulo')::date < (v.vendido_em at time zone 'America/Sao_Paulo')::date
          or (o.data_abertura at time zone 'America/Sao_Paulo')::date > (v.vendido_em at time zone 'America/Sao_Paulo')::date + 1)
  union all
  -- crédito só no cartão e a Nio com outra forma
  select 'pagamento', o.pedido, v.id,
         format('L-%s: o crédito foi aprovado só no cartão e a Nio mostra %s no pedido %s — conferir no portal',
                v.lead_numero, o.meio_pagamento, o.pedido),
         jsonb_build_object('pagamento', o.meio_pagamento),
         jsonb_build_object('forma', v.forma_pagamento, 'credito', v.credito_resultado)
    from public.nio_osab o
    join public.vendas v on v.nio_pedido = o.pedido
   where o.importacao_id = p_importacao_id and v.credito_resultado = 'so_cartao'
     and public._osab_forma(o.meio_pagamento) is not null and public._osab_forma(o.meio_pagamento) <> 'cartao'
     and v.status in ('1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio');

  -- grava: a que continua atualiza (e reabre a que tinha resolvido, sem o Ciente antigo); a nova entra
  insert into public.osab_conciliacao as c (tipo, pedido, venda_id, texto, nio, niogen, importacao_id)
  select d.tipo, d.pedido, d.venda_id, d.texto, d.nio, d.niogen, p_importacao_id from _osab_div d
  on conflict (parceiro_id, tipo, pedido) do update set
    venda_id = excluded.venda_id, texto = excluded.texto, nio = excluded.nio, niogen = excluded.niogen,
    importacao_id = excluded.importacao_id, visto_em = now(),
    aberta_em = case when c.resolvida_em is not null then now() else c.aberta_em end,
    ciente_em = case when c.resolvida_em is not null then null else c.ciente_em end,
    ciente_por = case when c.resolvida_em is not null then null else c.ciente_por end,
    resolvida_em = null;
  -- a que o OSAB de agora não mostra mais: resolvida
  update public.osab_conciliacao c set resolvida_em = now()
   where c.resolvida_em is null and not exists (select 1 from _osab_div d where d.tipo = c.tipo and d.pedido = c.pedido);

  select count(*)::int into n_bate
    from public.nio_osab o join public.vendas v on v.nio_pedido = o.pedido
   where o.importacao_id = p_importacao_id and not exists (select 1 from _osab_div d where d.venda_id = v.id);
  select count(*)::int, coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'tipo', c.tipo, 'pedido', c.pedido, 'venda_id', c.venda_id,
                                    'texto', c.texto, 'ciente', c.ciente_em is not null) order by c.tipo, c.pedido), '[]'::jsonb)
    into n_div, ab
    from public.osab_conciliacao c where c.resolvida_em is null;
  return jsonb_build_object('batem', n_bate, 'divergencias', (select count(*)::int from public.osab_conciliacao c where c.resolvida_em is null and c.ciente_em is null),
                            'abertas', ab);
end $f$;
comment on function public._osab_conciliar(uuid) is '0493: concilia o OSAB aplicado com o NIOGEN (osab_conciliacao) — chamada pela aplicar_osab';
revoke all on function public._osab_conciliar(uuid) from public, anon, authenticated;
grant execute on function public._osab_conciliar(uuid) to service_role;

-- ── Ciente ──
create or replace function public.osab_conciliacao_ciente(p_id bigint)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare c public.osab_conciliacao;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice marca Ciente na conciliação.' using errcode = '42501';
  end if;
  update public.osab_conciliacao set ciente_em = now(), ciente_por = auth.uid()
   where id = p_id and resolvida_em is null and ciente_em is null returning * into c;
  if c.id is null then return jsonb_build_object('ok', true, 'resumo', 'nada a marcar (já resolvida ou já ciente)'); end if;
  if c.venda_id is not null then
    insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
    values (c.venda_id, 'osab_conciliacao_ciente', jsonb_build_object('tipo', c.tipo, 'pedido', c.pedido, 'texto', c.texto), auth.uid());
  end if;
  return jsonb_build_object('ok', true, 'resumo', '✓ ciente · ' || c.tipo || ' · pedido ' || c.pedido);
end $f$;
comment on function public.osab_conciliacao_ciente(bigint) is '0493: botão Ciente da conciliação OSAB — esconde a divergência enquanto ela durar (autor e hora)';
revoke all on function public.osab_conciliacao_ciente(bigint) from public, anon;
grant execute on function public.osab_conciliacao_ciente(bigint) to authenticated, service_role;

-- ── aplicar_osab: forma de pagamento da Nio + conciliação no resumo ──
create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> 1 then
    raise exception '0493: % mudou — o trecho "%" não foi achado uma vez só', p_fn, left(p_velho, 80);
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0493: o remendo não entrou em %', p_fn; end if;
end $r$;

select pg_temp._remendar('public.aplicar_osab(uuid)'::regprocedure, 'n_forma     int',
$v$  v_resumo    jsonb;
$v$,
$v$  v_resumo    jsonb;
  v_forma     text;   -- 0493: conciliação
  v_fant      text;
  n_forma     int := 0;
  l_forma     jsonb := '[]'::jsonb;
  v_conc      jsonb;
$v$);

select pg_temp._remendar('public.aplicar_osab(uuid)'::regprocedure, '0493 (conciliação',
$v$      nio_osab_em              = now()
    where id = r.venda_id;
$v$,
$v$      nio_osab_em              = now()
    where id = r.venda_id;

    -- 0493 (conciliação, Ricardo 04/12: "A Osab precisa ser vista como extrato"): a forma de pagamento da Nio vence a do NIOGEN
    -- na venda viva. Crédito "só cartão" com a Nio ≠ cartão não troca: vira divergência (_osab_conciliar).
    v_forma := public._osab_forma(r.meio_pagamento);
    if v_forma is not null and r.v_status in ('1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio') then
      select x.forma_pagamento into v_fant from public.vendas x
       where x.id = r.venda_id and not (coalesce(x.credito_resultado, '') = 'so_cartao' and v_forma <> 'cartao');
      if found and v_fant is distinct from v_forma then
        update public.vendas set forma_pagamento = v_forma where id = r.venda_id;
        insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
        values (r.venda_id, 'osab_corrigiu', jsonb_build_object('campo', 'forma_pagamento', 'de', v_fant, 'para', v_forma,
                'pedido', r.pedido, 'importacao_id', p_importacao_id), auth.uid());
        n_forma := n_forma + 1;
        l_forma := l_forma || jsonb_build_object('pedido', r.pedido, 'venda_id', r.venda_id, 'campo', 'forma_pagamento', 'de', v_fant, 'para', v_forma);
      end if;
    end if;
$v$);

select pg_temp._remendar('public.aplicar_osab(uuid)'::regprocedure, '_osab_conciliar(p_importacao_id)',
$v$  v_resumo := coalesce(imp.resumo, '{}'::jsonb) || jsonb_build_object(
$v$,
$v$  -- 0493: conciliação OSAB × NIOGEN (o que bate, o que o OSAB corrigiu, o que pede gente)
  v_conc := public._osab_conciliar(p_importacao_id) || jsonb_build_object('corrigidas', n_forma, 'corrigidas_lista', l_forma);

  v_resumo := coalesce(imp.resumo, '{}'::jsonb) || jsonb_build_object(
$v$);

select pg_temp._remendar('public.aplicar_osab(uuid)'::regprocedure, $m$'conciliacao', v_conc$m$,
$v$'sem_venda_pedidos', sem);$v$,
$v$'sem_venda_pedidos', sem, 'conciliacao', v_conc);$v$);

-- ── conferência diária: item "Conciliação OSAB" ──
do $$
declare d text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  marca text := $m$'codigo', 'osab_conciliacao'$m$;
  bloco text := $b$
  -- 0493 — conciliação OSAB × NIOGEN: divergência aberta e sem Ciente (pedido sem venda, venda fora da OSAB, dia, pagamento)
  select count(*)::int into n from public.osab_conciliacao c where c.resolvida_em is null and c.ciente_em is null;
  it := it || jsonb_build_object('codigo', 'osab_conciliacao', 'nome', 'Conciliação OSAB',
    'nivel', case when n > 0 then 'atencao' else 'ok' end, 'n', n,
    'texto', case when n = 0 then 'o último OSAB bate com o NIOGEN (nada aberto)'
                  else (select string_agg(x.texto, ' · ') from (select c.texto from public.osab_conciliacao c
                         where c.resolvida_em is null and c.ciente_em is null order by c.aberta_em limit 5) x)
                       || case when n > 5 then format(' · e mais %s', n - 5) else '' end end,
    'fazer', case when n > 0 then 'Configurações › Importações › último OSAB: corrigir no NIOGEN (a Nio é a fonte) ou marcar Ciente. Some sozinho quando o OSAB seguinte bater.' end);

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0493: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', bloco);
  execute d;
  if position(marca in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0493: o item "Conciliação OSAB" não entrou na conferencia_itens';
  end if;
end $$;

-- conferência da própria migration
do $$
begin
  if position('_osab_conciliar(p_importacao_id)' in pg_get_functiondef('public.aplicar_osab(uuid)'::regprocedure)) = 0
     or position('osab_corrigiu' in pg_get_functiondef('public.aplicar_osab(uuid)'::regprocedure)) = 0 then
    raise exception '0493: aplicar_osab sem a conciliação';
  end if;
end $$;

notify pgrst, 'reload schema';

commit;
