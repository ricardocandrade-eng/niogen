-- NIOGEN | supabase/migrations/0541_regua_lead_e_feedback_agencia.sql | 14/12/2026 — Claude Code (Opus 5.5)
-- Pedido do Ricardo, 14/12: a agência diz que não vendeu porque o humano não entra em até 30 min depois da qualificação.
-- "Precisamos criar um funil muito claro, uma régua, que mostre aonde o lead realmente travou e o tempo em que o consultor assumiu."
-- Decisões dele: o relógio começa em "Viável + interesse"; mostrar também quem parou de responder e em qual etapa; prévia aprovada
-- ("Aprovada") com o pedido de um campo de comentário da agência sobre o atendimento, nas telas Conversas e Canais (Conversa por
-- conversa), e "Coloca um campo pra eu dar a réplica pra ele".
--
--   1) _regua_prazo(início, min): o fim do prazo contado no horário do time (config time_horario, o mesmo do _horas_uteis).
--   2) _regua_leads(ids): por conversa, os marcos da régua tirados do que já é gravado — deu endereço, viável, interesse (a Mari
--      marca o plano escolhido, os dados completos e o pedido de atendente nas tags), dados completos, crédito aprovado, OS e
--      instalação —, o relógio (início = viável + interesse; consultor = 1ª mensagem de pessoa do time depois do
--      interesse; a que veio antes não conta), a maior espera do cliente depois que o consultor assumiu, quem falou por último e a pergunta sem resposta.
--      Devolver a conversa para a Mari não zera o relógio: ele só olha mensagem de pessoa.
--   3) regua_agencia(de, até, agência): a régua pronta para a tela, com a etapa, o prazo e a conta de cada lead (público do anúncio,
--      já era da Nio, cliente, atendimento, Nio, em andamento, venda). SÓ O ADMIN até o Ricardo liberar (config_meta_ads_regras
--      regua_agencia_liberada = 1); liberada, a agência vê a dela, com a pergunta mascarada e sem o nome de quem atendeu.
--   4) agencia_feedback + agencia_feedback_lista/agencia_feedback_gravar: o comentário da agência sobre o atendimento de uma conversa
--      e a réplica do admin, em ordem, com autor e hora. Não muda nada do lead. Ninguém lê a tabela direto (RLS sem policy).
--   5) Aviso no celular do admin (push_pendentes): lead de agência viável, com interesse, e nenhuma pessoa do time escreveu — aos 10
--      e aos 20 min contados no horário do time. A Mari continua até alguém escrever.
--   6) Conferência diária: comentário da agência sem réplica há mais de 24 h.
--   7) Vigia da agência (agencia_leituras_indevidas): as três funções novas que atendem a agência entram na lista das conferidas.
-- Regra 20: (1) a régua só lê: etapa, vez e prazo continuam os do lead_estado; o prazo da régua é medida, não estado novo. (2) o
-- atraso vira aviso no celular (10 e 20 min) e o comentário sem réplica vira item da conferência. (3) o comentário grava só por
-- função, com autor. (4) a fonte é a conversa do NIOGEN (mari_turnos, funil_eventos) e a venda. (5) item novo na conferência.
-- Cenário X260.

begin;
set local lock_timeout = '8s';

-- ───────────────────────── 0. config (regra 15: nada fixo no código) ─────────────────────────
insert into public.config_meta_ads_regras (parceiro_id, chave, valor, descricao) values
  ('dharma', 'regua_prazo_min', 30, 'Régua do lead (0541): minutos, no horário do time, entre o lead viável com interesse e a 1ª mensagem do consultor'),
  ('dharma', 'regua_parado_h', 24, 'Régua do lead (0541): horas sem o cliente responder à nossa mensagem para contar como "parou de responder"'),
  ('dharma', 'regua_aviso_1_min', 10, 'Régua do lead (0541): 1º aviso no celular do admin, em minutos sem consultor (0 desliga)'),
  ('dharma', 'regua_aviso_2_min', 20, 'Régua do lead (0541): 2º aviso no celular do admin, em minutos sem consultor (0 desliga)'),
  ('dharma', 'regua_agencia_liberada', 0, 'Régua do lead (0541): 1 = a agência vê a régua dela no Canais; 0 = só o admin (decisão do Ricardo)')
