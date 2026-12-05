-- 0499 — Pocket: viabilidade pelo DFV ao vivo e pela mancha da Nio (Ricardo, 05/12/2026: "podemos fazer a consulta de viabilidade
-- pela api do DFV por enquanto. Se der viabilidade, ok, sinaliza o vendedor que pode seguir. Se der sem fachada e fora da mancha, já
-- sinaliza a inviabilidade. Se der: DFV próximo dos 200 metros ou dentro da mancha, sinaliza que a confirmação precisa ser realizada
-- pelo back office. Sem envolver o portal por enquanto" · "Entra com pendência." · localização do celular: "não cabe aqui" — muitos
-- parceiros vendem pela internet).
--
-- O que havia: o "Ver se tem Nio" do Pocket lia dfv_consultar, a base antiga aposentada na 0388 (não devolve nada). Todo endereço
-- caía em "Não achamos este endereço na lista da Nio. Pode enviar" — o parceiro nunca sabia se tinha Nio.
--
-- O que muda:
--   1. Edge function parceiro-viabilidade (nova): confere que quem chama é parceiro ativo, pergunta ao DFV (a mesma dfv-consulta da
--      tela e da Mari — API do Power BI) e, só quando o CEP não tem nenhuma fachada viável, acha o ponto do CEP (AwesomeAPI; só o
--      CEP sai do NIOGEN) para olhar a mancha. Grava a consulta por parceiro_viab_registrar e devolve parceiro_consultar_endereco.
--   2. parceiro_viab_consultas: cada consulta do Pocket (resumo do DFV, mancha, veredito). Só a edge function grava (service_role).
--   3. _pocket_viab_veredito(dfv, mancha) — a regra do Ricardo, num lugar só:
--        verde    : a fachada (número) está no DFV → pode seguir;
--        vermelho : o CEP não tem fachada viável E o ponto está fora da mancha (a mais de pocket_vermelho_m, padrão 200 m, de
--                   qualquer célula) ou dentro de célula bloqueada longe da borda → não envia;
--        amarelo  : o CEP tem fachada viável mas não esta (200 m) · ponto dentro/perto de célula livre ou semi · e TODA dúvida
--                   (DFV sem resposta, CEP sem ponto, UF sem mancha carregada) → envia com pendência para o backoffice.
--      O ponto é o do CEP (centro do logradouro, precisão "provável"); por isso o vermelho pede folga de 200 m e o resto é amarelo.
--   4. parceiro_consultar_endereco: o DFV vem da consulta registrada (deste parceiro, mesmo CEP e número, até 24 h). Sem consulta
--      (edge function fora) = amarelo, como antes.
--   5. parceiro_enviar_venda: verde grava o DFV na venda (viável, origem auto); amarelo grava "não encontrado" quando o DFV respondeu
--      e abre a pendência "Confirmar viabilidade com a Nio" (Revisar amanhã, descrição com o motivo do Pocket). Vermelho já é recusado
--      pela consulta. O resto da função é o da produção de 05/12 (0362).
--
-- O portal continua fora do Pocket: depois do envio, a venda entra na fila do robô do portal como sempre (0473).
-- Cinco regras (regra 20): (1) nenhuma situação nova — a venda nasce qualificada, como antes; a pendência é a de sempre;
-- (2) amarelo nunca para: vira pendência com data de revisão (já é cobrada pela fila de pendências); (3) a consulta só é gravada pela
-- edge function (service_role) e a venda só por parceiro_enviar_venda; (4) fontes: DFV (API) e mancha (nio_mancha_celulas) — as
-- mesmas da Mari; (5) cenário X221. Regra 15: parceiro_id = tenant na tabela nova; o freelancer é parceiro_ref; limite em
-- config_regras.mancha.pocket_vermelho_m. Regra 5: ao DFV e ao geocodificador sai só CEP e número — nunca nome ou CPF.
-- Desempenho: uma linha por "Ver se tem Nio"; leitura pelo índice (parceiro_ref, cep, numero).

begin;

