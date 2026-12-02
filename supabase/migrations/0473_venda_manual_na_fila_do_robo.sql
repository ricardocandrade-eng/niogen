-- NIOGEN | supabase/migrations/0473_venda_manual_na_fila_do_robo.sql | 02/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 02/12/2026 (caso L-918): "Cadastro de uma venda manual tem que ser o fluxo normal como se fosse a coleta dos dados da Mari"
-- · "E quando for venda de Parceiros PAP?" · "Pode seguir com a fila do robô na gaveta".
-- O que havia: a viabilidade do portal PAP só saía sozinha para CONVERSA (n8n mari_viabilidade → mari_viab_pendentes → operador
-- niogen-portal → mari_viab_gravar → gatilho _viab_espelho_conversa copia para a venda). A venda cadastrada pela gaveta "Nova venda de rua"
-- (tela Leads, Vendas, Cobertura — e a venda de Parceiro PAP, que é a mesma gaveta) não tem conversa: ficava sem a viabilidade do portal,
-- e a trava de virar venda (0393) exige "Viável". A 0470 deu a saída à mão; esta põe a venda na fila do robô, como a coleta da Mari.
-- O que muda (o n8n NÃO muda: ele devolve a gravar o mesmo id que recebeu de pendentes):
--   1. mari_viab_pendentes: sem conversa esperando, entrega UMA venda sem conversa — qualificada, sem viabilidade do portal, com CEP e
--      número, dos últimos 30 dias, com menos de 3 tentativas do robô no dia; ou que ficou presa (pega há 30 min sem resposta). O item
--      vem com conversa_id = id da venda (é o id que volta ao gravar), venda_id e alvo = 'venda'. A conversa continua com prioridade.
--   2. mari_viab_gravar: quando o id não é de conversa e é de venda, grava na venda (_viab_gravar_venda). O resto da função não muda.
--   3. _viab_gravar_venda: mesma leitura do resultado do portal da conversa. Grava na venda só se ela ainda está qualificada e sem
--      viabilidade do portal (a registrada à mão vence): Viável → "viavel" (fachada viável com unidade emprestada fica "indisponível":
--      o time confere a unidade); sem viabilidade; complemento fora da lista → "não encontrado"; o portal não decidiu (rua divergente,
--      erro, ocupado) → "indisponível" e o time registra à mão (0470). Ocupado/fora volta para a fila. Origem "niogen".
--      Tudo fica em nio_viab_log e operador_consultas (origem 'tela'), como a da conversa. Nada vai ao cliente (venda sem conversa).
-- Regra 5 (robôs): a consulta de viabilidade é a mesma leitura que o operador já faz para a Mari (Consulta de cobertura, lista
-- branca e travas em portal/). Nenhum clique novo no portal.
-- Regra 20: (1) nenhuma situação nova — a venda continua em "rodar crédito" / "gravar a OS"; (2) ninguém parado: o robô responde em
-- até 2 min (7h–23h) e o "não decidiu" volta ao time pela ficha (0470); (3) a viabilidade não é estado da porta: é dado da venda, gravado
-- só por esta função (robô) ou pelo momento Viabilidade (time); (4) fonte: o portal, lido pelo robô; (5) conferência: cenário X189.
-- Desempenho: pendentes ganha uma leitura de vendas (índice por status; hoje 1 candidata), só quando não há conversa — sem impacto em tela.

begin;

