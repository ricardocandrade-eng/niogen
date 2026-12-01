-- NIOGEN | supabase/migrations/0457_aviso_nao_sai_por_cima_da_pessoa.sql | 01/12/2026 — Claude Code / Fable 5.2
-- Ricardo, 01/12 (caso L-641): "ainda estávamos coletando os dados do cliente, fazendo as consultas de crédito, viabilidade e o
-- sistema disparou duas mensagens automáticas no meio da conversa com o humano (...) E o plano que eu ainda não havia coletado
-- ficou perdido entre as mensagens automáticas. Precisamos pensar em alguma trava" → proposta em 3 pontos → "Pode escrever essa
-- correção proposta por você".
-- O que houve: 12h02:25 crédito aprovado gravado pela ficha, com o Ricardo conversando; 12h02:30 saiu "Boa notícia! ✅ … me
-- confirma o plano, a forma…" em nome dele (0327/0366); a venda nasceu sozinha (0356) carimbando o handoff "dados completos", e
-- o gatilho da 0447 mandou o alerta de golpe 1 min depois ("seu pedido segue normal", sem haver pedido).
-- Medido em 14 dias: 54 avisos bo_* enviados, 23 com fala do time nos 10 min anteriores (número inflado: o aviso mandado em
-- nome da pessoa também é gravado como fala do time).
-- O que muda (regra de ouro 6 — "aviso da venda sai sempre" passa a ser "sai sempre, mas nunca por cima de quem está escrevendo"):
--  1) fila (backoffice_acoes_proximas): aviso automático ao cliente (texto bo_*, criado sem pessoa logada) espera enquanto uma
--     pessoa do time escreveu na conversa há menos de N minutos (config_regras.aviso_pessoa_falando, 10 min); teto de 60 min
--     depois de criado — nunca se perde. Botão apertado por pessoa e resposta do time não mudam. O aviso do link da biometria
--     (bo_ged_biometria, lista "livres" da configuração) nunca espera: a Nio acabou de mandar o link e o cliente precisa da
--     instrução na hora — é a mensagem que a pessoa quer que saia enquanto ela faz o pedido no portal.
--  2) aviso do crédito (_credito_avisar): com pessoa conduzindo — ela consultou, ou escreveu há menos de N minutos — o aviso não
--     vai ao cliente; vira nota para a pessoa com o texto pronto. O resultado fica marcado como avisado.
--  3) alerta de golpe: já resolvido na 0461 (01/12, aplicada antes desta) — o gatilho do handoff saiu e o alerta só nasce na OS
--     gravada. Esta migration não toca em _golpe_avisar_handoff.
-- Regra 20: (1) nenhuma situação nova; vez e prazo não mudam · (2) ninguém em silêncio: o aviso segurado tem hora para sair
-- (teto de 60 min) e o do crédito vira nota para quem conduz, com a vez no time · (3) nenhum estado muda por tela; a consequência
-- continua sendo linha em chatwoot_acoes · (4) fontes iguais (crédito: portal; fala do time: mari_turnos) · (5) sem número novo:
-- a fila já é conferida (R3, R7); cenário X176. Regra 15: nada fixo (minutos e liga/desliga em config_regras). Regra 19:
-- desempenho sem impacto em tela — nenhuma view ou função de tela tocada; _pessoa_falando usa o índice (conversa_id, created_at).
-- Volta sem deploy: update config_regras set valor = jsonb_set(valor, '{ligado}', 'false') where chave = 'aviso_pessoa_falando'.
-- Medir em 7 dias: avisos bo_* enviados com fala do time nos 10 min anteriores (hoje 23 de 54 → perto de 0) e quantos foram
-- segurados (payload ? 'segurada') × quantos chegaram ao teto de 60 min; notas "aviso do crédito segurado".

begin;

insert into public.config_regras (chave, valor, descricao)
values ('aviso_pessoa_falando', '{"ligado": true, "minutos": 10, "livres": ["bo_ged_biometria"]}'::jsonb,
        'Aviso automático ao cliente não sai enquanto uma pessoa do time escreveu na conversa há menos de N minutos (0457, L-641). ligado=false volta ao comportamento anterior.')
on conflict (chave) do nothing;

create or replace function public._aviso_pessoa_ligado()
returns boolean language sql stable set search_path = public as $$
  select coalesce((public._bo_cfg('aviso_pessoa_falando', '{"ligado": true}'::jsonb) ->> 'ligado')::boolean, true)
