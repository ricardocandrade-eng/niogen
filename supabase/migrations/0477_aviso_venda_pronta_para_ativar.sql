-- NIOGEN | supabase/migrations/0477_aviso_venda_pronta_para_ativar.sql | 03/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 03/12: "Sempre que tem uma venda qualificada pronta para ativar (e que vão parar na extensão), eu preciso que o Niogen
-- notifique que há venda para ativar e que fique sobre todas as telas" → "pronta é quando temos todos os dados do cliente para
-- fazer o pedido" · prazos 15 min (amarelo) e 30 min (vermelho, avisa o Ricardo) · "Todos" · "Sim, na Live também" · "Tente
-- reduzir o tamanho dessa faixa" · "tem vendas que realmente precisam esperar um pouco para ativar, por alguma pendência. Nesse
-- caso, acho que pode ter uma forma de silenciar ou adiar".
-- O que muda:
--  (1) vendas.pronta_portal_em: a hora em que a venda ficou pronta para o portal (todos os dados da fila da extensão — os mesmos
--      nove de portal_prontas — com status 0_qualificado e sem nº de pedido). Gravada por gatilho; volta a nulo se a venda deixa
--      de estar pronta (ganhou o pedido, saiu, perdeu um dado). O relógio do aviso conta daqui, não da criação da venda (desde a
--      0356 a venda nasce no crédito, antes de ter todos os dados).
--  (2) _ativar_fila(): a regra única — prontas, e quais estão adiadas (Adiar da Live 2.0: live2_baixas da venda em vigor e sem
--      mensagem do cliente depois do Adiar). Lida pela pílula e pelo push.
--  (3) ativar_aviso(): o que a pílula do menu mostra (todos os perfis do time; agência não). ativar_adiar(venda, horas, motivo):
--      o Adiar da pílula — motivo obrigatório; grava pela live2_baixa de sempre (só admin/backoffice; teto da Live, 30 dias).
--  (4) push_pendentes: dois avisos novos no celular de admin/backoffice — "venda_ativar" (pronta, não adiada) e
--      "venda_ativar_parada" (passou do prazo vermelho; só admin). Um por venda por dia, só das 8h às 21h (config).
--  (5) config_regras.ativar_aviso: ligado, amarelo_min, vermelho_min, push_de, push_ate.
-- Regra 20: (1) etapa, situação, vez e prazo da venda não mudam — o aviso mostra o prazo (15/30 min) e de quem é a vez (time);
-- (2) ninguém parado em silêncio: pronta sem pedido vira amarelo, vermelho e push ao admin; o Adiar tem data de volta e teto, e
-- volta na hora se o cliente escrever; (3) nenhum estado novo de lead: pronta_portal_em é carimbo derivado (gatilho) e o Adiar é a
-- live2_baixa de sempre, com autor e agora com motivo obrigatório; (4) fonte única: os dados da venda e live2_baixas; (5)
-- conferência: sem item novo — o aviso É o alarme da fila, e o Adiar já cai no Radar "em pausa" da Live 2.0.
-- Regras de ouro 2 e 10: nenhum evento novo na porta. push_pendentes é remendada da versão no ar. Cenário X193.
begin;

-- ───────────── (1) carimbo "pronta para o portal" ─────────────
alter table public.vendas add column if not exists pronta_portal_em timestamptz;
comment on column public.vendas.pronta_portal_em is
  '0477: quando a venda ficou pronta para o portal (todos os dados de portal_prontas, 0_qualificado, sem pedido). Gatilho; nulo se deixou de estar.';

create or replace function public._venda_pronta_portal(v public.vendas)
returns boolean language sql immutable set search_path = public as $$
  select v.status = '0_qualificado'
     and coalesce(btrim(v.nio_pedido), '') = ''
     and coalesce(btrim(v.cep), '') <> ''
     and coalesce(btrim(v.numero), '') <> ''
     and coalesce(btrim(v.ponto_referencia), '') <> ''
     and coalesce(btrim(v.cliente_cpf_cnpj), '') <> ''
     and coalesce(btrim(v.cliente_whatsapp), '') <> ''
     and coalesce(btrim(v.cliente_email), '') <> ''
     and v.plano_id is not null
     and v.forma_pagamento is not null
     and coalesce(btrim(v.instalacao_preferencia), '') <> ''
$$;
revoke all on function public._venda_pronta_portal(public.vendas) from public, anon, authenticated;

-- security definer: quem grava na venda pode ser o usuário logado (backoffice), que não executa _venda_pronta_portal (cenário X88)
create or replace function public._vendas_carimbo_pronta_portal()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public._venda_pronta_portal(new) then
    new.pronta_portal_em := coalesce(case when tg_op = 'UPDATE' then old.pronta_portal_em end, new.pronta_portal_em, now());
  else
    new.pronta_portal_em := null;
  end if;
  return new;
end $$;
revoke all on function public._vendas_carimbo_pronta_portal() from public, anon, authenticated;

-- "zz_": BEFORE roda em ordem alfabética — este vê a venda já com o que os outros gatilhos completaram
drop trigger if exists zz_vendas_pronta_portal on public.vendas;
create trigger zz_vendas_pronta_portal before insert or update on public.vendas
  for each row execute function public._vendas_carimbo_pronta_portal();

