-- NIOGEN | 0491_lembrete_boleto_d2.sql | 04/12/2026 — Claude Code / Opus 5.5 (pós-venda 4/4, P167)
-- Prompt: docs/Prompt_mari_pos_venda_4_lembrete_boleto_041226_1128.md (Drive). Pedido do Ricardo (04/12): "preparar a Mari tbem
-- para enviar lembretes de pagamentos antes do vencimento". Matriz aprovada: só boleto, só D−2, sem D0/D+5 (não sabemos quem pagou).
--
-- O que muda:
--   1. _fatura_vencimento(venda, n): vencimento da fatura n. Fonte 1 = a Nio (nio_faturas_abertas.dt_vencimento, FPD/SPD/TPD);
--      fonte 2 = o cálculo (1ª = instalado_em + 25 dias; as seguintes no mesmo dia do mês, dias 29–31 → último dia do mês;
--      a 1ª da Nio, quando existe, ancora as seguintes). Conferido em 04/12 nas 7 linhas da Nio: 6 iguais, 1 com o cálculo
--      1 dia ANTES (instalada 30/11 12h25, a Nio gerou a fatura em 01/12) — erro para o lado seguro (lembrete D−3).
--   2. _pag_lembrete_alvo(venda, já_lembrada, agora, cidade): a próxima fatura do boleto ainda não lembrada e ainda não vencida,
--      com o horário do D−2 (config_regras.pagamento_lembrete_hora = 10; dia sem toque → o dia permitido anterior; 9h–21h).
--      Só venda instalada (3_instalado, 4_ativo_provisorio, 5_comissao_firme) com forma_pagamento = 'boleto'; até a fatura
--      config_regras.pagamento_lembrete_ate_fatura (12).
--   3. Passo PAG_D2 na cadência (mari_cadencia_avaliar): aviso da venda (só Saída e Não contatar barram, como o CARTAO/BIO1),
--      uma vez por fatura (tabela pagamento_lembretes, única por venda e NÚMERO da fatura — o número não muda se o vencimento
--      for recalculado; tabela própria e não colunas em mari_conversas: o plano da v_jornada_base está no limite do X154),
--      só antes do dia do vencimento. Na janela de 24 h, o texto livre mari_lembrete_boleto; fora dela, o template UTILITY
--      nio_lembrete_boleto (nasce PENDING: até a Meta aprovar, a cadência barra com "template não aprovado").
--      Chave config_regras.pagamento_lembrete NASCE DESLIGADA: desligada, a cadência fica exatamente como antes.
--      Espera 2 h depois de fala do time (0274), não conta como toque de venda (0110), não para por provável bloqueio (0385).
--   4. mari_cadencia_registrar: PAG_D2 grava a linha em pagamento_lembretes (não mexe no cadencia_passo da escada).
--   5. Guard 2g (_mari_pode_falar_decide), conferência 18 (0228) e n8n (c06_guard.js): PAG_D2 é aviso da venda.
--   6. pagamento_lembretes_previstos(dias): a prévia — quem recebe, qual fatura, vencimento (Nio ou calculado), quando e o texto.
--   7. conferencia_itens: "Lembrete do boleto (D−2)" — hoje: previstos × enviados × com erro.
-- A resposta do cliente ao lembrete cai no pós-venda da 0486 (assunto fatura: os 3 caminhos da 2ª via). Nada novo aqui.
-- Regra 20: dono e prazo (Mari, D−2) · estado só por função (registrar) · uma fonte por fato (Nio > cálculo, marcado) ·
-- conta diária (conferência). NÃO liga a chave, não manda D0/D+5, não cita valor, não lembra cartão nem débito.

begin;

-- 1. valores
insert into public.config_regras (chave, valor, descricao) values
  ('pagamento_lembrete', 'false', 'Boleto (0491): lembrete D−2 do vencimento (PAG_D2). NASCE DESLIGADO — ligar só com o template nio_lembrete_boleto aprovado e a prévia conferida (Ricardo)'),
  ('pagamento_lembrete_hora', '10', 'Boleto (0491): hora do lembrete no D−2 do vencimento'),
  ('pagamento_lembrete_ate_fatura', '12', 'Boleto (0491): até qual fatura (nº) a Mari lembra')