on conflict (parceiro_id, chave) do nothing;

-- ───────────────────────── 1. fim do prazo no horário do time ─────────────────────────
create or replace function public._regua_prazo(p_ini timestamptz, p_min numeric)
returns timestamptz language plpgsql stable set search_path = public as $$
declare
  h jsonb := public._bo_cfg('time_horario', '{"1": [9, 21], "2": [9, 21], "3": [9, 21], "4": [9, 21], "5": [9, 21], "6": [10, 16]}'::jsonb);
  d date; ini timestamptz; fim timestamptz; faixa jsonb; resta numeric := coalesce(p_min, 0); livre numeric;
begin
  if p_ini is null then return null; end if;
  d := (p_ini at time zone 'America/Sao_Paulo')::date;
  for i in 0 .. 30 loop
    faixa := h -> extract(isodow from d)::int::text;
    if faixa is not null then
      ini := greatest((d + make_time((faixa ->> 0)::int, 0, 0)) at time zone 'America/Sao_Paulo', p_ini);
      fim := (d + make_time((faixa ->> 1)::int, 0, 0)) at time zone 'America/Sao_Paulo';
      if fim > ini then
        livre := extract(epoch from fim - ini) / 60;
        if livre >= resta then return ini + make_interval(secs => (resta * 60)::double precision); end if;
        resta := resta - livre;
      end if;
    end if;
    d := d + 1;
  end loop;
  return null;
end $$;

-- ───────────────────────── 2. os marcos e o relógio de cada conversa ─────────────────────────
create or replace function public._regua_leads(p_ids uuid[])
returns table (conversa_id uuid, endereco_em timestamptz, viavel_em timestamptz, interesse_em timestamptz, interesse_como text,
               dados_em timestamptz, credito_ok_em timestamptz, os_em timestamptz, instalado_em timestamptz, instalacao_para timestamptz,
               inicio_em timestamptz, prazo_em timestamptz, assumiu_em timestamptz, ate_assumir_min numeric,
               maior_espera_min numeric, maior_espera_em timestamptz, ultimo_quem text, ultima_cliente_em timestamptz,
               ultima_nossa_em timestamptz, nossas_sem_resposta int, esperando_nos_desde timestamptz, pergunta text)