create table if not exists public.parceiro_viab_consultas (
  id           bigserial primary key,
  parceiro_id  text not null default 'dharma',
  parceiro_ref uuid not null references public.parceiros (id) on delete cascade,
  criado_em    timestamptz not null default now(),
  cep          text not null,
  numero       text not null,
  complemento  text,
  dfv          jsonb,
  geo          jsonb,
  mancha       jsonb,
  veredito     text not null check (veredito in ('verde', 'amarelo', 'vermelho')),
  motivo       text not null
);
create index if not exists parceiro_viab_consultas_busca on public.parceiro_viab_consultas (parceiro_ref, cep, numero, criado_em desc);
alter table public.parceiro_viab_consultas enable row level security;
revoke all on public.parceiro_viab_consultas from public, anon, authenticated;
drop policy if exists parceiro_viab_consultas_ler on public.parceiro_viab_consultas;
create policy parceiro_viab_consultas_ler on public.parceiro_viab_consultas for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
grant select on public.parceiro_viab_consultas to authenticated;
comment on table public.parceiro_viab_consultas is
  '0499 — "Ver se tem Nio" do Pocket: resumo do DFV, mancha e veredito (verde/amarelo/vermelho). Só a edge function parceiro-viabilidade grava.';

-- a regra (pura): DFV resumido + mancha → veredito, motivo e a frase para o parceiro
create or replace function public._pocket_viab_veredito(p_dfv jsonb, p_mancha jsonb)
returns jsonb language plpgsql stable set search_path = public as $$
declare
  lim   numeric := coalesce((select (valor ->> 'pocket_vermelho_m')::numeric from public.config_regras where chave = 'mancha'), 200);
  viab  text := p_dfv ->> 'viabilidade';
  nfach int := coalesce((p_dfv ->> 'total_fachadas_no_cep')::int, 0);
  sit   text := p_mancha ->> 'situacao';
  v text; m text;
begin
  if p_dfv is null or viab is null then v := 'amarelo'; m := 'dfv_sem_resposta';
  elsif viab = 'viavel' then v := 'verde'; m := 'fachada_no_dfv';
  elsif nfach > 0 then v := 'amarelo'; m := 'dfv_200m';
  elsif sit in ('livre', 'semi', 'conferir_no_mapa') then v := 'amarelo'; m := 'dentro_da_mancha';
  elsif sit = 'fora' and coalesce((p_mancha ->> 'distancia_m')::numeric, 0) > lim then v := 'vermelho'; m := 'fora_da_mancha';
  elsif sit = 'fora' then v := 'amarelo'; m := 'perto_da_mancha';
  elsif sit = 'bloqueada' and coalesce((p_mancha ->> 'borda_m')::numeric, 0) > lim then v := 'vermelho'; m := 'celula_bloqueada';
  elsif sit = 'bloqueada' then v := 'amarelo'; m := 'perto_da_mancha';
  else v := 'amarelo'; m := 'mancha_sem_resposta';
  end if;
  return jsonb_build_object('veredito', v, 'motivo', m, 'texto', case m
    when 'fachada_no_dfv'      then 'Tem Nio neste endereço.'
    when 'dfv_200m'            then 'A Nio tem casas atendidas neste CEP, mas este número não está na lista.'
    when 'dentro_da_mancha'    then 'O endereço fica na área da rede da Nio, mas o CEP não tem casa atendida na lista.'
    when 'perto_da_mancha'     then 'O endereço fica perto da área da rede da Nio.'
    when 'fora_da_mancha'      then 'Sem cobertura da Nio neste endereço: não há casa viável no CEP e ele fica fora da área da rede da Nio.'
    when 'celula_bloqueada'    then 'A Nio não está vendendo nesta área agora (rede lotada). Não dá para enviar.'
    when 'dfv_sem_resposta'    then 'Não conseguimos consultar a Nio agora.'
    else                            'O CEP não tem casa atendida na lista e não deu para conferir a área da rede da Nio.' end);
end $$;
revoke execute on function public._pocket_viab_veredito(jsonb, jsonb) from public, anon, authenticated;

