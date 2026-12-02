-- NIOGEN | supabase/migrations/0466_mari_no_numero_do_disparo.sql | 02/12/2026 — Claude Code
-- Ricardo, 02/12/2026: "Vamos fazer as fases 2 e 4 de uma vez e só religar os disparos após isso" (desenho aprovado em 01/12:
-- "a conversa continua no número do disparo"). O número do disparo (+55 32 2888-0150, WABA 2949716945407409) ganhou a caixa
-- 162399 no Chatwoot e a Mari passa a atender nela. O template novo nio_fv_a3 (texto do A2, botões só de resposta rápida) faz o
-- toque do cliente virar mensagem aqui mesmo — sem número novo, sem "enviar".
-- 1. config fila_vero_mari_no_disparo {ligado}: com a Mari no número, o fila_vero_webhook não agenda mais o texto com o link
--    para o número da Mari (auto-resposta) nem a resposta avulsa ("este número só envia avisos").
-- 2. config fila_vero_ab_a3 {ligado, desde, min_envios, vencedor}: teste A2 x A3, 50/50 entre os "instalado" no 1º toque
--    (decisão do Ricardo, 02/12: vence com 200 envios de cada; medida = conversa com resposta e pedido por 100 entregues).
--    2º toque de quem recebeu o A3 vai no A1. Nasce DESLIGADO: liga quando o nio_fv_a3 estiver aprovado.
-- 3. mari_entrada__nucleo: quem recebeu a oferta nos últimos 7 dias e escreve liga a conversa à linha da fila (origem
--    fila_vero, turno de sistema com a rua da base, fila_vero → respondeu pela porta fila_vero_mudar); "Não tenho interesse"
--    vale como pedido de parar também na conversa da Mari.
-- Regra 20: (1) a linha da fila e a conversa seguem com status, vez e prazo da cadência da Mari; (2) a conversa entra na
-- cadência normal (F1–F5 na janela, D3/D7/D15 por template — copiados para a WABA do disparo); (3) status da fila só por
-- fila_vero_mudar; (4) conversa → NIOGEN; (5) conferência: o item "Fila Vero: quem respondeu tem conversa na Mari" já cobre.
-- Regra 15: liga/desliga e o teste em config_regras. Desempenho: uma busca por telefone na fila_vero por mensagem recebida
-- (índice único em telefone; _tel_chave nos dois lados — ver EXPLAIN no Diário).
-- Definições tiradas da produção (pg_get_functiondef em 02/12) e reescritas inteiras.
begin;

insert into public.config_regras (chave, valor, descricao) values
  ('fila_vero_mari_no_disparo', '{"ligado": false}'::jsonb,
   '0466: a Mari atende no número do disparo (caixa 162399 do Chatwoot); com ligado, o número não manda mais link nem resposta avulsa'),
  ('fila_vero_ab_a3', '{"ligado": false, "desde": null, "min_envios": 200, "vencedor": null}'::jsonb,
   '0466: teste A2 x A3 (conversa no número do disparo) — 50/50 no 1º toque dos "instalado"; vencedor fixa o template')
on conflict (chave) do nothing;

create or replace function public._fv_mari_no_disparo()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((public._fv_cfg('fila_vero_mari_no_disparo') ->> 'ligado')::boolean, false)
$$;

create or replace function public._fv_ab_a3_aberto()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((public._fv_cfg('fila_vero_ab_a3') ->> 'ligado')::boolean, false)
     and (public._fv_cfg('fila_vero_ab_a3') ->> 'vencedor') is null
$$;

create or replace function public._fv_ab_a3_desde()
returns timestamptz language sql stable security definer set search_path = public as $$
  select coalesce(nullif(public._fv_cfg('fila_vero_ab_a3') ->> 'desde', '')::timestamptz, '-infinity'::timestamptz)
$$;

revoke all on function public._fv_mari_no_disparo(), public._fv_ab_a3_aberto(), public._fv_ab_a3_desde() from public, anon;

