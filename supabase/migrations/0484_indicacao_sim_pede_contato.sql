-- NIOGEN | supabase/migrations/0484_indicacao_sim_pede_contato.sql | 04/12/2026 — Claude Code / Opus 5.5
-- Caso L-641 — Ricardo, 04/12: "Live está apontando estar parada desde há 4 horas" → "Pode corrigir".
-- O que houve: cliente instalada, a Mari pediu a indicação, insistiu às 16h ("Lembra de alguém? É só me mandar o nome e o WhatsApp")
-- e às 19h18 ela respondeu "Sim". O gatilho mari_turnos_pos_instalacao tratava QUALQUER resposta sem telefone depois da insistência
-- como "não tem quem indicar": encerrava a indicação, marcava a conversa dispensada e não mandava nada nem chamava o time. A cliente
-- ficou sem resposta e a v_mari_sem_resposta (que não lia o dispensada_em) abriu o alarme 36 — o Pulso da Live ficou em "Mari parada"
-- por ~5 h, com a Mari respondendo normalmente às outras conversas.
--   1. mari_turnos_pos_instalacao, estado 'pediu' depois da insistência (só o último ramo muda):
--      · "Sim", "lembro", "tenho", "vou mandar"… sem telefone → texto novo indicacao_manda_contato (pede nome e WhatsApp), UMA vez
--        (insistencias = 2); o pedido continua aberto.
--      · "não", "obrigada", "ok" (_saida_so_negacao / _saida_so_confirmacao) → encerra calado, como antes.
--      · qualquer outra fala → com_time (não marca tratado: a nota de pós-venda chama o time), em vez de sumir.
--   2. v_mari_sem_resposta: conversa dispensada DEPOIS da última fala do cliente (pelo sistema ou pelo botão "nada a responder")
--      não conta como "cliente esperando" — a mesma regra que v_jornada_base e v_conversas já usam desde a 0143 (dispensada_em
--      conta como resposta nossa). Fala nova do cliente depois disso volta a contar.
-- Cinco regras (20): 1) o lead mantém etapa, situação e destino (instalada); a vez fica clara — pedido aberto (cliente), encerrada
-- (ninguém) ou com_time (time, com nota); 2) ninguém parado em silêncio: o ramo que calava sem dono agora pede o contato ou chama o
-- time; o pedido aberto vence em 48 h (indicacao_tick, validade_pedido_horas); 3) os estados mudam no gatilho do banco, como antes;
-- 4) fonte: a conversa; 5) sem estado, tabela ou número novo — o alarme e o Pulso já são a conferência. Cenário X199.
-- Mensagem: resposta imediata a quem acabou de escrever (janela de 24 h aberta), como os outros textos da indicação.
-- Desempenho: a view ganha 1 leitura por chave primária por conversa candidata (só as com fala do cliente nas últimas 24 h).

begin;

insert into public.config_mari_textos (chave, texto) values
  ('indicacao_manda_contato', 'Oba! 🙌 Pode me mandar aqui mesmo o nome e o WhatsApp (com DDD) da pessoa. Se forem mais de uma, manda todas!')
on conflict (chave) do nothing;

CREATE OR REPLACE FUNCTION public.mari_turnos_pos_instalacao()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  cfg   jsonb;
  c     public.mari_conversas;
  p     public.pos_instalacao;
  i     public.indicacoes;
  t     text;
  tels  jsonb;
  e     jsonb;
  v_nome text;
  v_ok  int := 0;
  v_ja  int := 0;
  v_nomes text[] := '{}';
  v_reclama boolean;
  v_nega    boolean;
  v_sim     boolean;
  v_tratou  boolean := false;
  v_ddd text;
