-- NIOGEN | supabase/migrations/0522_conferir_endereco_em_paralelo.sql | 10/12/2026 — Claude Code (Fable 5.2)
-- Ricardo, 10/12 (P198): "Pode fazer o P198" e, sabendo que o status "conferir 200 m" calaria a Mari, "Conferir em paralelo".
-- Achado (produção): 12 leads em andamento viram os planos com o portal da Nio em "sem viabilidade" ou "indisponível" e o DFV
-- dizendo que dá pelos 200 m ou pela mancha (L-6, L-646, L-834, L-959, L-969, L-986, L-1136, L-1236, L-1277, L-1290, L-1308,
-- L-1309); entram ~2 por dia. Hoje o time só confere esse endereço no handoff (nota da Mari), depois que o cliente mandou os
-- dados. Passar o status para "conferir 200 m" (vez do time) faria a Mari parar de responder e de lembrar — não é isso.
-- Agora: esses leads ganham uma linha "conferir o endereço" na Live (aviso do Conferir, tipo Nio — o mesmo canal de "conferir a
-- rua" e "conferir a unidade"), com prazo de 4 h a contar da resposta do portal. A VEZ NÃO MUDA: status, situação, cadência e
-- resposta da Mari ficam como estão. A linha sai sozinha com o "viável", a Saída, o formulário enviado (o lead entra em espera e
-- aparece como "aguardando retorno do form"), qualquer espera com data, ou o crédito aprovado (aí o status já é "conferir 200 m",
-- vez do time). "Feito ✓" da Live esconde por 24 h ou até o cliente escrever.
-- Regra 20: (1) etapa, status, vez e prazo intactos; (2) o que estava parado sem dono ganha quem olhe (o time, 4 h);
--   (3) nada é gravado: a linha é leitura dos fatos; (4) fonte única: nio_viab_resultado + cobertura_decisao;
--   (5) sem estado, tabela ou número novo. X244 confere.
-- Regra 19: uma leitura a mais de mari_conversas dentro do live_conferir (filtro por funil_etapa e cobertura_decisao; 12 linhas hoje).

begin;
set local lock_timeout = '8s';

do $m$
declare
  d   text;
  n   int;
  v_a text;
  v_novo text;
begin
  -- 1. live_conferir: o item (u), antes do (m)
  d := pg_get_functiondef('public.live_conferir()'::regprocedure);
  if position('conferir_endereco' in d) = 0 then
    v_a := $t$    -- (m) 0210:$t$;
    n := (length(d) - length(replace(d, v_a, ''))) / length(v_a);
    if n <> 1 then raise exception '0522: live_conferir mudou — a âncora do item (m) apareceu % vez(es)', n; end if;
    v_novo := $t$    -- (u) 0522 (P198): conferir o endereço EM PARALELO — o cliente já viu os planos, o portal da Nio não deu "viável" e o
    -- DFV diz que dá pelos 200 m ou pela mancha. O time confere enquanto a Mari segue atendendo: vez, situação e cadência não mudam.
    -- Com o crédito aprovado o status já é "conferir 200 m" (vez do time): aqui não entra, para não duplicar.
    select 'conferir_endereco', c.id::text, c.id, c.venda_id, n.nome, coalesce(c.nio_viab_em, c.cobertura_em, c.updated_at),
           case when coalesce(c.nio_viab_em, c.cobertura_em, c.updated_at) < now() - interval '4 hours' then 1 else 2 end,
           format('Conferir o endereço%s — %s, nº %s · portal: %s · %s%s',
                  case when coalesce(c.humano_atribuido, false) or coalesce(c.time_atribuido, false) or c.chatwoot_agente is not null
                       then '' else ' (a Mari segue atendendo)' end,
                  coalesce(c.endereco_cep ->> 'logradouro', 'CEP ' || c.cep, '?'), coalesce(c.numero, '?'),
                  case coalesce(c.nio_viab_resultado, '') when 'sem_viabilidade' then 'sem viabilidade' when 'indisponivel' then 'indisponível'
                       when '' then 'sem resposta' else replace(c.nio_viab_resultado, '_', ' ') end,
                  case c.cobertura_decisao
                       when 'elegivel_mancha' then 'o endereço cai numa célula livre da mancha da Nio: confira o ponto no mapa (ficha › Viabilidade) e peça a liberação pelo formulário, motivo "dentro da mancha"'
                       when 'mancha_semi' then 'o endereço cai numa célula SEMI bloqueada da mancha da Nio: confira com a Nio antes de descartar'
                       else 'o DFV tem casa viável a até 200 m: consulte de novo no portal variando CEP, rua e número; deu viável, marque na ficha; não deu, peça a liberação à Nio; sem casa perto, Saída "Fachada não atendida"' end,
                  case when coalesce(c.nio_viab_em, c.cobertura_em, c.updated_at) < now() - interval '4 hours' then ' · PRAZO DE 4 h VENCIDO' else ' (prazo: 4 h)' end)
      from public.mari_conversas c
      join nomes n on n.id = c.id
      left join public.vendas v on v.id = c.venda_id
     where coalesce(c.funil_destino, 'em_andamento') = 'em_andamento'
       and c.funil_etapa = 'viu_planos'
       and c.cobertura_decisao in ('elegivel_200m', 'elegivel_mancha', 'mancha_semi')
       and coalesce(c.nio_viab_resultado, '') <> 'viavel' and coalesce(v.nio_viab_resultado, '') <> 'viavel'
       and coalesce(c.credito_resultado, '') !~ '^(aprovado|cartao)' and coalesce(v.credito_resultado, '') not in ('aprovado', 'so_cartao')
       and (v.id is null or v.status = '0_qualificado')
       and not n.nao_contatar
       and (c.espera_ate is null or c.espera_ate <= now())
       and c.rua_conferir_em is null and c.unidade_conferir_em is null   -- já têm a linha própria (0202 e 0233)
       and not exists (select 1 from public.venda_pendencias vp
                        where vp.venda_id = c.venda_id and vp.motivo = 'viabilidade_confirmar' and vp.encerrada_em is null)
    union all
$t$;
    d := replace(d, v_a, v_novo || v_a);
    execute d;
  end if;
  if position('conferir_endereco' in pg_get_functiondef('public.live_conferir()'::regprocedure)) = 0 then
    raise exception '0522: o item conferir_endereco não entrou no live_conferir';
  end if;

  -- 2. o tipo na Live 2.0: tarefa "Nio", como conferir a rua e conferir a unidade
  d := pg_get_functiondef('public._live2_tipo_conferir(text)'::regprocedure);
  if position('conferir_endereco' in d) = 0 then
    v_a := $t$'conferir_rua', 'conferir_unidade')$t$;
    n := (length(d) - length(replace(d, v_a, ''))) / length(v_a);
    if n <> 1 then raise exception '0522: _live2_tipo_conferir mudou — a lista do tipo "nio" apareceu % vez(es)', n; end if;
    execute replace(d, v_a, $t$'conferir_rua', 'conferir_unidade', 'conferir_endereco')$t$);
  end if;
  if public._live2_tipo_conferir('conferir_endereco') is distinct from 'nio' then
    raise exception '0522: conferir_endereco não ficou no tipo "nio"';
  end if;

  -- 3. o botão: abre a ficha na Viabilidade ("Feito ✓" vem do _live2_com_baixa, como em toda linha que só abre)
  select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
   where ns.nspname = 'public' and p.proname = '_live2_acoes';
  if position('conferir_endereco' in d) = 0 then
    v_a := $t$  elsif p_sub = 'conferir_rua' then$t$;
    n := (length(d) - length(replace(d, v_a, ''))) / length(v_a);
    if n <> 1 then raise exception '0522: _live2_acoes mudou — o ramo conferir_rua apareceu % vez(es)', n; end if;
    execute replace(d, v_a, $t$  elsif p_sub = 'conferir_endereco' then   -- 0522 (P198)
    a := a || jsonb_build_object('a', 'abrir', 'rotulo', 'Conferir o endereço', 'principal', true, 'etapa', 'viab');
$t$ || v_a);
  end if;
  if (select count(*) from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
       where ns.nspname = 'public' and p.proname = '_live2_acoes' and p.prosrc like '%conferir_endereco%') <> 1 then
    raise exception '0522: o botão do conferir_endereco não entrou no _live2_acoes';
  end if;
end $m$;

commit;
