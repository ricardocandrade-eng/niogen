-- NIOGEN | supabase/migrations/0524_live2_saida_sem_baixa.sql | 11/12/2026 — Claude Code (Fable 5.2)
-- Ricardo, 11/12 (L-1133 Jackeline e L-662 Ana Paula): "Esses dois leads estão na Live 2.0 e não tenho mais ação e mesmo assim não
-- consigo retirá-los da Live" → "Sim, pode fazer". Os dois já estavam em Saída "pode voltar"; em cada linha o botão em destaque
-- não mexia no que a mantinha na fila:
--   L-1133 — "Hora de voltar" (Saída "Sem resposta" com "Volta em 11/12"): só tinha Reabrir, +7 dias e Adiar. Ele ligou, registrou
--            "Não atendeu" (fechou a linha da ligação) e a da data de volta ficou. É a pendência P170 (04/12, caso Antônio Márcio).
--   L-662  — a linha era a "Retomada · ligar" (D3 de 10/12 sem resposta), mas a regra da 0398 ("o cliente recusou") trocava o
--            texto e punha "Registrar a Saída" na frente, porque a última fala dela (01/12) foi "não quero". Ela JÁ estava em
--            Saída: os cliques de 10/12 e 11/12 só regravaram a mesma Saída (a porta aceita como "troca o motivo").
-- Agora:
--   1. evento novo "volta_encerrar" pela porta (casca lead_volta_encerrar + _porta_volta_encerrar, molde do volta_adiar da 0318):
--      apaga a data de volta (vendas.interesse_futuro_em e mari_conversas.saida_volta_em), com nota no histórico e autor. Situação,
--      dono e vez não mudam ("="); a Retomada, se estiver andando, segue (D7 · D15); o lead volta se o cliente escrever;
--   2. a linha "Hora de voltar" da Live 2.0 ganha o botão "Tentei, segue na Saída" (lead_volta_encerrar);
--   3. live2_fila: "o cliente recusou" não vale para quem já está em Saída, Não contatar ou Cliente Nio — a linha aparece como o
--      que é (aqui, "Retomada · ligar", que Atendeu / Não atendeu / Pular fecham).
-- Regra 20: (1) nenhuma situação nova — o evento é "=" (etapa, status, destino, vez e prazo iguais); (2) a tarefa "Hora de voltar"
-- passa a ter saída que não é adiar; o lead em Saída "pode voltar" segue com a Retomada e a volta por mensagem do cliente;
-- (3) a data muda só pela porta, com evento declarado em config_evento/config_transicao, nota e autor; (4) sem fonte nova;
-- (5) sem número novo: a conferência é o cenário X246 no portão (e o X227 segue cobrando "toda linha tem botão que a fecha").
-- Regras de ouro: botão só onde o banco aceita (volta_encerrar: Saída aceita, andamento recusa com a frase); a porta() muda por
-- remendo, sem reescrever casca nenhuma (R11). Tela Live: debatido e aprovado pelo Ricardo em 11/12; o front não muda (os botões
-- vêm do banco). Guia do backoffice: ver o registro. Desempenho: dois testes a mais numa linha já em memória — live2_fila medida
-- antes e depois (registro de 11/12).

begin;

-- remendo de função: troca um trecho que tem de existir p_vezes (texto exato, de uma linha só) — falha alto se a função mudou
create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text, p_vezes int default 1)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> p_vezes then
    raise exception '0524: % mudou — o trecho "%" não foi achado % vez(es)', p_fn, left(p_velho, 80), p_vezes;
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0524: o remendo não entrou em %', p_fn; end if;
end $r$;

-- ───────────── 1. o evento: encerrar a data de volta, pela porta ─────────────
insert into public.config_evento (codigo, funcao, nome, nota, quem) values
  ('volta_encerrar', 'lead_volta_encerrar', 'Encerrar a data de volta',
   'Hora de voltar → "Tentei, segue na Saída": apaga a data de volta; situação, dono e vez não mudam (0524)', 'time')
on conflict (codigo) do update set nome = excluded.nome, funcao = excluded.funcao, quem = excluded.quem, nota = excluded.nota;
delete from public.config_transicao where evento = 'volta_encerrar';
insert into public.config_transicao (evento, de, para, aceito, frase, nota, exige) values
  ('volta_encerrar', 'saida', array['='], true, null,
   'Ricardo 11/12 (L-1133): "Hora de voltar" ganha "Tentei, segue na Saída"; o lead segue na Saída, sem data de volta', null),
  ('volta_encerrar', 'andamento', null, false, 'Este lead não está em Saída: não há data de volta para encerrar.', '0524', null);

