-- NIOGEN | supabase/migrations/0503_aviso_mensagem_nao_entregue.sql | 05/12/2026 22h25 — Claude Code / Opus 5.5
-- Ricardo, 05/12 ~22h, depois do L-957 (3 mensagens das 21h35–21h36 recusadas pela Meta, erro 131026, e ninguém soube): "faz o
-- NIOGEN avisar quando a mensagem falhar" → "Celular + faixa" · "Quem mandou".
-- O que muda:
--  (1) _msg_falhou_ativas(): as conversas com mensagem nossa recusada pelo WhatsApp (mari_msg_cw.status = 'falhou', que o 2 · Entrada
--      já grava desde a 0334) nas últimas 6 h, sem nada entregue/lido nem fala do cliente depois. Uma linha por conversa: quantas,
--      desde quando, a chave da sequência (conversa:1ª mensagem recusada) e quem mandou a última (chatwoot_acoes.criada_por da
--      mensagem que saiu no mesmo minuto; Mari, aviso automático ou envio pelo Chatwoot = sem autor).
--  (2) push_pendentes: aviso novo "msg_falhou" no celular de quem mandou; sem autor, ou autor sem celular cadastrado, vai para
--      admin e backoffice. Um por sequência (a chave muda quando uma mensagem volta a ser entregue ou o cliente escreve). Sem
--      horário: quem manda está acordado. Remendada da versão no ar (md5 eb7df183…), só o bloco novo.
--  (3) push_envios.gatilho aceita 'msg_falhou'.
-- A faixa vermelha na conversa (docs/assets/conversa.js) sai já na 1ª recusa, lendo a mari_msg_cw que a tela já carrega.
-- Regra 15: sem tabela nova. Regra 20: (1) sem estado novo de lead — a recusa é fato da mensagem (fonte: a Meta via Chatwoot);
-- (2) ninguém parado em silêncio: a recusa, que era só um ⚠ no balão, vira push e faixa com o que fazer (ligar); (3) nada grava
-- estado; (4) fonte única: mari_msg_cw; (5) conferência: sem item novo — o aviso é o alarme, medido no push_envios.
-- Regras de ouro 2 e 10: nenhum evento novo na porta. Cenário X225. Desempenho: push_pendentes +1 leitura pequena (falhas de 6 h,
-- pelo índice mari_msg_cw_conversa); tela: nenhuma consulta nova.
begin;

alter table public.push_envios drop constraint if exists push_envios_gatilho_check;
alter table public.push_envios add constraint push_envios_gatilho_check check (gatilho = any (array['venda_ativar', 'venda_ativar_parada',
  'campanha_nova', 'janela_24h', 'objecao', 'docs_vencendo', 'fatura_d5', 'm10_risco', 'mari_parada', 'teste', 'handoff_sem_resposta',
  'msg_falhou']));

create index if not exists mari_msg_cw_falhou on public.mari_msg_cw (criado_em desc) where status = 'falhou' and direcao = 'out';

create or replace function public._msg_falhou_ativas(p_horas int default 6)
returns table (conversa_id uuid, chave text, n int, desde timestamptz, ultima timestamptz, autor uuid)
language sql stable security definer set search_path = public as $$
  with f as (
    select m.conversa_id, m.chatwoot_conversation_id, m.cw_msg_id, m.criado_em
      from public.mari_msg_cw m
     where m.direcao = 'out' and m.status = 'falhou' and m.conversa_id is not null
       and m.criado_em > now() - make_interval(hours => greatest(coalesce(p_horas, 6), 1))
       and not exists (select 1 from public.mari_msg_cw d
                        where d.conversa_id = m.conversa_id and d.criado_em > m.criado_em
                          and (d.direcao = 'in' or d.status in ('entregue', 'lida')))
  ), g as (
    select f.conversa_id, count(*)::int as n, min(f.criado_em) as desde, max(f.criado_em) as ultima,
           (array_agg(f.cw_msg_id order by f.criado_em))[1] as primeira,
           (array_agg(f.chatwoot_conversation_id order by f.criado_em desc))[1] as cw
      from f group by f.conversa_id
  )
  select g.conversa_id, g.conversa_id::text || ':' || g.primeira, g.n, g.desde, g.ultima,
         (select a.criada_por from public.chatwoot_acoes a
           where a.chatwoot_conversation_id = g.cw and a.tipo = 'mensagem' and a.criada_por is not null
             and a.feita_em between g.ultima - interval '1 minute' and g.ultima + interval '1 minute'
           order by abs(extract(epoch from (a.feita_em - g.ultima))) limit 1)
    from g
