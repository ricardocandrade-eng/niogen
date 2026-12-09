-- NIOGEN | supabase/migrations/0511_referencia_nenhum_e_colar_whatsapp.sql | 09/12/2026 — Claude Code
-- Pedido do Ricardo (09/12): "Os vendedores PAP [...] enviam sempre mensagem corrida pelo Whatsapp [...] Tem como criar uma forma de
-- colar esses dados pelo Niogen, Pocket e Extensão" · "a Nio não exige esses campos, apenas ponto de referência, que quando estiver
-- vazio o sistema já pode gravar 'Nenhum'. Isso vale inclusive para todas as vendas do Niogen. E se já tiver campo pra armazenar no
-- banco, pode salvar já."
--   1. vendas_referencia_nenhum (gatilho BEFORE INSERT OR UPDATE OF ponto_referencia): referência vazia vira "Nenhum", de qualquer
--      origem (Nova venda, Pocket, Mari, ficha). Roda depois de vendas_referencia_da_mari (ordem alfabética dos gatilhos BEFORE):
--      a referência que a Mari coletou continua tendo prioridade. Nada para trás: em 09/12 só 14 vendas estavam sem referência,
--      todas instaladas ou em Saída.
--   3. venda_dados_do_portal (remendo por texto, o resto igual à produção): a referência lida no portal pela extensão entra quando
--      a venda está sem referência OU com "Nenhum" — antes do gatilho, só quando vazia. Achado pelo X82 na rodada do portão.
--   2. parceiro_enviar_venda: grava p ->> 'ponto_referencia' (o Pocket manda o campo novo e o que veio na ficha colada). O resto é a
--      versão no ar, igual à 0499 (md5 do corpo de2e681e… conferido na produção em 09/12).
-- Regra 20: (1) nenhuma etapa, status, vez ou prazo novo — a venda nasce como antes; (2) nenhum estado novo; (3) não muda estado:
-- só o valor de um campo de endereço, pela mesma porta de antes (INSERT da tela, parceiro_enviar_venda, ficha); (4) fonte única:
-- a referência é dado do cadastro do NIOGEN; (5) sem número novo para conferir: a regra é um gatilho, e o cenário X233 a prova.
-- Regra 15: sem tabela nova. Desempenho: um gatilho de uma linha por INSERT/UPDATE; nenhuma view ou tela nova no banco.
begin;

create or replace function public.vendas_referencia_nenhum()
returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(btrim(new.ponto_referencia), '') = '' then
    new.ponto_referencia := 'Nenhum';
  end if;
  return new;
end;
$$;
comment on function public.vendas_referencia_nenhum() is
  '0511 (Ricardo 09/12): ponto de referência vazio grava "Nenhum" (a Nio só exige este campo). Depois de vendas_referencia_da_mari.';

drop trigger if exists vendas_referencia_nenhum on public.vendas;
create trigger vendas_referencia_nenhum
  before insert or update of ponto_referencia on public.vendas
  for each row execute function public.vendas_referencia_nenhum();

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
                             trava_cpf_valido, dfv_viabilidade, dfv_origem, dfv_classificacao, ponto_referencia)
  values ('0_qualificado', 'parceiro_pap', par.id, btrim(p ->> 'cliente_nome'), doc, zap, nullif(btrim(coalesce(p ->> 'cliente_email', '')), ''), seg,
          cep, nullif(btrim(coalesce(p ->> 'logradouro', '')), ''), num, nullif(btrim(coalesce(p ->> 'complemento', '')), ''),
          nullif(btrim(coalesce(p ->> 'bairro', '')), ''), nullif(btrim(coalesce(p ->> 'cidade', '')), ''), upper(coalesce(nullif(p ->> 'uf', ''), 'MG')),
          plano, forma, nullif(p ->> 'instalacao_preferencia', ''), length(doc) = 11,
          vdfv, case when vdfv <> 'nao_consultado' then 'auto' end, vcls,
          left(nullif(btrim(coalesce(p ->> 'ponto_referencia', '')), ''), 200))   -- 0511: vazio vira "Nenhum" no gatilho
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

-- 3. a referência do portal (extensão) vence o "Nenhum"
do $p$
declare
  d text := pg_get_functiondef('public.venda_dados_do_portal(uuid, jsonb)'::regprocedure);
  velho text := 'coalesce(btrim(v.ponto_referencia), '''') = ''''';
  novo  text := 'coalesce(nullif(btrim(v.ponto_referencia), ''Nenhum''), '''') = ''''';
begin
  if (length(d) - length(replace(d, velho, ''))) / length(velho) <> 1 then
    raise exception '0511: venda_dados_do_portal mudou (esperava 1 condição da referência)';
  end if;
  execute replace(d, velho, novo);
end;
$p$;

commit;
