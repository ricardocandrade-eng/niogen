-- NIOGEN | supabase/migrations/0481_resposta_automatica_nao_e_cliente.sql | 03/12/2026 — Claude Code / Opus 5.5
-- Caso L-186 (Fila Vero) — Ricardo, 03/12: "Avalie a Mari no lead L-186" → "Sim, conserta".
-- O que mudou: a Mari mandou a retomada e, 7 s depois, chegou a resposta automática do WhatsApp Business da cliente (menu do salão
-- dela). O banco contou como "o cliente respondeu": a Retomada fechou, a Mari respondeu ao robô e o lead ficou parado desde 18/11, em
-- Saída "Sem resposta", sem D3, ligação, D7 nem D15. Agora essa mensagem vira nota do sistema e nada muda.
--   · _resposta_automatica (nova): reconhece pela hora (até 10 min depois de mensagem nossa, sem fala do cliente no meio) e pelo texto
--     (frase de robô ou menu numerado); nunca para pedido de parar ou "não tenho interesse".
--   · mari_entrada__nucleo (a casca mari_entrada não muda — porta em sombra): checa antes de qualquer reabertura; devolve silêncio.
--   · mari_registrar_turno (guard do n8n, conversa com o time): a mesma checagem.
-- Cinco regras (20): 1) o lead mantém etapa, situação, vez e prazo que tinha — nada muda; 2) a Retomada/cadência segue, então o lead
-- não fica parado (era a falha); 3) não muda estado nenhum — só grava a nota; 4) a conversa segue sendo a fonte; 5) não cria estado,
-- tabela nem número: sem item novo em conferencia_itens(). Cenário X196. Desempenho: 1 leitura do último turno por mensagem recebida.

begin;