language sql stable security definer set search_path = public as $$
  with cfg as materialized (
    select coalesce((select valor from public.config_meta_ads_regras where parceiro_id = 'dharma' and chave = 'regua_prazo_min'), 30) as prazo
  ), c as materialized (
    select m.id, m.created_at, m.cep, m.nio_viab_resultado, m.nio_viab_em, m.cobertura_decisao, m.cobertura_em, m.funil_destino, m.saida_motivo, m.credito_resultado, m.credito_em, m.venda_id
      from public.mari_conversas m where m.id = any (p_ids)
  ), ev as materialized (
    select f.conversa_id as id,
           min(f.em) filter (where f.para = 'cep') as cep_em,
           min(f.em) filter (where f.para = 'viavel') as viavel_ev,
           min(f.em) filter (where f.para = 'qualificada') as qual_em
      from public.funil_eventos f where f.conversa_id = any (p_ids) and f.tipo = 'etapa' group by f.conversa_id
  ), t as materialized (
    -- regra 19: as mensagens são lidas uma vez só; cada conta abaixo é um agrupamento sobre elas, nunca uma busca por lead
    select x.conversa_id as id, x.id as ord, x.papel, x.created_at as em, x.texto,
           case when x.papel <> 'mari' then null
                when x.tags -> 'handoff' ->> 'motivo_handoff' in ('pedido_humano', 'urgencia_alta') then 'pediu atendente'
                when nullif(x.tags ->> 'plano_escolhido', '') is not null then 'escolheu o plano'
                when x.tags -> 'handoff' ->> 'motivo_handoff' = 'dados_completos' then 'mandou os dados' end as sinal,
           x.papel = 'mari' and x.tags -> 'handoff' ->> 'motivo_handoff' = 'dados_completos' as dados,
           lag(x.papel) over w as ant,
           min(case when x.papel <> 'lead' then x.created_at end) over (w rows between 1 following and unbounded following) as prox_nossa
      from public.mari_turnos x where x.conversa_id = any (p_ids) and x.papel in ('lead', 'mari', 'humano')
    window w as (partition by x.conversa_id order by x.created_at, x.id)
  ), mk as materialized (
    select t.id, min(t.em) filter (where t.dados) as dados_hand_em,
           max(t.em) filter (where t.papel = 'lead') as ult_cli, max(t.em) filter (where t.papel <> 'lead') as ult_nossa,
           (array_agg(t.papel order by t.em desc, t.ord desc))[1] as ult_papel,
           (array_agg(t.em order by t.em, t.ord) filter (where t.sinal is not null))[1] as f1_em,
           (array_agg(t.sinal order by t.em, t.ord) filter (where t.sinal is not null))[1] as f1_sinal
      from t group by t.id
  ), b as materialized (
    -- viável = o portal da Nio confirmou, ou a cobertura do NIOGEN deu positivo, o portal não recusou e o lead não saiu sem cobertura.
    -- O evento "viavel" sozinho não basta: sai também pela mancha que o portal depois recusa (L-1294, L-1298, L-1309, L-1322, L-1323).
    select c.id,
           coalesce(ev.cep_em, case when c.cep is not null then coalesce(c.cobertura_em, c.nio_viab_em, c.created_at) end) as endereco_em,
           case when c.nio_viab_resultado = 'viavel' then least(ev.viavel_ev, c.nio_viab_em, c.cobertura_em)
                when coalesce(c.nio_viab_resultado, '') <> 'sem_viabilidade' and c.cobertura_decisao in ('viavel', 'elegivel_200m', 'elegivel_mancha')
                     and coalesce(c.funil_destino, '') <> 'sem_cobertura' and coalesce(c.saida_motivo, '') not in ('fachada_nao_atendida', 'sem_cobertura')
                  then coalesce(least(ev.viavel_ev, c.cobertura_em), ev.qual_em) end as viavel_em,
           least(mk.dados_hand_em, ev.qual_em) as dados_em,
           case when c.credito_resultado in ('aprovado_todas', 'aprovado', 'aprovado_cartao', 'so_cartao', 'aprovado_parcial') then c.credito_em end as credito_ok_em,
           v.nio_os_em, v.instalado_em, v.instalacao_agendada_para, mk.ult_cli, mk.ult_nossa, mk.ult_papel, mk.f1_em, mk.f1_sinal
      from c left join ev on ev.id = c.id left join mk on mk.id = c.id left join public.vendas v on v.id = c.venda_id
  ), f2 as materialized (
    select t.id, (array_agg(t.em order by t.em, t.ord))[1] as em, (array_agg(t.sinal order by t.em, t.ord))[1] as sinal
      from t join b on b.id = t.id where t.sinal is not null and t.em >= b.viavel_em group by t.id
  ), s as materialized (
    -- interesse = o 1º sinal depois de viável (escolheu o plano, mandou os dados ou pediu atendente); se o sinal veio antes de
    -- viável, o relógio começa quando ficou viável. Mensagem do consultor antes do interesse não conta como "já assumiu" (L-1312).
    select b.*, i.interesse_em, i.como,
           case when b.viavel_em is not null and i.interesse_em is not null then greatest(b.viavel_em, i.interesse_em) end as inicio
      from b left join f2 on f2.id = b.id
      cross join lateral (select case when b.viavel_em is null then b.f1_em else coalesce(f2.em, case when b.f1_em < b.viavel_em then b.viavel_em end) end as interesse_em,
                                 case when b.viavel_em is null then b.f1_sinal else coalesce(f2.sinal, b.f1_sinal) end as como) i
  ), h as materialized (
    select t.id, min(t.em) as assumiu from t join s on s.id = t.id where t.papel = 'humano' and t.em >= s.inicio group by t.id
  ), a as materialized (
    select s.*, public._regua_prazo(s.inicio, (select prazo from cfg)) as prazo, h.assumiu
      from s left join h on h.id = s.id
  ), fim as materialized (
    -- depois da última fala do cliente: quantas mensagens nossas, e a 1ª pergunta que ficou sem resposta
    select t.id, count(*)::int as nossas,
           (array_agg(left(t.texto, 600) order by (t.texto like '%?%') desc, t.em, t.ord))[1] as pergunta
      from t join a on a.id = t.id where t.papel <> 'lead' and t.em > coalesce(a.ult_cli, '-infinity') group by t.id
  ), esp as materialized (
    -- o cliente esperando: do 1º recado de cada vez dele (depois que o consultor assumiu) até a nossa resposta. O horário do time
    -- só é contado nas 3 esperas mais longas no relógio comum (regra 19).
    select q.id, round(max(q.espera)) as maior, (array_agg(q.em order by q.espera desc))[1] as maior_em,
           max(q.em) filter (where q.aberta) as esperando_desde
      from (select y.id, y.em, y.prox_nossa is null as aberta, public._horas_uteis(y.em, coalesce(y.prox_nossa, now())) * 60 as espera
              from (select t.id, t.em, t.prox_nossa, row_number() over (partition by t.id order by coalesce(t.prox_nossa, now()) - t.em desc) as n
                      from t join a on a.id = t.id
                     where t.papel = 'lead' and t.ant is distinct from 'lead' and (t.em > a.assumiu or t.prox_nossa is null)) y
             where y.n <= 3 or y.prox_nossa is null) q
     group by q.id
  )
  select a.id, a.endereco_em, a.viavel_em, a.interesse_em, a.como, a.dados_em, a.credito_ok_em, a.nio_os_em, a.instalado_em,
         a.instalacao_agendada_para, a.inicio, a.prazo, a.assumiu,
         case when a.inicio is null then null else round(public._horas_uteis(a.inicio, coalesce(a.assumiu, now())) * 60) end,
         case when a.assumiu is not null then esp.maior end, case when a.assumiu is not null then esp.maior_em end,
         a.ult_papel, a.ult_cli, a.ult_nossa, coalesce(fim.nossas, 0),
         case when a.ult_papel = 'lead' then esp.esperando_desde end,
         case when a.ult_papel <> 'lead' then fim.pergunta end
    from a left join fim on fim.id = a.id left join esp on esp.id = a.id