-- ───────────── 3. gravar o resultado do robô na venda ─────────────
create or replace function public._viab_gravar_venda(p_venda uuid, p_saida jsonb, p_dfv jsonb default null, p_erro text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare v public.vendas; v_op text := p_saida ->> 'resultado'; v_res text; v_dfv text; v_dec text;
        v_uac jsonb := p_saida -> 'unidade_a_confirmar';
begin
  select * into v from public.vendas where id = p_venda;
  if v.id is null then return jsonb_build_object('ok', false, 'motivo', 'venda não encontrada'); end if;
  -- operador ocupado/fora sem DFV: volta para a fila (a tentativa conta no teto do dia)
  if coalesce(p_saida ->> 'retry', '') = 'true' and p_dfv is null then
    update public.vendas set nio_viab_em = null where id = v.id and nio_viab_resultado is null;
    insert into public.operador_consultas (tipo, origem, venda_id, cep, numero, complemento, resultado, decisao, detalhe)
    values ('viabilidade', 'tela', v.id, v.cep, v.numero, v.complemento, 'retry', null, jsonb_build_object('portal', p_saida));
    return jsonb_build_object('ok', true, 'resultado', 'de_volta_na_fila', 'alvo', 'venda');
  end if;
  if coalesce(p_saida ->> 'retry', '') = 'true' then v_op := null; end if;
  v_res := case when v_op = 'viavel' and v_uac is null then 'viavel'
                when v_op = 'sem_viabilidade' then 'sem_viabilidade'
                when v_op = 'complemento_fora_lista' then 'nao_encontrado'
                else 'indisponivel' end;
  v_dfv := public._dfv_veredito(p_dfv);
  v_dec := public.cobertura_decidir(v_op, v_dfv);
  -- só grava se a venda ainda espera a viabilidade do portal (a do time vence; Saída e venda já gravada não mudam)
  update public.vendas set nio_viab_resultado = v_res,
         nio_viab_velocidade = case when v_res = 'viavel' then nullif(p_saida ->> 'velocidade', '') end,
         nio_viab_em = now(), nio_viab_origem = 'niogen',
         nio_viab_endereco_portal = coalesce(nullif(p_saida -> 'endereco' ->> 'resolvido', ''), nio_viab_endereco_portal)
   where id = v.id and status = '0_qualificado' and nio_viab_resultado is null;
  insert into public.nio_viab_log (origem, venda_id, cep, numero, complemento, saida, resultado, erro)
  values ('niogen', v.id, coalesce(v.cep, ''), coalesce(v.numero, ''), v.complemento, p_saida - 'cpf_mascara', v_res,
          coalesce(p_erro, case when v_res = 'indisponivel' then left(coalesce(p_saida ->> 'motivo', v_op, 'portal não decidiu'), 300) end));
  insert into public.operador_consultas (tipo, origem, venda_id, cep, numero, complemento, resultado, decisao, detalhe, ms)
  values ('viabilidade', 'tela', v.id, v.cep, v.numero, v.complemento, coalesce(v_op, 'nao_decidiu'), v_dec,
          jsonb_build_object('portal', p_saida - 'cpf_mascara' - 'pedido_portal', 'dfv_veredito', v_dfv), nullif(p_saida ->> 'ms', '')::int);
  if p_dfv is not null then
    insert into public.operador_consultas (tipo, origem, venda_id, cep, numero, complemento, resultado, decisao, detalhe)
    values ('dfv', 'tela', v.id, v.cep, v.numero, v.complemento, v_dfv, v_dec, p_dfv - 'opcoes' - 'unidades');
  end if;
  return jsonb_build_object('ok', true, 'alvo', 'venda', 'resultado', v_res, 'operador', v_op, 'dfv', v_dfv, 'decisao', v_dec);
end $$;
revoke all on function public._viab_gravar_venda(uuid, jsonb, jsonb, text) from public, anon, authenticated;
grant execute on function public._viab_gravar_venda(uuid, jsonb, jsonb, text) to service_role;

-- ───────────── 2. gravar: id de venda vai para a venda (o resto igual à produção de 02/12) ─────────────
CREATE OR REPLACE FUNCTION public.mari_viab_gravar(p_conversa uuid, p_saida jsonb, p_dfv jsonb DEFAULT NULL::jsonb, p_erro text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_res text; v_op text := p_saida->>'resultado'; v_dfv text; v_dec text; c record; v_conf text;
        v_uac jsonb := p_saida -> 'unidade_a_confirmar';   -- 0233: viável na fachada com a unidade emprestada
        v_bateu text;                                      -- 0343: a unidade da lista que bate com o complemento da conversa
begin
  -- 0473: venda sem conversa na fila do robô — o n8n devolve o id que recebeu de mari_viab_pendentes (o da venda)
  if not exists (select 1 from public.mari_conversas where id = p_conversa)
     and exists (select 1 from public.vendas where id = p_conversa) then
    return public._viab_gravar_venda(p_conversa, p_saida, p_dfv, p_erro);
  end if;
  if coalesce(p_saida->>'retry', '') = 'true' and p_dfv is null then
    update public.mari_conversas set nio_viab_em = null, viab_consultas = greatest(viab_consultas - 1, 0)
     where id = p_conversa and nio_viab_resultado is null;
    return jsonb_build_object('ok', true, 'resultado', 'de_volta_na_fila');
  end if;
  if coalesce(p_saida->>'retry', '') = 'true' then v_op := null; end if;   -- portal não decidiu; o DFV pode decidir
  -- 0343: viável na fachada, mas o cliente já deu uma unidade que ESTÁ na lista (o complemento chegou depois da consulta)
  if v_op = 'viavel' and v_uac is not null and jsonb_typeof(p_saida->'opcoes'->'lista') = 'array' then
    select u into v_bateu
      from public.mari_conversas mc, jsonb_array_elements_text(p_saida->'opcoes'->'lista') u
     where mc.id = p_conversa and public._unidade_chave(mc.complemento) <> ''
       and public._unidade_chave(u) = public._unidade_chave(mc.complemento)
     limit 1;
  end if;
  -- 0383 (Michele, L-82): popup "já existe um pedido (Nova Fibra) em andamento para o endereço" — a rede chega; o que trava é o
  -- pedido de lá. O portal não decidiu a viabilidade (o DFV decide) e a conversa fica marcada: nio_pedido_aberto = 'endereco'.
  v_res := case v_op when 'viavel' then 'viavel' when 'sem_viabilidade' then 'sem_viabilidade'
                     when 'complemento_fora_lista' then 'nao_encontrado' else 'indisponivel' end;
  v_dfv := public._dfv_veredito(p_dfv);
  v_dec := public.cobertura_decidir(v_op, v_dfv);   -- rua_divergente = portal não decidiu: o DFV decide (a Mari segue o fluxo normal)
  -- 0202: portal em outra rua, ou portal "sem viabilidade" com a própria fachada viável no DFV → o time confere a rua
  v_conf := case when v_op = 'rua_divergente' then 'rua_divergente'
                 when v_op = 'sem_viabilidade' and p_dfv ->> 'match' = 'exato' and coalesce(p_dfv ->> 'fonte', '') <> 'base_congelada'
                 then 'portal_nao_dfv_exato' end;
  update public.mari_conversas set nio_viab_resultado = v_res,
         nio_viab_velocidade = case when v_res = 'viavel' then nullif(p_saida->>'velocidade', '') end,
         nio_viab_em = now(), cobertura_decisao = v_dec, cobertura_em = now(),
         cobertura_detalhe = jsonb_strip_nulls(jsonb_build_object(
           'portal', v_op, 'dfv', v_dfv, 'velocidade', p_saida->>'velocidade',
           'portal_texto', p_saida->'endereco'->>'viabilidade', 'portal_motivo', p_saida->>'motivo',
           'unidades', case when v_op = 'complemento_fora_lista' or v_uac is not null then p_saida->'opcoes'->'lista' end,
           'unidade_a_confirmar', case when v_uac is not null and v_bateu is null then true end,   -- 0343: bateu → não há o que confirmar
           'unidade_cliente', v_bateu,                                                          -- 0343
           'dfv_fachadas_cep', p_dfv->'total_fachadas_no_cep', 'dfv_fonte', coalesce(p_dfv->>'fonte', case when p_dfv is not null then 'ao_vivo' end),
           'dfv_match', p_dfv->>'match', 'portal_endereco', p_saida->'endereco'->>'resolvido', 'conferir_rua', v_conf))
   where id = p_conversa
  returning id, cep, numero, complemento, venda_id into c;
  if c.id is null then return jsonb_build_object('ok', false, 'motivo', 'conversa não encontrada'); end if;
  if v_op = 'pedido_endereco' then   -- 0383
    update public.mari_conversas set nio_pedido_aberto = 'endereco', nio_pedido_aberto_em = now(),
           cobertura_detalhe = coalesce(cobertura_detalhe, '{}'::jsonb) || jsonb_build_object('pedido_endereco', true)
     where id = p_conversa;
  end if;
  if v_conf is not null then
    perform public._cobertura_rua_marcar(p_conversa, v_conf, p_saida->'endereco'->>'resolvido', p_saida->'endereco'->>'esperado',
                                         p_dfv->'fachada'->>'logradouro', 'mari_viab_gravar');
  elsif v_op is not null then   -- o portal decidiu de novo sem conflito: a conferência pendente fecha sozinha
    update public.mari_conversas set rua_conferir_em = null where id = p_conversa and rua_conferir_em is not null;
  end if;
  -- 0233: unidade a confirmar. Viável com a unidade emprestada → o cliente escolhe (a Mari mostra a lista); o portal sem
  -- NENHUMA unidade cadastrada → o time pede o cadastro à Nio. A unidade do cliente bateu → a conferência fecha sozinha.
  if v_op = 'viavel' and v_uac is not null and v_bateu is null then   -- 0343: só quando a unidade do cliente não está na lista
    perform public._cobertura_unidade_marcar(p_conversa, 'escolher', p_saida->'opcoes'->'lista', v_uac->>'informada', v_uac->>'usada', 'mari_viab_gravar');
  elsif v_op = 'complemento_fora_lista' and p_saida->'opcoes'->>'situacao' = 'nenhuma' then
    perform public._cobertura_unidade_marcar(p_conversa, 'sem_cadastro', '[]'::jsonb, c.complemento, null, 'mari_viab_gravar');
  elsif v_op = 'viavel' then
    update public.mari_conversas set unidade_conferir_em = null where id = p_conversa and unidade_conferir_em is not null;
  end if;
  insert into public.nio_viab_log (origem, conversa_id, cep, numero, complemento, saida, resultado, erro)
  values ('mari', p_conversa, c.cep, c.numero, c.complemento, p_saida - 'cpf_mascara', v_res,
          coalesce(p_erro, case when v_res = 'indisponivel' and v_op is distinct from 'pedido_endereco' then left(coalesce(p_saida->>'motivo', v_op, 'portal não decidiu'), 300) end));
  insert into public.operador_consultas (tipo, origem, conversa_id, venda_id, cep, numero, complemento, resultado, decisao, detalhe, ms)
  values ('viabilidade', 'mari', p_conversa, c.venda_id, c.cep, c.numero, c.complemento, coalesce(v_op, 'nao_decidiu'), v_dec,
          jsonb_build_object('portal', p_saida - 'cpf_mascara' - 'pedido_portal', 'dfv_veredito', v_dfv), nullif(p_saida->>'ms', '')::int);
  if p_dfv is not null then
    insert into public.operador_consultas (tipo, origem, conversa_id, venda_id, cep, numero, complemento, resultado, decisao, detalhe)
    values ('dfv', 'mari', p_conversa, c.venda_id, c.cep, c.numero, c.complemento, v_dfv, v_dec, p_dfv - 'opcoes' - 'unidades');
  end if;
  return jsonb_build_object('ok', true, 'resultado', v_res, 'operador', v_op, 'dfv', v_dfv, 'decisao', v_dec, 'conferir_rua', v_conf,
                            'unidade_cliente', v_bateu);
end $function$;

-- ───────────── 1. pendentes: sem conversa esperando, uma venda sem conversa (o resto igual à produção de 02/12) ─────────────
CREATE OR REPLACE FUNCTION public.mari_viab_pendentes(p_limite integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  -- Teto por telefone: mais de 3 conversas consultadas em 7 dias → não consulta (marca para não voltar à fila).
  -- 0137: conta ENDEREÇOS diferentes (CEP+nº), não conversas — quem volta ao mesmo endereço não pesa (teste do Ricardo, 12/11 09h).
  update public.mari_conversas c set nio_viab_em = now(), cobertura_decisao = 'indefinida',
         cobertura_detalhe = jsonb_build_object('teto', 'telefone: 3 endereços diferentes consultados em 7 dias'), cobertura_em = now()
   where c.nio_viab_em is null and c.updated_at > now() - interval '12 hours'
     and (select count(distinct (regexp_replace(coalesce(o.cep, ''), '\D', '', 'g'), btrim(coalesce(o.numero, ''))))
            from public.mari_conversas o
           where o.telefone = c.telefone and o.viab_consultas > 0 and o.cobertura_em > now() - interval '7 days'
             and (regexp_replace(coalesce(o.cep, ''), '\D', '', 'g'), btrim(coalesce(o.numero, '')))
                 is distinct from (regexp_replace(coalesce(c.cep, ''), '\D', '', 'g'), btrim(coalesce(c.numero, '')))) >= 3;
  with alvo as (
    select c.id from public.mari_conversas c
     where regexp_replace(coalesce(c.cep, ''), '\D', '', 'g') ~ '^\d{8}$'
       and nullif(btrim(coalesce(c.numero, '')), '') is not null
       and c.nio_viab_em is null
       and c.viab_consultas < 3                       -- teto por conversa: 3 endereços
       and coalesce(c.telefone, '') !~ '^55000000'    -- telefones de teste (bateria) nunca vão ao operador
       and coalesce(c.nao_contatar, false) = false
       and coalesce(c.dentro_area, true)
       and c.updated_at > now() - interval '12 hours'
       and (c.venda_id is null or c.handoff_em > now() - interval '12 hours')
     order by c.updated_at desc
     limit greatest(1, least(p_limite, 5))
     for update skip locked
  ), marcadas as (
    update public.mari_conversas c set nio_viab_em = now(), viab_consultas = c.viab_consultas + 1
      from alvo where c.id = alvo.id
    returning c.id, c.cep, c.numero, c.complemento, c.cidade, c.uf,
              coalesce(nullif(btrim(c.dados ->> 'rua_confirmada'), ''), nullif(btrim(c.dados ->> 'rua_informada'), ''),
                       nullif(btrim(c.endereco_cep ->> 'logradouro'), '')) as rua
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'conversa_id', id,
           'cep', regexp_replace(cep, '\D', '', 'g'),
           'numero', btrim(numero),
           'complemento', case when complemento ~* '(ap|apto|apartamento|bloco|bl|sala|loja|casa\s+[a-z0-9]\b|fundos|\d)' and complemento !~* '^\s*(casa|nenhum|nao|não|sem)\s*$'
                               then left(btrim(complemento), 60) else '' end,
           'uf', coalesce(uf, 'MG'), 'municipio', upper(coalesce(cidade, '')),
           'logradouro_esperado', coalesce(left(rua, 120), ''))), '[]'::jsonb)   -- 0202: o operador confere a rua do portal
    into v from marcadas;
  -- 0473: nenhuma conversa esperando → uma venda sem conversa (gaveta Nova venda: tela Leads, Parceiro PAP), como a coleta da Mari.
  -- conversa_id = id da venda: é o id que o n8n devolve a mari_viab_gravar, que reconhece a venda.
  if v = '[]'::jsonb then
    with alvo as (
      select x.id from public.vendas x
       where x.status = '0_qualificado'
         and x.nio_viab_resultado is null
         and (x.nio_viab_em is null or x.nio_viab_em < now() - interval '30 minutes')   -- presa: pega e sem resposta
         and regexp_replace(coalesce(x.cep, ''), '\D', '', 'g') ~ '^\d{8}$'
         and nullif(btrim(coalesce(x.numero, '')), '') is not null
         and x.criado_em > now() - interval '30 days'
         and coalesce(x.cliente_whatsapp, '') !~ '^(55)?000000'
         and not exists (select 1 from public.mari_conversas mc where mc.venda_id = x.id)
         and (select count(*) from public.operador_consultas oc
               where oc.venda_id = x.id and oc.tipo = 'viabilidade' and oc.criado_em > now() - interval '24 hours') < 3
       order by x.criado_em desc
       limit 1
       for update skip locked
    ), marcadas as (
      update public.vendas x set nio_viab_em = now() from alvo where x.id = alvo.id
      returning x.id, x.cep, x.numero, x.complemento, x.cidade, x.uf, x.logradouro
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'conversa_id', id, 'venda_id', id, 'alvo', 'venda',
             'cep', regexp_replace(cep, '\D', '', 'g'),
             'numero', btrim(numero),
             'complemento', case when complemento ~* '(ap|apto|apartamento|bloco|bl|sala|loja|casa\s+[a-z0-9]\b|fundos|\d)' and complemento !~* '^\s*(casa|nenhum|nao|não|sem)\s*$'
                                 then left(btrim(complemento), 60) else '' end,
             'uf', coalesce(uf, 'MG'), 'municipio', upper(coalesce(cidade, '')),
             'logradouro_esperado', coalesce(left(logradouro, 120), ''))), '[]'::jsonb)
      into v from marcadas;
  end if;
  return v;
end $function$;

commit;