on conflict (chave) do nothing;

-- 2. registro do lembrete (uma vez por fatura: única por venda e número)
create table if not exists public.pagamento_lembretes (
  id          bigserial primary key,
  venda_id    uuid not null references public.vendas(id) on delete cascade,
  conversa_id uuid references public.mari_conversas(id) on delete set null,
  fatura      int not null,
  vencimento  date,
  fonte       text,            -- nio | calculado
  enviado_em  timestamptz not null default now(),
  unique (venda_id, fatura)
);
comment on table public.pagamento_lembretes is '0491: lembretes D−2 do boleto (PAG_D2) que saíram — um por venda e fatura';
alter table public.pagamento_lembretes enable row level security;
drop policy if exists pagamento_lembretes_le on public.pagamento_lembretes;
create policy pagamento_lembretes_le on public.pagamento_lembretes for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));

-- 3. textos e template
insert into public.config_mari_textos (chave, texto) values
('mari_lembrete_boleto', $t$Oi, {nome}! É a Mari, da Nio 👋 Passando para lembrar que a fatura da sua internet Nio vence em {vencimento}.

Você pode pagar ou tirar a 2ª via de 3 jeitos:
• pelo App Nio;
• pelo WhatsApp da Nio, (21) 3605-1000;
• pelo site https://negociacao.niointernet.com.br/negociar/

Se já pagou, pode desconsiderar. Se travar em algum passo, me chama aqui que eu te ajudo 😊$t$)
on conflict (chave) do update set texto = excluded.texto, atualizado_em = now();

insert into public.config_templates_waba (nome, categoria, corpo, botoes, rodape, meta_id, status, uso) values
  ('nio_lembrete_boleto', 'UTILITY',
   E'Oi, {{1}}! É a Mari, da Nio 👋 Passando para lembrar que a fatura da sua internet Nio vence em {{2}}.\n\nVocê pode pagar ou tirar a 2ª via de 3 jeitos:\n• pelo App Nio;\n• pelo WhatsApp da Nio, (21) 3605-1000;\n• pelo site https://negociacao.niointernet.com.br/negociar/\n\nSe já pagou, pode desconsiderar. Se travar em algum passo, me chama aqui que eu te ajudo 😊',
   '[]', null, null, 'PENDING', 'PAG_D2 — lembrete do boleto (0491)')
on conflict (nome) do nothing;

-- 4. vencimento da fatura n
create or replace function public._fatura_vencimento(p_venda uuid, p_n int, p_so_calculo boolean default false)
returns date language plpgsql stable set search_path to 'public' as $f$
declare v_nio date; v_base date; v_dia int; v_mes date;
begin
  if p_venda is null or p_n is null or p_n < 1 then return null; end if;
  if not p_so_calculo then
    if p_n <= 3 then   -- a aba FPD SPD TPD do Dashboard só tem as 3 primeiras
      select f.dt_vencimento into v_nio from public.nio_faturas_abertas f
       where f.venda_id = p_venda and f.indicador = (array['FPD', 'SPD', 'TPD'])[p_n] and f.dt_vencimento is not null
       order by f.lido_em desc limit 1;
      if v_nio is not null then return v_nio; end if;
    end if;
    select f.dt_vencimento into v_base from public.nio_faturas_abertas f   -- a 1ª da Nio ancora as seguintes
     where f.venda_id = p_venda and f.indicador = 'FPD' and f.dt_vencimento is not null
     order by f.lido_em desc limit 1;
  end if;
  if v_base is null then
    select (v.instalado_em at time zone 'America/Sao_Paulo')::date + 25 into v_base from public.vendas v where v.id = p_venda;
  end if;
  if v_base is null or p_n = 1 then return v_base; end if;
  v_dia := extract(day from v_base)::int;
  v_mes := (date_trunc('month', v_base) + make_interval(months => p_n - 1))::date;
  if v_dia >= 29 then return (v_mes + interval '1 month' - interval '1 day')::date; end if;
  return v_mes + (v_dia - 1);