$$;

-- ───────────────────────── 3. a régua pronta para a tela ─────────────────────────
create or replace function public.regua_agencia(p_de date default null, p_ate date default null, p_agencia_id text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_lib numeric; v_prazo numeric; v_parado numeric; v_ag boolean; v_ids uuid[]; r jsonb; v_lim int := 1500;
begin
  select coalesce(max(valor) filter (where chave = 'regua_agencia_liberada'), 0), coalesce(max(valor) filter (where chave = 'regua_prazo_min'), 30),
         coalesce(max(valor) filter (where chave = 'regua_parado_h'), 24)
    into v_lib, v_prazo, v_parado
    from public.config_meta_ads_regras where parceiro_id = 'dharma' and chave like 'regua\_%';
  if coalesce(public.meu_perfil(), '') = 'admin' then v_ag := false;
  elsif public.sou_agencia() and v_lib >= 1 then v_ag := true;
  else return null;   -- backoffice, vendedor e a agência antes da liberação não recebem nada
  end if;
  select array_agg(x.id) into v_ids from (
    select c.id from public.v_mari_conversa_anuncio a join public.mari_conversas c on c.id = a.conversa_id
     where a.campanha_id in (select public.agencia_campanhas(p_agencia_id))
       and c.origem = 'meta_ads' and c.canal = 'whatsapp' and coalesce(c.telefone, '') not like '5500000000%'
       and (p_de is null or c.created_at >= (p_de::timestamp at time zone 'America/Sao_Paulo'))
       and (p_ate is null or c.created_at < ((p_ate + 1)::timestamp at time zone 'America/Sao_Paulo'))
     order by c.created_at desc limit v_lim) x;
  with g as materialized (select * from public._regua_leads(coalesce(v_ids, '{}'::uuid[])) offset 0),
  ad as materialized (
    select a.conversa_id, a.ad_nome, a.campanha_nome, d.agencia_id
      from (select * from public.v_mari_conversa_anuncio where conversa_id = any (coalesce(v_ids, '{}'::uuid[])) offset 0) a
      left join public.meta_ads_campanhas_dono d on d.campanha_id = a.campanha_id
  ), x as materialized (
    select g.*, c.lead_numero, c.created_at as chegou_em, c.funil_destino as destino, c.funil_destino_em, c.saida_motivo, c.credito_resultado,
           c.funil_etapa, ad.ad_nome, ad.campanha_nome, ad.agencia_id,
           coalesce(nullif(btrim(c.dados ->> 'nome'), ''), case when length(regexp_replace(coalesce(c.nome_contato, ''), '\D', '', 'g')) < 8 then nullif(btrim(c.nome_contato), '') end) as nome,
           case when g.instalado_em is not null then 7 when g.os_em is not null then 6 when g.credito_ok_em is not null then 5
                when g.viavel_em is not null and g.dados_em is not null then 4 when g.viavel_em is not null and g.interesse_em is not null then 3
                when g.viavel_em is not null then 2 when g.endereco_em is not null then 1 else 0 end as nivel,
           case when g.inicio_em is null then 'sem_relogio'
                when g.assumiu_em is not null then case when g.assumiu_em <= g.prazo_em then 'no_prazo' else 'atrasou' end
                when coalesce(c.funil_destino, 'em_andamento') <> 'em_andamento' and coalesce(c.funil_destino_em, now()) <= coalesce(g.prazo_em, now()) then 'saiu_antes'
                when g.prazo_em < now() then 'vencido' else 'correndo' end as prazo_status,
           coalesce(c.funil_destino, 'em_andamento') in ('em_andamento', 'sem_resposta') and g.os_em is null and g.instalacao_para is null
             and coalesce(g.ultimo_quem, 'mari') <> 'lead'
             and coalesce(g.ultima_cliente_em, c.created_at) < now() - make_interval(hours => v_parado::int) as parado
      from g join public.mari_conversas c on c.id = g.conversa_id left join ad on ad.conversa_id = g.conversa_id
  ), y as (
    select x.*,
           case when x.os_em is not null or x.instalado_em is not null then 'venda'
                when x.destino in ('ja_cliente_nio', 'pedido_nio') or x.saida_motivo in ('ja_cliente_nio', 'pedido_nio_cpf', 'pedido_nio_endereco') then 'ja_nio'
                when x.destino = 'sem_cobertura' or x.saida_motivo in ('fachada_nao_atendida', 'sem_cobertura') then case when x.nivel >= 2 then 'nio' else 'publico' end
                when x.destino in ('fora_area', 'credito_negado', 'reprovado_biometria')
                  or x.saida_motivo in ('cidade_nao_atendida', 'fora_area', 'credito_negado', 'reprovado_biometria', 'venda_indevida_fraude') then 'publico'
                when x.saida_motivo = 'nio_nao_instalou' then 'nio'
                when x.destino = 'sem_resposta' or x.parado then case when x.nivel >= 3 and x.prazo_status in ('atrasou', 'vencido') then 'atendimento' else 'cliente' end
                when x.destino = 'em_andamento' or x.destino is null then 'andamento'
                else 'cliente' end as conta
      from x
  )
  select jsonb_build_object(
           'linhas', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'id', y.conversa_id, 'lead', coalesce('L-' || y.lead_numero::text, 'C-' || left(y.conversa_id::text, 6)), 'nome', public.mascarar_texto(y.nome),
             'chegou_em', y.chegou_em, 'agencia_id', y.agencia_id, 'ad_nome', y.ad_nome, 'campanha_nome', y.campanha_nome,
             'destino', y.destino, 'saida_motivo', y.saida_motivo, 'credito', y.credito_resultado, 'nivel', y.nivel, 'conta', y.conta,
             'endereco_em', y.endereco_em, 'viavel_em', y.viavel_em, 'interesse_em', y.interesse_em, 'interesse_como', y.interesse_como,
             'dados_em', y.dados_em, 'credito_ok_em', y.credito_ok_em, 'os_em', y.os_em, 'instalado_em', y.instalado_em, 'instalacao_para', y.instalacao_para,
             'inicio_em', y.inicio_em, 'prazo_em', y.prazo_em, 'assumiu_em', y.assumiu_em, 'ate_assumir_min', y.ate_assumir_min,
             'prazo_status', y.prazo_status, 'maior_espera_min', y.maior_espera_min, 'maior_espera_em', y.maior_espera_em,
             'ultimo_quem', case y.ultimo_quem when 'lead' then 'cliente' when 'mari' then 'mari' when 'humano' then 'time' end,
             'ultima_cliente_em', y.ultima_cliente_em, 'ultima_nossa_em', y.ultima_nossa_em, 'nossas_sem_resposta', y.nossas_sem_resposta,
             'esperando_nos_desde', y.esperando_nos_desde, 'parado', y.parado,
             'pergunta', left(case when v_ag then regexp_replace(public._agencia_fala(y.pergunta), '(Aqui é|\m[Ss]ou) (o |a )?[A-ZÀ-Ú][a-zà-ú]+( [A-ZÀ-Ú][a-zà-ú]+)?', '\1 [atendente]', 'g')
                                   else public._agencia_fala(y.pergunta) end, 220)
           )) order by y.chegou_em desc), '[]'::jsonb),
           'prazo_min', v_prazo, 'parado_h', v_parado, 'agencia', v_ag, 'liberada', v_lib >= 1,
           'truncado', coalesce(array_length(v_ids, 1), 0) >= v_lim) into r
    from y;
  return r;