$$;
create or replace function public._aviso_pessoa_minutos()
returns int language sql stable set search_path = public as $$
  select greatest(1, least(60, coalesce((public._bo_cfg('aviso_pessoa_falando', '{"minutos": 10}'::jsonb) ->> 'minutos')::int, 10)))
$$;

-- A última mensagem que uma PESSOA escreveu ao cliente nos últimos N minutos (null = ninguém falando). Aviso automático mandado
-- "em nome da pessoa" também é gravado como papel 'humano': sai da conta pelo texto igual ao de uma ação com texto_chave.
create or replace function public._pessoa_falando(p_conversa uuid)
returns timestamptz language sql stable security definer set search_path = public as $$
  select max(t.created_at)
    from public.mari_turnos t
   where t.conversa_id = p_conversa and t.papel = 'humano'
     and t.created_at > now() - make_interval(mins => public._aviso_pessoa_minutos())
     and not exists (select 1 from public.chatwoot_acoes a
                      where a.conversa_id = t.conversa_id and a.tipo = 'mensagem' and a.payload ->> 'texto_chave' is not null
                        and a.payload ->> 'content' = t.texto and a.criada_em > t.created_at - interval '30 minutes')
$$;
-- Textos que nunca esperam (config_regras.aviso_pessoa_falando.livres).
create or replace function public._aviso_pessoa_livre(p_chave text)
returns boolean language sql stable set search_path = public as $$
  select coalesce(public._bo_cfg('aviso_pessoa_falando', '{}'::jsonb) -> 'livres', '["bo_ged_biometria"]'::jsonb) ? coalesce(p_chave, '')
$$;
revoke all on function public._aviso_pessoa_livre(text) from public, anon, authenticated;
revoke all on function public._pessoa_falando(uuid) from public, anon, authenticated;
revoke all on function public._aviso_pessoa_ligado() from public, anon, authenticated;
revoke all on function public._aviso_pessoa_minutos() from public, anon, authenticated;

-- 1. a fila: aviso automático espera a pessoa parar de escrever (= produção + o bloco 0457)
CREATE OR REPLACE FUNCTION public.backoffice_acoes_proximas(p_limite integer DEFAULT 20)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  a      public.chatwoot_acoes;
  c      public.mari_conversas;
  conta  text := public._bo_cfg('chatwoot_conta', '195428') #>> '{}';
  usr    jsonb := public._bo_cfg('backoffice_cred_usuario', '[]'::jsonb);
  base   text;
  n      int := 0;
  v_fala timestamptz;
  v_min  int := public._aviso_pessoa_minutos();