-- grava a consulta (só a edge function, com a service_role). A mancha só é lida quando o CEP não tem fachada viável e há ponto.
create or replace function public.parceiro_viab_registrar(p_parceiro uuid, p_cep text, p_numero text, p_complemento text,
                                                          p_dfv jsonb, p_geo jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  cep_n text := regexp_replace(coalesce(p_cep, ''), '\D', '', 'g');
  num_n text := btrim(coalesce(p_numero, ''));
  v_m   jsonb;
  v_r   jsonb;
  v_id  bigint;
  v_lat float8; v_lon float8;
begin
  -- porta no próprio corpo (conferência 0362/0406): só a service_role da edge function parceiro-viabilidade
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Só a consulta do Pocket grava.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.parceiros where id = p_parceiro and status = 'ativo') then
    raise exception 'Parceiro não está ativo.' using errcode = 'P0001';
  end if;
  if length(cep_n) <> 8 or num_n = '' then
    raise exception 'Informe CEP e número.' using errcode = 'P0001';
  end if;
  if p_dfv ->> 'viabilidade' is not null and p_dfv ->> 'viabilidade' <> 'viavel'
     and coalesce((p_dfv ->> 'total_fachadas_no_cep')::int, 0) = 0
     and p_geo is not null and jsonb_typeof(p_geo) = 'object'
     and coalesce((select (valor ->> 'ligado')::boolean from public.config_regras where chave = 'mancha'), true) then
    begin v_lat := (p_geo ->> 'lat')::float8; v_lon := (p_geo ->> 'lon')::float8; exception when others then v_lat := null; end;
    v_m := public._mancha_ponto(v_lat, v_lon);
  end if;
  v_r := public._pocket_viab_veredito(p_dfv, v_m);
  insert into public.parceiro_viab_consultas (parceiro_ref, cep, numero, complemento, dfv, geo, mancha, veredito, motivo)
  values (p_parceiro, cep_n, num_n, nullif(btrim(coalesce(p_complemento, '')), ''), p_dfv, p_geo, v_m, v_r ->> 'veredito', v_r ->> 'motivo')
  returning id into v_id;
  return v_r || jsonb_build_object('consulta_id', v_id);