end $$;

-- ───────────────────────── 4. comentário da agência e réplica do admin ─────────────────────────
create table if not exists public.agencia_feedback (
  id          bigint generated always as identity primary key,
  parceiro_id text not null default 'dharma',
  conversa_id uuid not null references public.mari_conversas (id) on delete cascade,
  agencia_id  text not null,
  de          text not null check (de in ('agencia', 'dharma')),
  texto       text not null check (length(btrim(texto)) between 2 and 1500),
  autor       uuid not null default auth.uid(),
  criado_em   timestamptz not null default now()
);
create index if not exists agencia_feedback_conversa on public.agencia_feedback (conversa_id, criado_em);
create index if not exists agencia_feedback_agencia on public.agencia_feedback (agencia_id, criado_em desc);
alter table public.agencia_feedback enable row level security;   -- sem policy: só pelas funções abaixo
revoke all on public.agencia_feedback from anon, authenticated;
comment on table public.agencia_feedback is
  'Comentário da agência sobre o atendimento de uma conversa de anúncio dela, e a réplica do admin (0541). Só por agencia_feedback_gravar/_lista.';

create or replace function public.agencia_feedback_lista(p_agencia_id text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') and not public.sou_agencia() then return null; end if;
  -- chave = o nº do lead ("L-1312"), o mesmo que as telas mostram (a lista do Canais não traz o id da conversa)
  select coalesce(jsonb_object_agg(z.lead, z.itens), '{}'::jsonb) into r
    from (select coalesce('L-' || c.lead_numero::text, 'C-' || left(c.id::text, 6)) as lead,
                 jsonb_agg(jsonb_build_object('id', f.id, 'de', f.de, 'texto', f.texto, 'em', f.criado_em) order by f.criado_em, f.id) as itens
            from public.agencia_feedback f join public.mari_conversas c on c.id = f.conversa_id
           where f.conversa_id in (select a.conversa_id from public.v_mari_conversa_anuncio a where a.campanha_id in (select public.agencia_campanhas(p_agencia_id)))
           group by c.id, c.lead_numero) z;
  return r;
end $$;

create or replace function public.agencia_feedback_gravar(p_conversa uuid, p_texto text, p_agencia_id text default null, p_lead text default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare v_de text; v_ag text; v_txt text := btrim(coalesce(p_texto, '')); v_id bigint; v_em timestamptz;
begin
  -- a lista do Canais conhece o lead pelo número ("L-1312"): sem o id, acha a conversa por ele
  if p_conversa is null and p_lead ~ '^L-\d+$' then
    select c.id into p_conversa from public.mari_conversas c where c.lead_numero = substr(p_lead, 3)::bigint limit 1;
  end if;
  if public.sou_agencia() then v_de := 'agencia';
  elsif coalesce(public.meu_perfil(), '') = 'admin' then v_de := 'dharma';
  else raise exception 'Só a agência comenta e só o admin responde aqui.' using errcode = '42501';
  end if;
  if length(v_txt) < 2 then raise exception 'Escreva o comentário.' using errcode = 'P0001'; end if;
  if length(v_txt) > 1500 then raise exception 'Comentário longo demais: até 1.500 letras.' using errcode = 'P0001'; end if;
  -- a porta: a conversa precisa ser de uma campanha da agência, pela mesma regra das outras funções da agência
  select d.agencia_id into v_ag
    from public.v_mari_conversa_anuncio a join public.mari_conversas c on c.id = a.conversa_id
    join public.meta_ads_campanhas_dono d on d.campanha_id = a.campanha_id
   where a.conversa_id = p_conversa and a.campanha_id in (select public.agencia_campanhas(p_agencia_id))
     and c.origem = 'meta_ads' and c.canal = 'whatsapp' and coalesce(c.telefone, '') not like '5500000000%'
   limit 1;
  if v_ag is null then raise exception 'Esta conversa não é de um anúncio da agência.' using errcode = 'P0001'; end if;
  if (select count(*) from public.agencia_feedback f where f.conversa_id = p_conversa) >= 100 then
    raise exception 'Esta conversa já tem 100 comentários.' using errcode = 'P0001';
  end if;
  insert into public.agencia_feedback (conversa_id, agencia_id, de, texto, autor)
  values (p_conversa, v_ag, v_de, v_txt, auth.uid()) returning id, criado_em into v_id, v_em;
  return jsonb_build_object('id', v_id, 'de', v_de, 'texto', v_txt, 'em', v_em);
end $$;

revoke all on function public._regua_prazo(timestamptz, numeric) from public, anon, authenticated;
revoke all on function public._regua_leads(uuid[]) from public, anon, authenticated;
revoke all on function public.regua_agencia(date, date, text) from public, anon;
revoke all on function public.agencia_feedback_lista(text) from public, anon;
revoke all on function public.agencia_feedback_gravar(uuid, text, text, text) from public, anon;
grant execute on function public.regua_agencia(date, date, text) to authenticated;
grant execute on function public.agencia_feedback_lista(text) to authenticated;
grant execute on function public.agencia_feedback_gravar(uuid, text, text, text) to authenticated;

-- ───────────────────────── 5. aviso no celular aos 10 e aos 20 min ─────────────────────────
create or replace function public._regua_avisos()
returns table (conversa_id uuid, lead_numero bigint, marco int, como text, prazo_min numeric, prazo_em timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare v_a1 numeric; v_a2 numeric; v_p numeric; v_ids uuid[];
begin
  select coalesce(max(valor) filter (where chave = 'regua_aviso_1_min'), 10), coalesce(max(valor) filter (where chave = 'regua_aviso_2_min'), 20),
         coalesce(max(valor) filter (where chave = 'regua_prazo_min'), 30)
    into v_a1, v_a2, v_p from public.config_meta_ads_regras where parceiro_id = 'dharma' and chave like 'regua\_%';
  if coalesce(v_a1, 0) <= 0 and coalesce(v_a2, 0) <= 0 then return; end if;
  -- regra 19 (4): a lista vem antes, em comando próprio
  select array_agg(c.id) into v_ids
    from public.mari_conversas c join public.v_mari_conversa_anuncio a on a.conversa_id = c.id
    join public.meta_ads_campanhas_dono d on d.campanha_id = a.campanha_id and d.dono = 'agencia'
   where c.origem = 'meta_ads' and c.canal = 'whatsapp' and coalesce(c.funil_destino, 'em_andamento') = 'em_andamento'
     and coalesce(c.telefone, '') not like '5500000000%' and c.updated_at > now() - interval '3 days';
  if v_ids is null then return; end if;
  return query
    select g.conversa_id, c.lead_numero,
           (case when v_a2 > 0 and g.ate_assumir_min >= v_a2 then v_a2 else v_a1 end)::int, g.interesse_como, v_p, g.prazo_em
      from public._regua_leads(v_ids) g join public.mari_conversas c on c.id = g.conversa_id
     where g.inicio_em is not null and g.assumiu_em is null
       and g.ate_assumir_min >= least(nullif(v_a1, 0), nullif(v_a2, 0)) and g.ate_assumir_min < v_p + 30;
end $$;
revoke all on function public._regua_avisos() from public, anon, authenticated;

do $do$
declare
  d text := pg_get_functiondef('public.push_pendentes(text)'::regprocedure);
  marca constant text := E'\n  ), alvo as (';
  novo constant text := $novo$
    union all
    -- 0541: régua do lead da agência (Ricardo, 14/12): viável, com interesse, e nenhuma pessoa do time escreveu — aos 10 e aos 20 min
    -- contados no horário do time; um aviso por marco (a chave leva o marco). Só o admin.
    select 'regua_prazo'::text, rg.conversa_id::text || ':' || rg.marco, rg.conversa_id, null::uuid,
           '⏱ L-' || rg.lead_numero || ' esperando o consultor há ' || rg.marco || ' min',
           'Lead de agência ' || coalesce(rg.como, 'com interesse') || '. Prazo de ' || rg.prazo_min::int || ' min'
             || coalesce(' às ' || to_char(rg.prazo_em at time zone 'America/Sao_Paulo', 'HH24"h"MI'), '') || '. A Mari segue até você escrever.',
           'conversas.html?de=push#c=' || rg.conversa_id, true
      from public._regua_avisos() rg
  ), alvo as ($novo$;
begin
  if position('''regua_prazo''' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, marca, ''))) / length(marca) <> 1 then
    raise exception '0541: push_pendentes mudou — o "), alvo as (" não foi achado uma vez só';
  end if;
  d := replace(d, marca, novo);
  if position('when ''campanha_nova'' then 0' in d) > 0 then
    d := replace(d, 'when ''campanha_nova'' then 0', 'when ''campanha_nova'' then 0 when ''regua_prazo'' then 0');
  end if;
  execute d;
end;
$do$;

-- ───────────────────────── 6. conferência diária ─────────────────────────
do $do$
declare
  d     text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  fim   constant text := E'return it;\\s*end;\\s*\\$function\\$\\s*$';
  novo  constant text := $novo$-- 0541 — comentário da agência sobre o atendimento sem réplica do admin há mais de 24 h
  select count(*), string_agg(coalesce('L-' || c.lead_numero::text, 'conversa'), ', ' order by z.em) into n, ex
    from (select distinct on (f.conversa_id) f.conversa_id, f.de, f.criado_em as em from public.agencia_feedback f
           order by f.conversa_id, f.criado_em desc, f.id desc) z
    join public.mari_conversas c on c.id = z.conversa_id
   where z.de = 'agencia' and z.em < now() - interval '24 hours';
  it := it || jsonb_build_object('codigo', 'agencia_feedback_sem_replica', 'nome', 'Agência: comentário sobre o atendimento sem réplica',
    'nivel', case when n = 0 then 'ok' else 'atencao' end, 'n', n,
    'texto', case when n = 0 then 'todo comentário da agência tem réplica' else format('%s conversa(s) com comentário da agência sem réplica há mais de 24 h: %s', n, left(ex, 160)) end,
    'fazer', case when n = 0 then null else 'Canais › Leads e atendimento › Conversa por conversa: abrir o comentário e responder.' end);

  return it;
end;
$function$
$novo$;
begin
  if position('agencia_feedback_sem_replica' in d) > 0 then return; end if;
  if d !~ fim then
    raise exception '0541: conferencia_itens mudou — o "return it;" final não foi achado';
  end if;
  execute left(d, length(d) - length(substring(d from fim))) || novo;
  if position('agencia_feedback_sem_replica' in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0541: o item do comentário da agência não entrou na conferencia_itens';
  end if;
end;
$do$;

-- ───────────────────────── 7. vigia da agência ─────────────────────────
do $$
declare d text := pg_get_functiondef('public.agencia_leituras_indevidas'::regproc);
begin
  if position('''regua_agencia''' in d) > 0 then return; end if;
  if regexp_count(d, 'funcoes_ok text\[\] := array\[') <> 1 then
    raise exception '0541: agencia_leituras_indevidas mudou — refazer a lista das funções conferidas a partir da versão no ar';
  end if;
  d := regexp_replace(d, 'funcoes_ok text\[\] := array\[',
                      'funcoes_ok text[] := array[''regua_agencia'', ''agencia_feedback_lista'', ''agencia_feedback_gravar'', ');   -- 0541
  execute d;
end $$;

notify pgrst, 'reload schema';

commit;
