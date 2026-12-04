-- NIOGEN | 0489_cartao_no_mesmo_dia.sql | 04/12/2026 — Claude Code / Opus 5.5 (pós-venda 3/4, caso L-946, P167)
-- Pedido do Ricardo (04/12): "clientes que são aprovados no cartão, a Mari precisa dar uma forçada para o cliente efetuar o pagamento
-- no mesmo dia do pedido. O cliente precisa fazer o cadastro do cartão antes da atribuição da visita do técnico da Nio." Matriz: "Ok".
-- Medido em 04/12: 8 vendas no cartão chegaram à biometria; a biometria sai minutos depois da OS, mas o cartão demorou 1h22, 4h46,
-- 17 h, 21 h e ~2,6 dias (só 2 no mesmo dia), e 3 das 8 nunca cadastraram (Saída). A demora está no cartão, não na biometria.
--
-- O que muda:
--   1. CARTAO2 (lembrete) sai 2 h depois do aviso (config_regras.cartao_lembrete_min = 120), dentro de 9h–21h — antes: 24 h ou véspera.
--   2. CARTAO3 (reforço, novo): às 19h do dia do lembrete, ou 2 h depois dele se o lembrete saiu depois das 17h; o que passar das 21h
--      vai para as 9h do dia seguinte (mari_proximo_horario). Texto curto em config_mari_textos.mari_cartao_reforco. Coluna nova
--      mari_conversas.cartao_reforco_em. Lembrete com mais de 36 h (vendas de antes desta migration) não ganha reforço: é do time.
--   3. Textos mais firmes (bo_cartao_link, mari_cartao_aviso, mari_cartao_lembrete): "cadastre hoje; sem o cadastro a Nio não confirma
--      o técnico e a instalação atrasa". Sem data prometida, sem cancelamento, e sem "me avisa quando fizer" — a palavra do cliente
--      não marca nada; quem tira do aguarda_cartao é a Consulta OS (OS fora de "Aguardando Pagamento").
--   4. O time é cobrado às 9h do dia seguinte à biometria aprovada (config_regras.cartao_time_hora = 9), e não mais com 48 h:
--      _cartao_prazo_time(bio) alimenta o 'agora' da v_jornada_base e o prazo_em/atrasado da v_leads no status aguarda_cartao.
--      Só o prazo muda; a tela é a mesma. A véspera e o dia da visita continuam como estão (regras da v_jornada_base).
--   5. CARTAO3 é aviso da venda como o CARTAO2: sai com a conversa na vez do time (0226/P161: aviso de pagamento, não conversa),
--      espera 2 h depois de fala de pessoa do time (0274), para com a OS em rascunho (0278) — listas atualizadas no avaliar, no
--      _mari_pode_falar_decide (guard 2g), na conferência 18 (0228) e no n8n (c06_guard.js, deploy_cadencia).
--   6. conferencia_itens: "Cartão sem cadastro desde ontem" — vendas no cartão com biometria aprovada ontem e ainda sem cadastro.
-- Regra 20: dono e prazo (cliente; 9h do dia seguinte → time) · estado só por função · fonte do pagamento = Consulta OS.

begin;

-- 1. valores
insert into public.config_regras (chave, valor, descricao) values
  ('cartao_lembrete_min', '120', 'Cartão (0489): minutos entre o aviso do cadastro do cartão e o lembrete CARTAO2 (dentro de 9h–21h)'),
  ('cartao_reforco_hora', '19', 'Cartão (0489): hora do reforço CARTAO3 no dia do lembrete'),
  ('cartao_reforco_tarde_hora', '17', 'Cartão (0489): lembrete que saiu a partir desta hora → o reforço sai cartao_reforco_apos_min depois dele'),
  ('cartao_reforco_apos_min', '120', 'Cartão (0489): minutos entre o lembrete da tarde e o reforço CARTAO3 (passou das 21h → 9h do dia seguinte)'),
  ('cartao_time_hora', '9', 'Cartão (0489): hora do dia seguinte à biometria aprovada em que a venda sem cadastro acende "agora" para o time')
on conflict (chave) do nothing;

