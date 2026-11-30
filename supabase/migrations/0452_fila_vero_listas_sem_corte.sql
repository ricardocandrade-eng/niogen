-- NIOGEN | supabase/migrations/0452_fila_vero_listas_sem_corte.sql | 30/11/2026 — Claude Code (Fable 5.2)
-- Ricardo, 30/11: "O volume de leads no Fila Vero está aumentando e acho que vamos precisar colocar em lista os dois blocos:
-- Falaram com a Mari e Clicou na oferta e não falou com a Mari. Adicione filtros de data".
-- A tela (docs/filavero.html) passou a mostrar os dois blocos em lista com filtro de período. Só que fila_vero_painel() cortava
-- as listas: "Falaram com a Mari" nos 50 mais recentes e "Clicou e não falou" em 30, e só os cliques dos últimos 7 dias.
-- Com 5–6 por dia em cada lista (35 e 34 no banco em 30/11), em poucos dias o filtro de data mostraria um período pela metade.
-- O que muda (só leitura; nenhuma tabela, estado ou número novo):
--   1. na_mari_lista: até 500 (era 50).
--   2. clicou_sem_mari: cliques dos últimos 60 dias, até 500 (eram 7 dias e 30).
--   3. cada linha de clicou_sem_mari ganha 'fora_em' (fila_vero.fora_enviado_em, o "Chamar por fora" da 0426) e 'destino'
--      (mari_conversas.funil_destino): clique antigo que já teve o contato por fora ou já saiu não aparece na tela como
--      "chame pelo WhatsApp" — a regra 8 dá 1 contato por fora, e a tela não pode convidar a um segundo.
--   4. o painel devolve 'lista_teto' (500) e 'clicou_dias' (60), para a tela avisar quando a lista encher.
-- A definição é a que está no banco (pg_get_functiondef lido em 30/11, md5 cab56d4f5961e6e6cd2e6c92a39efe7a), com só essas trocas.
-- A guarda abaixo recusa se a função da produção for outra (alguém mexeu) e deixa passar se esta migration já rodou.
-- Sistema fechado (regra 20): (1)–(3) não cria nem muda estado de lead; (4) fonte única: fila_vero e mari_conversas, as mesmas
-- de antes; (5) conferência: não precisa — nenhum estado nem número novo. Regra 19: função de tela, uma chamada só; tempo e
-- memória medidos antes e depois na cópia (linha do registro). Regra 15: nada de parceiro fixo no código. Cenário X172.
begin;

do $mig$
declare
  v text := replace(pg_get_functiondef('public.fila_vero_painel()'::regprocedure), E'\r\n', E'\n');
begin
  if position('''lista_teto''' in v) = 0 and md5(v) <> 'cab56d4f5961e6e6cd2e6c92a39efe7a' then
    raise exception '0452: fila_vero_painel() no banco não é a definição lida em 30/11 (md5 %). Releia a função antes de aplicar.', md5(v);
  end if;
end
$mig$;