-- ───────────── (5) config ─────────────
insert into public.config_regras (chave, valor, descricao)
values ('ativar_aviso', '{"ligado": true, "amarelo_min": 15, "vermelho_min": 30, "push_de": 8, "push_ate": 21}'::jsonb,
        '0477: pílula "venda pronta para ativar" (menu, todas as telas) e push. amarelo/vermelho em minutos desde pronta_portal_em; push só entre push_de e push_ate (hora de Brasília).')
on conflict (chave) do nothing;

-- ───────────── (2) a regra única ─────────────
create or replace function public._ativar_fila()
returns table (venda_id uuid, lead bigint, nome text, cidade text, plano text, desde timestamptz,
               adiada boolean, ate timestamptz, nota text)
language sql stable security definer set search_path = public as $$
  with p as materialized (
    select v.id, v.lead_numero, v.cliente_nome, v.cidade, pl.nome as plano, coalesce(v.pronta_portal_em, v.criado_em) as desde
      from public.vendas v
      left join public.config_planos pl on pl.id = v.plano_id
     where v.status = '0_qualificado' and coalesce(btrim(v.nio_pedido), '') = ''
       and public._venda_pronta_portal(v)
  )
  select p.id, p.lead_numero,
         -- nome curto: primeiro nome + inicial do último sobrenome ("Dirlene de Souza" → "Dirlene S.")
         nullif(btrim(split_part(btrim(coalesce(p.cliente_nome, '')), ' ', 1)
                || case when btrim(coalesce(p.cliente_nome, '')) ~ '\s'
                        then ' ' || upper(left((regexp_match(btrim(p.cliente_nome), '(\S+)$'))[1], 1)) || '.' else '' end), ''),
         p.cidade, p.plano, p.desde,
         (b.ate is not null and not exists (
            select 1 from public.mari_conversas mc join public.mari_turnos t on t.conversa_id = mc.id
             where mc.venda_id = p.id and t.papel = 'lead' and t.created_at > b.em)),
         b.ate, b.nota
    from p
    left join lateral (select x.em, x.ate, x.nota from public.live2_baixas x
                        where x.k = p.id::text and x.ate > now() order by x.em desc limit 1) b on true
$$;
revoke all on function public._ativar_fila() from public, anon, authenticated;

-- ───────────── (3) o que a pílula lê e o Adiar dela ─────────────
create or replace function public.ativar_aviso()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_cfg    jsonb := coalesce((select valor from public.config_regras where chave = 'ativar_aviso'), '{}'::jsonb);
  v_perfil text := public.meu_perfil();
  v_res    jsonb;
begin
  if v_perfil is null or v_perfil = 'agencia' then return null; end if;
  if not coalesce((v_cfg ->> 'ligado')::boolean, true) then
    return jsonb_build_object('prontas', '[]'::jsonb, 'adiadas', '[]'::jsonb);
  end if;
  select jsonb_build_object(
           'prontas', coalesce(jsonb_agg(jsonb_build_object('venda_id', a.venda_id, 'lead', a.lead, 'nome', a.nome, 'cidade', a.cidade,
                                                            'plano', a.plano, 'desde', a.desde) order by a.desde) filter (where not a.adiada), '[]'::jsonb),
           'adiadas', coalesce(jsonb_agg(jsonb_build_object('venda_id', a.venda_id, 'lead', a.lead, 'nome', a.nome, 'ate', a.ate,
                                                            'nota', a.nota) order by a.ate) filter (where a.adiada), '[]'::jsonb),
           'amarelo_min', coalesce((v_cfg ->> 'amarelo_min')::int, 15),
           'vermelho_min', coalesce((v_cfg ->> 'vermelho_min')::int, 30),
           'pode_adiar', v_perfil in ('admin', 'backoffice'),
           'agora', now())
    into v_res
    from public._ativar_fila() a;
  return v_res;
end $$;
revoke all on function public.ativar_aviso() from public, anon;
grant execute on function public.ativar_aviso() to authenticated;