begin
  if not coalesce((public._bo_cfg('backoffice_chatwoot_ligado', 'true') #>> '{}')::boolean, true) then return; end if;
  -- 0200: resolvida com o time e janela de 24 h fechada → volta para a Mari (varredura barata, a cada rodada de 1 min).
  begin perform public._conversas_volta_mari(); exception when others then
    insert into public.mari_erros (no_n8n, mensagem) values ('_conversas_volta_mari', sqlerrm); end;
  -- 0325 (caso Kell): viabilidade sem cobertura depois dos planos — avisa o cliente que ficou sem aviso.
  begin perform public._cobertura_avisa_veredito(); exception when others then
    insert into public.mari_erros (no_n8n, mensagem) values ('_cobertura_avisa_veredito', sqlerrm); end;
  -- 0229 (revisão dos fluxos, M8): mensagem presa em 'executando' cujo ECO já chegou na conversa saiu de verdade (o n8n só não
  -- conseguiu avisar o banco): fecha como feita, sem reenviar. Casos Joao 11/11 e Michele 13/11 — a mesma resposta 2×, 10 min depois.
  update public.chatwoot_acoes q set status = 'feita', feita_em = coalesce(q.feita_em, now()),
         erro = 'confirmada pelo eco da conversa (o n8n não avisou o banco)'
   where q.status = 'executando' and q.pega_em < now() - interval '10 minutes' and q.tipo = 'mensagem'
     and nullif(btrim(q.payload ->> 'content'), '') is not null
     and exists (select 1 from public.mari_turnos t where t.conversa_id = q.conversa_id and t.papel in ('humano', 'mari')
                  and t.texto = q.payload ->> 'content' and t.created_at >= q.pega_em - interval '1 minute');
  -- 'executando' preso há mais de 10 min (execução caiu no meio) volta para a fila.
  update public.chatwoot_acoes set status = case when tentativas < 3 then 'pendente' else 'erro' end,
         erro = coalesce(erro, 'execução interrompida')
   where status = 'executando' and pega_em < now() - interval '10 minutes';
  for a in
    select x.* from public.chatwoot_acoes x
     where x.status = 'pendente' and x.executar_apos <= now()
       -- 0083: o clique inteiro sai na mesma rodada (o n8n executa etiquetas primeiro e o resto na ordem do id). Só espera
       -- quando uma ação anterior do grupo ainda vai sair mais tarde (mensagem fora do horário) ou está numa rodada anterior.
       and not exists (select 1 from public.chatwoot_acoes y
                        where y.grupo = x.grupo and y.ordem < x.ordem
                          and (y.status = 'executando' or (y.status = 'pendente' and y.executar_apos > now())))
     order by x.executar_apos, x.grupo, x.ordem
     limit greatest(1, least(coalesce(p_limite, 20), 50))
     for update skip locked
  loop
    select * into c from public.mari_conversas where id = a.conversa_id;
    if a.tipo in ('mensagem', 'midia') and coalesce(c.nao_contatar, false) then   -- 0333: a mídia também
      update public.chatwoot_acoes set status = 'cancelada', erro = 'cliente pediu para não ser contatado', feita_em = now() where id = a.id;
      continue;
    end if;
    -- 0457 (L-641, Ricardo 01/12: "o sistema disparou duas mensagens automáticas no meio da conversa com o humano"): aviso
    -- AUTOMÁTICO ao cliente (texto bo_*, criado sem pessoa logada: robô, gatilho, importação) não sai por cima de quem está
    -- escrevendo — espera a pessoa ficar v_min minutos sem escrever. Nunca se perde: 60 min depois de criado, sai de qualquer jeito.
    -- Botão apertado por uma pessoa (criada_por preenchido) e resposta do time saem na hora, como sempre.
    if a.tipo = 'mensagem' and a.criada_por is null and left(coalesce(a.payload ->> 'texto_chave', ''), 3) = 'bo_'
       and not public._aviso_pessoa_livre(a.payload ->> 'texto_chave')
       and a.criada_em > now() - interval '60 minutes' and public._aviso_pessoa_ligado() then
      v_fala := public._pessoa_falando(a.conversa_id);
      if v_fala is not null then
        update public.chatwoot_acoes
           set executar_apos = least(v_fala + make_interval(mins => v_min), criada_em + interval '60 minutes'),
               payload = payload || jsonb_build_object('segurada', coalesce((payload ->> 'segurada')::int, 0) + 1)
         where id = a.id;
        continue;
      end if;
    end if;
    update public.chatwoot_acoes set status = 'executando', tentativas = tentativas + 1, pega_em = now() where id = a.id;
    base := 'https://app.chatwoot.com/api/v1/accounts/' || conta || '/conversations/' || a.chatwoot_conversation_id;
    n := n + 1;
    return next jsonb_build_object(
      'id', a.id, 'tipo', a.tipo, 'momento', a.momento,
      'usuario', (usr ? a.tipo) or coalesce(a.payload ->> 'como', '') = 'humano',   -- 0090: resposta do time sai como pessoa
      'url_base', base,
      'url', base || case a.tipo when 'atribuir' then '/assignments' when 'desatribuir' then '/assignments'
                                 when 'etiquetas' then '/labels' when 'resolver' then '/toggle_status' else '/messages' end,
      'corpo', case a.tipo
                 when 'nota' then jsonb_build_object('content', a.payload ->> 'content', 'message_type', 'outgoing', 'private', true)
                 when 'mensagem' then (a.payload - 'texto_chave' - 'rotulo' - 'template' - 'motivo' - 'como' - 'conta' - 'segurada')
                 -- 0333: foto, documento ou áudio do time — o n8n baixa do bucket (caminho) e manda como anexo (multipart)
                 when 'midia' then jsonb_build_object('content', coalesce(a.payload ->> 'content', ''), 'caminho', a.payload ->> 'caminho',
                                                      'mime', a.payload ->> 'mime', 'nome', a.payload ->> 'nome')
                 when 'etiquetas' then '{}'::jsonb
                 else a.payload end,
      'add', coalesce(a.payload -> 'add', '[]'::jsonb), 'remove', coalesce(a.payload -> 'remove', '[]'::jsonb));
  end loop;
  return;
end;
$function$;

-- 2. aviso do crédito: com pessoa conduzindo, vira nota para ela (= produção + o bloco 0457)
CREATE OR REPLACE FUNCTION public._credito_avisar(p_conversa uuid, p_venda uuid, p_res text, p_formas jsonb, p_origem text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c       public.mari_conversas;
  v       public.vendas;
  g       uuid := gen_random_uuid();
  v_fp    text;
  v_fpcod text;
  v_lib   text[];
  v_chave text;
  v_flag  text;
  v_vars  jsonb := '{}'::jsonb;
  r       jsonb;
  v_formas_txt text;
  v_plano text;
  v_arr   text[];
  v_falta text;
  v_txt   text;
  k       text;
  v_per   text;   -- 0381: preferência de período da instalação
begin
  if p_conversa is not null then
    select * into c from public.mari_conversas where id = p_conversa;
  else
    select * into c from public.mari_conversas where venda_id = p_venda and canal = 'whatsapp' order by created_at desc limit 1;
  end if;
  if c.id is null then return jsonb_build_object('aviso', null, 'motivo', 'sem conversa'); end if;
  if p_venda is not null then select * into v from public.vendas where id = p_venda;
  elsif c.venda_id is not null then select * into v from public.vendas where id = c.venda_id; end if;

  if c.canal <> 'whatsapp' or coalesce(c.chatwoot_conversation_id, '') = '' or coalesce(c.telefone, '') like '5500000000%' then
    return jsonb_build_object('aviso', null, 'motivo', 'sem canal');
  end if;
  -- Saída barra (regra de ouro 6). Não contatar barra dentro do _bo_mensagem (fica "bloqueada", visível na fila).
  if coalesce(v.status, '') = 'saida' or c.saida_motivo is not null or c.quadro_encerrada_motivo is not null
     or (c.funil_destino is not null and c.funil_destino not in ('em_andamento')) then
    return jsonb_build_object('aviso', null, 'motivo', 'em Saída');
  end if;
  -- crédito lido no endereço PADRÃO não vale para o do cliente (0204): o time consulta de novo antes de avisar.
  if p_venda is null and coalesce(c.credito_endereco, '') = 'padrao' and p_res like 'aprovado%' then
    return jsonb_build_object('aviso', null, 'motivo', 'crédito lido no endereço padrão');
  end if;
  -- uma vez: o mesmo aviso (mesmo resultado) nos últimos 30 min não sai de novo — Mari e botão gravando o mesmo crédito.
  if exists (select 1 from public.chatwoot_acoes a
              where a.conversa_id = c.id and a.tipo = 'mensagem' and a.payload ->> 'rotulo' = 'aviso do crédito: ' || p_res
                and a.criada_em > now() - interval '30 minutes' and a.status <> 'cancelada') then
    return jsonb_build_object('aviso', null, 'motivo', 'já avisado');
  end if;

  -- o botão/extensão grava "aprovado" na venda, mas a consulta da Mari (mais detalhada) já disse SÓ CARTÃO ou PARCIAL nesta conversa:
  -- não avisa "aprovado" — a extensão grava "aprovado" sem ler o popup em um caminho (content.js r.e5). Fica a palavra da Mari.
  if p_venda is not null and p_res = 'aprovado' and coalesce(c.credito_resultado, '') in ('aprovado_cartao', 'aprovado_parcial') then
    return jsonb_build_object('aviso', null, 'motivo', 'a venda diz aprovado, a consulta da Mari disse ' || c.credito_resultado || ' — vale a da Mari');
  end if;
  -- a forma que o cliente escolheu durante a conversa (Ricardo); sem ela, a da venda.
  v_fp := coalesce(nullif(c.forma_pagamento, ''), nullif(v.forma_pagamento, ''));
  v_fpcod := case v_fp when 'boleto' then 'BOLETO' when 'cartao' then 'CREDITO' when 'debito' then 'DACC' end;
  v_lib := array(select upper(x) from jsonb_array_elements_text(case when jsonb_typeof(p_formas) = 'array' then p_formas else '[]'::jsonb end) x);

  if p_res in ('aprovado_todas', 'aprovado')
     or (p_res = 'aprovado_parcial' and (v_fpcod is null or v_fpcod = any (v_lib)))
     or (p_res in ('aprovado_cartao', 'so_cartao') and v_fp = 'cartao') then
    v_chave := 'bo_credito_aprovado'; v_flag := 'credito_aprovado_avisado';
    v_vars := jsonb_build_object('forma', case v_fp when 'boleto' then ', no boleto' when 'cartao' then ', no cartão de crédito'
                                                    when 'debito' then ', no débito em conta' else '' end);
    -- 0366 (L-248, Ricardo 23/11): "Nesse balão não pode falar ainda de biometria, porque ele ainda não havia escolhido o plano e nem
    -- a forma de pagamento" — a biometria só sai quando o time faz o pedido no portal. Sem plano ou sem forma, o aviso pede o que falta.
    v_plano := coalesce(nullif(btrim(coalesce(c.plano_escolhido, '')), ''), v.plano_id::text);
    -- 0381 (B4, Parte 3): o link da biometria sai no "Continuar" do crédito, antes da agenda — o aviso pede também a preferência de
    -- período quando falta (só preferência; quem confirma a data é o time). Desliga sem deploy: credito_pede_periodo = 'nao'.
    v_per := case when coalesce((select t.texto from public.config_mari_textos t where t.chave = 'credito_pede_periodo'), 'sim') = 'nao' then 'x'
                  else nullif(btrim(coalesce(c.instalacao_preferencia, v.instalacao_preferencia, v.instalacao_turno, '')), '') end;
    if v_fp is null or v_plano is null or v_per is null then
      v_arr := array(select case x when 'BOLETO' then 'boleto' when 'CREDITO' then 'cartão de crédito' when 'DACC' then 'débito em conta' else lower(x) end
                       from unnest(case when coalesce(array_length(v_lib, 1), 0) = 0 or p_res in ('aprovado_todas', 'aprovado')
                                        then array['BOLETO', 'CREDITO', 'DACC'] else v_lib end) x order by x);
      v_formas_txt := case when array_length(v_arr, 1) > 1
                           then array_to_string(v_arr[1:array_length(v_arr, 1) - 1], ', ') || ' ou ' || v_arr[array_length(v_arr, 1)]
                           else v_arr[1] end;
      v_falta := case when v_fp is null and v_plano is null then 'o plano e a forma de pagamento (' || v_formas_txt || ')'
                      when v_fp is null then 'a forma de pagamento: ' || v_formas_txt
                      when v_plano is null then 'o plano que você escolheu' end;
      if v_per is null then
        v_falta := case when v_falta is null then 'se prefere a instalação de manhã ou à tarde'
                        else replace(v_falta, 'o plano e a forma', 'o plano, a forma') || ' e se prefere a instalação de manhã ou à tarde' end;
      end if;
      v_chave := 'bo_credito_aprovado_falta';
      v_vars := v_vars || jsonb_build_object('falta', v_falta);
    end if;
  elsif p_res = 'aprovado_parcial' then
    v_formas_txt := (select string_agg(case x when 'BOLETO' then 'boleto' when 'CREDITO' then 'cartão de crédito' when 'DACC' then 'débito em conta'
                                              else lower(x) end, ' ou ' order by x) from unnest(v_lib) x);
    if v_formas_txt is null then return jsonb_build_object('aviso', null, 'motivo', 'aprovado parcial sem formas'); end if;
    v_chave := 'bo_credito_forma'; v_flag := 'credito_forma_avisado';
    v_vars := jsonb_build_object('forma', case v_fp when 'boleto' then 'no boleto' when 'cartao' then 'no cartão' else 'no débito em conta' end,
                                 'formas', v_formas_txt);
  elsif p_res in ('aprovado_cartao', 'so_cartao') then
    v_chave := 'bo_credito_cartao'; v_flag := 'credito_cartao_avisado';
  elsif p_res = 'negado' then
    if coalesce(c.credito_consultas, 0) >= 2 then
      return jsonb_build_object('aviso', null, 'motivo', 'negado na 2ª consulta: o time vê com o cliente');
    end if;
    v_chave := 'bo_credito_negado'; v_flag := 'credito_negado_avisado';
  elsif p_res = 'pendente' then
    v_chave := 'bo_credito_pendente'; v_flag := 'credito_pendente_avisado';
  else
    return jsonb_build_object('aviso', null, 'motivo', 'resultado sem aviso automático: ' || coalesce(p_res, '?'));
  end if;
  -- uma vez por conversa: este aviso já saiu (pela Mari ou pelo botão, a qualquer tempo) → não sai de novo. Ex.: a Mari consulta e dá
  -- só cartão; horas depois o BKO grava o mesmo "só cartão" na ficha ou na extensão → nada sai. Resultado novo (negado → parente
  -- aprovado) tem aviso próprio.
  if coalesce((c.dados ->> v_flag)::boolean, false) then
    return jsonb_build_object('aviso', null, 'motivo', 'este resultado já foi avisado nesta conversa');
  end if;

  -- 0457 (L-641, Ricardo 01/12): com uma pessoa do time conduzindo a conversa — foi ela quem consultou (sessão logada) ou ela
  -- escreveu ao cliente nos últimos minutos — o aviso NÃO vai ao cliente: vira nota para a pessoa, com o texto pronto. Quem conduz
  -- decide o que perguntar. O resultado fica marcado como avisado (a Mari não repete). Volta sem deploy: aviso_pessoa_falando.ligado.
  if public._aviso_pessoa_ligado()
     and (coalesce(c.humano_atribuido, false) or coalesce(c.time_atribuido, false) or c.chatwoot_agente is not null)
     and (auth.uid() is not null or public._pessoa_falando(c.id) is not null) then
    select texto into v_txt from public.config_mari_textos where chave = v_chave;
    for k in select jsonb_object_keys(coalesce(v_vars, '{}'::jsonb)) loop
      v_txt := replace(v_txt, '{' || k || '}', coalesce(v_vars ->> k, ''));
    end loop;
    perform public._bo_enfileirar(g, 1, 'credito', coalesce(p_venda, c.venda_id), c, 'nota', jsonb_build_object(
      'content', '💳 Crédito: ' || p_res || '. O aviso automático NÃO foi enviado ao cliente porque há uma pessoa conduzindo a conversa. '
                 || 'Texto pronto, se quiser mandar: «' || coalesce(v_txt, '') || '»',
      'rotulo', 'aviso do crédito segurado: ' || p_res));
    update public.mari_conversas
       set dados = coalesce(dados, '{}'::jsonb) || jsonb_build_object(v_flag, true)
                   || case when v_chave = 'bo_credito_negado' then jsonb_build_object('credito_negado_sistema', true) else '{}'::jsonb end
     where id = c.id;
    return jsonb_build_object('aviso', v_chave, 'status', 'segurado', 'motivo', 'pessoa do time conduzindo a conversa', 'origem', p_origem);
  end if;

  r := public._bo_mensagem(g, 1, 'credito', coalesce(p_venda, c.venda_id), c, v_chave, v_vars, null, null, 'aviso do crédito: ' || p_res);
  -- a nota "📣 já avisou" só na consulta automática da Mari: no botão, quem clicou já sabe e a porta já deixa a nota dela (H5).
  if r ->> 'status' = 'pendente' and p_origem = 'mari' then
    perform public._bo_enfileirar(g, 2, 'credito', coalesce(p_venda, c.venda_id), c, 'nota', jsonb_build_object('content',
      '📣 O NIOGEN já avisou o cliente do crédito (' || case v_chave when 'bo_credito_aprovado' then 'aprovado' || replace(v_vars ->> 'forma', ',', '')
        when 'bo_credito_aprovado_falta' then 'aprovado' || replace(v_vars ->> 'forma', ',', '') || ' — pediu ' || (v_vars ->> 'falta')
        when 'bo_credito_forma' then 'aprovado, mas a forma escolhida não foi liberada — ofereceu ' || (v_vars ->> 'formas')
        when 'bo_credito_cartao' then 'só no cartão — o aviso não fala de outro titular; se o cliente disser que não usa cartão, quem oferece é você'
        when 'bo_credito_negado' then 'negado — ofereceu um parente ou familiar como titular'
        else 'pendente — a Nio responde em até 24 h' end
      || '). Não precisa repetir: siga com a resposta dele.'));
  end if;
  -- a Mari não repete (o 7 · Extrair lê estas flags); no negado com a Mari atendendo, ela passa ao time na próxima fala do cliente.
  if r ->> 'status' in ('pendente', 'repetida') then
    update public.mari_conversas
       set dados = coalesce(dados, '{}'::jsonb) || jsonb_build_object(v_flag, true)
                   || case when v_chave = 'bo_credito_negado' then jsonb_build_object('credito_negado_sistema', true) else '{}'::jsonb end
     where id = c.id;
  end if;
  return jsonb_build_object('aviso', v_chave, 'status', r ->> 'status', 'motivo', r ->> 'motivo', 'origem', p_origem);
end $function$;

commit;