CREATE OR REPLACE FUNCTION public.fila_vero_painel()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with f as (select fv.*, c.funil_etapa, c.funil_destino as cdestino, c.venda_id as cvenda from public.fila_vero fv left join public.mari_conversas c on c.id = fv.conversa_id),
  v as (select f.template1, f.faixa, vd.status, vd.comissao_prevista from f join public.vendas vd on vd.id = coalesce(f.venda_id, f.cvenda)),
  tp as (select template1 t, count(*) enviados, count(entregue_em) entregues, count(lido_em) lidos, count(clicou_em) cliques,
                count(respondeu_em) na_mari, count(*) filter (where status = 'opt_out') opt_out,
                count(*) filter (where funil_etapa in ('qualificada', 'pedido', 'biometria', 'agendada', 'instalada')) qualificados
           from f where template1 is not null group by 1),
  fx as (select faixa, count(*) filter (where status = 'apto') aptos, count(*) filter (where toques > 0) enviados, count(entregue_em) entregues,
                count(clicou_em) cliques, count(respondeu_em) na_mari, count(*) filter (where status = 'opt_out' and toques > 0) opt_out
           from f where faixa is not null group by 1)
  select jsonb_build_object(
    'ativo', coalesce((public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, false),
    'dentro_horario', public.fila_vero_dentro_horario(),
    'ritmo', coalesce((public._fv_cfg('fila_vero_ritmo_dia') #>> '{}')::int, 100),
    'hoje', public._fv_enviados_hoje(),
    'rampa', public._fv_cfg('fila_vero_rampa'),
    'ab', public._fv_cfg('fila_vero_ab'),
    'qualidade', public._fv_cfg('fila_vero_qualidade'),
    'prioridade_b', public._fv_cfg('fila_vero_prioridade_b'),
    'hist', public._fv_cfg('fila_vero_ativo_hist'),
    'clique_auto', jsonb_build_object('ligado', coalesce((public._fv_cfg('fila_vero_clique') ->> 'ligado')::boolean, false),
                                      'template', (select status from public.config_templates_waba where nome = 'nio_fv_clique')),
    'base', (select count(*) from f),
    'por_status', (select jsonb_object_agg(status, n) from (select status, count(*) n from f group by 1) s),
    'enviados', (select count(*) from f where toques > 0),
    'segundo_toque', (select count(*) from f where toques >= 2),
    'entregues', (select count(entregue_em) from f),
    'lidos', (select count(lido_em) from f),
    'cliques', (select count(clicou_em) from f),
    'na_mari', (select count(respondeu_em) from f),
    'mari_chamou', (select count(clique_msg_em) from f),
    'qualificados', (select count(*) from f where funil_etapa in ('qualificada', 'pedido', 'biometria', 'agendada', 'instalada')),
    'pedidos', (select count(*) from f where funil_etapa in ('pedido', 'biometria', 'agendada', 'instalada')),
    'instaladas', (select count(*) from v where status in ('3_instalado', '4_ativo_provisorio', '5_comissao_firme')),
    'comissao', (select coalesce(sum(comissao_prevista), 0) from v where status <> 'saida'),
    'opt_out', (select count(*) from f where status = 'opt_out' and toques > 0),
    'por_template', (select coalesce(jsonb_object_agg(t, to_jsonb(tp) - 't'), '{}'::jsonb) from tp),
    'por_faixa', (select coalesce(jsonb_object_agg(faixa, to_jsonb(fx) - 'faixa'), '{}'::jsonb) from fx),
    'falhas', (select coalesce(jsonb_object_agg(coalesce(erro_codigo, '?'), n), '{}'::jsonb) from (select erro_codigo, count(*) n from f where erro_codigo is not null group by 1) e),
    'clicou_sem_mari', (select coalesce(jsonb_agg(x order by x ->> 'clicou_em' desc), '[]'::jsonb) from (
        select jsonb_build_object('id', id, 'nome', initcap(lower(split_part(btrim(coalesce(nome, '')), ' ', 1))), 'telefone', telefone,
                                  'template', template1, 'clicou_em', clicou_em, 'lugar', lugar, 'conversa_id', conversa_id,
                                  'mari_em', clique_msg_em, 'erro', clique_msg_erro, 'tentativas', clique_tentativas,
                                  'fora_em', fora_enviado_em, 'destino', cdestino,
                                  'liberado', coalesce(public._fv_cfg('fila_vero_clique') -> 'liberados', '[]'::jsonb) @> to_jsonb(id)) x
          from f where clicou_em is not null and respondeu_em is null and clicou_em > now() - make_interval(days => 60)
           and status not in ('opt_out', 'ja_cliente_nio') order by clicou_em desc limit 500) c),
    'na_mari_lista', (select coalesce(jsonb_agg(x order by x ->> 'em' desc), '[]'::jsonb) from (
        select jsonb_build_object('conversa_id', f.conversa_id, 'nome', coalesce(nullif(split_part(btrim(c.nome_contato), ' ', 1), ''), initcap(lower(split_part(btrim(coalesce(f.nome, '')), ' ', 1)))),
                                  'template', f.template1, 'em', f.respondeu_em, 'etapa', c.funil_etapa, 'destino', c.funil_destino,
                                  'chatwoot', c.chatwoot_conversation_id, 'lugar', f.lugar, 'pelo_clique', f.clique_msg_em is not null,
                                  'vez', c.status) x
          from f join public.mari_conversas c on c.id = f.conversa_id where f.respondeu_em is not null
         order by f.respondeu_em desc limit 500) m),
    'lista_teto', 500,
    'clicou_dias', 60,
    'em', now())
  where public.meu_perfil() in ('admin', 'backoffice') or session_user <> 'authenticator';
$function$;

commit;