-- p_ate (opcional): a hora exata da volta ("amanhã 9h", uma data às 9h). A live2_baixa conta em horas inteiras a partir de agora;
-- com p_ate, grava pela live2_baixa (mesmo teto, mesmo autor) e acerta a volta para a hora pedida, nunca depois do teto dela.
create or replace function public.ativar_adiar(p_venda uuid, p_horas int, p_motivo text, p_ate timestamptz default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_h   int := greatest(coalesce(p_horas, 1), 1);
  v_r   jsonb;
  v_ate timestamptz;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só o backoffice adia a ativação.' using errcode = '42501';
  end if;
  if length(btrim(coalesce(p_motivo, ''))) < 3 then
    raise exception 'Diga o motivo: o que a venda está esperando para ser ativada.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public._ativar_fila() a where a.venda_id = p_venda) then
    raise exception 'Esta venda não está mais esperando ativação.' using errcode = 'P0001';
  end if;
  if p_ate is not null then
    if p_ate <= now() + interval '10 minutes' then
      raise exception 'Escolha uma volta no futuro.' using errcode = 'P0001';
    end if;
    v_h := greatest(ceil(extract(epoch from (p_ate - now())) / 3600)::int, 1);
  end if;
  v_r := public.live2_baixa(p_venda::text, 'agora_nao', v_h, btrim(p_motivo));
  v_ate := (v_r ->> 'ate')::timestamptz;
  if p_ate is not null and p_ate < v_ate then
    update public.live2_baixas set ate = p_ate
     where id = (select b.id from public.live2_baixas b where b.k = p_venda::text order by b.em desc, b.id desc limit 1);
    v_ate := p_ate;
  end if;
  return jsonb_build_object('ok', true, 'ate', v_ate,
    'resumo', format('✓ Adiada · volta %s (antes, se o cliente escrever)',
                     to_char(v_ate at time zone 'America/Sao_Paulo', 'DD/MM "às" HH24:MI')));
end $$;
revoke all on function public.ativar_adiar(uuid, int, text, timestamptz) from public, anon;
grant execute on function public.ativar_adiar(uuid, int, text, timestamptz) to authenticated;

-- ───────────── (4) push ─────────────
-- push_envios aceita só gatilhos conhecidos: acrescenta os dois à lista que estiver no ar
do $$
declare c record; d text;
begin
  select conname, pg_get_constraintdef(oid) as def into c from pg_constraint
   where conrelid = 'public.push_envios'::regclass and contype = 'c' and pg_get_constraintdef(oid) ~ 'gatilho';
  if c.conname is null or position('venda_ativar' in c.def) > 0 then return; end if;
  if position('ARRAY[' in c.def) = 0 then raise exception '0477: a regra de gatilho do push_envios mudou de forma — refazer'; end if;
  d := replace(c.def, 'ARRAY[', 'ARRAY[''venda_ativar''::text, ''venda_ativar_parada''::text, ');
  execute format('alter table public.push_envios drop constraint %I', c.conname);
  execute format('alter table public.push_envios add constraint %I %s', c.conname, d);
end $$;

-- push_pendentes: os dois avisos entram antes de "), alvo as (" na versão que estiver no ar (sem reescrever a função)
do $mig$
declare d text := pg_get_functiondef('public.push_pendentes(text)'::regprocedure);
begin
  if position('venda_ativar' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, '  ), alvo as (', ''))) <> length('  ), alvo as (') then
    raise exception '0477: push_pendentes mudou — refazer o trecho do aviso de venda para ativar a partir da versão no ar';
  end if;
  if position('when ''handoff_sem_resposta'' then 0' in d) = 0 then raise exception '0477: push_pendentes mudou (ordem da fila)'; end if;
  d := replace(d, '  ), alvo as (', $s$    union all
    -- 0477: venda pronta para ativar (pronta para o portal, não adiada) e parada além do prazo vermelho (só admin), das 8h às 21h
    select 'venda_ativar'::text, a.venda_id::text, null::uuid, a.venda_id, '⚡ Venda pronta para ativar',
           coalesce(a.nome, 'Cliente') || coalesce(' · ' || a.cidade, '') || coalesce(' · ' || a.plano, '') || ' — faça o pedido no portal da Nio',
           'venda.html?de=push&id=' || a.venda_id, false
      from public._ativar_fila() a, (select coalesce((select valor from public.config_regras where chave = 'ativar_aviso'), '{}'::jsonb) as c) k
     where not a.adiada and coalesce((k.c ->> 'ligado')::boolean, true)
       and extract(hour from now() at time zone 'America/Sao_Paulo') >= coalesce((k.c ->> 'push_de')::int, 8)
       and extract(hour from now() at time zone 'America/Sao_Paulo') < coalesce((k.c ->> 'push_ate')::int, 21)
    union all
    select 'venda_ativar_parada'::text, a.venda_id::text, null::uuid, a.venda_id,
           '🔴 Venda parada sem ativar há ' || floor(extract(epoch from (now() - a.desde)) / 60)::int || ' min',
           coalesce(a.nome, 'Cliente') || coalesce(' · ' || a.cidade, '') || ' — pronta para o portal e ninguém fez o pedido',
           'venda.html?de=push&id=' || a.venda_id, true
      from public._ativar_fila() a, (select coalesce((select valor from public.config_regras where chave = 'ativar_aviso'), '{}'::jsonb) as c) k
     where not a.adiada and coalesce((k.c ->> 'ligado')::boolean, true)
       and a.desde < now() - make_interval(mins => coalesce((k.c ->> 'vermelho_min')::int, 30))
       and extract(hour from now() at time zone 'America/Sao_Paulo') >= coalesce((k.c ->> 'push_de')::int, 8)
       and extract(hour from now() at time zone 'America/Sao_Paulo') < coalesce((k.c ->> 'push_ate')::int, 21)
  ), alvo as ($s$);
  d := replace(d, 'when ''handoff_sem_resposta'' then 0', 'when ''handoff_sem_resposta'' then 0 when ''venda_ativar'' then 0 when ''venda_ativar_parada'' then 0');
  execute d;
end $mig$;

commit;