begin
  if new.papel <> 'lead' then return new; end if;
  select * into c from public.mari_conversas where id = new.conversa_id;
  if c.id is null then return new; end if;

  -- (0) o indicado respondeu por uma conversa diferente da que abrimos (telefone com/sem o 9): a indicação acompanha a conversa viva
  if coalesce(c.funil_destino, '') <> 'instalada' then
    select * into i from public.indicacoes x
     where x.tel_chave = public._tel_chave(c.telefone) and x.estado in ('recebida', 'contatada') and x.conversa_id is distinct from c.id
     limit 1;
    if i.id is not null then
      update public.indicacoes set conversa_id = c.id, estado = 'contatada', contatada_em = coalesce(contatada_em, now()) where id = i.id;
      update public.mari_conversas set origem = 'indicacao' where id = c.id and origem in ('direto', 'desconhecida');   -- 0302
      update public.mari_conversas m set status = 'encerrado_humano'
       where m.id = i.conversa_id and m.status in ('ativo', 'handoff_realizado')
         and not exists (select 1 from public.mari_turnos tt where tt.conversa_id = m.id and tt.papel = 'lead');
    end if;
    if i.id is null then perform public._ind_indicado_fala(c, new); end if;   -- 0427
    return new;
  end if;

  -- (1) cliente instalado respondendo ao pós-instalação
  select * into p from public.pos_instalacao x where x.conversa_id = c.id and x.estado in ('enviada', 'pediu')
   order by x.criado_em desc limit 1 for update;
  if p.id is null then
    perform public._ind_varredura_resposta(c, new);   -- 0303: resposta ao pedido da varredura da base instalada
    return new;
  end if;
  -- 0226 (M4): uma pessoa/o time atendendo o cliente instalado → as respostas automáticas da indicação não saem
  if coalesce(c.humano_atribuido, false) or coalesce(c.time_atribuido, false) or c.chatwoot_agente is not null then return new; end if;
  cfg := public._ind_cfg();
  if not coalesce((cfg ->> 'ligado')::boolean, false) then return new; end if;

  t := public._ind_norm(new.texto);
  v_reclama := t ~ coalesce(cfg ->> 're_reclama',
    '(problema|ruim|pessim|horrivel|lent[ao]|caindo|caiu|cai toda|sem sinal|sem internet|nao funciona|nao esta funcionando|travando|oscila|reclam|cancel|demor|errad|insatisf|decep|arrepend|defeito|quebr|fatura|boleto|cobranca|procon|anatel|tecnico nao|nao veio|nao instal)');
  v_nega := t ~ coalesce(cfg ->> 're_nega', '(^| )(nao|nem|mais ou menos|pouco|nada)( |$)');
  v_sim := length(t) <= 80 and t ~ coalesce(cfg ->> 're_sim',
    '^(sim|s|ss|ok|blz|top|show|super|beleza|certinho|excelente)( |$)|^(tudo certo|deu tudo certo|deu certo|tudo otimo|tudo ok|tudo bem|tudo perfeito|tudo joia|tudo show|tudo certinho|otim[oa]|perfeit[oa]|maravilh|muito bo[am]|mto bo[am]|bom demais|gostei|adorei|amei|funcionando|esta otim|ta otim|satisfeit|foi sim|deu sim|com certeza)');
  c.ultima_msg_lead_at := now();   -- a mari_entrada só grava isto depois: a fala que chegou agora abre a janela de 24 h

  if p.estado = 'enviada' then
    if v_reclama or v_nega then
      update public.pos_instalacao set estado = 'insatisfeito', respondeu_em = now(), resposta = left(new.texto, 300), encerrada_em = now() where id = p.id;
      perform public._bo_mensagem(gen_random_uuid(), 1, 'pos_instalacao', p.venda_id, c, 'indicacao_problema', '{}'::jsonb);
      -- não marca "tratado": o pós-venda de sempre (etiqueta, nota e linha no Live) chama o time
    elsif v_sim then
      update public.pos_instalacao set estado = 'pediu', respondeu_em = now(), pediu_em = now(), resposta = left(new.texto, 300) where id = p.id;
      perform public._bo_mensagem(gen_random_uuid(), 1, 'indicacao_pedido', p.venda_id, c, 'indicacao_pedido', '{}'::jsonb);
      v_tratou := true;
    else
      update public.pos_instalacao set estado = 'com_time', respondeu_em = now(), resposta = left(new.texto, 300), encerrada_em = now() where id = p.id;
    end if;

  else   -- 'pediu': esperando o contato
    v_ddd := substr(public._tel_chave(c.telefone), 1, 2);
    tels := public._ind_telefones(new.texto, v_ddd);
    if jsonb_array_length(tels) > 0 then
      v_nome := case when jsonb_array_length(tels) = 1 then public._ind_nome(new.texto) end;
      for e in select * from jsonb_array_elements(tels) loop
        if (e ->> 'chave') = public._tel_chave(c.telefone)
           or exists (select 1 from public.indicacoes x where x.tel_chave = e ->> 'chave' and x.estado <> 'invalida')
           or exists (select 1 from public.vendas v where public._tel_chave(v.cliente_whatsapp) = e ->> 'chave') then
          v_ja := v_ja + 1;
          continue;
        end if;
        insert into public.indicacoes (pos_instalacao_id, indicador_venda_id, indicador_conversa_id, indicado_nome, indicado_telefone,
                                       tel_chave, texto_original, conversa_id, estado, contatada_em, motivo)
        select p.id, p.venda_id, c.id, v_nome, e ->> 'tel', e ->> 'chave', left(new.texto, 500), m.id,
               case when m.id is null then 'recebida' else 'contatada' end, case when m.id is null then null else now() end,
               case when m.id is null then null else 'já estava em atendimento com a Mari' end
          from (select 1) z
          left join lateral (select mc.id from public.mari_conversas mc
                              where public._tel_chave(mc.telefone) = e ->> 'chave' and mc.canal = 'whatsapp'
                                and mc.status in ('ativo', 'handoff_realizado') limit 1) m on true;
        v_ok := v_ok + 1;
        v_nomes := v_nomes || coalesce(public._ind_primeiro_nome(v_nome), 'a pessoa');
      end loop;
      if v_ok > 0 then
        perform public._bo_mensagem(gen_random_uuid(), 1, 'indicacao_obrigado', p.venda_id, c, 'indicacao_obrigado',
                                    jsonb_build_object('nome', case when v_ok = 1 then v_nomes[1] else 'cada uma dessas pessoas' end));
      else
        perform public._bo_mensagem(gen_random_uuid(), 1, 'indicacao_obrigado', p.venda_id, c, 'indicacao_ja', '{}'::jsonb);
      end if;
      update public.pos_instalacao set resposta = left(new.texto, 300) where id = p.id;
      v_tratou := true;
    elsif v_reclama or new.midia is not null then
      update public.pos_instalacao set estado = 'com_time', encerrada_em = now(), resposta = left(new.texto, 300) where id = p.id;
    elsif public._ind_nome_sem_telefone(c, new, null, p.id, p.venda_id) then   -- 0427: nome sem telefone
      update public.pos_instalacao set resposta = left(new.texto, 300) where id = p.id;
      v_tratou := true;
    elsif p.insistencias = 0 then
      update public.pos_instalacao set insistencias = 1, insistiu_em = now() where id = p.id;
      perform public._bo_mensagem(gen_random_uuid(), 1, 'indicacao_insistir', p.venda_id, c, 'indicacao_insistir', '{}'::jsonb);
      v_tratou := true;
    -- 0484 (L-641): "Sim" / "lembro" / "tenho" depois da insistência = tem quem indicar e ainda não mandou → pede o contato, uma vez.
    elsif p.insistencias = 1 and length(t) <= 60
          and t ~ '^(sim|s|ss|claro|tenho|lembro|conheco|pode ser|com certeza)( |$)|(lembro|tenho|conheco) (sim|de |da |do |uma|um )|vou (te )?(mandar|passar|enviar)|ja (te )?(mando|passo|envio)' then
      update public.pos_instalacao set insistencias = 2, resposta = left(new.texto, 300) where id = p.id;
      perform public._bo_mensagem(gen_random_uuid(), 1, 'indicacao_insistir', p.venda_id, c, 'indicacao_manda_contato', '{}'::jsonb);
      v_tratou := true;
    -- 0484: "não", "obrigada", "ok" → não tem quem indicar (ou só agradeceu): encerra calado, como antes
    elsif v_nega or public._saida_so_negacao(new.texto) or public._saida_so_confirmacao(new.texto) then
      update public.pos_instalacao set estado = 'encerrada', encerrada_em = now(), resposta = left(new.texto, 300) where id = p.id;
      v_tratou := true;
    -- 0484: qualquer outra fala (pergunta, pedido, conversa) não some: vai ao time pela nota de pós-venda
    else
      update public.pos_instalacao set estado = 'com_time', encerrada_em = now(), resposta = left(new.texto, 300) where id = p.id;
    end if;
  end if;

  if v_tratou then
    update public.pos_instalacao set tratado_em = now() where id = p.id;
    update public.mari_conversas set dispensada_em = now() where id = c.id;   -- a linha "pós-venda" do Live não acende
  end if;
  return new;
exception when others then
  insert into public.mari_erros (conversa_id, no_n8n, mensagem) values (new.conversa_id, 'mari_turnos_pos_instalacao', sqlerrm);
  return new;   -- nunca derruba a gravação da fala do cliente
end $function$;

-- 2. a vigia: dispensada depois da última fala do cliente = já tratada (mesma regra da 0143 em v_jornada_base / v_conversas)
do $do$
declare
  d    text := pg_get_viewdef('public.v_mari_sem_resposta'::regclass, true);
  de   text := 'WHERE cfg.ligado AND ';
  para text := 'WHERE cfg.ligado AND NOT (EXISTS ( SELECT 1 FROM mari_conversas cd WHERE cd.id = b.id AND cd.dispensada_em >= b.ultima_msg_lead_at)) AND ';
begin
  if position('cd.dispensada_em' in d) > 0 then return; end if;   -- já aplicada
  if (length(d) - length(replace(d, de, ''))) / length(de) <> 1 then
    raise exception '0484: o "WHERE cfg.ligado AND" não está uma vez só na v_mari_sem_resposta';
  end if;
  execute 'create or replace view public.v_mari_sem_resposta with (security_invoker = true) as ' || replace(d, de, para);   -- 0420
end $do$;

commit;
