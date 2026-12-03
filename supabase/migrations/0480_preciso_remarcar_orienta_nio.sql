-- NIOGEN | supabase/migrations/0480_preciso_remarcar_orienta_nio.sql | 03/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 03/12/2026: "Até a Nio liberar para nós mesmos reagendarmos, todo e qualquer agendamento ou cancelamento de OS é feito
-- apenas pelo cliente" → (P165) no "Preciso remarcar" da véspera, a Mari também manda o cliente ao WhatsApp da Nio: "Sim, pela Nio".
-- Casos reais: L-199 (03/12 10h28, o time explicou à mão: "Tem que ser o próprio cliente, diretamente com a Nio, pelo Whatsapp")
-- e L-644 (02/12 09h05 pediu para remarcar, ninguém orientou; a visita de 03/12 caiu como "7065 – LOCAL FECHADO").
--
-- O que muda:
--   1. Gatilho em eventos_venda (instalacao_remarcar, gravado pelo mari_turnos_confirmacao_instalacao da 0112): na hora, nota ao
--      time + mensagem ao cliente (bo_instalacao_remarcar) — quem remarca é o cliente, pelo WhatsApp da Nio (21) 3605-1000; ele
--      conta a nova data aqui. Uma vez por venda e data agendada. A janela de 24 h está aberta (o cliente acabou de tocar no
--      botão); nunca fora das 9h–21h. O lead segue em "remarcar" com a vez do time (4 h): confirmar que o cliente remarcou e
--      gravar a nova data em Reagendar (ou a Consulta OS lê a data nova).
--   2. bo_instalacao_confirmada: "Se precisar remarcar, é só me avisar por aqui" → avisa por aqui e a Mari explica como remarcar
--      com a Nio (mantém o cliente falando conosco — é por aqui que o time acompanha).
--   3. Ajuda da situação "Pediu para remarcar" diz o novo papel do time.
-- Fica para debater (regra: Live só com o Ricardo): o cartão da Live ainda diz "reagendar no portal e gravar" (live, 0363).
--
-- Sistema fechado (regra 20): (1) situação existente (remarcar) com vez e prazo de 4 h — nada novo; (2) ninguém parado: a vez
-- é do time, com prazo; (3) a mensagem e a nota são consequências do evento, gravadas por função do banco; (4) fonte: a
-- resposta do cliente (conversa → NIOGEN); (5) conferência: sem item novo — mensagem que falha/bloqueia cai no item de ação
-- falhou/bloqueada. Regras de ouro 2/6: nenhum evento de porta novo; aviso automático da venda, uma vez, nunca de madrugada.
-- Regra 15: texto em config_mari_textos. Mari (conteúdo): não promete data. Desempenho: sem view; gatilho só em instalacao_remarcar.
-- Cenário X195 (e E3 segue valendo: vez do time, 4 h).

begin;

insert into public.config_mari_textos (chave, texto) values
  ('bo_instalacao_remarcar', E'Tudo bem! Quem remarca a visita é a própria Nio: é só chamar no WhatsApp oficial da Nio, (21) 3605-1000, dizer que já tem um pedido de instalação e pedir o novo dia.\n\nAssim que remarcar, me conta aqui a nova data que eu acompanho com você 😊')
on conflict (chave) do update set texto = excluded.texto;

update public.config_mari_textos
   set texto = replace(texto, 'Se precisar remarcar, é só me avisar por aqui 😊',
                       'Se precisar remarcar, me avisa por aqui que eu te explico como fazer com a Nio 😊')
 where chave = 'bo_instalacao_confirmada';
do $$ begin
  if (select texto from public.config_mari_textos where chave = 'bo_instalacao_confirmada') not like '%remarcar%com a Nio%' then
    raise exception '0480: o texto bo_instalacao_confirmada mudou — ajustar o replace a partir do texto no ar';
  end if;
end $$;

create or replace function public._instalacao_remarcar_orienta()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v   public.vendas;
  c   public.mari_conversas;
  g   uuid := gen_random_uuid();
  ag  text := coalesce(new.detalhe ->> 'agendada_para', '');
begin
  if new.tipo is distinct from 'instalacao_remarcar' then return new; end if;
  select * into v from public.vendas where id = new.venda_id;
  if not found or v.status not in ('1_vendido', '2_aguardando_instalacao') then return new; end if;
  if exists (select 1 from public.chatwoot_acoes a
              where a.venda_id = v.id and a.tipo = 'mensagem' and a.payload ->> 'texto_chave' = 'bo_instalacao_remarcar'
                and coalesce(a.payload ->> 'agendada_para', '') = ag) then return new; end if;
  select * into c from public.mari_conversas where id = nullif(new.detalhe ->> 'conversa_id', '')::uuid;
  if c.id is null or coalesce(c.chatwoot_conversation_id, '') = '' then
    select * into c from public.mari_conversas
     where venda_id = v.id and canal = 'whatsapp' and coalesce(chatwoot_conversation_id, '') <> ''
     order by created_at desc limit 1;
  end if;
  if c.id is null then return new; end if;

  perform public._bo_enfileirar(g, 1, 'instalacao', v.id, c, 'nota', jsonb_build_object('content',
    '📅 O cliente tocou em "Preciso remarcar". Quem remarca é o cliente, pelo WhatsApp da Nio (21) 3605-1000 — a Mari já orientou. '
    || 'Confirme hoje que ele remarcou e grave a nova data em Reagendar (ou ⟳ OS lê a data nova na Nio).'));
  perform public._bo_mensagem(g, 2, 'instalacao', v.id, c, 'bo_instalacao_remarcar', '{}'::jsonb, null, null,
                              'preciso remarcar → WhatsApp da Nio');
  update public.chatwoot_acoes
     set payload = payload || jsonb_build_object('agendada_para', ag),
         executar_apos = greatest(executar_apos, coalesce(public.mari_proximo_horario(now(), c.cidade), executar_apos))
   where grupo = g and tipo = 'mensagem';
  return new;
exception when others then
  return new;   -- nunca derruba a gravação do evento (que vem da fala do cliente)
end $$;
revoke all on function public._instalacao_remarcar_orienta() from public, anon, authenticated;

drop trigger if exists eventos_venda_remarcar_orienta on public.eventos_venda;
create trigger eventos_venda_remarcar_orienta after insert on public.eventos_venda
  for each row when (new.tipo = 'instalacao_remarcar') execute function public._instalacao_remarcar_orienta();

update public.config_lead
   set ajuda = 'O cliente respondeu "Preciso remarcar" ao aviso da instalação. Até a Nio liberar para nós, quem remarca é o CLIENTE, '
            || 'pelo WhatsApp da Nio (21) 3605-1000 — a Mari já orientou na hora. Confirme hoje que ele remarcou e grave a nova data em '
            || 'Reagendar (o NIOGEN avisa o cliente). A Mari não promete data.'
 where parceiro_id = 'dharma' and tipo = 'status' and codigo = 'remarcar';

commit;
