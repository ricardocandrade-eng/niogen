-- NIOGEN | supabase/migrations/0462_bio_link_novo_e_trilha_le_a_venda.sql | 01/12/2026 — Claude Code / Fable 5.2
-- Ricardo, 01/12 (caso L-644): "Não recebeu as mensagens de biometria e instalação agendada. Os dados do plano e do agendamento
-- também continuam em branco na trilha dos dados coletados dentro da ficha. O plano, forma de pagamento e agendamento poderiam
-- ser gravados pela extensão na ficha no momento que a gente faz o pedido, não?" → proposta → "Sim, escreve as duas".
-- O que houve no L-644: a venda teve DOIS links de biometria (protocolo 1630074 às 13h35, avisado às 13h40; protocolo 1632255
-- por volta de 18h30, sem aviso nem nota — o Ricardo escreveu à mão "A Nio deve ter te enviado agora o link"). O aviso só saía
-- na 1ª vez que a venda via um link (biometria "nao_enviada" → "pendente"). O aviso da instalação saiu (18h50, 4 min depois da
-- OS). Na trilha "Dados 7/9" faltavam forma de pagamento e período: a venda tinha boleto e quinta à tarde, mas a trilha
-- (v_mari_quadro, config_mari_itens) lê só a conversa.
-- O que muda:
--  1) trilha dos dados coletados (v_mari_quadro e v_mari_quadro_jornada): forma de pagamento e período que faltam na
--     conversa vêm da VENDA dela (o plano já é gravado na conversa; buscá-lo na venda custava memória de plano — X154). Sem cópia de dado: a conversa não é alterada; só o que a trilha
--     enxerga. As colunas das views não mudam.
--  2) GED360 (venda e lead sem venda): link NOVO — outro protocolo, em LINK ENVIADO — gera nota e aviso ao cliente de novo.
--     O mesmo protocolo nunca repete (a nota guarda o protocolo); aviso de biometria saído nos 5 min antes do envio (o do
--     Pedido/OS, que sai junto com o link) não é repetido. O link novo tem texto próprio (bo_ged_biometria_novo: "um novo
--     link… use este último"), porque a mesma mensagem não repete em 12 h (0226) e o cliente precisa saber que é outro link.
-- Regra 20: (1) nenhuma situação nova · (2) ninguém em silêncio: o cliente sabe do link novo · (3) consequência = linhas em
-- chatwoot_acoes · (4) uma fonte por dado: o pedido vale pela venda; o link, pelo GED360 · (5) cenário X180. Regra de ouro 6:
-- nunca repetido para o mesmo link; Saída e Não contatar seguem barrando (_bo_mensagem). Regra 15: nada fixo novo.
-- Desempenho (regra 19): as duas views já juntavam a venda; entra um jsonb por linha. A 1ª versão (com CASE da Saída e busca do
-- plano) estourou por 4 kB o teto do plano da v_jornada_base no X154 (11.004 kB para 11.000); esta, enxuta, cabe — X154 verde.
-- Medir em 7 dias: avisos "NOVO link" enviados × vendas com 2+ protocolos; fichas com venda e trilha incompleta (hoje: L-644).

begin;

-- 0. texto do link NOVO (a mesma mensagem não repete em 12 h — _bo_mensagem, 0226 —, e o cliente precisa saber que é outro link)
insert into public.config_mari_textos (chave, texto) values
  ('bo_ged_biometria_novo', E'A Nio acabou de te mandar um novo link da biometria, por WhatsApp e por e-mail 😊 Use este último: ele pede os 5 primeiros números do seu CPF e uma selfie, sem óculos e num lugar bem iluminado.\n\nMe avisa quando terminar?')
on conflict (chave) do nothing;
-- como o aviso do 1º link, o do link novo nunca espera a pessoa parar de escrever (0457)
update public.config_regras
   set valor = jsonb_set(valor, '{livres}', coalesce(valor -> 'livres', '[]'::jsonb) || '["bo_ged_biometria_novo"]'::jsonb)
 where chave = 'aviso_pessoa_falando' and not coalesce(valor -> 'livres', '[]'::jsonb) ? 'bo_ged_biometria_novo';

-- 1. a trilha lê da venda o que falta na conversa
do $m$
declare
  v_view text;
  v_def  text;
  v_alvo constant text := 'to_jsonb(c.*) AS j,';
  v_novo constant text := $e$to_jsonb(c.*) || jsonb_strip_nulls(jsonb_build_object('forma_pagamento', COALESCE(c.forma_pagamento, v.forma_pagamento), 'instalacao_preferencia', COALESCE(c.instalacao_preferencia, v.instalacao_preferencia, v.instalacao_turno))) AS j,$e$;
begin
  foreach v_view in array array['v_mari_quadro', 'v_mari_quadro_jornada'] loop
    v_def := pg_get_viewdef(('public.' || v_view)::regclass, true);
    if position('jsonb_strip_nulls(jsonb_build_object(''forma_pagamento''' in v_def) > 0 then continue; end if;   -- já aplicada
    if (length(v_def) - length(replace(v_def, v_alvo, ''))) / length(v_alvo) <> 1 then
      raise exception '0462: % não tem exatamente um "%"', v_view, v_alvo;
    end if;
    execute 'create or replace view public.' || v_view || ' with (security_invoker = true) as ' || replace(v_def, v_alvo, v_novo);
  end loop;
end $m$;

-- 2. GED360, venda: link novo (outro protocolo) avisa de novo (= produção + os blocos 0462)
CREATE OR REPLACE FUNCTION public._ged360_aplicar(p_b nio_biometria)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  cfg public.config_biometria_resultado;
  v   public.vendas;
  feito text := null;
  c     public.mari_conversas;
  g     uuid := gen_random_uuid();
  v_alerta text;
  v_nivel  text;
  v_primeiro boolean := false;
  v_novo     boolean := false;
begin
  select * into cfg from public.config_biometria_resultado where parceiro_id = p_b.parceiro_id and resultado = p_b.resultado;
  if not found then
    return jsonb_build_object('alerta', null, 'nivel', null, 'feito', 'desconhecido');
  end if;
  -- "Concluído" sem Data da Conferência = ainda esperando a Nio; com conferência e sem regra própria, também espera (não chuta).
  if cfg.acao in ('espera') then
    -- 0247 (Ricardo, 16/11: "a biometria aprovada é uma etapa anterior à criação da OS"): o link saiu (LINK ENVIADO, EM ANÁLISE…)
    -- → a biometria fica pendente já no Qualificado e os lembretes (BIO1/BIO3) contam do link, não da OS.
    if p_b.venda_id is not null and p_b.resultado <> 'AGUARDANDO ENVIO' then
      update public.vendas set biometria_status = 'pendente',
             biometria_link_enviado_em = coalesce(least(p_b.primeira_leitura, p_b.data_envio), now())
       where id = p_b.venda_id and status in ('0_qualificado', '1_vendido', '2_aguardando_instalacao')
         and coalesce(biometria_status, 'nao_enviada') = 'nao_enviada';
      v_primeiro := found;
      -- 0462 (L-644, Ricardo 01/12: "Não recebeu as mensagens de biometria"): a Nio mandou um SEGUNDO link (outro protocolo) e o
      -- aviso não saiu — ele só saía na 1ª vez que a venda via um link. Link NOVO = outro protocolo, em LINK ENVIADO, numa venda
      -- que já tinha a biometria pendente por um protocolo anterior, ainda sem nota deste protocolo e sem aviso de biometria
      -- nos 5 min antes do envio (o aviso do Pedido/OS, que sai junto com o link, não é repetido).
      if not v_primeiro and p_b.resultado = 'LINK ENVIADO' and coalesce(p_b.protocolo, '') <> '' then
        select * into v from public.vendas where id = p_b.venda_id;
        select * into c from public.mari_conversas
         where venda_id = v.id and canal = 'whatsapp' and coalesce(chatwoot_conversation_id, '') <> ''
         order by created_at desc limit 1;
        v_novo := c.id is not null
          and v.status in ('0_qualificado', '1_vendido', '2_aguardando_instalacao') and v.biometria_status = 'pendente'
          and exists (select 1 from public.nio_biometria b2 where b2.venda_id = v.id and b2.protocolo is distinct from p_b.protocolo)
          and not exists (select 1 from public.chatwoot_acoes a
                           where a.conversa_id = c.id and a.tipo = 'nota'
                             and a.payload ->> 'content' like '%GED360%protocolo ' || p_b.protocolo || '%')
          and not exists (select 1 from public.chatwoot_acoes a
                           where (a.venda_id = v.id or a.conversa_id = c.id) and a.tipo = 'mensagem' and a.status in ('pendente', 'executando', 'feita')
                             and a.payload ->> 'texto_chave' in ('bo_pedido_biometria', 'bo_os_biometria', 'bo_ged_biometria', 'bo_ged_biometria_novo')
                             and a.criada_em >= coalesce(p_b.data_envio, p_b.primeira_leitura, now()) - interval '5 minutes');
        if v_novo then
          update public.vendas set biometria_link_enviado_em = coalesce(p_b.data_envio, p_b.primeira_leitura, now()) where id = v.id;
        end if;
      end if;
      if v_primeiro or v_novo then
        -- 0321 (casos L-203 e L-209, 19/11): o link sai do portal na etapa do crédito (0247), sem Pedido gravado — o aviso ao
        -- cliente só saía pelo Pedido/OS. Agora o GED360, ao ver o link pela 1ª vez, deixa nota e avisa o cliente UMA vez:
        -- não repete se o aviso da biometria já saiu (Pedido, OS ou leitura anterior); Saída fica fora (filtro acima);
        -- Não contatar e janela sem template barram dentro do _bo_mensagem (fica "bloqueada", visível na fila).
        select * into v from public.vendas where id = p_b.venda_id;
        select * into c from public.mari_conversas
         where venda_id = v.id and canal = 'whatsapp' and coalesce(chatwoot_conversation_id, '') <> ''
         order by created_at desc limit 1;
        if c.id is not null then
          perform public._bo_enfileirar(g, 1, 'biometria', v.id, c, 'etiquetas', jsonb_build_object('add', jsonb_build_array('biometria-pendente')));
          perform public._bo_enfileirar(g, 2, 'biometria', v.id, c, 'nota', jsonb_build_object('content',
            '🔗 GED360: a Nio mandou ' || case when v_novo then 'um NOVO link' else 'o link' end || ' da biometria (' || p_b.resultado || ', protocolo ' || coalesce(p_b.protocolo, '?') || ', envio '
            || coalesce(to_char(p_b.data_envio at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI'), '?') || '). '
            || 'Aguardando o cliente fazer; aprovada, o NIOGEN marca sozinho.'));
          if v_novo or not exists (select 1 from public.chatwoot_acoes a
                          -- 0353: o aviso pode ter saído quando o lead ainda não era venda (fica só com a conversa)
                          where (a.venda_id = v.id or a.conversa_id = c.id) and a.tipo = 'mensagem' and a.status in ('pendente', 'executando', 'feita')
                            and a.payload ->> 'texto_chave' in ('bo_pedido_biometria', 'bo_os_biometria', 'bo_ged_biometria', 'bo_ged_biometria_novo')) then
            perform public._bo_mensagem(g, 3, 'biometria', v.id, c, case when v_novo then 'bo_ged_biometria_novo' else 'bo_ged_biometria' end, '{}'::jsonb,
                                        'nio_lembrete_biometria_v2', jsonb_build_array(public.mari_cadencia_nome(c)), case when v_novo then 'aviso do NOVO link da biometria (GED360)' else 'aviso do link da biometria (GED360)' end);
            return jsonb_build_object('alerta', null, 'nivel', null, 'feito', 'biometria pendente (link da Nio visto no GED360) · aviso ao cliente');
          end if;
        end if;
        return jsonb_build_object('alerta', null, 'nivel', null, 'feito', 'biometria pendente (link da Nio visto no GED360)');
      end if;
    end if;
    return jsonb_build_object('alerta', null, 'nivel', null, 'feito', 'espera');
  end if;
  if cfg.acao = 'alerta' then
    return jsonb_build_object('alerta', cfg.texto, 'nivel', cfg.nivel, 'feito', 'alerta');
  end if;
  if p_b.venda_id is null then
    return jsonb_build_object('alerta', null, 'nivel', null, 'feito', null);
  end if;
  select * into v from public.vendas where id = p_b.venda_id for update;
  if not found or v.status = 'saida' then return jsonb_build_object('alerta', null, 'nivel', null, 'feito', null); end if;
  if cfg.acao = 'aprovada' then
    if v.biometria_status is distinct from 'validada' then
      -- 0247: a biometria vem ANTES da OS — aprovada sem OS vale na hora; o próximo passo é a OS no portal.
      if coalesce(btrim(v.nio_os), '') = '' then
        v_nivel := 'agora';
        v_alerta := case when coalesce(btrim(v.nio_interesse), '') <> ''   -- 0210: pedido parado no Interesse do portal
                         then format('Biometria APROVADA · abrir o Interesse %s no portal (Histórico de Pedidos › tipo Interesse) e gerar a OS', v.nio_interesse)
                         else 'Biometria APROVADA · seguir no portal: forma de pagamento, agenda e OS → Gravar venda' end;
      end if;
      update public.vendas set biometria_status = 'validada' where id = v.id;
      insert into public.eventos_venda (venda_id, tipo, detalhe)
      values (v.id, 'biometria_validada', jsonb_build_object('origem', 'ged360', 'protocolo', p_b.protocolo, 'resultado', p_b.resultado));
      feito := 'biometria validada (GED360)';
      -- 0246 (caso Queroly): a etiqueta biometria-pendente ficava no Chatwoot depois da aprovação lida pelo GED360.
      select * into c from public.mari_conversas
       where venda_id = v.id and canal = 'whatsapp' and coalesce(chatwoot_conversation_id, '') <> ''
       order by created_at desc limit 1;
      if c.id is not null then
        perform public._bo_enfileirar(g, 1, 'biometria', v.id, c, 'etiquetas', jsonb_build_object('remove', jsonb_build_array('biometria-pendente')));
        perform public._bo_enfileirar(g, 2, 'biometria', v.id, c, 'nota', jsonb_build_object('content',
          '✅ Biometria aprovada no GED360 (' || p_b.resultado || ', protocolo ' || coalesce(p_b.protocolo, '?') || '). '
          || case when coalesce(btrim(v.nio_os), '') = '' then 'Próximo: forma de pagamento, agenda e OS no portal → Gravar venda no NIOGEN.'
                  when v.forma_pagamento = 'cartao' then 'Cartão: a Nio manda o link do cadastro do cartão; a visita depende dele.'
                  else 'A Mari confirma a instalação ao cliente.' end));
      end if;
    end if;
    return jsonb_build_object('alerta', v_alerta, 'nivel', v_nivel, 'feito', feito);
  end if;
  if cfg.acao = 'risco' then
    -- Não regride: antes da instalação (0191: a OS vem antes da biometria), e só se o GED360 disse isso DEPOIS de alguém marcar validada.
    if v.status in ('0_qualificado', '1_vendido', '2_aguardando_instalacao') and (v.biometria_status is distinct from 'validada' or v.biometria_validada_em < p_b.resultado_desde)
       and v.biometria_status is distinct from 'com_risco' then
      update public.vendas set biometria_status = 'com_risco' where id = v.id;
      feito := 'biometria com risco (GED360)';
    end if;
    return jsonb_build_object('alerta', cfg.texto, 'nivel', cfg.nivel, 'feito', feito);
  end if;
  return jsonb_build_object('alerta', null, 'nivel', null, 'feito', null);
end;
$function$;

-- 3. GED360, lead sem venda: idem (= produção + o bloco 0462)
CREATE OR REPLACE FUNCTION public._ged360_lead(p_b nio_biometria)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  cfg public.config_biometria_resultado;
  c   public.mari_conversas;
  g   uuid := gen_random_uuid();
  r   jsonb;
  v_novo boolean := false;
begin
  if p_b.venda_id is not null or coalesce(p_b.cpf_cnpj, '') = '' then return null; end if;
  select * into cfg from public.config_biometria_resultado where parceiro_id = p_b.parceiro_id and resultado = p_b.resultado;
  if not found or cfg.acao not in ('espera', 'aprovada') or p_b.resultado = 'AGUARDANDO ENVIO' then return null; end if;
  -- o lead: conversa de WhatsApp sem venda, em andamento, com o crédito aprovado gravado (o pedido no portal é nosso) e o mesmo CPF
  select * into c from public.mari_conversas m
   where m.venda_id is null and m.canal = 'whatsapp' and coalesce(m.chatwoot_conversation_id, '') <> ''
     and public._so_digitos(m.dados ->> 'cpf') = p_b.cpf_cnpj
     and coalesce(m.funil_destino, 'em_andamento') = 'em_andamento' and m.saida_motivo is null and m.quadro_encerrada_motivo is null
     and coalesce(m.credito_resultado, '') ~ '^(aprovado|cartao)' and m.credito_em is not null
     and coalesce(p_b.data_envio, p_b.primeira_leitura) > m.created_at - interval '1 hour'   -- folga: o GED360 dá o envio só até o minuto
   order by m.credito_em desc
   limit 1
   for update;
  if c.id is null then return null; end if;

  if cfg.acao = 'aprovada' then
    if c.dados ? 'bio_ged_aprovada' then return null; end if;
    perform public._bo_enfileirar(g, 1, 'biometria', null, c, 'nota', jsonb_build_object('content',
      '✅ Biometria aprovada no GED360 (' || p_b.resultado || ', protocolo ' || coalesce(p_b.protocolo, '?') || '). '
      || 'Este lead ainda não é venda no NIOGEN: clique em Virar venda (na ficha ou na extensão) e grave a OS e a agenda.'));
    update public.mari_conversas
       set dados = coalesce(dados, '{}'::jsonb) || jsonb_build_object('bio_ged_aprovada', coalesce(p_b.protocolo, '?'))
     where id = c.id;
    return jsonb_build_object('alerta', 'Biometria APROVADA · lead sem venda: Virar venda e gravar a OS e a agenda', 'nivel', 'agora',
                              'feito', 'lead sem venda: biometria aprovada (nota ao time)');
  end if;

  -- link visto: avisa o cliente uma vez (não repete se já avisou, nem depois da aprovada)
  -- 0462 (L-644): link NOVO (outro protocolo, em LINK ENVIADO) avisa de novo; o mesmo protocolo, nunca.
  if c.dados ? 'bio_ged_aprovada' then return null; end if;
  if c.dados ? 'bio_ged_link' then
    if c.dados ->> 'bio_ged_link' = coalesce(p_b.protocolo, '?') or p_b.resultado <> 'LINK ENVIADO' or coalesce(p_b.protocolo, '') = '' then
      return null;
    end if;
    v_novo := not exists (select 1 from public.chatwoot_acoes a
                           where a.conversa_id = c.id and a.tipo = 'mensagem' and a.status in ('pendente', 'executando', 'feita')
                             and a.payload ->> 'texto_chave' in ('bo_pedido_biometria', 'bo_os_biometria', 'bo_ged_biometria', 'bo_ged_biometria_novo')
                             and a.criada_em >= coalesce(p_b.data_envio, p_b.primeira_leitura, now()) - interval '5 minutes');
  end if;
  perform public._bo_enfileirar(g, 1, 'biometria', null, c, 'nota', jsonb_build_object('content',
    '🔗 GED360: a Nio mandou ' || case when c.dados ? 'bio_ged_link' then 'um NOVO link' else 'o link' end || ' da biometria (' || p_b.resultado || ', protocolo ' || coalesce(p_b.protocolo, '?') || ', envio '
    || coalesce(to_char(p_b.data_envio at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI'), '?') || '). '
    || 'Este lead ainda não é venda no NIOGEN: quando a biometria aprovar, vire venda para gravar a OS e a agenda.'));
  if v_novo or not exists (select 1 from public.chatwoot_acoes a
                  where a.conversa_id = c.id and a.tipo = 'mensagem' and a.status in ('pendente', 'executando', 'feita')
                    and a.payload ->> 'texto_chave' in ('bo_pedido_biometria', 'bo_os_biometria', 'bo_ged_biometria', 'bo_ged_biometria_novo')) then
    r := public._bo_mensagem(g, 2, 'biometria', null, c, case when v_novo then 'bo_ged_biometria_novo' else 'bo_ged_biometria' end, '{}'::jsonb,
                             'nio_lembrete_biometria_v2', jsonb_build_array(public.mari_cadencia_nome(c)), 'aviso do link da biometria (GED360, lead sem venda)');
  end if;
  update public.mari_conversas
     set dados = coalesce(dados, '{}'::jsonb) || jsonb_build_object('bio_ged_link', coalesce(p_b.protocolo, '?'))
   where id = c.id;
  return jsonb_build_object('alerta', null, 'nivel', null,
                            'feito', 'lead sem venda: link da biometria visto' || case when r is not null then ' · aviso ao cliente (' || coalesce(r ->> 'status', '?') || ')' else '' end);
end $function$;

commit;
