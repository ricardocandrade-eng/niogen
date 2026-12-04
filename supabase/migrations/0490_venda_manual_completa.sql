-- NIOGEN | supabase/migrations/0490_venda_manual_completa.sql | 04/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 04/12/2026, caso L-1004 (pedido feito à mão no portal ontem, lançado hoje no NIOGEN): "Tentativa de lançar venda a mão, sem
-- sucesso. Tentei editar pela ficha, mas o crédito não passa." · "ao tentar clicar em "Registrar venda" ele deu a mensagem: Ainda não é
-- venda: falta o nº do pedido (OS) do portal. Mesmo eu tendo colocado o número da OS na etapa 5".
-- O que havia (três furos):
--   1. A gaveta "Nova venda" (tela Leads) gravava o nº só em vendas.nio_pedido e o status 1_vendido direto na tabela. A trava de virar
--      venda (vendas_antes_status) exige também nio_os (desde a 0191 o pedido É a OS), a viabilidade do portal e, para a OS, a agenda —
--      que a gaveta não tem. O botão "Registrar venda" nunca passava, e a mensagem era a do pedido (a do nio_os é a mesma frase).
--   2. Salva como qualificada e levada pela ficha (viabilidade → OS e agenda), a venda passou sem crédito gravado. Depois da OS a porta
--      recusa qualquer crédito ("O crédito já foi aprovado…", config_transicao) — mesmo vazio. O "Corrigir o crédito" passa pela
--      mesma porta. Não havia saída.
--   3. A venda contou no dia em que a OS foi gravada no NIOGEN (vendido_em = now()), e não no dia em que foi feita no portal (regra 23).
-- O que muda:
--   1. exige 'credito_vazio' (novo): crédito aprovado / só cartão depois da OS (instalacao_agendar, _aguardando, _pendencia) passa a
--      valer quando o crédito da venda está vazio — o passo que faltou. Gravado, volta a ser recusado com a frase de sempre.
--      porta (recusa) e porta_botoes (botão) conferem; a mudança é só a linha nova em cada uma (remendo pelo texto da produção).
--   2. venda_data_portal(venda, dia): o dia da venda no portal (até 7 dias atrás, nunca no futuro) vira vendido_em, ao meio-dia de
--      Brasília, com evento vendido_em_portal (antes e depois). Admin e backoffice. vendido_em é dado, não situação: não passa pela porta.
--   3. venda_manual_registrar(venda, os, dia, período, forma, dia_portal): o "Registrar venda" da gaveta. Pela porta, em uma transação:
--      viabilidade Viável (se faltar: o portal só abre pedido em endereço viável) → crédito aprovado (se faltar: o portal só abre pedido
--      com crédito aprovado) → OS e agenda (VENDA, sem aviso ao cliente) → dia da venda no portal. Qualquer recusa desfaz tudo.
-- Regra 20: (1) nenhuma situação nova — a venda segue o caminho de sempre (gravar a OS → aguardando instalação, vez da Nio, prazo da
-- instalação); (2) a venda manual que ficava presa em "qualificado" ou sem crédito ganha a saída; (3) toda mudança de estado passa
-- pela porta (backoffice_momento); o dia da venda é dado, com evento e autor; (4) fonte: o portal da Nio, registrado pelo time (o
-- OSAB confere depois); (5) conferência: cenário X207; nenhum número novo (vendido_em já existe e já é conferido pelo OSAB).
-- Desempenho: porta_botoes ganha uma leitura por id de venda só nas 6 linhas com exige credito_vazio — sem impacto em tela.
-- Guia do backoffice: muda o passo "Nova venda" (a gaveta grava a venda com OS, agenda e dia do portal).

begin;
set local lock_timeout = '8s';

-- ───────────── 1. crédito que faltou depois da OS ─────────────
alter table public.config_transicao drop constraint if exists config_transicao_exige_check;
alter table public.config_transicao add constraint config_transicao_exige_check
  check (exige is null or exige in ('admin', 'cliente_escreveu_depois', 'ged_sem_leitura', 'os_morta', 'credito_vazio'));

update public.config_transicao
   set aceito = true, para = '{=}', exige = 'credito_vazio',
       nota = coalesce(nota, '') || ' · 0490 (L-1004): crédito que faltou'
 where evento in ('momento:credito:aprovado', 'momento:credito:so_cartao')
   and de in ('instalacao_agendar', 'instalacao_aguardando', 'instalacao_pendencia');

do $$
declare d text; n text; k int;
begin
  -- porta: recusa quando o crédito já está gravado
  select pg_get_functiondef('public.porta(text, uuid, uuid, jsonb)'::regprocedure) into d;
  k := regexp_count(d, E'\\r?\\n  if r\\.exige = ''cliente_escreveu_depois'' and c\\.id is not null then');
  if k <> 1 then raise exception '0490: ponto de inserção na porta achado % vezes', k; end if;
  n := regexp_replace(d, E'(\\r?\\n)(  if r\\.exige = ''cliente_escreveu_depois'' and c\\.id is not null then)',
         E'\\1  if r.exige = ''credito_vazio'' and v.credito_resultado is not null then   -- 0490 (L-1004): só o crédito que faltou\\1    raise exception ''%'', r.frase;\\1  end if;\\1\\2');
  execute n;

  -- porta_botoes: o botão só aparece com o crédito vazio
  select pg_get_functiondef('public.porta_botoes(uuid, uuid)'::regprocedure) into d;
  k := regexp_count(d, E'\\r?\\n    elsif r\\.aceito and r\\.exige = ''cliente_escreveu_depois'' then');
  if k <> 1 then raise exception '0490: ponto de inserção em porta_botoes achado % vezes', k; end if;
  n := regexp_replace(d, E'(\\r?\\n)(    elsif r\\.aceito and r\\.exige = ''cliente_escreveu_depois'' then)',
         E'\\1    elsif r.aceito and r.exige = ''credito_vazio'' then   -- 0490 (L-1004): crédito depois da OS só quando faltou\\1      ok := exists (select 1 from public.vendas x where x.id = vend and x.credito_resultado is null);\\1\\2');
  execute n;