end $f$;
comment on function public._fatura_vencimento(uuid, int, boolean) is
  '0491: vencimento da fatura n — a da Nio (nio_faturas_abertas) quando existe; senão instalado_em + 25 dias e o mesmo dia nos meses seguintes (29–31 → último dia)';

-- 5. a próxima fatura do boleto a lembrar (e quando)
create or replace function public._pag_lembrete_alvo(p_venda uuid, p_ja int, p_agora timestamptz default now(), p_cidade text default null)
returns table (n int, vencimento date, d2_em timestamptz)
language plpgsql stable set search_path to 'public' as $f$
declare
  v_hoje date := (p_agora at time zone 'America/Sao_Paulo')::date;
  v_ate  int := coalesce((select (r.valor #>> '{}')::int from public.config_regras r where r.chave = 'pagamento_lembrete_ate_fatura'), 12);
  v_hora int := coalesce((select (r.valor #>> '{}')::int from public.config_regras r where r.chave = 'pagamento_lembrete_hora'), 10);
  v_venc date; d date; i int;
begin
  if not exists (select 1 from public.vendas v where v.id = p_venda and v.forma_pagamento = 'boleto' and v.instalado_em is not null
                   and v.status in ('3_instalado', '4_ativo_provisorio', '5_comissao_firme')) then
    return;
  end if;
  for i in 1..v_ate loop
    continue when p_ja is not null and i <= p_ja;   -- já lembrada
    v_venc := public._fatura_vencimento(p_venda, i);
    exit when v_venc is null;
    continue when v_venc <= v_hoje;                  -- só ANTES do vencimento (sem D0)
    d := v_venc - 2;
    while not public.mari_dia_toque(d, p_cidade) loop d := d - 1; end loop;
    n := i; vencimento := v_venc;
    d2_em := public.mari_proximo_horario((d::timestamp + make_interval(hours => v_hora)) at time zone 'America/Sao_Paulo', p_cidade);
    return next;
    return;
  end loop;
end $f$;
comment on function public._pag_lembrete_alvo(uuid, int, timestamptz, text) is
  '0491: próxima fatura do boleto (venda instalada) ainda não lembrada e não vencida, com o horário do lembrete D−2';

-- remendo conferido: o trecho velho existe uma vez só; a marca diz se já foi aplicado
create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> 1 then
    raise exception '0491: % mudou — o trecho "%" não foi achado uma vez só', p_fn, left(p_velho, 80);
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0491: o remendo não entrou em %', p_fn; end if;
end $r$;

-- 6. mari_cadencia_avaliar
-- 6a. variáveis
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure, 'v_pag_venc date',
  $v$  v_volta  timestamptz;   -- 0196$v$,
  $v$  v_pag    boolean;   -- 0491: lembrete D−2 do boleto chegou a hora (PAG_D2)
  v_pag_n  int; v_pag_venc date; v_pag_at timestamptz;
  v_volta  timestamptz;   -- 0196$v$);
-- 6b. o lembrete do boleto é aviso da venda: limpa as paradas (só Não contatar e telefone de teste ficam) e entra no ramo da venda
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure, '_pag_lembrete_alvo(c.venda_id',
$v$    if (v_inst or v_bio) and not coalesce(c.nao_contatar, false) and not (c.canal = 'whatsapp' and c.telefone like '5500000000%') then
      v_bloq := null;
    end if;
    if c.status = 'handoff_realizado' or v_inst or v_bio then$v$,
$v$    -- 0491 (pós-venda 4/4): lembrete D−2 do boleto — aviso da venda (regra de ouro 6). Chave desligada → nada muda aqui.
    v_pag := false; v_pag_n := null; v_pag_venc := null; v_pag_at := null;
    if c.venda_id is not null
       and coalesce((select (r.valor #>> '{}')::boolean from public.config_regras r where r.chave = 'pagamento_lembrete'), false) then
      select a.n, a.vencimento, a.d2_em into v_pag_n, v_pag_venc, v_pag_at
        from public._pag_lembrete_alvo(c.venda_id, (select max(pl.fatura) from public.pagamento_lembretes pl where pl.venda_id = c.venda_id),
                                       p_agora, c.cidade) a;   -- uma vez por fatura (por venda, mesmo com 2 conversas)
      v_pag := v_pag_at is not null and p_agora >= v_pag_at;
    end if;
    if (v_inst or v_bio or v_pag) and not coalesce(c.nao_contatar, false) and not (c.canal = 'whatsapp' and c.telefone like '5500000000%') then
      v_bloq := null;
    end if;
    if c.status = 'handoff_realizado' or v_inst or v_bio or v_pag then$v$);
-- 6c. o passo PAG_D2 no lugar do "continue" do ramo da venda
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure, 'mari_lembrete_boleto',
$v$      else
        continue;   -- nada a fazer nesta conversa em handoff$v$,
$v$      elsif v_pag then
        -- 0491 (pós-venda 4/4): o boleto vence em 2 dias → a Mari lembra (10h; dia sem toque → o dia permitido anterior).
        -- Sem valor (não temos). Uma vez por fatura. A resposta do cliente cai no pós-venda (0486, assunto fatura).
        v_passo := 'PAG_D2'; v_at := v_pag_at;
        v_params := jsonb_build_array(public.mari_cadencia_nome(c), to_char(v_pag_venc, 'DD/MM'));
        if v_janela then
          select replace(replace(t.texto, '{nome}', v_params ->> 0), '{vencimento}', v_params ->> 1)
            into v_txt from public.config_mari_textos t where t.chave = 'mari_lembrete_boleto';
          v_acao := 'texto'; v_tpl := null;
        else
          v_acao := 'template'; v_tpl := 'nio_lembrete_boleto'; v_cat := 'UTILITY';
          v_txt := public.mari_render_template(v_tpl, v_params);
        end if;
      else
        continue;   -- nada a fazer nesta conversa em handoff$v$);
-- 6d. as listas dos avisos da venda
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure,
  $v$v_passo not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIOVOLTA', 'PAG_D2')$v$,
  $v$v_passo not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIOVOLTA')$v$,
  $v$v_passo not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIOVOLTA', 'PAG_D2')$v$);
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure,
  $v$v_passo in ('BIO1', 'BIOVOLTA', 'CARTAO2', 'CARTAO3', 'VESPERA', 'PAG_D2')$v$,
  $v$v_passo in ('BIO1', 'BIOVOLTA', 'CARTAO2', 'CARTAO3', 'VESPERA')$v$,
  $v$v_passo in ('BIO1', 'BIOVOLTA', 'CARTAO2', 'CARTAO3', 'VESPERA', 'PAG_D2')$v$);
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure,
  $v$('RETORNO', 'BIO1', 'BIO3', 'BIOVOLTA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'INSTALACAO', 'VESPERA', 'PAG_D2')$v$,
  $v$('RETORNO', 'BIO1', 'BIO3', 'BIOVOLTA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'INSTALACAO', 'VESPERA')$v$,
  $v$('RETORNO', 'BIO1', 'BIO3', 'BIOVOLTA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'INSTALACAO', 'VESPERA', 'PAG_D2')$v$);

-- 7. mari_cadencia_registrar: PAG_D2 grava a fatura lembrada
select pg_temp._remendar('public.mari_cadencia_registrar(uuid,text,boolean,text,timestamp with time zone,text,text)'::regprocedure,
  'public.pagamento_lembretes (venda_id',
$v$  elsif p_passo = 'CARTAO3' then   -- 0489
    update public.mari_conversas set cartao_reforco_em = p_agora where id = p_conversa;$v$,
$v$  elsif p_passo = 'CARTAO3' then   -- 0489
    update public.mari_conversas set cartao_reforco_em = p_agora where id = p_conversa;
  elsif p_passo = 'PAG_D2' then   -- 0491: uma vez por fatura (venda + número; o vencimento e a fonte ficam de registro)
    insert into public.pagamento_lembretes (venda_id, conversa_id, fatura, vencimento, fonte, enviado_em)
    select c.venda_id, c.id, a.n, a.vencimento,
           case when a.n <= 3 and exists (select 1 from public.nio_faturas_abertas f where f.venda_id = c.venda_id
                                             and f.indicador = (array['FPD', 'SPD', 'TPD'])[a.n] and f.dt_vencimento = a.vencimento)
                then 'nio' else 'calculado' end, p_agora
      from public._pag_lembrete_alvo(c.venda_id, (select max(pl.fatura) from public.pagamento_lembretes pl where pl.venda_id = c.venda_id),
                                     p_agora, c.cidade) a
     where c.venda_id is not null
    on conflict (venda_id, fatura) do nothing;$v$);

-- 8. guard 2g: o lembrete do boleto é aviso da venda (sai na vez do time)
select pg_temp._remendar('public._mari_pode_falar_decide(text,text,text)'::regprocedure,
  $v$'BIOVOLTA', 'PAG_D2')$v$,
  $v$in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIO1', 'BIOVOLTA');   -- 0489: CARTAO3$v$,
  $v$in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIO1', 'BIOVOLTA', 'PAG_D2');   -- 0489: CARTAO3 · 0491: PAG_D2$v$);

-- 9. a prévia: quem recebe, qual fatura, quando e o texto
create or replace function public.pagamento_lembretes_previstos(p_dias int default 30, p_agora timestamptz default now())
returns table (venda_id uuid, conversa_id uuid, cliente text, cidade text, fatura int, vencimento date, fonte text,
               vencimento_calculado date, lembrete_em timestamptz, chave_ligada boolean, texto text)
language plpgsql stable security definer set search_path to 'public' as $f$
begin
  if not public._os_pode_gravar() then
    raise exception 'Só admin ou backoffice.' using errcode = '42501';
  end if;
  return query
  select v.id, c.id, v.cliente_nome, c.cidade, a.n, a.vencimento,
         case when a.n <= 3 and exists (select 1 from public.nio_faturas_abertas f where f.venda_id = v.id
                                          and f.indicador = (array['FPD', 'SPD', 'TPD'])[a.n] and f.dt_vencimento is not null)
              then 'nio' else 'calculado' end,
         public._fatura_vencimento(v.id, a.n, true), a.d2_em,
         coalesce((select (r.valor #>> '{}')::boolean from public.config_regras r where r.chave = 'pagamento_lembrete'), false),
         (select replace(replace(t.texto, '{nome}', public.mari_cadencia_nome(c)), '{vencimento}', to_char(a.vencimento, 'DD/MM'))
            from public.config_mari_textos t where t.chave = 'mari_lembrete_boleto')
    from public.vendas v
    join public.mari_conversas c on c.id = (select mc.id from public.mari_conversas mc where mc.venda_id = v.id and mc.canal = 'whatsapp'
                                              order by mc.updated_at desc nulls last limit 1)
    cross join lateral public._pag_lembrete_alvo(v.id, (select max(pl.fatura) from public.pagamento_lembretes pl where pl.venda_id = v.id),
                                                 p_agora, c.cidade) a
   where v.forma_pagamento = 'boleto' and not coalesce(c.nao_contatar, false)
     and (a.d2_em at time zone 'America/Sao_Paulo')::date <= (p_agora at time zone 'America/Sao_Paulo')::date + greatest(coalesce(p_dias, 30), 0)
   order by a.d2_em;
end $f$;
comment on function public.pagamento_lembretes_previstos(int, timestamptz) is
  '0491: prévia do lembrete D−2 do boleto — próxima fatura de cada venda no boleto, vencimento (Nio ou calculado), quando sai e o texto';
revoke all on function public.pagamento_lembretes_previstos(int, timestamptz) from public, anon;
grant execute on function public.pagamento_lembretes_previstos(int, timestamptz) to authenticated, service_role;

-- 10. conferência: PAG_D2 é aviso da venda na 18 (0228) + item "Lembrete do boleto (D−2)"
select pg_temp._remendar('public.conferencia_itens(text)'::regprocedure,
  $v$'CARTAO3', 'BIO1', 'BIOVOLTA', 'PAG_D2')$v$,
  $v$not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIO1', 'BIOVOLTA')$v$,
  $v$not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIO1', 'BIOVOLTA', 'PAG_D2')$v$);
do $$
declare d text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  marca text := $m$'codigo', 'pagamento_lembrete'$m$;
  bloco text := $b$
  -- 0491 — lembrete D−2 do boleto: hoje, previstos × enviados × com erro (previstos = enviados + os que já deviam ter saído)
  select count(*)::int into n from public.contatos_cliente cc
   where cc.toque = 'PAG_D2' and cc.direcao = 'saida'
     and (cc.em at time zone 'America/Sao_Paulo')::date = (now() at time zone 'America/Sao_Paulo')::date;
  select count(*)::int into n2 from public.mari_erros e
   where e.mensagem like 'envio da cadência falhou (PAG_D2)%'
     and (e.created_at at time zone 'America/Sao_Paulo')::date = (now() at time zone 'America/Sao_Paulo')::date;
  select count(*)::int into v_tot from public.pagamento_lembretes_previstos(0) p where p.lembrete_em <= now();
  select count(*)::int into v_soma from public.pagamento_lembretes_previstos(7) p;
  if not coalesce((select (r.valor #>> '{}')::boolean from public.config_regras r where r.chave = 'pagamento_lembrete'), false) then
    it := it || jsonb_build_object('codigo', 'pagamento_lembrete', 'nome', 'Lembrete do boleto (D−2)', 'nivel', 'ok', 'n', 0,
      'texto', format('desligado (config_regras.pagamento_lembrete) · %s lembrete(s) previsto(s) nos próximos 7 dias — prévia: pagamento_lembretes_previstos()', v_soma),
      'fazer', null);
  else
    it := it || jsonb_build_object('codigo', 'pagamento_lembrete', 'nome', 'Lembrete do boleto (D−2)',
      'nivel', case when n2 > 0 then 'atencao'
                    when v_tot > 0 and extract(hour from now() at time zone 'America/Sao_Paulo') >= 18 then 'atencao' else 'ok' end,
      'n', n2 + case when extract(hour from now() at time zone 'America/Sao_Paulo') >= 18 then v_tot else 0 end,
      'texto', format('hoje: %s previsto(s) · %s enviado(s) · %s com erro · %s ainda por sair', n + v_tot, n, n2, v_tot),
      'fazer', case when n2 > 0 or (v_tot > 0 and extract(hour from now() at time zone 'America/Sao_Paulo') >= 18)
                    then 'Ver o motivo na cadência (mari_cadencia_avaliar, passo PAG_D2): template aprovado? conversa com "não contatar"? Se não sair até 21h, o cliente fica sem o lembrete desta fatura.' end);
  end if;

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0491: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', bloco);
  execute d;
  if position(marca in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0491: o item "Lembrete do boleto (D−2)" não entrou na conferencia_itens';
  end if;
end $$;

grant select on public.pagamento_lembretes to authenticated;
grant all on public.pagamento_lembretes to service_role;
grant execute on function public._fatura_vencimento(uuid, int, boolean) to authenticated, service_role;
grant execute on function public._pag_lembrete_alvo(uuid, int, timestamptz, text) to authenticated, service_role;

notify pgrst, 'reload schema';

commit;