$$;
revoke all on function public._msg_falhou_ativas(int) from public, anon, authenticated;

create or replace function public.push_pendentes(p_vapid_publica text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_cfg   jsonb := coalesce((select valor from public.config_regras where chave = 'push'), '{}'::jsonb);
  v_max   int := coalesce((v_cfg ->> 'max_por_rodada')::int, 40);
  v_docs  int := coalesce((select (valor #>> '{}')::int from public.config_regras where chave = 'prazo_docs_dias'), 15);
  v_docs_on boolean := coalesce((select (valor #>> '{}')::boolean from public.config_regras where chave = 'docs_exigidos'), true);
  v_saida jsonb;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'Só o n8n (service role).' using errcode = '42501'; end if;
  if nullif(btrim(p_vapid_publica), '') is not null and v_cfg ->> 'vapid_publica' is distinct from btrim(p_vapid_publica) then
    update public.config_regras set valor = jsonb_set(valor, '{vapid_publica}', to_jsonb(btrim(p_vapid_publica))), atualizado_em = now()
     where chave = 'push';
  end if;
  if not coalesce((v_cfg ->> 'ligado')::boolean, true) then return '[]'::jsonb; end if;

  with ev as (
    select 'janela_24h'::text as gatilho, o.conversa_id::text as chave, o.conversa_id, null::uuid as venda_id,
           '⏱ Janela de 24 h fechando' || coalesce(' · R$ ' || to_char(o.valor_mes, 'FM999G990'), '') as titulo,
           coalesce(nullif(split_part(btrim(o.nome), ' ', 1), ''), 'Cliente') || coalesce(' · ' || o.cidade, '') || ' — ' || o.motivo as corpo,
           'fila.html?de=push#conversa=' || o.conversa_id as url, false as so_admin
      from public.v_oportunidades o where 'O1' = any (o.regras)
    union all
    select 'objecao', o.conversa_id::text, o.conversa_id, null,
           '🔥 Objeção parada' || coalesce(' · R$ ' || to_char(o.valor_mes, 'FM999G990'), ''),
           coalesce(nullif(split_part(btrim(o.nome), ' ', 1), ''), 'Cliente') || coalesce(' · ' || o.cidade, '') || ' — ' || o.motivo,
           'fila.html?de=push#conversa=' || o.conversa_id, false
      from public.v_oportunidades o where 'O3' = any (o.regras)
    union all
    select 'fatura_d5', o.conversa_id::text, o.conversa_id, null, '💰 Fatura em aberto',
           coalesce(nullif(split_part(btrim(o.nome), ' ', 1), ''), 'Cliente') || ' — ' || o.motivo,
           'fila.html?de=push#conversa=' || o.conversa_id, false
      from public.v_oportunidades o where o.regras && array['O8', 'O9']
    union all
    select 'docs_vencendo', v.id::text, null, v.id, '📄 Documentos vencendo',
           coalesce(nullif(split_part(btrim(v.cliente_nome), ' ', 1), ''), 'Cliente') || coalesce(' · ' || v.cidade, '') || ' — '
             || case when v.instalado_em + make_interval(days => v_docs) < now() then 'prazo dos documentos à Nio venceu em '
                     else 'documentos à Nio até ' end
             || to_char((v.instalado_em + make_interval(days => v_docs)) at time zone 'America/Sao_Paulo', 'DD/MM'),
           'fila.html?de=push#venda=' || v.id, false
      from public.vendas v
     where v_docs_on and v.status in ('3_instalado', '4_ativo_provisorio') and v.instalado_em is not null
       and v.docs_entregues_em is null and v.docs_dispensados_em is null
       and v.instalado_em > now() - interval '90 days'
       and v.instalado_em + make_interval(days => v_docs) <= now() + interval '3 days'
    union all
    select 'mari_parada', a.conversa_id::text, a.conversa_id, null, case when s.vez_do_time then '🙋 Cliente esperando o time' else '🔴 Mari parada' end,
           coalesce(nullif(split_part(btrim(s.nome), ' ', 1), ''), 'Cliente') || ' esperando resposta há '
             || floor(extract(epoch from (now() - a.episodio_inicio)) / 60)::int || ' min — ninguém respondeu',
           'conversas.html?de=push#c=' || a.conversa_id, true
      from public.mari_alarmes a join public.v_mari_sem_resposta s on s.id = a.conversa_id
     where a.resolvido_em is null and a.avisado_em is not null
    union all
    -- 0296 (C4, Ricardo 17/11): handoff para o time sem ninguém responder em 2 h úteis → aviso no celular do admin
    -- (em 24 h úteis a Mari volta sozinha: prazo:handoff_sem_resposta, na _porta_prazos)
    select 'handoff_sem_resposta', m.id::text, m.id, null,
           '🙋 Handoff sem resposta há ' || floor(public._horas_uteis(m.handoff_em, now()))::int || ' h úteis',
           coalesce(nullif(split_part(btrim(coalesce(m.nome_contato, '')), ' ', 1), ''), 'Cliente') || coalesce(' · ' || m.cidade, '')
             || ' — pediu ' || case m.handoff_motivo when 'pedido_humano' then 'uma pessoa' when 'objecao' then 'ajuda com uma objeção'
                                                     else 'atenção urgente' end || ' e ninguém do time respondeu',
           'fila.html?de=push#conversa=' || m.id, true
      from public.mari_conversas m
     where m.canal = 'whatsapp' and m.status = 'handoff_realizado' and m.handoff_motivo in ('pedido_humano', 'objecao', 'urgencia_alta')
       and coalesce(m.funil_destino, 'em_andamento') = 'em_andamento' and m.espera_ate is null
       and (coalesce(m.time_atribuido, false) or m.chatwoot_time is not null)
       and m.chatwoot_agente is null and not coalesce(m.humano_atribuido, false)
       and coalesce(m.telefone, '') not like '5500000000%'
       and m.handoff_em > now() - interval '7 days'
       and not exists (select 1 from public.mari_turnos t where t.conversa_id = m.id and t.papel = 'humano' and t.created_at > m.handoff_em)
       and public._horas_uteis(m.handoff_em, now())
           >= coalesce(nullif(public._bo_cfg('handoff_aviso_celular_horas_uteis', '2'::jsonb) #>> '{}', '')::numeric, 2)
    union all
    -- 0406: campanha nova na conta da Meta, sem dono: o admin diz se é da agência. 1 aviso por campanha (avisada_em), só das 8h às 21h
    -- (fora disso sai às 8h), até 3 por dia.
    select * from (
      select 'campanha_nova'::text, d.campanha_id, null::uuid, null::uuid, '📣 Campanha nova na Meta',
             coalesce(d.campanha_nome, d.campanha_id) || ' — é da agência ou nossa? Toque para dizer.',
             'configuracoes.html?de=push#agencia', true
        from public.meta_ads_campanhas_dono d
       where d.dono is null and d.avisada_em is null
         and extract(hour from now() at time zone 'America/Sao_Paulo') between 8 and 20
       order by d.vista_em
       limit greatest(0, 3 - (select count(distinct p.chave)::int from public.push_envios p
                                where p.gatilho = 'campanha_nova'
                                  and p.criado_em >= ((now() at time zone 'America/Sao_Paulo')::date::timestamp at time zone 'America/Sao_Paulo')))
    ) cn
    union all
    -- 0477: venda pronta para ativar (pronta para o portal, não adiada) e parada além do prazo vermelho (só admin), das 8h às 21h
    select 'venda_ativar'::text, a.venda_id::text, null::uuid, a.venda_id, '⚡ Venda pronta para ativar',
           coalesce(a.nome, 'Cliente') || coalesce(' · ' || a.cidade, '') || coalesce(' · ' || a.plano, '') || ' — faça o pedido no portal da Nio',
           'venda.html?de=push&id=' || a.venda_id, false
      from public._ativar_fila() a, (select coalesce((select valor from public.config_regras where chave = 'ativar_aviso'), '{}'::jsonb) as c) k
     where not a.adiada and coalesce((k.c ->> 'ligado')::boolean, true)
       and extract(hour from now() at time zone 'America/Sao_Paulo') >= coalesce((k.c ->> 'push_de')::int, 8)
       and extract(hour from now() at time zone 'America/Sao_Paulo') < coalesce((k.c ->> 'push_ate')::int, 21)
    union all
    select 'venda_ativar_parada'::text, a.venda_id::text, null::uuid, a.venda_id,
           '🔴 Venda parada sem ativar há ' || floor(extract(epoch from (now() - a.desde)) / 60)::int || ' min',
           coalesce(a.nome, 'Cliente') || coalesce(' · ' || a.cidade, '') || ' — pronta para o portal e ninguém fez o pedido',
           'venda.html?de=push&id=' || a.venda_id, true
      from public._ativar_fila() a, (select coalesce((select valor from public.config_regras where chave = 'ativar_aviso'), '{}'::jsonb) as c) k
     where not a.adiada and coalesce((k.c ->> 'ligado')::boolean, true)
       and a.desde < now() - make_interval(mins => coalesce((k.c ->> 'vermelho_min')::int, 30))
       and extract(hour from now() at time zone 'America/Sao_Paulo') >= coalesce((k.c ->> 'push_de')::int, 8)
       and extract(hour from now() at time zone 'America/Sao_Paulo') < coalesce((k.c ->> 'push_ate')::int, 21)
  ), alvo as (
    select s.id as sub_id, s.perfil, s.endpoint, s.keys, u.perfil as tipo
      from public.push_subscriptions s join public.usuarios u on u.id = s.perfil
     where s.ativo and u.ativo and u.perfil in ('admin', 'backoffice')
  ), novos as (
    insert into public.push_envios (subscription_id, perfil, gatilho, chave, conversa_id, venda_id, titulo, corpo, url)
    select a.sub_id, a.perfil, e.gatilho, e.chave, e.conversa_id, e.venda_id, left(e.titulo, 80), left(e.corpo, 180), e.url
      from ev e join alvo a on (not e.so_admin or a.tipo = 'admin')
     order by case e.gatilho when 'mari_parada' then 0 when 'handoff_sem_resposta' then 0 when 'venda_ativar' then 0 when 'venda_ativar_parada' then 0 when 'campanha_nova' then 0 when 'janela_24h' then 1 when 'docs_vencendo' then 2 else 3 end
     limit v_max
    on conflict (subscription_id, gatilho, chave, dia) do nothing
    returning id, subscription_id, gatilho, chave, titulo, corpo, url
  ), falhou_ev as (
    -- 0503 (Ricardo, 05/12: "faz o NIOGEN avisar quando a mensagem falhar"): o WhatsApp recusou mensagem nossa e nada foi entregue
    -- nem o cliente escreveu depois → push no celular de quem mandou (sem ninguém com celular: admin e backoffice). Um por sequência.
    select f.conversa_id, f.chave, f.autor,
           '📵 Mensagem não entregue' as titulo,
           coalesce(nullif(split_part(btrim(coalesce(c.nome_contato, '')), ' ', 1), ''), 'Cliente')
             || coalesce(' · L-' || c.lead_numero, '') || ' — o WhatsApp recusou '
             || case when f.n = 1 then 'a mensagem das ' else f.n || ' mensagens desde ' end
             || to_char(f.desde at time zone 'America/Sao_Paulo', 'HH24"h"MI') || '. Ligue antes de mandar outra.' as corpo,
           'conversas.html?de=push#c=' || f.conversa_id as url
      from public._msg_falhou_ativas() f join public.mari_conversas c on c.id = f.conversa_id
  ), falhou_novos as (
    insert into public.push_envios (subscription_id, perfil, gatilho, chave, conversa_id, venda_id, titulo, corpo, url)
    select a.sub_id, a.perfil, 'msg_falhou', e.chave, e.conversa_id, null, left(e.titulo, 80), left(e.corpo, 180), e.url
      from falhou_ev e join alvo a
        on (a.perfil = e.autor
            or (not exists (select 1 from alvo a2 where a2.perfil = e.autor) and a.tipo in ('admin', 'backoffice')))
    on conflict (subscription_id, gatilho, chave, dia) do nothing
    returning id, subscription_id, gatilho, chave, titulo, corpo, url
  ), campanha_avisada as (
    update public.meta_ads_campanhas_dono set avisada_em = now()
     where avisada_em is null and campanha_id in (select chave from novos where gatilho = 'campanha_nova')
    returning 1
  ), testes as (
    select p.id, p.subscription_id, p.gatilho, p.chave, p.titulo, p.corpo, p.url
      from public.push_envios p where p.gatilho = 'teste' and p.status = 'pendente' and p.criado_em > now() - interval '30 minutes'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', n.id, 'endpoint', s.endpoint, 'keys', s.keys,
           'payload', jsonb_build_object('titulo', n.titulo, 'corpo', n.corpo,
                                         'url', n.url,
                                         'envio', n.id, 'tag', n.gatilho || ':' || n.chave, 'gatilho', n.gatilho))), '[]'::jsonb)
    into v_saida
    from (select * from novos union all select * from falhou_novos union all select * from testes) n join public.push_subscriptions s on s.id = n.subscription_id;
  return v_saida;
end $function$;

commit;