end $$;
revoke execute on function public.parceiro_viab_registrar(uuid, text, text, text, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.parceiro_viab_registrar(uuid, text, text, text, jsonb, jsonb) to service_role;

-- a consulta do Pocket: atendimento, área e o veredito registrado (até 24 h, mesmo CEP e número)
create or replace function public.parceiro_consultar_endereco(
  p_cep text, p_numero text, p_complemento text, p_cidade text, p_uf text, p_bairro text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  p     public.parceiros%rowtype := public.parceiro_ativo_ou_erro();
  atend text;
  cl    text;
  cq    public.parceiro_viab_consultas;
  vr    jsonb;
  cob   text;
  pode  boolean;
  msg   text;
begin
  atend := public.parceiro_checar_endereco(p_cep, p_numero, p_complemento);
  cl := public.cluster_da_area(p_cidade, coalesce(p_uf, 'MG'), p_bairro);
  -- 0499: o DFV/mancha vem da consulta que a edge function parceiro-viabilidade acabou de gravar
  select * into cq from public.parceiro_viab_consultas c
   where c.parceiro_ref = p.id and c.cep = regexp_replace(coalesce(p_cep, ''), '\D', '', 'g')
     and lower(c.numero) = lower(btrim(coalesce(p_numero, ''))) and c.criado_em > now() - interval '24 hours'
   order by c.criado_em desc limit 1;
  vr := case when cq.id is not null then public._pocket_viab_veredito(cq.dfv, cq.mancha) end;
  cob := case coalesce(cq.veredito, 'amarelo') when 'verde' then 'tem' when 'vermelho' then 'sem' else 'confirmar' end;
  pode := atend = 'livre' and cl is not null and cob in ('tem', 'confirmar');
  msg := case
    when cl is null then 'Esta cidade fica fora da nossa área. Não dá para vender aqui.'
    when atend <> 'livre' then 'Este endereço já está em atendimento com a gente. Não dá para enviar.'
    when cob = 'tem' then 'Tem Nio neste endereço. Ninguém está atendendo. Pode seguir.'
    when cob = 'sem' then vr ->> 'texto'
    when vr is not null then (vr ->> 'texto') || ' Pode enviar: a venda entra com pendência e o backoffice confirma com a Nio antes do pedido.'
    else 'Não conseguimos consultar a Nio agora. Pode enviar: a venda entra com pendência e o backoffice confirma com a Nio antes do pedido.' end;
  return jsonb_build_object('pode_seguir', pode, 'cobertura', cob, 'em_atendimento', atend <> 'livre',
                            'na_area', cl is not null, 'tabela', cl, 'mensagem', msg,
                            'veredito', coalesce(cq.veredito, 'amarelo'), 'motivo', coalesce(cq.motivo, 'sem_consulta'), 'consulta_id', cq.id);
end;
$$;
revoke execute on function public.parceiro_consultar_endereco(text, text, text, text, text, text) from public, anon;
grant execute on function public.parceiro_consultar_endereco(text, text, text, text, text, text) to authenticated;

-- o envio: igual à produção (0362), mais o DFV na venda e a pendência do amarelo
create or replace function public.parceiro_enviar_venda(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  par    public.parceiros%rowtype := public.parceiro_ativo_ou_erro();
  cfg    public.config_parceiros%rowtype;
  doc    text := regexp_replace(coalesce(p ->> 'cliente_doc', ''), '\D', '', 'g');
  zap    text := public.tel_norm(p ->> 'cliente_whatsapp');
  cep    text := regexp_replace(coalesce(p ->> 'cep', ''), '\D', '', 'g');
  num    text := btrim(coalesce(p ->> 'numero', ''));
  seg    text := coalesce(nullif(p ->> 'segmento', ''), 'PF');
  forma  text := coalesce(nullif(p ->> 'forma_pagamento', ''), 'boleto');
  plano  bigint := nullif(p ->> 'plano_id', '')::bigint;
  pl     record;
  cons   jsonb;
  cq     public.parceiro_viab_consultas;
  vdfv   text := 'nao_consultado';
  vcls   text;
  vid    uuid;
  obs    text := nullif(btrim(coalesce(p ->> 'observacao', '')), '');
  uid    text[];
  mot    public.config_motivos_pendencia;
begin
  select * into cfg from public.config_parceiros;
  if cfg.termo_versao_vigente is not null
     and not exists (select 1 from public.parceiro_aceites a where a.parceiro_id = par.id and a.versao = cfg.termo_versao_vigente) then
    raise exception 'Aceite o termo do programa antes de enviar venda.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.vendas v where v.parceiro_id = par.id and v.criado_em > now() - interval '1 day') >= cfg.envios_por_dia then
    raise exception 'Você já enviou muitas vendas hoje. Fale com a gente.' using errcode = 'P0001';
  end if;

  if coalesce(btrim(p ->> 'cliente_nome'), '') = '' or position(' ' in btrim(p ->> 'cliente_nome')) = 0 then
    raise exception 'Escreva o nome completo do cliente.' using errcode = 'P0001';
  end if;
  if not ((length(doc) = 11 and public.mari_cpf_valido(doc)) or length(doc) = 14) then
    raise exception 'CPF do cliente inválido. Confira os números.' using errcode = 'P0001';
  end if;
  if seg in ('MEI', 'NMEI') and length(doc) <> 14 then
    raise exception 'Para empresa, escreva o CNPJ.' using errcode = 'P0001';
  end if;
  if zap is null or zap !~ '^55[0-9]{10,11}$' then
    raise exception 'WhatsApp do cliente inválido: DDD + número.' using errcode = 'P0001';
  end if;
  if zap = par.whatsapp then
    raise exception 'O WhatsApp tem que ser o do cliente, não o seu.' using errcode = 'P0001';
  end if;
  if length(cep) <> 8 or num = '' then
    raise exception 'Falta CEP ou número do endereço.' using errcode = 'P0001';
  end if;
  if seg not in ('PF', 'MEI', 'NMEI') or forma not in ('boleto', 'cartao', 'dacc') then
    raise exception 'Escolha o tipo de cliente e a forma de pagamento.' using errcode = 'P0001';
  end if;

  cons := public.parceiro_consultar_endereco(cep, num, p ->> 'complemento', p ->> 'cidade', p ->> 'uf', p ->> 'bairro');
  if not (cons ->> 'pode_seguir')::boolean then
    raise exception '%', cons ->> 'mensagem' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.vendas v where v.status <> 'saida' and regexp_replace(coalesce(v.cliente_cpf_cnpj, ''), '\D', '', 'g') = doc) then
    raise exception 'Este cliente já está em atendimento com a gente.' using errcode = 'P0001';
  end if;

  select x.* into pl from public.parceiro_planos(p ->> 'cidade', p ->> 'uf', p ->> 'bairro') x where x.plano_id = plano;
  if not found then
    raise exception 'Escolha um plano da lista.' using errcode = 'P0001';
  end if;
  if not (seg = any (pl.segmentos)) then
    raise exception 'Este plano não vale para este tipo de cliente.' using errcode = 'P0001';
  end if;
  if not (forma = any (pl.formas)) then
    raise exception 'Este plano não aceita esta forma de pagamento.' using errcode = 'P0001';
  end if;

  -- 0499: o DFV da consulta do Pocket vai para a venda (viável · não encontrado; sem resposta fica "não consultado")
  if (cons ->> 'consulta_id') is not null then
    select * into cq from public.parceiro_viab_consultas where id = (cons ->> 'consulta_id')::bigint;
    vdfv := case when cq.veredito = 'verde' then 'viavel'
                 when cq.dfv ->> 'viabilidade' is not null then 'nao_encontrado' else 'nao_consultado' end;
    vcls := case when upper(cq.dfv ->> 'classificacao') in ('ALTO', 'MEDIO', 'BAIXO') then upper(cq.dfv ->> 'classificacao') end;
  end if;

  uid := public.parceiro_uid_suspender();
  insert into public.vendas (status, origem, parceiro_id, cliente_nome, cliente_cpf_cnpj, cliente_whatsapp, cliente_email, segmento,
                             cep, logradouro, numero, complemento, bairro, cidade, uf, plano_id, forma_pagamento, instalacao_preferencia,
                             trava_cpf_valido, dfv_viabilidade, dfv_origem, dfv_classificacao)
  values ('0_qualificado', 'parceiro_pap', par.id, btrim(p ->> 'cliente_nome'), doc, zap, nullif(btrim(coalesce(p ->> 'cliente_email', '')), ''), seg,
          cep, nullif(btrim(coalesce(p ->> 'logradouro', '')), ''), num, nullif(btrim(coalesce(p ->> 'complemento', '')), ''),
          nullif(btrim(coalesce(p ->> 'bairro', '')), ''), nullif(btrim(coalesce(p ->> 'cidade', '')), ''), upper(coalesce(nullif(p ->> 'uf', ''), 'MG')),
          plano, forma, nullif(p ->> 'instalacao_preferencia', ''), length(doc) = 11,
          vdfv, case when vdfv <> 'nao_consultado' then 'auto' end, vcls)
  returning id into vid;

  insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
  values (vid, 'parceiro_enviou', jsonb_strip_nulls(jsonb_build_object('parceiro_id', par.id, 'parceiro', par.nome, 'observacao', obs,
          'tempo_s', case when (p ->> 'tempo_s') ~ '^[0-9]{1,6}$' then (p ->> 'tempo_s')::int end,
          'pocket_viabilidade', cons ->> 'veredito', 'pocket_motivo', cons ->> 'motivo', 'pocket_consulta', cons ->> 'consulta_id')), null);

  -- 0499: amarelo → pendência "Confirmar viabilidade com a Nio" (o backoffice confirma; Revisar amanhã)
  if cons ->> 'cobertura' = 'confirmar' then
    select * into mot from public.config_motivos_pendencia where codigo = 'viabilidade_confirmar' and ativo;
    if mot.codigo is not null then
      insert into public.venda_pendencias (venda_id, motivo, descricao, quem_destrava, aberta_por, revisar_em)
      values (vid, mot.codigo, 'Pocket (parceiro): ' || coalesce(public._pocket_viab_veredito(cq.dfv, cq.mancha) ->> 'texto',
                                                         'consulta à Nio sem resposta no envio.'),
              mot.quem_destrava, null, (now() at time zone 'America/Sao_Paulo')::date + 1);
      insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
      values (vid, 'pendencia', jsonb_build_object('acao', 'aberta', 'motivo', mot.codigo, 'nome', mot.nome, 'quem', mot.quem_destrava,
              'revisar_em', (now() at time zone 'America/Sao_Paulo')::date + 1, 'descricao', 'aberta pelo Pocket (cobertura a confirmar)'), null);
    end if;
  end if;
  perform public.parceiro_uid_devolver(uid);

  return jsonb_build_object('venda_id', vid, 'comissao', pl.comissao, 'veredito', cons ->> 'veredito',
                            'mensagem', case when cons ->> 'cobertura' = 'confirmar'
                              then 'Enviada. A gente confirma a cobertura com a Nio e liga para o cliente em até ' || cfg.sla_conferencia_horas || ' h úteis.'
                              else 'Enviada. A gente liga para o cliente em até ' || cfg.sla_conferencia_horas || ' h úteis.' end);
end;
$$;
revoke execute on function public.parceiro_enviar_venda(jsonb) from public, anon;
grant execute on function public.parceiro_enviar_venda(jsonb) to authenticated;

commit;