-- 2. coluna do reforço
alter table public.mari_conversas add column if not exists cartao_reforco_em timestamptz;
comment on column public.mari_conversas.cartao_reforco_em is '0489: quando saiu o reforço do cadastro do cartão (CARTAO3)';

-- 3. textos
insert into public.config_mari_textos (chave, texto) values
('bo_cartao_link', $t$Como você escolheu pagar no cartão de crédito 💳, a Nio te manda um link, por WhatsApp e por e-mail, para cadastrar o cartão. É por ali, no ambiente da própria Nio, que você coloca os dados: por aqui a gente nunca pede esses números.

Fica tranquilo: nada é cobrado hoje. O cadastro só faz uma pré-reserva do valor da fatura. Faz o cadastro hoje, por favor: sem ele, a Nio não confirma o técnico e a instalação atrasa. Se travar em algum passo, me conta aqui que eu te ajudo 😊$t$),
('mari_cartao_aviso', $t${nome}, sua biometria foi aprovada! 🎉

Como você escolheu pagar no cartão de crédito, a Nio vai te mandar agora uma mensagem, por WhatsApp e por e-mail, com um link para cadastrar o cartão. É por ali, no ambiente da própria Nio, que você coloca os dados do cartão: por aqui a gente nunca pede esses números.

Faz o cadastro hoje, por favor: sem ele, a Nio não confirma o técnico para {dia}, {periodo}, e a instalação atrasa. Se não encontrar a mensagem, dá uma olhadinha no spam ou me chama que eu te ajudo 😊$t$),
('mari_cartao_lembrete', $t$Oi, {nome}! Conseguiu fazer o cadastro do cartão no link que a Nio te mandou? É bom fazer ainda hoje: sem o cadastro, a Nio não confirma o técnico e a instalação atrasa. Se não achou a mensagem (vale olhar o spam) ou se travou em algum passo, me conta que eu te ajudo 😊$t$),
('mari_cartao_reforco', $t${nome}, conseguiu fazer o cadastro do cartão? Se travou em algum passo, me conta que eu te ajudo 😊$t$)
on conflict (chave) do update set texto = excluded.texto, atualizado_em = now();

-- 4. o prazo do time: 9h do dia seguinte à biometria aprovada
create or replace function public._cartao_prazo_time(p_bio timestamptz)
returns timestamptz language sql stable set search_path to 'public' as $f$
  select case when p_bio is null then null else
    ((((p_bio at time zone 'America/Sao_Paulo')::date + 1)::timestamp
      + make_interval(hours => coalesce((select r.valor::int from public.config_regras r where r.chave = 'cartao_time_hora'), 9)))
     at time zone 'America/Sao_Paulo') end
$f$;
comment on function public._cartao_prazo_time(timestamptz) is
  '0489: venda no cartão sem cadastro — o time é cobrado às cartao_time_hora (9h) do dia seguinte à biometria aprovada';
grant execute on function public._cartao_prazo_time(timestamptz) to authenticated, service_role;

-- remendo conferido: o trecho velho existe uma vez só; a marca diz se já foi aplicado
create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> 1 then
    raise exception '0489: % mudou — o trecho "%" não foi achado uma vez só', p_fn, left(p_velho, 80);
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0489: o remendo não entrou em %', p_fn; end if;
end $r$;

-- 5. mari_cadencia_avaliar
-- 5a. CARTAO2 2 h depois do aviso
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure, '''cartao_lembrete_min''',
$v$          v_at := greatest(c.cartao_avisado_em + interval '2 hours',
                    least(public.mari_proximo_horario(c.cartao_avisado_em + interval '24 hours', c.cidade),
                          public.mari_proximo_horario((vis_dia::timestamp) at time zone 'America/Sao_Paulo', c.cidade)));$v$,
$v$          -- 0489 (pós-venda 3/4, L-946): o lembrete sai no mesmo dia, 2 h depois do aviso (dentro de 9h–21h)
          v_at := public.mari_proximo_horario(c.cartao_avisado_em
                    + make_interval(mins => coalesce((select r.valor::int from public.config_regras r where r.chave = 'cartao_lembrete_min'), 120)), c.cidade);$v$);
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure, '(2 h depois do aviso)',
  $v$'aguardando o lembrete do cartão (24 h ou a véspera da visita)'$v$,
  $v$'aguardando o lembrete do cartão (2 h depois do aviso)'$v$);