end $$;

-- ───────────── 2. o dia da venda no portal ─────────────
create or replace function public.venda_data_portal(p_venda uuid, p_dia date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.vendas; hoje date := (now() at time zone 'America/Sao_Paulo')::date; novo timestamptz;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice muda o dia da venda.' using errcode = '42501';
  end if;
  if p_dia is null then raise exception 'Informe o dia da venda no portal.'; end if;
  if p_dia > hoje then raise exception 'O dia da venda no portal não pode ser no futuro.'; end if;
  if p_dia < hoje - 7 then raise exception 'O dia da venda no portal só volta até 7 dias.'; end if;
  select * into v from public.vendas where id = p_venda for update;
  if v.id is null then raise exception 'Venda não encontrada.'; end if;
  if v.vendido_em is null then raise exception 'Ainda não é venda: grave antes a OS.'; end if;
  novo := (p_dia::text || ' 12:00')::timestamp at time zone 'America/Sao_Paulo';
  if (v.vendido_em at time zone 'America/Sao_Paulo')::date = p_dia then
    return jsonb_build_object('ok', true, 'mudou', false, 'vendido_em', v.vendido_em);
  end if;
  update public.vendas set vendido_em = novo where id = v.id;
  insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
  values (v.id, 'vendido_em_portal', jsonb_build_object('antes', v.vendido_em, 'depois', novo), auth.uid());
  return jsonb_build_object('ok', true, 'mudou', true, 'vendido_em', novo);
end $$;
revoke all on function public.venda_data_portal(uuid, date) from public, anon;
grant execute on function public.venda_data_portal(uuid, date) to authenticated;

-- ───────────── 3. o "Registrar venda" da gaveta, pela porta ─────────────
create or replace function public.venda_manual_registrar(p_venda uuid, p_os text, p_dia date, p_periodo text,
                                                         p_forma text default null, p_dia_portal date default null)
returns jsonb language plpgsql set search_path = public as $$
declare v public.vendas; feito jsonb := '[]'::jsonb; r jsonb;
begin
  select * into v from public.vendas where id = p_venda;
  if v.id is null then raise exception 'Venda não encontrada.'; end if;
  if v.status <> '0_qualificado' then raise exception 'Esta venda já não está qualificada: siga pela ficha.'; end if;
  if v.credito_resultado = 'negado' then raise exception 'O crédito desta venda foi negado: não é venda.'; end if;
  if v.nio_viab_resultado is distinct from 'viavel' then
    r := public.backoffice_momento(v.id, 'viabilidade', '{"resultado": "viavel"}'::jsonb);
    feito := feito || jsonb_build_array('viabilidade Viável (o portal abriu o pedido)');
  end if;
  if v.credito_resultado is null or v.credito_resultado = 'pendente' then
    r := public.backoffice_momento(v.id, 'credito',
           jsonb_build_object('resultado', case when p_forma = 'cartao' then 'so_cartao' else 'aprovado' end, 'origem', 'gaveta'));
    feito := feito || jsonb_build_array('crédito aprovado (o portal abriu o pedido)');
  end if;
  r := public.backoffice_momento(v.id, 'os_agendar', jsonb_build_object('os', p_os, 'dia', p_dia, 'periodo', p_periodo,
         'forma', p_forma, 'origem', 'gaveta', 'sem_aviso', true));
  feito := feito || jsonb_build_array(coalesce(r ->> 'resumo', 'OS e agenda gravadas'));
  if p_dia_portal is not null and p_dia_portal < (now() at time zone 'America/Sao_Paulo')::date then
    r := public.venda_data_portal(v.id, p_dia_portal);
    feito := feito || jsonb_build_array('venda conta em ' || to_char(p_dia_portal, 'DD/MM') || ' (dia do portal)');
  end if;
  return jsonb_build_object('ok', true, 'venda_id', v.id, 'feito', feito);
end $$;
revoke all on function public.venda_manual_registrar(uuid, text, date, text, text, date) from public, anon;
grant execute on function public.venda_manual_registrar(uuid, text, date, text, text, date) to authenticated;

do $$
begin
  if (select count(*) from public.config_transicao where exige = 'credito_vazio') <> 6 then
    raise exception '0490: esperava 6 linhas com exige credito_vazio, achou %', (select count(*) from public.config_transicao where exige = 'credito_vazio');
  end if;
  if pg_get_functiondef('public.porta(text, uuid, uuid, jsonb)'::regprocedure) not like '%credito_vazio%' then
    raise exception '0490: porta sem a exceção';
  end if;
  if pg_get_functiondef('public.porta_botoes(uuid, uuid)'::regprocedure) not like '%credito_vazio%' then
    raise exception '0490: porta_botoes sem a exceção';
  end if;
end $$;

commit;