-- Devolve a conversa quando o texto é a resposta automática do WhatsApp do cliente (WhatsApp Business: saudação, menu, horário);
-- nulo quando não é. Só vale logo depois de uma mensagem NOSSA (Mari ou time, até 10 min), sem fala do cliente no meio, e nunca para
-- pedido de parar ou "não tenho interesse" — esses seguem pelo caminho de sempre.
create or replace function public._resposta_automatica(p_conversa uuid, p_texto text)
returns uuid
language plpgsql
stable
set search_path to 'public'
as $function$
declare
  t text := translate(lower(coalesce(p_texto, '')), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc');
  v_ult public.mari_turnos;
  v_menu int;
begin
  if p_conversa is null or length(btrim(t)) < 60 then return null; end if;
  if public._mari_optout(p_texto) or t ~ 'interesse' then return null; end if;
  select * into v_ult from public.mari_turnos
   where conversa_id = p_conversa and papel in ('lead', 'mari', 'humano')
   order by created_at desc, id desc limit 1;
  if v_ult.id is null or v_ult.papel = 'lead' or v_ult.created_at < now() - interval '10 minutes' then return null; end if;
  select count(*) into v_menu from regexp_split_to_table(t, E'\n') l
   where l ~ '^\s*[1-9](\s*[-–—).:]|️?⃣)\s*\S';
  if t ~ '(mensagem|resposta) automatica|agradece (o |a )?(seu |sua )?(contato|mensagem)|agradecemos (o |a |pelo |pela )?(seu |sua )?(contato|mensagem)|(escolha|selecione|digite) (uma das|a opcao|o numero da opcao)|em breve (retornaremos|responderemos|entraremos|daremos|te responderemos)|retornaremos (o mais breve|assim que|em breve)|(nosso|o) horario de atendimento|fora do (nosso )?horario|no momento (nao (podemos|estamos|conseguimos)|estamos (ausentes|indisponiveis|fora))'
     or (v_menu >= 2 and t !~ 'r\$|mega|giga|plano|cep') then
    return p_conversa;
  end if;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.mari_entrada__nucleo(p_telefone text, p_nome text, p_texto text, p_canal text DEFAULT 'teste'::text, p_origem text DEFAULT NULL::text, p_chatwoot_conversation_id text DEFAULT NULL::text, p_midia jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_tel  text := regexp_replace(coalesce(p_telefone, ''), '\D', '', 'g');
  v_conv public.mari_conversas;
  v_ts   timestamptz := clock_timestamp();
  v_orig text := case when exists (select 1 from public.config_canais k where k.canal = p_origem) then p_origem end;   -- 0302: lista em config_canais
  v_cw   text := nullif(btrim(coalesce(p_chatwoot_conversation_id, '')), '');
  v_pos  boolean;
  v_opt  boolean;
  v_sil  boolean := false;   -- 0261: silenciada (cliente Nio)
  v_cob  boolean := false;   -- 0279: volta depois de Saída por falta de cobertura (a Mari não responde)
  v_g    uuid;   -- 0155: cliente pediu para parar (SAIR, PARAR…)
  v_posv boolean;   -- 0155: cliente já instalado → pós-venda, com o time
  v_fv   public.fila_vero;   -- 0466: quem recebeu a oferta da Fila Vero e escreve (no número do disparo)
  v_fv_sair boolean := false;
  v_auto uuid;   -- 0481: conversa em que chegou a resposta automática do cliente
begin
  if v_tel !~ '^\d{10,15}$' then
    raise exception 'telefone inválido' using errcode = '22023';
  end if;

  select * into v_conv from public.mari_conversas
   where telefone = v_tel and canal = p_canal and status in ('ativo', 'handoff_realizado')
   for update;

  -- 0481 (L-186, Ricardo 03/12: "Sim, conserta"): a resposta automática do WhatsApp Business do cliente (menu "1 – Agendamentos…",
  -- "agradece seu contato"), chegada logo depois de uma mensagem nossa, não é o cliente: vira nota do sistema, a Mari fica calada e
  -- nada muda — a Retomada não fecha, a Saída não reabre, a Fila Vero não marca "respondeu". Antes ela fechou a Retomada do L-186
  -- e o lead ficou 15 dias parado sem toque nenhum.
  v_auto := public._resposta_automatica(coalesce(v_conv.id,
              (select x.id from public.mari_conversas x where x.telefone = v_tel and x.canal = p_canal and x.status = 'encerrado_ia'
                order by x.updated_at desc limit 1)), p_texto);
  if v_auto is not null then
    insert into public.mari_turnos (conversa_id, papel, texto, pendente)
    values (v_auto, 'sistema', '[resposta automática do WhatsApp do cliente — não conta como resposta: a Retomada, a cadência e a Saída seguem como estavam; a Mari não responde] «' || left(btrim(coalesce(p_texto, '')), 300) || '»', false);
    return jsonb_build_object('conversa_id', v_auto, 'ts', v_ts, 'status', (select x.status from public.mari_conversas x where x.id = v_auto),
                              'silencio', true, 'optout', false, 'pos_venda', false, 'pos_handoff', false, 'nova', false, 'auto_resposta', true);
  end if;

  -- 0155 (D2): quem saiu pelo fim da cadência (encerrado_ia) e volta a escrever reaproveita a mesma linha, no mesmo degrau.
  if not found then
    update public.mari_conversas m
       set status = 'ativo', etapa = 'retomada', cadencia_passo = 'nenhum', cadencia_proximo_em = null,
           ciclo_anterior = jsonb_strip_nulls(jsonb_build_object('motivo', m.handoff_motivo, 'em', m.handoff_em, 'encerrado_em', now(),
                              'origem', 'cliente voltou depois do fim da cadência', 'venda_id', m.venda_id)),
           ciclos_encerrados = coalesce(m.ciclos_encerrados, 0) + 1,
           handoff_motivo = null, handoff_em = null, handoff_briefing = null, chatwoot_resolvida = false, processando_ate = null,
           chatwoot_conversation_id = coalesce(v_cw, m.chatwoot_conversation_id)
     where m.id = (select x.id from public.mari_conversas x
                    where x.telefone = v_tel and x.canal = p_canal and x.status = 'encerrado_ia'
                    order by x.updated_at desc limit 1)
    returning * into v_conv;
    if found then
      insert into public.mari_turnos (conversa_id, papel, texto, pendente)
      values (v_conv.id, 'sistema', '[cliente voltou depois do fim da cadência — a conversa segue de onde parou]', false);
    end if;
  end if;

  if not found then
    insert into public.mari_conversas (telefone, nome_contato, canal, origem, chatwoot_conversation_id)
    values (v_tel, nullif(btrim(p_nome), ''), p_canal,
            coalesce(v_orig, case when p_canal = 'teste' then 'teste' else public._origem_sem_marca(v_tel) end),   -- 0302: nunca mais 'direto' por falta de marca
            p_chatwoot_conversation_id)
    returning * into v_conv;
  elsif v_conv.origem in ('direto', 'desconhecida') and v_orig is not null and v_orig not in ('direto', 'desconhecida', 'teste') then   -- 0302
    -- 0033: conversa que já existia sem origem conhecida ganha a 1ª origem identificada (link (IG)/(FB) ou anúncio).
    update public.mari_conversas set origem = v_orig where id = v_conv.id returning * into v_conv;
  end if;

  -- 0466 (Ricardo, 02/12: conversa no próprio número do disparo): o cliente que recebeu a oferta nos últimos 7 dias e escreve
  -- (toque em "Quero ver a oferta" do A3, ou texto) liga a conversa à linha da fila. A Mari recebe o contexto (rua da base, de
  -- onde veio) num turno de sistema; "Não tenho interesse" vale como pedido de parar. O caminho do link (código FV-) segue
  -- com o gatilho mari_turnos_fila_vero e com o fila_vero_clique_resultado.
  if p_canal = 'whatsapp' and coalesce(p_texto, '') !~ '\(FV-' then
    select f.* into v_fv from public.fila_vero f
     where public._tel_chave(f.telefone) = public._tel_chave(v_tel) and f.conversa_id is null
       and f.status = 'enviado' and f.ultimo_toque_em > now() - interval '7 days'
     order by f.ultimo_toque_em desc limit 1
     for update skip locked;
    if v_fv.id is not null then
      v_fv_sair := public._mari_optout(p_texto) or coalesce(p_texto, '') ~* 'n[aã]o tenho interesse';
      if not v_fv_sair then
        if v_conv.created_at >= now() and coalesce(v_conv.origem, '') <> 'fila_vero' then
          update public.mari_conversas set origem = 'fila_vero' where id = v_conv.id returning * into v_conv;
        end if;
        insert into public.mari_turnos (conversa_id, papel, texto, pendente)
        values (v_conv.id, 'sistema', '[Fila Vero: cliente antigo da equipe respondeu à oferta da fibra Nio que recebeu neste WhatsApp (template '
                || coalesce(v_fv.template, '?') || ', oferta "' || coalesce(v_fv.lugar, '') || '"). Endereço da base: '
                || coalesce(v_fv.lugar, 'sem endereço') || '. Confirme se é esse o endereço e siga a viabilidade. '
                || 'Não citar de onde veio o contato além de "você já foi cliente de internet com a nossa equipe".]', false);
        update public.fila_vero set conversa_id = v_conv.id, respondeu_em = coalesce(respondeu_em, now()) where id = v_fv.id;
        perform public.fila_vero_mudar(v_fv.id, 'respondeu', 'respondeu à oferta no número do disparo', 'mari_entrada');
      end if;
    end if;
    -- 0472 (L-927, Ricardo 02/12: "Quando o lead clica em 'Não tenho interesse', a Mari não pode seguir a conversa dessa
    -- forma"): o toque no botão "Não tenho interesse" do template cala a Mari mesmo sem achar a linha "enviado" da fila — a
    -- linha pode já estar em opt_out (o webhook do disparo chegou antes) ou fora do estado esperado. Vale quando a mensagem
    -- inteira é a frase do botão e a conversa nasceu agora ou o telefone está na Fila Vero.
    if v_fv.id is null and coalesce(p_texto, '') ~* '^\s*n[aã]o tenho interesse[\s.!]*$'
       and (v_conv.created_at >= now()
            or exists (select 1 from public.fila_vero f2 where public._tel_chave(f2.telefone) = public._tel_chave(v_tel))) then
      v_fv_sair := true;
    end if;
  end if;

  if v_conv.status = 'handoff_realizado' and p_canal = 'whatsapp' and v_cw is not null
        and v_conv.chatwoot_conversation_id is distinct from v_cw then
    perform public._mari_fechar_ciclo(v_conv.id, 'nova conversa no Chatwoot (' || v_cw || ')');
    update public.mari_conversas set chatwoot_conversation_id = v_cw
     where id = v_conv.id returning * into v_conv;
  end if;
  -- 0259 (A4, conferência da sombra): também com a conversa ATIVA (ex.: Saída "pode voltar", que fica ativa) — o cliente escreveu
  -- numa conversa nova do Chatwoot e o NIOGEN seguia mandando etiquetas, notas, mensagens e "resolver" na antiga, já resolvida.
  if p_canal = 'whatsapp' and v_cw is not null and v_conv.chatwoot_conversation_id is distinct from v_cw then
    insert into public.mari_turnos (conversa_id, papel, texto, pendente)
    values (v_conv.id, 'sistema', '[o cliente escreveu numa conversa nova do Chatwoot (' || v_cw || ', antes ' || coalesce(v_conv.chatwoot_conversation_id, '—')
            || ') — o NIOGEN passa a usar a nova]', false);
    update public.mari_conversas set chatwoot_conversation_id = v_cw, chatwoot_status = 'open', chatwoot_agente = null, chatwoot_time = null,
           chatwoot_etiquetas = '{}'
     where id = v_conv.id returning * into v_conv;
  end if;

  -- 0167 (Ricardo, 13/11; conversa #86): a Mari avisou "sem cobertura" e convidou o cliente a mandar o CEP ou o número certo.
  -- Se ele volta a escrever e ninguém do time assumiu, a conversa reabre na etapa do endereço para a Mari conferir de novo —
  -- até 3 voltas por conversa. dados.sem_cobertura_avisado guarda a hora do veredito: enquanto o endereço for o mesmo, a Mari
  -- sabe que já avisou e não repete; endereço novo zera o veredito (gatilho da 0133) e a consulta sai de novo.
  if v_conv.status = 'handoff_realizado' and v_conv.handoff_motivo = 'sem_cobertura' and v_conv.cobertura_decisao = 'sem_cobertura'
     and v_conv.cobertura_em is not null
     and not coalesce(v_conv.humano_atribuido, false) and v_conv.chatwoot_agente is null and not coalesce(v_conv.nao_contatar, false)
     and coalesce(case when v_conv.dados->>'sem_cobertura_voltas' ~ '^[0-9]+$' then (v_conv.dados->>'sem_cobertura_voltas')::int end, 0) < 3
     and not public._mari_optout(p_texto)
     and not exists (select 1 from public.mari_turnos t
                      where t.conversa_id = v_conv.id and t.papel = 'humano' and t.created_at > v_conv.handoff_em) then
    update public.mari_conversas m
       set status = 'ativo', etapa = 'endereco', handoff_motivo = null, handoff_em = null, handoff_briefing = null,
           chatwoot_resolvida = false,
           dados = coalesce(m.dados, '{}'::jsonb) || jsonb_build_object(
             'sem_cobertura_avisado', floor(extract(epoch from m.cobertura_em))::bigint,
             'sem_cobertura_voltas', coalesce(case when m.dados->>'sem_cobertura_voltas' ~ '^[0-9]+$' then (m.dados->>'sem_cobertura_voltas')::int end, 0) + 1)
     where m.id = v_conv.id
    returning * into v_conv;
    insert into public.mari_turnos (conversa_id, papel, texto, pendente)
    values (v_conv.id, 'sistema', '[cliente voltou a escrever depois do aviso de sem cobertura — a Mari confere o endereço de novo]', false);
  end if;

  -- 0189 (Ricardo, 13/11; conversa #39, Waldir): saiu por recusa (ou por sem contato), clicou no anúncio de novo e a Mari
  -- ficou muda. Recusa não é pedido de parar: quem volta a escrever reabre na retomada, com a Mari. Não reabre se alguém do
  -- time é o dono, se o time falou nas últimas 12 h, se o cliente pediu para parar, nem na despedida logo depois da saída.
  if v_conv.status = 'handoff_realizado' and v_conv.handoff_motivo in ('recusa_compra', 'sem_contato')
     and not coalesce(v_conv.humano_atribuido, false) and v_conv.chatwoot_agente is null and not coalesce(v_conv.nao_contatar, false)
     and not public._mari_optout(p_texto)
     and coalesce(v_conv.handoff_em, '-infinity') < now() - interval '30 minutes'
     and not exists (select 1 from public.mari_turnos t
                      where t.conversa_id = v_conv.id and t.papel = 'humano' and t.created_at > now() - interval '12 hours') then
    perform public._mari_fechar_ciclo(v_conv.id, 'cliente voltou a escrever depois da saída');
    update public.mari_conversas set chatwoot_resolvida = false where id = v_conv.id returning * into v_conv;
  end if;

  -- 0265 (passo 5): a volta do cliente em Saída passa pela porta. "Pode voltar" (recusou, sem resposta…) e escreveu de verdade
  -- (não só "ok, obrigado") mais de 30 min depois da Saída → reabre onde parou, com a Mari. Definitiva, Não contatar e cliente
  -- Nio não reabrem (a tabela diz). Era o ramo "cliente voltou a escrever" do _funil_antes, que saiu.
  -- 0279 (caso Felix, 18/11): Saída dada pelo time por falta de cobertura (fachada ou cidade não atendida) NÃO reabre com a Mari —
  -- ela voltava sem saber o motivo e prometia instalação. O cliente recebe a verdade uma vez; se insistir, a conversa vai ao time.
  if coalesce(v_conv.saida_motivo, '') in ('fachada_nao_atendida', 'cidade_nao_atendida')
     and coalesce(v_conv.funil_destino, 'em_andamento') <> 'em_andamento'
     and not coalesce(v_conv.nao_contatar, false) and not public._mari_optout(p_texto)
     and public._porta_situacao(v_conv.id, null::uuid) = 'saida_pode_voltar' then
    v_cob := true;
    if p_midia is not null or not public._saida_so_confirmacao(p_texto) then
      perform public.porta('cliente_escreveu:sem_cobertura', v_conv.id, null::uuid, jsonb_build_object('texto', p_texto));
      select * into v_conv from public.mari_conversas where id = v_conv.id;
    end if;
  end if;

  -- 0303: Saída "Crédito negado" pediu indicação e o cliente mandou um WhatsApp → anota e agradece; a venda não reabre e a Mari fica calada
  if coalesce(v_conv.saida_motivo, '') = 'credito_negado' and coalesce(v_conv.funil_destino, 'em_andamento') <> 'em_andamento'
     and not coalesce(v_conv.nao_contatar, false) and public._ind_tem_telefone(p_texto)
     and public._ind_resposta_saida(v_conv, p_texto) is not null then
    v_cob := true;
    select * into v_conv from public.mari_conversas where id = v_conv.id;
  end if;

  -- 0383 (L-82, Michele, #76 — Ricardo, 24/11: "Sim, repasse direto"): quem volta a escrever em Saída definitiva, em Saída
  -- "Já tem pedido Nio" (CPF ou endereço) ou com a venda na OS/instalação NÃO fala com a Mari: o contexto está no que o time fez
  -- (outros CPFs, protocolos, o pedido de outra revenda) e o modelo reabria a venda e prometia o que não pode. O cliente recebe uma
  -- fala fixa (uma vez a cada 12 h) e a conversa abre para o time com nota; a situação não muda. "Ok/obrigado" fica só em silêncio.
  if not v_cob and coalesce(v_conv.canal, '') = 'whatsapp' and not coalesce(v_conv.nao_contatar, false) and not public._mari_optout(p_texto)
     and coalesce(v_conv.funil_destino, '') <> 'teste_duplicada'
     and (v_conv.status = 'ativo' or coalesce(v_conv.funil_destino, 'em_andamento') <> 'em_andamento') then
    declare v_s text := public._porta_situacao(v_conv.id, null::uuid);
    begin
      if (v_s = 'saida_definitiva' and not (public._mari_retoma_saida(v_conv) and (p_midia is not null or not (public._saida_so_confirmacao(p_texto) or public._norm_resposta(p_texto) in ('confirmo', 'tudo certo') or public._saida_so_negacao(p_texto)))))
         or (v_s = 'saida_pode_voltar' and coalesce(v_conv.saida_motivo, '') in ('pedido_nio_cpf', 'pedido_nio_endereco'))
         or (v_conv.status = 'ativo' and v_s in ('qualificado_os', 'instalacao_agendar', 'instalacao_aguardando', 'instalacao_pendencia')) then
        v_cob := true;
        if p_midia is not null or not (public._saida_so_confirmacao(p_texto) or public._norm_resposta(p_texto) in ('confirmo', 'tudo certo') or (v_s like 'saida%' and public._saida_so_negacao(p_texto))) then
          perform public.porta('cliente_escreveu:ao_time', v_conv.id, null::uuid, jsonb_build_object('texto', p_texto));
          select * into v_conv from public.mari_conversas where id = v_conv.id;
        end if;
      end if;
    end;
  end if;

  if not v_cob and coalesce(v_conv.funil_destino, 'em_andamento') not in ('em_andamento', 'instalada', 'teste_duplicada')
     and not coalesce(v_conv.nao_contatar, false) and not public._mari_optout(p_texto)
     and (p_midia is not null or not public._saida_so_confirmacao(p_texto))
     and coalesce(v_conv.saida_em, v_conv.funil_destino_em, '-infinity') < now() - interval '30 minutes'   -- 0189: despedida não reabre
     and public._porta_situacao(v_conv.id, null::uuid) = 'saida_pode_voltar' then
    perform public.porta('cliente_escreveu', v_conv.id, null::uuid, jsonb_build_object('acao', 'reabrir'));
    select * into v_conv from public.mari_conversas where id = v_conv.id;
  end if;

  -- 0261 (Ricardo, 17/11: "Cliente já é Nio, em qualquer situação, educadamente a Mari encerra a conversa, pedindo para procurar os
  -- canais oficiais. Se depois de alguns minutos o cliente insistir, silencie a conversa. Somos uma revenda da Nio"): conversa em
  -- "já é cliente Nio" em que já houve a despedida (a própria Mari deu a Saída, ou falamos depois dela) e o cliente escreve de novo → silenciada.
  if coalesce(v_conv.funil_destino, '') = 'ja_cliente_nio' and coalesce(v_conv.quadro_encerrada_motivo, '') <> 'suporte_nio'
     and (v_conv.handoff_motivo = 'ja_cliente_nio' or v_conv.ciclo_anterior ->> 'motivo' = 'ja_cliente_nio'   -- a Mari se despediu ao dar a Saída
          or exists (select 1 from public.mari_turnos t where t.conversa_id = v_conv.id and t.papel in ('mari', 'humano')
                      and t.created_at > coalesce(v_conv.funil_destino_em, v_conv.handoff_em, v_conv.created_at))) then
    -- 0265: o silêncio é da porta (cliente_escreveu em "Cliente Nio")
    perform public.porta('cliente_escreveu', v_conv.id, null::uuid, jsonb_build_object('acao', 'silenciar'));
    select * into v_conv from public.mari_conversas where id = v_conv.id;
  end if;
  -- 0261: silenciada (cliente Nio) = a Mari não responde, e o time também não (situação 15: ninguém)
  v_sil := coalesce(v_conv.quadro_encerrada_motivo, '') = 'suporte_nio' or v_cob;

  v_pos := public._mari_pos_handoff(v_conv);

  -- 0250 (H2): Não contatar gravado no NIOGEN cala a Mari, mesmo que tirem a etiqueta à mão no Chatwoot
  v_opt  := public._mari_optout(p_texto) or coalesce(v_conv.nao_contatar, false) or v_fv_sair;   -- 0466: "Não tenho interesse" da oferta
  v_posv := coalesce(v_conv.funil_destino, '') = 'instalada';

  insert into public.mari_turnos (conversa_id, papel, texto, pendente, midia)
  values (v_conv.id, 'lead', coalesce(p_texto, ''), (v_conv.status = 'ativo' or v_pos) and not v_opt and not v_posv and not v_sil, public._midia_ok(p_midia));

  update public.mari_conversas
     set ultima_entrada_ts = v_ts,
         ultima_msg_lead_at = now(),
         nome_contato = coalesce(nome_contato, nullif(btrim(p_nome), '')),
         -- 0155: a trava "resolvida" da cadência cai quando o cliente escreve e a conversa segue em andamento
         chatwoot_resolvida = case when coalesce(funil_destino, 'em_andamento') = 'em_andamento' then false else chatwoot_resolvida end
   where id = v_conv.id;

  if v_opt and not coalesce(v_conv.nao_contatar, false) then perform public.conversa_nao_contatar(v_conv.id, 'cliente escreveu: ' || left(btrim(coalesce(p_texto, '')), 40)); end if;
  if v_posv and not v_opt then perform public._mari_pos_venda(v_conv.id); end if;

  return jsonb_build_object(
    'conversa_id', v_conv.id,
    'ts', v_ts,
    'status', v_conv.status,
    'silencio', (v_conv.status <> 'ativo' and not v_pos) or v_opt or v_posv or v_sil,
    'optout', v_opt, 'pos_venda', v_posv,   -- em handoff: humano conduz, Mari calada (salvo a janela 0061)
    'pos_handoff', v_pos,
    'nova', v_conv.created_at >= now() - interval '1 second');
end;
$function$;

CREATE OR REPLACE FUNCTION public.mari_registrar_turno(p_telefone text, p_nome text, p_texto text, p_papel text, p_canal text DEFAULT 'whatsapp'::text, p_chatwoot_conversation_id text DEFAULT NULL::text, p_midia jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_tel  text := regexp_replace(coalesce(p_telefone, ''), '\D', '', 'g');
  v_txt  text := btrim(coalesce(p_texto, ''));
  v_conv public.mari_conversas;
  v_link text;
  v_venda record;
  v_capt text;
begin
  if p_papel not in ('lead', 'humano') then
    raise exception 'papel inválido: % (use lead | humano)', p_papel using errcode = '22023';
  end if;
  if v_tel !~ '^\d{10,15}$' then
    raise exception 'telefone inválido' using errcode = '22023';
  end if;
  if v_txt = '' then
    return jsonb_build_object('ignorado', true, 'motivo', 'texto vazio');
  end if;

  select * into v_conv from public.mari_conversas
   where telefone = v_tel and canal = p_canal and status in ('ativo', 'handoff_realizado')
   for update;

  if not found then
    insert into public.mari_conversas (telefone, nome_contato, canal, origem, chatwoot_conversation_id)
    values (v_tel, nullif(btrim(p_nome), ''), p_canal,
            case when p_canal = 'teste' then 'teste' else public._origem_sem_marca(v_tel) end, p_chatwoot_conversation_id)   -- 0302
    returning * into v_conv;
  end if;

  -- 0481 (L-186): resposta automática do WhatsApp do cliente não é fala dele — nota do sistema, nada muda.
  if p_papel = 'lead' and public._resposta_automatica(v_conv.id, v_txt) is not null then
    insert into public.mari_turnos (conversa_id, papel, texto, pendente)
    values (v_conv.id, 'sistema', '[resposta automática do WhatsApp do cliente — não conta como resposta: a Retomada, a cadência e a Saída seguem como estavam; a Mari não responde] «' || left(btrim(coalesce(v_txt, '')), 300) || '»', false);
    return jsonb_build_object('ignorado', true, 'motivo', 'resposta automática do WhatsApp do cliente', 'conversa_id', v_conv.id);
  end if;

  if p_papel = 'humano' then
    if exists (select 1 from public.mari_turnos
                where conversa_id = v_conv.id and papel = 'mari'
                  and (btrim(texto) = v_txt or position(v_txt in texto) > 0)
                  and created_at > now() - interval '10 minutes') then
      return jsonb_build_object('ignorado', true, 'motivo', 'eco da Mari', 'conversa_id', v_conv.id);
    end if;
    if exists (select 1 from public.mari_turnos
                where conversa_id = v_conv.id and papel = 'humano'
                  and btrim(texto) = v_txt and created_at > now() - interval '1 minute') then
      return jsonb_build_object('ignorado', true, 'motivo', 'repetido', 'conversa_id', v_conv.id);
    end if;
  end if;

  insert into public.mari_turnos (conversa_id, papel, texto, pendente, tags, midia)
  values (v_conv.id, p_papel, v_txt, false, jsonb_build_object('sem_resposta', true),
          case when p_papel = 'lead' then public._midia_ok(p_midia) end);

  if p_papel = 'lead' then
    update public.mari_conversas
       set ultima_msg_lead_at = now(),
           nome_contato = coalesce(nome_contato, nullif(btrim(p_nome), ''))
     where id = v_conv.id;
  end if;

  -- 0027: link da biometria mandado pelo atendente → venda da conversa.
  if p_papel = 'humano' then
    v_link := substring(v_txt from '(https://ged360\.niointernet\.com\.br/brprontopdv/pdv-mobile/biometria/login/[A-Za-z0-9_-]+)');
    if v_link is not null then
      select v.id, v.status, v.biometria_status, v.biometria_link, v.nio_pedido into v_venda
        from public.vendas v where v.id = v_conv.venda_id for update;
      if not found then
        v_capt := 'conversa sem venda no NIOGEN';
      elsif v_venda.status <> '0_qualificado' or v_venda.biometria_status = 'validada' then
        v_capt := 'venda já passou da biometria';
      elsif v_venda.biometria_link is not distinct from v_link and v_venda.biometria_status in ('pendente', 'com_risco') then
        v_capt := 'mesmo link já registrado';
      elsif coalesce(btrim(v_venda.nio_pedido), '') <> '' then
        -- 0032: o pedido já definiu a biometria (pendente) e a contagem (hora do pedido). O link colado só fica
        -- guardado como referência, se a venda ainda não tiver um; nada mais muda.
        if v_venda.biometria_link is null then
          update public.vendas set biometria_link = v_link where id = v_venda.id;
          insert into public.eventos_venda (venda_id, tipo, detalhe)
          values (v_venda.id, 'biometria_link', jsonb_build_object(
            'origem', 'chatwoot', 'conversa_id', v_conv.id, 'so_referencia', true));
          v_capt := 'link guardado (o pedido já define a contagem)';
        else
          v_capt := 'pedido já registrado (link não muda a contagem)';
        end if;
      else
        -- 0032: fallback — sem nº do pedido no NIOGEN, o link colado ainda marca a biometria pendente e a contagem.
        update public.vendas
           set biometria_link = v_link,
               biometria_status = case when biometria_status = 'com_risco' then 'com_risco' else 'pendente' end,
               biometria_link_enviado_em = now()
         where id = v_venda.id;
        insert into public.eventos_venda (venda_id, tipo, detalhe)
        values (v_venda.id, 'biometria_link', jsonb_build_object(
          'origem', 'chatwoot', 'conversa_id', v_conv.id, 'reenvio', v_venda.biometria_link is not null));
        v_capt := case when v_venda.biometria_link is null then 'link registrado' else 'link trocado (reenvio)' end;
      end if;
    end if;
  end if;

  return jsonb_strip_nulls(jsonb_build_object('ignorado', false, 'conversa_id', v_conv.id, 'papel', p_papel,
                                              'biometria_link', v_capt));
end;
$function$;

commit;