-- 5b. CARTAO3 no lugar do "continue"
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure, 'mari_cartao_reforco',
$v$        elsif v_venda.forma_pagamento = 'cartao' and not v_venda.cartao_ok then
          continue;   -- 0191: lembrete já saiu; esperando o cadastro do cartão (48 h → o time liga)$v$,
$v$        elsif v_venda.forma_pagamento = 'cartao' and not v_venda.cartao_ok and c.cartao_reforco_em is null
              and c.cartao_lembrete_em > p_agora - interval '36 hours' then
          -- 0489 (pós-venda 3/4, L-946): reforço no mesmo dia — às 19h do dia do lembrete, ou 2 h depois dele se saiu a partir das 17h;
          -- o que passar das 21h vai para as 9h do dia seguinte. Lembrete antigo (> 36 h) não ganha reforço: o time já foi cobrado.
          v_passo := 'CARTAO3';
          v_at := public.mari_proximo_horario(
                    case when extract(hour from c.cartao_lembrete_em at time zone 'America/Sao_Paulo')
                              >= coalesce((select r.valor::int from public.config_regras r where r.chave = 'cartao_reforco_tarde_hora'), 17)
                         then c.cartao_lembrete_em
                              + make_interval(mins => coalesce((select r.valor::int from public.config_regras r where r.chave = 'cartao_reforco_apos_min'), 120))
                         else ((((c.cartao_lembrete_em at time zone 'America/Sao_Paulo')::date)::timestamp
                               + make_interval(hours => coalesce((select r.valor::int from public.config_regras r where r.chave = 'cartao_reforco_hora'), 19)))
                               at time zone 'America/Sao_Paulo') end, c.cidade);
          v_params := jsonb_build_array(public.mari_cadencia_nome(c),
            semana[extract(isodow from v_dia)::int] || ', ' || to_char(v_dia, 'DD/MM'),
            case v_turno when 'tarde' then 'tarde, 13h às 17h' else 'manhã, 8h às 12h' end);
          select replace(t.texto, '{nome}', v_params ->> 0) into v_txt from public.config_mari_textos t where t.chave = 'mari_cartao_reforco';
          if v_janela then v_acao := 'texto'; v_tpl := null;
          else v_acao := 'template'; v_tpl := 'nio_cartao_cadastro'; v_cat := 'UTILITY'; end if;
          if p_agora < v_at then v_bloq := 'aguardando o reforço do cartão (19h, ou 2 h depois do lembrete da tarde)'; end if;
        elsif v_venda.forma_pagamento = 'cartao' and not v_venda.cartao_ok then
          continue;   -- 0191/0489: lembrete e reforço já saíram; esperando o cadastro (9h do dia seguinte à biometria → o time liga)$v$);