create or replace function public._porta_volta_encerrar(c public.mari_conversas, v public.vendas)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  era   date := coalesce(v.interesse_futuro_em, c.saida_volta_em);
  quem  text;
  mexeu int := 0;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice encerra a data de volta.' using errcode = '42501';
  end if;
  quem := coalesce(nullif(split_part(btrim(coalesce((select u.nome from public.usuarios u where u.id = auth.uid()), '')), ' ', 1), ''), 'time');
  if v.id is not null and v.interesse_futuro_em is not null then
    update public.vendas set interesse_futuro_em = null where id = v.id;
    insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
    values (v.id, 'volta_encerrada', jsonb_build_object('era', v.interesse_futuro_em), auth.uid());
    mexeu := mexeu + 1;
  end if;
  if c.id is not null and c.saida_volta_em is not null then
    update public.mari_conversas set saida_volta_em = null where id = c.id;
    mexeu := mexeu + 1;
  end if;
  if mexeu = 0 then raise exception 'Este lead não tem data de volta para encerrar. Atualize a tela.' using errcode = 'P0001'; end if;
  if c.id is not null then
    insert into public.mari_turnos (conversa_id, papel, texto, pendente)
    values (c.id, 'sistema', '[📅 data de volta (' || to_char(era, 'DD/MM') || ') encerrada — ' || quem
            || ' · o lead segue na Saída e volta se o cliente escrever]', false);
  end if;
  return jsonb_build_object('ok', true, 'era', era,
    'resumo', '✓ Data de volta encerrada · segue na Saída; volta se o cliente escrever');
end $$;
revoke all on function public._porta_volta_encerrar(public.mari_conversas, public.vendas) from public, anon, authenticated;

create or replace function public.lead_volta_encerrar(p_conversa uuid, p_venda uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; v_a text;
begin
  -- casca da porta (como lead_volta_adiar): anota o evento; quem decide e executa é a porta
  perform set_config('porta.dentro', 'lead_volta_encerrar', true);
  v_a := public._porta_situacao(p_conversa, p_venda);
  r := public.porta('volta_encerrar', p_conversa, p_venda, '{}'::jsonb);
  perform set_config('porta.dentro', '', true);
  perform public._porta_anotar('volta_encerrar', 'lead_volta_encerrar', p_conversa, p_venda, v_a, r);
  return r;
end $$;
revoke all on function public.lead_volta_encerrar(uuid, uuid) from public, anon;
grant execute on function public.lead_volta_encerrar(uuid, uuid) to authenticated;
comment on function public.lead_volta_encerrar(uuid, uuid) is
  '0524 (Ricardo, 11/12, L-1133): "Hora de voltar" → "Tentei, segue na Saída". Apaga a data de volta pela porta (evento volta_encerrar); o lead segue na Saída. Cobrado pelo X246.';

-- a porta ganha o ramo, logo depois do volta_adiar (situação, dono e vez não mudam)
select pg_temp._remendar('public.porta(text,uuid,uuid,jsonb)'::regprocedure, '_porta_volta_encerrar(',
  $v$    return public._porta_volta_adiar(c, v, coalesce(p_dados, '{}'::jsonb));$v$,
  $v$    return public._porta_volta_adiar(c, v, coalesce(p_dados, '{}'::jsonb));
  elsif p_evento = 'volta_encerrar' then   -- 0524: Hora de voltar → tentei, segue na Saída (apaga a data); situação, dono e vez não mudam
    return public._porta_volta_encerrar(c, v);$v$);

-- ───────────── 2. o botão na linha "Hora de voltar" ─────────────
select pg_temp._remendar('public._live2_acoes(text,text,text,uuid,uuid,text,text,text,jsonb)'::regprocedure, 'lead_volta_encerrar',
  $v$'args', jsonb_build_object('p_conversa', conv, 'p_venda', vend, 'p_dias', 7));$v$,
  $v$'args', jsonb_build_object('p_conversa', conv, 'p_venda', vend, 'p_dias', 7))
           || jsonb_build_object('a', 'rpc', 'fn', 'lead_volta_encerrar', 'rotulo', 'Tentei, segue na Saída', 'leve', true,   -- 0524
                                 'confirma', 'Encerrar a data de volta? O lead continua em Saída e só volta se o cliente escrever. Se a Retomada da Mari estiver andando, ela segue.',
                                 'args', jsonb_build_object('p_conversa', conv, 'p_venda', vend));$v$);

-- ───────────── 3. "o cliente recusou" não vale para quem já está em Saída ─────────────
select pg_temp._remendar('public.live2_fila()'::regprocedure, '0524: quem já está em Saída',
  $v$coalesce(x.ult_time > x.ult_lead and x.etapa_k <= 3 and length(x.ult_lead_txt) between 1 and 80 and x.ult_lead_txt ~* v_rx, false) as recusa,$v$,
  $v$coalesce(x.ult_time > x.ult_lead and x.etapa_k <= 3 and length(x.ult_lead_txt) between 1 and 80 and x.ult_lead_txt ~* v_rx
                    /* 0524: quem já está em Saída não "recusou" de novo — a linha aparece como o que é */
                    and coalesce(p.situacao, '') not in ('saida_pode_voltar', 'saida_definitiva', 'nao_contatar', 'cliente_nio')
                    and coalesce(p.etapa, 1) <> 0, false) as recusa,$v$);

commit;
