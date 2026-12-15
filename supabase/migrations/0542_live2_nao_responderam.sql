-- NIOGEN | supabase/migrations/0542_live2_nao_responderam.sql | 15/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 15/12 (L-1361, L-1368, L-1369): leads do anúncio que só mandaram a mensagem pronta e não responderam à abertura da
-- Mari não apareciam em lugar nenhum da Live. "Não é melhor ter uma guia separada, fora do Reforço? … Esses seriam leads frios
-- ainda" → "Sim, construir".
-- O que muda:
--  (1) _live2_nao_responderam(): a lista da aba nova "Não responderam". Entra a conversa com a Mari atendendo, sem venda, em
--      andamento, com a janela aberta, em que o cliente NÃO falou depois da 1ª resposta da Mari e ela saiu há calado_min (20) ou
--      mais. Traz quando chegou, quantos toques a Mari já deu, o próximo e até que hora dá para escrever (última fala + 23 h, o
--      mesmo limite do Soprar). A janela que fecha primeiro vem em cima. Quem já está no Reforço não repete aqui.
--  (2) live2_fila() devolve "nao_responderam", calculado antes da consulta principal (regra 19, como o Reforço na 0434).
--  A cadência da Mari não muda: depois de um Soprar ela já recomeça a contar da fala nova (15 min ou mais; a última chamada,
--  45 min ou mais) — o X261 prova.
-- Os botões são os do Reforço (reforco_soprar, Assumir, reforco_registrar) com o sinal 'nao_abriu'; o desfecho sai separado em
-- reforco_resultado() e a tela mostra numa tabela própria em "7 dias".
-- Regra 20: (1) situação, vez (Mari) e prazo não mudam — a aba não é tarefa; (2) ninguém parado: a cadência da Mari segue
-- D3/D7/D15; (3) nenhum estado novo, Soprar e Assumir passam pela porta de sempre; (4) fonte única: mari_turnos; (5) conferência:
-- sem item novo, não cria estado nem número. Regra de ouro 10: nenhum evento novo. Regra 15: limiar em config. Cenário X261.
-- A live2_fila é remendada da versão no ar.
begin;

insert into public.config_regras (chave, valor, descricao)
values ('live2_nao_responderam', jsonb_build_object('ligado', true, 'calado_min', 20),
        'Live 2.0 · aba Não responderam (0542): o cliente não falou depois da 1ª resposta da Mari, há calado_min minutos; "ligado": false esvazia a aba')
on conflict (chave) do nothing;

create or replace function public._live2_nao_responderam()
returns jsonb
language plpgsql
stable security definer
set search_path = public
as $$
declare
  p   jsonb := coalesce((select valor from public.config_regras where chave = 'live2_nao_responderam'), '{}'::jsonb);
  rs  jsonb := coalesce((select valor from public.config_regras where chave = 'reforco_sinais'), '{}'::jsonb);
  r   jsonb;
begin
  if not coalesce((p ->> 'ligado')::boolean, true) then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'conversa_id', c.id, 'k', 'c:' || c.id::text, 'sinal', 'nao_abriu', 'lead', c.lead_numero,
           'nome', coalesce(nullif(btrim(c.dados ->> 'nome'), ''), nullif(btrim(c.nome_contato), ''), 'Contato'),
           'cidade', c.cidade, 'origem', c.origem, 'chegou_em', l1.em, 'respondida_em', m1.em,
           'toques', tq.n, 'ultimo_toque_em', tq.ultimo,
           'proximo_toque_em', case when c.cadencia_proximo_em > now() then c.cadencia_proximo_em end,
           'escrever_ate', c.ultima_msg_lead_at + interval '23 hours')
           order by c.ultima_msg_lead_at, c.id), '[]'::jsonb)
    into r
    from public.mari_conversas c
    join public.lead_estado e on e.conversa_id = c.id and e.venda_id is null and e.situacao = 'mari_atendendo'
    cross join lateral (select min(t.created_at) as em from public.mari_turnos t where t.conversa_id = c.id and t.papel = 'lead') l1
    cross join lateral (select min(t.created_at) as em from public.mari_turnos t
                         where t.conversa_id = c.id and t.papel = 'mari' and t.created_at >= l1.em) m1
    cross join lateral (select count(*) as n, max(t.created_at) as ultimo from public.mari_turnos t
                         where t.conversa_id = c.id and t.papel = 'mari' and t.created_at > m1.em and coalesce(t.tags ->> 'cadencia', '') <> '') tq
   where c.canal = 'whatsapp' and coalesce(c.telefone, '') not like '5500000000%'
     and not coalesce(c.nao_contatar, false) and c.venda_id is null
     and coalesce(c.funil_destino, 'em_andamento') = 'em_andamento'
     and c.ultima_msg_lead_at > now() - interval '23 hours'
     and m1.em < now() - make_interval(mins => coalesce((p ->> 'calado_min')::int, 20))
     and not exists (select 1 from public.mari_turnos t where t.conversa_id = c.id and t.papel = 'lead' and t.created_at > m1.em)
     and not exists (select 1 from public.reforco_log g where g.conversa_id = c.id
                      and ((g.modo in ('soprar', 'assumir') and g.em > now() - make_interval(hours => coalesce((rs ->> 'descanso_horas')::int, 2)))
                        or (g.modo = 'agora_nao' and g.em > now() - make_interval(hours => coalesce((rs ->> 'agora_nao_horas')::int, 24)))));
  return r;
end $$;
revoke all on function public._live2_nao_responderam() from public, anon, authenticated;

-- ───────────── (2) live2_fila devolve a lista ─────────────
do $mig$
declare
  d  text := pg_get_functiondef('public.live2_fila()'::regprocedure);
  a1 text := $a$v_ref := coalesce(public._live2_reforco(), '[]'::jsonb);$a$;
  a2 text := $a$'reforco', v_ref,$a$;
  a3 text := $a$v_ref   jsonb;$a$;
begin
  if position('v_nao' in d) > 0 then raise notice '0542: live2_fila já devolve nao_responderam'; return; end if;
  if (length(d) - length(replace(d, a1, ''))) / length(a1) <> 1 or (length(d) - length(replace(d, a2, ''))) / length(a2) <> 1
     or (length(d) - length(replace(d, a3, ''))) / length(a3) <> 1 then
    raise exception '0542: não achei os pontos de encaixe em live2_fila';
  end if;
  d := replace(d, a3, $b$v_nao jsonb; /* 0542 */ $b$ || a3);
  d := replace(d, a1, a1 || $b$ /* 0542: quem está no Reforço não repete em "Não responderam" */ v_nao := coalesce((select jsonb_agg(x.v order by x.o) from jsonb_array_elements(public._live2_nao_responderam()) with ordinality x(v, o) where not exists (select 1 from jsonb_array_elements(v_ref) y where y ->> 'conversa_id' = x.v ->> 'conversa_id')), '[]'::jsonb);$b$);
  d := replace(d, a2, a2 || $b$ 'nao_responderam', v_nao,$b$);
  execute d;
end $mig$;

commit;