-- 5c. as listas dos avisos da venda
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure,
  $v$v_passo not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIOVOLTA')$v$,
  $v$v_passo not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'BIOVOLTA')$v$,
  $v$v_passo not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIOVOLTA')$v$);
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure,
  $v$v_passo in ('BIO1', 'BIOVOLTA', 'CARTAO2', 'CARTAO3', 'VESPERA')$v$,
  $v$v_passo in ('BIO1', 'BIOVOLTA', 'CARTAO2', 'VESPERA')$v$,
  $v$v_passo in ('BIO1', 'BIOVOLTA', 'CARTAO2', 'CARTAO3', 'VESPERA')$v$);
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure,
  $v$v_passo in ('BIO1', 'BIO3', 'BIOVOLTA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'INSTALACAO', 'VESPERA')$v$,
  $v$v_passo in ('BIO1', 'BIO3', 'BIOVOLTA', 'CARTAO', 'CARTAO2', 'INSTALACAO', 'VESPERA')$v$,
  $v$v_passo in ('BIO1', 'BIO3', 'BIOVOLTA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'INSTALACAO', 'VESPERA')$v$);
select pg_temp._remendar('public.mari_cadencia_avaliar(timestamp with time zone,uuid)'::regprocedure,
  $v$('RETORNO', 'BIO1', 'BIO3', 'BIOVOLTA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'INSTALACAO', 'VESPERA')$v$,
  $v$('RETORNO', 'BIO1', 'BIO3', 'BIOVOLTA', 'CARTAO', 'CARTAO2', 'INSTALACAO', 'VESPERA')$v$,
  $v$('RETORNO', 'BIO1', 'BIO3', 'BIOVOLTA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'INSTALACAO', 'VESPERA')$v$);

-- 6. mari_cadencia_registrar: o reforço grava cartao_reforco_em
select pg_temp._remendar('public.mari_cadencia_registrar(uuid,text,boolean,text,timestamp with time zone,text,text)'::regprocedure,
  'cartao_reforco_em = p_agora',
$v$  elsif p_passo = 'CARTAO2' then
    update public.mari_conversas set cartao_lembrete_em = p_agora where id = p_conversa;$v$,
$v$  elsif p_passo = 'CARTAO2' then
    update public.mari_conversas set cartao_lembrete_em = p_agora where id = p_conversa;
  elsif p_passo = 'CARTAO3' then   -- 0489
    update public.mari_conversas set cartao_reforco_em = p_agora where id = p_conversa;$v$);

-- 7. guard 2g: o reforço é aviso da venda (sai na vez do time, como o CARTAO2)
select pg_temp._remendar('public._mari_pode_falar_decide(text,text,text)'::regprocedure,
  $v$'CARTAO2', 'CARTAO3', 'BIO1'$v$,
  $v$in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'BIO1', 'BIOVOLTA');$v$,
  $v$in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIO1', 'BIOVOLTA');   -- 0489: CARTAO3$v$);

-- 8. conferência: o reforço é aviso da venda na 18 (0228) + item novo "Cartão sem cadastro desde ontem"
select pg_temp._remendar('public.conferencia_itens(text)'::regprocedure,
  $v$'CARTAO2', 'CARTAO3', 'BIO1'$v$,
  $v$not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'BIO1', 'BIOVOLTA')$v$,
  $v$not in ('INSTALACAO', 'VESPERA', 'CARTAO', 'CARTAO2', 'CARTAO3', 'BIO1', 'BIOVOLTA')$v$);
do $$
declare d text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  marca text := $m$'codigo', 'cartao_sem_cadastro'$m$;
  bloco text := $b$
  -- 0489 — cartão: vendas no cartão com a biometria aprovada ONTEM e ainda sem o cadastro (a Consulta OS não saiu de "Aguardando
  -- Pagamento"). A Mari cobrou no mesmo dia (2 h e 19h); às 9h de hoje a venda acendeu "agora" para o time ligar.
  select count(*), string_agg(coalesce(nullif(btrim(v.cliente_nome), ''), 'Venda') || coalesce(' (OS ' || v.nio_pedido || ')', ''), ', ')
    into n, ex
    from public.vendas v
   where v.forma_pagamento = 'cartao' and v.biometria_status = 'validada'
     and v.status in ('0_qualificado', '1_vendido', '2_aguardando_instalacao')
     and (v.biometria_validada_em at time zone 'America/Sao_Paulo')::date = (now() at time zone 'America/Sao_Paulo')::date - 1
     and not exists (select 1 from public.os_andamento oa
                      where oa.venda_id = v.id and oa.estado is not null and oa.estado <> 'aguardando_pagamento'
                        and oa.mudou_em > v.biometria_validada_em);
  it := it || jsonb_build_object('codigo', 'cartao_sem_cadastro', 'nome', 'Cartão sem cadastro desde ontem',
    'nivel', case when n = 0 then 'ok' else 'atencao' end, 'n', n,
    'texto', case when n = 0 then 'nenhuma venda no cartão com biometria aprovada ontem e ainda sem o cadastro'
                  else format('%s venda(s) no cartão com biometria aprovada ontem e sem o cadastro: %s', n, left(ex, 160)) end,
    'fazer', case when n = 0 then null else 'Ligar hoje para cada uma (Live: "Cartão sem cadastro"): sem o cadastro no link da Nio o técnico não é confirmado.' end);

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0489: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', bloco);
  execute d;
  if position(marca in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0489: o item "Cartão sem cadastro desde ontem" não entrou na conferencia_itens';
  end if;
end $$;

-- 9. v_jornada_base: o "agora" do cartão sem cadastro às 9h do dia seguinte à biometria (antes: 48 h)
do $m$
declare
  v_def  text := pg_get_viewdef('public.v_jornada_base'::regclass, true);
  v_opt  text := (select array_to_string(reloptions, ', ') from pg_class where oid = 'public.v_jornada_base'::regclass);
  v_alvo text := $a$vd.biometria_validada_em < (now() - '48:00:00'::interval) THEN jsonb_build_array('agora', ('Cartão sem cadastro há '$a$;
  v_novo text := $a$now() >= _cartao_prazo_time(vd.biometria_validada_em) THEN jsonb_build_array('agora', ('Cartão sem cadastro há '$a$;
begin
  if position('_cartao_prazo_time(vd.biometria_validada_em)' in v_def) > 0 then return; end if;   -- já aplicada
  if (length(v_def) - length(replace(v_def, v_alvo, ''))) / length(v_alvo) <> 1 then
    raise exception '0489: v_jornada_base não tem exatamente um prazo de 48 h do cartão';
  end if;
  execute 'create or replace view public.v_jornada_base' || coalesce(' with (' || v_opt || ')', '') || ' as ' || replace(v_def, v_alvo, v_novo);
end $m$;

-- 10. v_leads: prazo_em e atrasado do aguarda_cartao pelo mesmo relógio
do $m$
declare
  v_def  text := pg_get_viewdef('public.v_leads'::regclass);
  v_opt  text := (select array_to_string(reloptions, ', ') from pg_class where oid = 'public.v_leads'::regclass);
  v_soma text := $a$(s.base_em + make_interval(mins => ((cs.prazo_horas * (60)::numeric))::integer))$a$;
  v_a1   text := $a$WHEN ((s.base_em IS NOT NULL) AND (cs.prazo_horas IS NOT NULL)) THEN $a$ || v_soma;
  v_n1   text := $a$WHEN ((s.status = 'aguarda_cartao'::text) AND (s.base_em IS NOT NULL)) THEN _cartao_prazo_time(s.base_em) $a$ || v_a1;
  v_a2   text := $a$(cs.prazo_horas IS NOT NULL) AND ($a$ || v_soma || $a$ < now())$a$;
  v_n2   text := $a$(cs.prazo_horas IS NOT NULL) AND (CASE WHEN (s.status = 'aguarda_cartao'::text) THEN _cartao_prazo_time(s.base_em) ELSE $a$ || v_soma || $a$ END < now())$a$;
begin
  if position('_cartao_prazo_time(s.base_em)' in v_def) > 0 then return; end if;   -- já aplicada
  if (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1
     or (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 then
    raise exception '0489: v_leads não tem exatamente um prazo_em e um atrasado pelo prazo_horas';
  end if;
  execute 'create or replace view public.v_leads' || coalesce(' with (' || v_opt || ')', '') || ' as ' || replace(replace(v_def, v_a1, v_n1), v_a2, v_n2);
end $m$;

-- 11. texto de ajuda do status (prazo_horas fica como referência; o relógio do aguarda_cartao é o _cartao_prazo_time)
update public.config_lead set ajuda = 'Biometria aprovada e pagamento no cartão: a Nio mandou o link para o cliente cadastrar o cartão. A Nio agenda a visita mesmo assim, mas SEM o cadastro NÃO instala. A Mari cobra o cadastro no mesmo dia (na hora, 2 h depois e às 19h); se às 9h do dia seguinte não cadastrou, a venda acende para você ligar. Véspera sem cartão = fale com o cliente; dia da visita sem cartão = ligue já. "Já cadastrei" do cliente não tira daqui: sai sozinho quando a Consulta OS deixa de mostrar "Aguardando Pagamento".'
 where codigo = 'aguarda_cartao' and tipo = 'status';

notify pgrst, 'reload schema';

commit;
