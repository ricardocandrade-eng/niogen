-- NIOGEN | supabase/migrations/0447_alerta_golpe_no_handoff.sql | 29/11/2026 — Claude Code / Fable 5.2
-- Ricardo, 29/11: "O alerta precisa ir depois que enviamos essa mensagem: 'Pronto, Alison, anotei tudo por aqui! (...) o nosso
-- consultor confirma com você a cobertura no seu endereço (...)' Ou seja, depois do handoff".
-- A 0446 (28/11) mandava o alerta de golpe quando a OS é gravada. Agora ele sai antes: logo depois da despedida da Mari no
-- handoff de dados completos (a conversa passa ao time para abrir o pedido).
--  1) gatilho novo em mari_conversas: handoff "dados_completos" gravado → o alerta entra na fila com 1 minuto de espera.
--     Por quê a espera: o banco grava o handoff ANTES de a Mari mandar a despedida (nó 9 antes do 12c); a fila roda de minuto
--     em minuto, então o alerta chega 1 a 2 min depois do handoff, depois da despedida.
--  2) a peça única _golpe_alerta ganha o parâmetro da espera (os dois gatilhos da 0446 seguem iguais, sem espera);
--  3) os gatilhos da OS (0446) e da instalação (0366) continuam como segunda e terceira chance — nunca repete (uma vez por
--     conversa), então quem recebeu no handoff não recebe de novo.
-- Sem horário: o alerta é parte da resposta ao cliente que acabou de escrever (a despedida da Mari também sai a qualquer hora).
-- Regra 20: (1) nenhuma situação nova · (2) nenhum estado muda — só um aviso · (3) consequência = linha em chatwoot_acoes ·
-- (4) fonte do handoff: a conversa (mari_handoff) · (5) cenário X169; X168 e X92 ajustados. Regra de ouro 6: Saída e Não contatar
-- barram; nunca repetido. Desempenho: sem impacto em tela. Medir em 7 dias: handoffs de dados completos × alertas enviados.

begin;

-- 1. a peça única, agora com espera opcional
drop function if exists public._golpe_alerta(public.mari_conversas, uuid, text, text);
create or replace function public._golpe_alerta(c public.mari_conversas, p_venda uuid, p_momento text, p_rotulo text,
                                                p_espera interval default null)
returns text language plpgsql security definer set search_path = public as $$
declare v_status text; r jsonb;
begin
  if c.id is null then return 'sem conversa'; end if;
  if c.canal <> 'whatsapp' or coalesce(c.chatwoot_conversation_id, '') = '' or coalesce(c.telefone, '') like '5500000000%'
     or coalesce(c.nao_contatar, false) then return 'sem canal ou não contatar'; end if;
  if c.saida_motivo is not null or c.quadro_encerrada_motivo is not null
     or (c.funil_destino is not null and c.funil_destino not in ('em_andamento')) then return 'em Saída'; end if;
  if coalesce(p_venda, c.venda_id) is not null then
    select status into v_status from public.vendas where id = coalesce(p_venda, c.venda_id);
    if coalesce(v_status, '') = 'saida' then return 'em Saída'; end if;
  end if;
  -- janela de 24 h fechada: o alerta não vira pendência de "mandar à mão" (o próximo gatilho tenta de novo).
  if c.ultima_msg_lead_at is null or now() >= c.ultima_msg_lead_at + interval '23 hours' then return 'janela fechada'; end if;
  -- uma vez por conversa
  if exists (select 1 from public.chatwoot_acoes a
              where a.conversa_id = c.id and a.tipo = 'mensagem' and a.payload ->> 'texto_chave' = 'bo_alerta_golpe'
                and a.status in ('pendente', 'executando', 'feita')) then return 'já avisado'; end if;
  r := public._bo_mensagem(gen_random_uuid(), 1, p_momento, coalesce(p_venda, c.venda_id), c, 'bo_alerta_golpe', '{}'::jsonb,
                           null, null, p_rotulo);
  -- com espera (handoff): sai depois da despedida da Mari e na voz dela, nunca como fala de uma pessoa do time
  -- (fala de pessoa contaria como resposta do time ao handoff).
  if r ->> 'status' = 'pendente' and p_espera is not null then
    update public.chatwoot_acoes set executar_apos = now() + p_espera, payload = payload - 'como'
     where conversa_id = c.id and tipo = 'mensagem' and status = 'pendente' and payload ->> 'texto_chave' = 'bo_alerta_golpe';
  end if;
  return coalesce(r ->> 'status', '?');
end $$;
revoke all on function public._golpe_alerta(public.mari_conversas, uuid, text, text, interval) from public, anon, authenticated;

-- 2. gatilho novo: handoff de dados completos gravado (o UPDATE do mari_handoff que carimba handoff_em).
create or replace function public._golpe_avisar_handoff()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public._golpe_alerta(new, new.venda_id, 'alerta_golpe', 'alerta de golpe (depois do handoff)', interval '1 minute');
  return null;
exception when others then
  insert into public.mari_erros (conversa_id, no_n8n, mensagem, payload)
  values (new.id, '0447 · alerta de golpe no handoff', sqlerrm, jsonb_build_object('handoff_em', new.handoff_em));
  return null;
end $$;
revoke all on function public._golpe_avisar_handoff() from public, anon, authenticated;

drop trigger if exists mari_conversas_golpe_handoff on public.mari_conversas;
create trigger mari_conversas_golpe_handoff after update of handoff_em on public.mari_conversas
  for each row when (new.handoff_em is not null and new.handoff_motivo = 'dados_completos'
                     and old.handoff_em is distinct from new.handoff_em)
  execute function public._golpe_avisar_handoff();

commit;