CREATE OR REPLACE FUNCTION public._fv_template(p_segmento text, p_toque integer, p_template1 text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case
    when p_segmento <> 'instalado' then 'nio_fv_b1'
    when p_toque = 2 then case p_template1 when 'nio_fv_a1' then 'nio_fv_a2' when 'nio_fv_a2' then 'nio_fv_a1'
                                           when 'nio_fv_a3' then 'nio_fv_a1' else 'nio_fv_b1' end   -- 0466: 2º toque do A3 vai no A1
    -- 0466: teste A2 x A3 (conversa no número do disparo) — vencedor dele, senão 50/50 pela contagem do 1º toque
    when public._fv_ab_a3_aberto() then case
      when (select count(*) filter (where template1 = 'nio_fv_a2' and primeiro_toque_em >= public._fv_ab_a3_desde()) from public.fila_vero)
        <= (select count(*) filter (where template1 = 'nio_fv_a3') from public.fila_vero) then 'nio_fv_a2'
      else 'nio_fv_a3' end
    when (public._fv_cfg('fila_vero_ab_a3') ->> 'vencedor') is not null then public._fv_cfg('fila_vero_ab_a3') ->> 'vencedor'
    when (public._fv_cfg('fila_vero_ab') ->> 'vencedor') is not null then public._fv_cfg('fila_vero_ab') ->> 'vencedor'
    when (select count(*) filter (where template1 = 'nio_fv_a1') from public.fila_vero)
       <= (select count(*) filter (where template1 = 'nio_fv_a2') from public.fila_vero) then 'nio_fv_a1'
    else 'nio_fv_a2' end;
$function$;

CREATE OR REPLACE FUNCTION public.fila_vero_rodada(p_max integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ritmo int; v_hoje int; v_resto int; v_rodadas int; v_quota int; v_fim time; v_l timestamp;
        itens jsonb := '[]'::jsonb; r record; n_enc int := 0; v_tpl text; v_prox_a text := public._fv_template('instalado', 1, null);
begin
  if not public._os_pode_gravar() then raise exception 'Só serviço.' using errcode = '42501'; end if;
  -- saídas automáticas (regra 20.2): 2º toque sem clique/resposta há 7 dias → encerrado
  for r in select id from public.fila_vero
            where status = 'enviado' and toques >= 2 and ultimo_toque_em < now() - interval '7 days'
              and clicou_em is null and respondeu_em is null
  loop
    perform public.fila_vero_mudar(r.id, 'encerrado', '2 toques sem resposta (D+7)', 'rodada'); n_enc := n_enc + 1;
  end loop;
  -- respostas em texto no número do disparo → link da Mari (fora da cota)
  for r in select * from public.fila_vero_auto_respostas() where not public._fv_mari_no_disparo() loop   -- 0466
    itens := itens || jsonb_build_object('id', r.id, 'tipo', 'texto', 'telefone', r.telefone,
      'texto', 'Oi! Quem te atende é a Mari, da nossa equipe, pelo WhatsApp da Nio. Toque no link para falar com ela agora: '
               || 'https://niogen.dharmatelecom.com.br/fv.html?t=' || coalesce(upper(substr(r.template, 8)), 'A1') || '&c=' || r.codigo
               || E'\nSe não quiser mais receber, responda SAIR.');
  end loop;
  -- 0300: qualquer outra mensagem no número do disparo → texto curto com o WhatsApp da Mari (1 vez a cada 24 h por telefone)
  for r in select * from public.fila_vero_avulsos_pendentes() where not public._fv_mari_no_disparo() loop   -- 0466
    itens := itens || jsonb_build_object('id', 'a:' || r.telefone, 'tipo', 'texto', 'telefone', r.telefone, 'texto', r.texto);
  end loop;
  if coalesce((public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, false) is not true or not public.fila_vero_dentro_horario() then
    return jsonb_build_object('itens', itens, 'enviar', 0, 'encerrados', n_enc, 'motivo', 'desligado ou fora do horário');
  end if;
  v_ritmo := coalesce((public._fv_cfg('fila_vero_ritmo_dia') #>> '{}')::int, 100);
  v_hoje := public._fv_enviados_hoje();
  v_resto := greatest(0, v_ritmo - v_hoje);
  v_l := now() at time zone 'America/Sao_Paulo';
  v_fim := case when extract(isodow from v_l) = 6 then coalesce((public._fv_cfg('fila_vero_horario') #>> '{sabado,1}')::time, '16:00')
                else coalesce((public._fv_cfg('fila_vero_horario') #>> '{semana,1}')::time, '21:00') end;
  v_rodadas := greatest(1, ceil(extract(epoch from (v_fim - v_l::time)) / 300.0)::int);
  v_quota := least(p_max, ceil(v_resto::numeric / v_rodadas)::int);
  for r in
    with cand as (
      select fv.*, case when fv.status = 'enviado' then 2 else 1 end as toque
        from public.fila_vero fv
       where (fv.reservado_em is null or fv.reservado_em < now() - interval '15 minutes')
         and fv.telefone ~ '^55\d{2}9\d{8}$' and fv.lugar is not null
         and length(split_part(btrim(coalesce(fv.nome, '')), ' ', 1)) >= 2
         and ((fv.status = 'apto' and fv.toques = 0
               and (fv.faixa = 'endereco' or coalesce((public._fv_cfg('fila_vero_prioridade_b') #>> '{}')::boolean, true)))
           or (fv.status = 'enviado' and fv.toques = 1 and fv.ultimo_toque_em < now() - interval '3 days'
               and fv.clicou_em is null and fv.respondeu_em is null and fv.resposta_disparo_em is null
               and coalesce(fv.meta_status, '') <> 'failed'))
         and not exists (select 1 from public.mari_conversas c
                          where c.telefone in (fv.telefone, substr(fv.telefone, 1, 4) || substr(fv.telefone, 6))))
    select * from cand
     order by toque desc, (faixa = 'endereco') desc, md5(codigo)
     limit v_quota
  loop
    update public.fila_vero set reservado_em = now() where id = r.id;
    v_tpl := public._fv_template(r.segmento, r.toque, r.template1);
    if r.segmento = 'instalado' and r.toque = 1 and (public._fv_cfg('fila_vero_ab') ->> 'vencedor') is null then
      v_tpl := v_prox_a;                                   -- A/B: alterna a1/a2 também dentro da rodada
      v_prox_a := case v_prox_a when 'nio_fv_a1' then 'nio_fv_a2' else 'nio_fv_a1' end;
    elsif r.segmento = 'instalado' and r.toque = 1 and public._fv_ab_a3_aberto() then
      v_tpl := v_prox_a;                                   -- 0466: teste A2 x A3, alterna dentro da rodada
      v_prox_a := case v_prox_a when 'nio_fv_a2' then 'nio_fv_a3' else 'nio_fv_a2' end;
    end if;
    v_tpl := public._fv_template_ok(v_tpl);              -- 0267: template com nota baixa/pausado sai do disparo
    if v_tpl is null then
      update public.fila_vero set reservado_em = null where id = r.id;
      continue;
    end if;
    itens := itens || jsonb_build_object('id', r.id, 'tipo', 'template', 'telefone', r.telefone, 'toque', r.toque,
      'template', v_tpl, 'codigo', r.codigo,
      'params', jsonb_build_array(initcap(lower(split_part(btrim(r.nome), ' ', 1))), r.lugar));
  end loop;
  return jsonb_build_object('itens', itens, 'enviar', v_quota, 'ritmo', v_ritmo, 'hoje', v_hoje, 'encerrados', n_enc);
end $function$;

CREATE OR REPLACE FUNCTION public.fila_vero_webhook(p_value jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s jsonb; m jsonb; v public.fila_vero%rowtype; txt text; cod text; n_s int := 0; n_m int := 0; v_sair boolean; v_de text;
begin
  if not public._os_pode_gravar() then raise exception 'Só serviço.' using errcode = '42501'; end if;
  if coalesce(p_value #>> '{metadata,phone_number_id}', '') <> '1124589070738034' then
    return jsonb_build_object('ignorado', 'outro número');
  end if;
  for s in select * from jsonb_array_elements(coalesce(p_value -> 'statuses', '[]')) loop
    select * into v from public.fila_vero where wamid = s ->> 'id';
    continue when v.id is null;
    n_s := n_s + 1;
    update public.fila_vero set
      meta_status = s ->> 'status',
      entregue_em = case when s ->> 'status' in ('delivered', 'read') then coalesce(entregue_em, now()) else entregue_em end,
      lido_em     = case when s ->> 'status' = 'read' then coalesce(lido_em, now()) else lido_em end
     where id = v.id;
    if s ->> 'status' = 'failed' and v.status = 'enviado' then
      cod := s #>> '{errors,0,code}';
      perform public.fila_vero_mudar(v.id, case when cod = '131050' then 'opt_out' else 'erro' end,
                                     left(format('Meta %s: %s', cod, coalesce(s #>> '{errors,0,title}', s #>> '{errors,0,message}', '')), 300),
                                     'webhook');
      update public.fila_vero set erro_codigo = cod where id = v.id;
    end if;
  end loop;
  for m in select * from jsonb_array_elements(coalesce(p_value -> 'messages', '[]')) loop
    v_de := m ->> 'from';
    continue when coalesce(v_de, '') !~ '^\d{10,15}$';
    n_m := n_m + 1;
    txt := coalesce(m #>> '{button,text}', m #>> '{interactive,button_reply,title}', m #>> '{text,body}', '');
    v_sair := txt ~* '^\s*(n[aã]o tenho interesse|sair|parar|pare|stop|cancelar|n[aã]o quero|remover|descadastrar)\M'
              or txt ~* 'n[aã]o tenho interesse';
    v := null;
    select * into v from public.fila_vero where id = public._fila_vero_por_wa(m #>> '{context,id}', v_de);
    if v.id is not null then
      insert into public.contatos_cliente (canal, direcao, por, em, resumo, telefone, toque, tipo)
      values ('whatsapp', 'entrada', 'cliente', now(), left('Fila Vero (número do disparo): ' || txt, 300), v.telefone, 'fila_vero', 'receptivo');
      if v_sair then
        if v.status not in ('opt_out', 'ja_cliente_nio') then
          perform public.fila_vero_mudar(v.id, 'opt_out', left('Cliente pediu para parar: ' || txt, 200), 'webhook');
        end if;
        continue;
      end if;
      update public.fila_vero set resposta_disparo_em = coalesce(resposta_disparo_em, now()),
             -- 0466: a Mari atende neste número (caixa do Chatwoot) → o texto com o link para o número dela não sai
             auto_resposta_em = case when public._fv_mari_no_disparo() then coalesce(auto_resposta_em, now()) else auto_resposta_em end
       where id = v.id;
      -- o caminho antigo responde com o link da oferta? então não precisa da resposta avulsa
      continue when exists (select 1 from public.fila_vero fv where fv.id = v.id and fv.auto_resposta_em is null
                              and fv.status not in ('opt_out', 'ja_cliente_nio') and fv.resposta_disparo_em > now() - interval '24 hours');
    end if;
    continue when v_sair;
    continue when public._fv_mari_no_disparo();   -- 0466: quem escreve aqui fala com a Mari, sem a resposta avulsa
    insert into public.fila_vero_avulsos (telefone, fila_id, pediu_em) values (v_de, v.id, now())
    on conflict (telefone) do update set pediu_em = now(), fila_id = coalesce(excluded.fila_id, fila_vero_avulsos.fila_id),
      tentativas = case when fila_vero_avulsos.respondido_em is null or fila_vero_avulsos.respondido_em >= fila_vero_avulsos.pediu_em
                        then 0 else fila_vero_avulsos.tentativas end;
  end loop;
  return jsonb_build_object('status', n_s, 'mensagens', n_m);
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
begin
  if v_tel !~ '^\d{10,15}$' then
    raise exception 'telefone inválido' using errcode = '22023';
  end if;

  select * into v_conv from public.mari_conversas
   where telefone = v_tel and canal = p_canal and status in ('ativo', 'handoff_realizado')
   for update;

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

commit;
