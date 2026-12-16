-- NIOGEN | supabase/migrations/0548_empresa_cnpj_e_sem_biometria.sql | 15/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 15/12 (L-1376): "Esse é um pedido para Empresa. Não consegui gravar o CNPJ na ficha e ao ativar pela extensão, também não
-- existe campo para o CNPJ" · "para Empresa, o portal não envia link para biometria. Pula essa etapa."
-- O que muda:
--   1. venda_empresa_gravar(): grava CNPJ + CPF do sócio + MEI/Empresa na venda, antes ou depois da OS (depois, só se a venda já é de
--      empresa e ainda está no CPF da pessoa: completa o documento, não troca o titular). A ficha e a extensão usam a mesma função.
--   2. Venda de empresa (segmento MEI/NMEI, CNPJ ou plano da linha Empresas) com o crédito aprovado ou com OS: a biometria fica
--      dispensada sozinha, com motivo e evento. Deixou de ser empresa antes da OS → a dispensa cai.
--   3. Plano de empresas em venda de pessoa → segmento MEI/NMEI (o bônus dependia disso e a venda do L-1376 nasceu PF).
--   4. mari_handoff: plano de empresas ou CNPJ na conversa → a venda nasce de empresa, com o CNPJ e o CPF do sócio.
--   5. lead_corrigir: CNPJ com dígito conferido marca empresa; campos novos cpf_socio e mei. dados_portal devolve empresa e sócio.
--   6. Aviso do crédito aprovado, notas e aviso do cartão de empresa não falam de biometria.
-- Regra 20: (1) a venda de empresa sai de "biometria" e fica em "abrir a OS", vez do time, com o prazo que já existe; (2) saída
-- automática da etapa que nunca seria cumprida; (3) muda por função do banco e gatilho, com autor e motivo; (4) pedido/OS seguem da
-- Nio; (5) sem item novo na conferência: o estado novo não existe, é o "validada" de sempre. Regra 19: gatilho só nas colunas que
-- importam, uma leitura por chave primária. Cenários X266 e X267.
begin;

create or replace function public._cnpj_ok(p text) returns boolean language plpgsql immutable as $f$
declare x text := regexp_replace(coalesce(p, ''), '\D', '', 'g'); pesos int[] := array[6,5,4,3,2,9,8,7,6,5,4,3,2]; s int; d int; k int; i int;
begin
  if length(x) <> 14 or x ~ '^(\d)\1{13}$' then return false; end if;
  foreach k in array array[12, 13] loop
    s := 0;
    for i in 1..k loop s := s + substr(x, i, 1)::int * pesos[13 - k + i]; end loop;
    d := s % 11; d := case when d < 2 then 0 else 11 - d end;
    if d <> substr(x, k + 1, 1)::int then return false; end if;
  end loop;
  return true;
end $f$;

-- é venda de empresa? segmento, CNPJ ou plano da linha Empresas
create or replace function public._e_empresa(p_segmento text, p_doc text, p_plano bigint) returns boolean
language sql stable security definer set search_path to 'public' as $f$
  select coalesce(p_segmento, '') in ('MEI', 'NMEI', 'empresas')
      or length(regexp_replace(coalesce(p_doc, ''), '\D', '', 'g')) = 14
      or exists (select 1 from public.config_planos p where p.id = p_plano and p.portfolio = 'empresas')
$f$;
create or replace function public._venda_e_empresa(p_venda uuid) returns boolean
language sql stable security definer set search_path to 'public' as $f$
  select coalesce((select public._e_empresa(v.segmento, v.cliente_cpf_cnpj, v.plano_id) from public.vendas v where v.id = p_venda), false)
$f$;

create or replace function public._venda_empresa_antes() returns trigger language plpgsql security definer set search_path to 'public' as $f$
declare
  k_motivo constant text := 'empresa (CNPJ): a Nio não pede biometria';
  v_emp boolean;
begin
  -- plano da linha Empresas em venda de pessoa: o segmento acompanha (MEI se a conversa disse MEI)
  if coalesce(new.segmento, 'PF') = 'PF' and new.plano_id is not null
     and (tg_op = 'INSERT' or new.plano_id is distinct from old.plano_id)
     and exists (select 1 from public.config_planos p where p.id = new.plano_id and p.portfolio = 'empresas') then
    new.segmento := case when coalesce((select c.mei from public.mari_conversas c where c.venda_id = new.id order by c.created_at desc limit 1), false)
                         then 'MEI' else 'NMEI' end;
  end if;
  v_emp := public._e_empresa(new.segmento, new.cliente_cpf_cnpj, new.plano_id);
  if v_emp and new.status in ('0_qualificado', '1_vendido', '2_aguardando_instalacao')
     and coalesce(new.biometria_status, 'nao_enviada') in ('nao_enviada', 'pendente')
     and (new.credito_resultado in ('aprovado', 'so_cartao') or coalesce(btrim(new.nio_os), '') <> '') then
    new.biometria_status := 'validada';
    new.biometria_em := now();
    new.biometria_validada_em := coalesce(new.biometria_validada_em, now());
    new.biometria_dispensada_em := now();
    new.biometria_dispensada_por := auth.uid();
    new.biometria_dispensa_motivo := k_motivo;
  elsif tg_op = 'UPDATE' and not v_emp and old.biometria_dispensa_motivo = k_motivo and new.status = '0_qualificado'
        and coalesce(btrim(new.nio_os), '') = '' then
    -- deixou de ser empresa antes da OS (titular trocado para pessoa): a biometria volta a ser exigida
    new.biometria_status := 'nao_enviada';
    new.biometria_validada_em := null; new.biometria_link_enviado_em := null;
    new.biometria_dispensada_em := null; new.biometria_dispensada_por := null; new.biometria_dispensa_motivo := null;
  end if;
  return new;
end $f$;
-- o nome vem antes de vendas_a_transicao (que exige a biometria na OS): gatilhos rodam em ordem alfabética
drop trigger if exists vendas_a_empresa on public.vendas;
create trigger vendas_a_empresa before insert or update of plano_id, segmento, cliente_cpf_cnpj, credito_resultado, biometria_status, nio_os, nio_pedido, status
  on public.vendas for each row execute function public._venda_empresa_antes();

create or replace function public._venda_empresa_depois() returns trigger language plpgsql security definer set search_path to 'public' as $f$
begin
  insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
  values (new.id, 'biometria_dispensada', jsonb_build_object('motivo', new.biometria_dispensa_motivo, 'origem', 'sistema'), auth.uid());
  return null;
end $f$;
drop trigger if exists vendas_empresa_dispensa_evento on public.vendas;
create trigger vendas_empresa_dispensa_evento after update on public.vendas for each row
  when (new.biometria_dispensa_motivo = 'empresa (CNPJ): a Nio não pede biometria' and old.biometria_dispensa_motivo is distinct from new.biometria_dispensa_motivo)
  execute function public._venda_empresa_depois();
drop trigger if exists vendas_empresa_dispensa_evento_i on public.vendas;
create trigger vendas_empresa_dispensa_evento_i after insert on public.vendas for each row
  when (new.biometria_dispensa_motivo = 'empresa (CNPJ): a Nio não pede biometria') execute function public._venda_empresa_depois();

-- CNPJ, sócio e tipo da empresa numa venda (ficha e extensão)
create or replace function public.venda_empresa_gravar(p_venda uuid, p_cnpj text, p_cpf_socio text default null, p_mei boolean default null, p_razao text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare
  v       public.vendas;
  c       public.mari_conversas;
  doc     text := public._so_digitos(p_cnpj);
  socio   text := nullif(public._so_digitos(p_cpf_socio), '');
  atual   text;
  nome    text := nullif(btrim(regexp_replace(coalesce(p_razao, ''), '\s+', ' ', 'g')), '');
  v_seg   text;
  v_os    boolean;
  v_outra int;
  v_aviso text;
  v_bio   text;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice grava o CNPJ.' using errcode = '42501';
  end if;
  if not public._cnpj_ok(doc) then raise exception 'CNPJ inválido: são 14 números, confira os dígitos.' using errcode = 'P0001'; end if;
  if socio is not null and not public._cpf_ok(socio) then raise exception 'CPF do sócio inválido (confira os dígitos).' using errcode = 'P0001'; end if;
  select * into v from public.vendas where id = p_venda for update;
  if not found then raise exception 'Venda não encontrada.' using errcode = 'P0001'; end if;
  if v.status = 'saida' then raise exception 'A venda está em Saída: reabra pela ficha.' using errcode = 'P0001'; end if;
  atual := coalesce(public._so_digitos(v.cliente_cpf_cnpj), '');
  v_os := v.status <> '0_qualificado' or coalesce(btrim(v.nio_os), '') <> '';
  if v_os and atual <> doc then
    if length(atual) = 14 then
      raise exception 'Esta venda já tem OS em outro CNPJ. Outra empresa é venda nova: dê Saída nesta e abra outra.' using errcode = 'P0001';
    end if;
    if not public._e_empresa(v.segmento, v.cliente_cpf_cnpj, v.plano_id) then
      raise exception 'Esta venda tem OS com plano de pessoa. Depois da OS o titular não muda: dê Saída nesta e abra uma venda nova no CNPJ.' using errcode = 'P0001';
    end if;
  end if;
  -- sem o sócio informado: o CPF que já estava como titular é o dele
  socio := coalesce(socio, v.cliente_cpf_socio, case when public._cpf_ok(atual) then atual end);
  v_seg := case when p_mei is true then 'MEI' when p_mei is false then 'NMEI'
                when v.segmento in ('MEI', 'NMEI') then v.segmento else 'NMEI' end;
  if nome is not null and length(nome) < 3 then raise exception 'Razão social muito curta.' using errcode = 'P0001'; end if;

  update public.vendas set
    cliente_cpf_cnpj = doc, cliente_cpf_socio = socio, segmento = v_seg, trava_cpf_valido = true,
    contato_nome = case when nome is not null and lower(nome) <> lower(coalesce(cliente_nome, '')) then coalesce(contato_nome, cliente_nome) else contato_nome end,
    cliente_nome = coalesce(nome, cliente_nome)
  where id = v.id returning biometria_status into v_bio;

  select * into c from public.mari_conversas where venda_id = v.id order by created_at desc limit 1;
  if c.id is not null then
    update public.mari_conversas set segmento = 'empresas', mei = (v_seg = 'MEI'),
           dados = coalesce(dados, '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object('cnpj', doc, 'cpf_socio', socio))
     where id = c.id;
    if v.biometria_status = 'pendente' and v_bio = 'validada' and coalesce(c.chatwoot_conversation_id, '') <> '' then
      perform public._bo_enfileirar(gen_random_uuid(), 1, 'biometria', v.id, c, 'etiquetas', jsonb_build_object('remove', jsonb_build_array('biometria-pendente')));
    end if;
  end if;

  -- a trilha guarda o que mudou, sem o número
  insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
  values (v.id, 'empresa_gravada', jsonb_build_object('segmento', v_seg, 'antes', v.segmento, 'tinha_cpf', length(atual) = 11,
          'socio', socio is not null, 'depois_da_os', v_os), auth.uid());

  select count(*) into v_outra from public.vendas x where x.id <> v.id and x.status <> 'saida' and public._so_digitos(x.cliente_cpf_cnpj) = doc;
  v_aviso := concat_ws(' ', case when v_outra > 0 then 'Este CNPJ já tem outra venda ativa no NIOGEN: confira.' end,
                            case when socio is null then 'Falta o CPF do sócio: o portal pede.' end);
  return jsonb_build_object('ok', true, 'segmento', v_seg, 'cpf_socio', socio, 'aviso', nullif(v_aviso, ''),
    'resumo', 'CNPJ gravado · ' || case v_seg when 'MEI' then 'MEI' else 'Empresa' end || case when socio is not null then ' · CPF do sócio gravado' else '' end);
end $f$;
revoke all on function public.venda_empresa_gravar(uuid, text, text, boolean, text) from public, anon;
grant execute on function public.venda_empresa_gravar(uuid, text, text, boolean, text) to authenticated, service_role;
revoke all on function public._e_empresa(text, text, bigint) from public, anon;
revoke all on function public._venda_e_empresa(uuid) from public, anon;
grant execute on function public._e_empresa(text, text, bigint), public._venda_e_empresa(uuid) to authenticated, service_role;
revoke all on function public._venda_empresa_antes() from public, anon, authenticated;
revoke all on function public._venda_empresa_depois() from public, anon, authenticated;

insert into public.config_mari_textos (chave, texto) values ('bo_credito_aprovado_empresa',
  E'Boa notícia! ✅ A análise de crédito da Nio aprovou o pedido da sua empresa{forma}.\n\nAgora a gente abre o pedido na Nio e te confirma por aqui o dia da instalação 😊')
on conflict (chave) do nothing;

-- remendos nas funções que já existem: cada trecho tem de aparecer exatamente uma vez
do $m$
declare p record; f record; d text; n int;
begin
  for f in select distinct fn from (values ('public._porta_momento(uuid,text,jsonb)'), ('public.mari_handoff__nucleo(uuid,text,jsonb)'),
      ('public.lead_corrigir(uuid,jsonb)'), ('public.dados_portal(uuid)'), ('public._credito_avisar(uuid,uuid,text,jsonb,text)'),
      ('public.mari_cadencia_avaliar(timestamptz,uuid)')) t(fn) loop
    d := replace(pg_get_functiondef(f.fn::regprocedure), E'\r', '');
    if position('0548' in d) > 0 then continue; end if;
    for p in select * from (values
      -- botões da venda: textos de empresa
      ('public._porta_momento(uuid,text,jsonb)',
       $a$feito := feito || 'próximo: a biometria (link da Nio); aprovada, forma de pagamento, agenda e OS no portal'::text;$a$,
       $b$feito := feito || case when public._venda_e_empresa(v.id) /* 0548 */ then 'próximo: forma de pagamento, agenda e OS no portal (empresa não tem biometria)'
                              else 'próximo: a biometria (link da Nio); aprovada, forma de pagamento, agenda e OS no portal' end::text;$b$),
      ('public._porta_momento(uuid,text,jsonb)',
       $a$'💳 Crédito no portal: ' || case v_res when 'aprovado' then$a$,
       $b$'💳 Crédito no portal: ' || case when v_res in ('aprovado', 'so_cartao') and public._venda_e_empresa(v.id)
          then case v_res when 'aprovado' then 'aprovado' else 'aprovado só no cartão' end || ' — empresa não tem biometria. Próximo: forma de pagamento, agenda e OS'
          else case v_res when 'aprovado' then$b$),
      ('public._porta_momento(uuid,text,jsonb)',
       $a$else 'negado — pedido outro CPF' end end
        ||$a$,
       $b$else 'negado — pedido outro CPF' end end end
        ||$b$),
      ('public._porta_momento(uuid,text,jsonb)',
       $a$case v_turno when 'tarde' then 'tarde' else 'manhã' end
                         || ' · a Nio manda o link da biometria')::text;$a$,
       $b$case v_turno when 'tarde' then 'tarde' else 'manhã' end
                         || case when v.biometria_status = 'validada' then '' else ' · a Nio manda o link da biometria' end)::text;$b$),
      -- a Mari passa a venda: empresa pelo plano ou pelo CNPJ
      ('public.mari_handoff__nucleo(uuid,text,jsonb)',
       $a$v_cpf := regexp_replace(coalesce(d ->> 'cpf', ''), '\D', '', 'g');$a$,
       $b$v_cpf := regexp_replace(coalesce(d ->> 'cpf', ''), '\D', '', 'g');
  -- 0548: empresa com o CPF de quem fala e o CNPJ à parte → o titular é o CNPJ e o CPF é do sócio
  if public._cnpj_ok(d ->> 'cnpj') and length(v_cpf) <> 14 then
    d := d || jsonb_strip_nulls(jsonb_build_object('cpf_socio', coalesce(nullif(d ->> 'cpf_socio', ''), case when public._cpf_ok(v_cpf) then v_cpf end)));
    v_cpf := public._so_digitos(d ->> 'cnpj');
  end if;$b$),
      ('public.mari_handoff__nucleo(uuid,text,jsonb)',
       $a$v_seg := case when c.segmento = 'empresas' then$a$,
       $b$v_seg := case when public._e_empresa(c.segmento, v_cpf, v_plano.id) then$b$),
      ('public.mari_handoff__nucleo(uuid,text,jsonb)',
       $a$cliente_whatsapp, cliente_email, segmento,$a$, $b$cliente_whatsapp, cliente_email, segmento, cliente_cpf_socio,$b$),
      ('public.mari_handoff__nucleo(uuid,text,jsonb)',
       $a$nullif(btrim(d ->> 'email'), ''), v_seg,$a$,
       $b$nullif(btrim(d ->> 'email'), ''), v_seg,
        case when v_seg <> 'PF' and public._cpf_ok(d ->> 'cpf_socio') then public._so_digitos(d ->> 'cpf_socio') end,$b$),
      ('public.mari_handoff__nucleo(uuid,text,jsonb)',
       $a$then public.mari_cpf_valido(v_cpf) end,$a$, $b$then public.mari_cpf_valido(v_cpf) or public._cnpj_ok(v_cpf) end,$b$),
      -- corrigir o lead: CNPJ, sócio e MEI
      ('public.lead_corrigir(uuid,jsonb)', $a$'plano', 'forma', 'instalacao') then$a$, $b$'plano', 'forma', 'instalacao', 'cpf_socio', 'mei' /* 0548 */) then$b$),
      ('public.lead_corrigir(uuid,jsonb)',
       $a$elsif length(v_dig) = 14 then v_dados := v_dados || jsonb_build_object('cpf', v_dig);$a$,
       $b$elsif public._cnpj_ok(v_dig) then
      if public._cpf_ok(v_dados ->> 'cpf') and coalesce(v_dados ->> 'cpf_socio', '') = '' then
        v_dados := v_dados || jsonb_build_object('cpf_socio', public._so_digitos(v_dados ->> 'cpf'));   -- quem conversava é o sócio
      end if;
      v_dados := v_dados || jsonb_build_object('cpf', v_dig); c.segmento := 'empresas';$b$),
      ('public.lead_corrigir(uuid,jsonb)',
       $a$    mud := array_append(mud, 'CPF');
  end if;$a$,
       $b$    mud := array_append(mud, case when length(v_dig) = 14 then 'CNPJ' else 'CPF' end);
  end if;
  if p_campos ? 'cpf_socio' then
    v_dig := regexp_replace(coalesce(p_campos ->> 'cpf_socio', ''), '\D', '', 'g');
    if v_dig = '' then v_dados := v_dados - 'cpf_socio';
    elsif public._cpf_ok(v_dig) then v_dados := v_dados || jsonb_build_object('cpf_socio', v_dig);
    else raise exception 'CPF do sócio inválido (confira os dígitos).'; end if;
    mud := array_append(mud, 'CPF do sócio');
  end if;
  if jsonb_typeof(p_campos -> 'mei') = 'boolean' then
    c.mei := (p_campos ->> 'mei')::boolean; c.segmento := 'empresas';
    mud := array_append(mud, case when c.mei then 'MEI' else 'empresa' end);
  end if;$b$),
      ('public.lead_corrigir(uuid,jsonb)', $a$set dados = v_dados, cep = c.cep,$a$, $b$set dados = v_dados, segmento = c.segmento, mei = c.mei, cep = c.cep,$b$),
      -- extensão: a venda é de empresa? quem é o sócio?
      ('public.dados_portal(uuid)', $a$'segmento', v.segmento),$a$,
       $b$'segmento', v.segmento,
      'empresa', public._e_empresa(v.segmento, v.cliente_cpf_cnpj, v.plano_id),   -- 0548
      'cpf_socio', v.cliente_cpf_socio),$b$),
      -- aviso do crédito ao cliente: empresa não espera link de biometria
      ('public._credito_avisar(uuid,uuid,text,jsonb,text)',
       $a$    v_chave := 'bo_credito_aprovado'; v_flag := 'credito_aprovado_avisado';$a$,
       $b$    -- 0548: empresa não tem biometria — texto próprio, sem falar do link
    v_chave := case when public._e_empresa(c.segmento, coalesce(v.cliente_cpf_cnpj, c.dados ->> 'cpf'),
                           coalesce(v.plano_id, (select p.id from public.config_planos p where p.codigo = c.plano_escolhido))) or coalesce(v.segmento, 'PF') <> 'PF'
                    then 'bo_credito_aprovado_empresa' else 'bo_credito_aprovado' end;
    v_flag := 'credito_aprovado_avisado';$b$),
      ('public._credito_avisar(uuid,uuid,text,jsonb,text)',
       $a$case v_chave when 'bo_credito_aprovado' then 'aprovado' || replace(v_vars ->> 'forma', ',', '')$a$,
       $b$case v_chave when 'bo_credito_aprovado' then 'aprovado' || replace(v_vars ->> 'forma', ',', '')
        when 'bo_credito_aprovado_empresa' then 'aprovado' || replace(v_vars ->> 'forma', ',', '')$b$),
      ('public.mari_cadencia_avaliar(timestamptz,uuid)',
       $a$into v_txt from public.config_mari_textos t where t.chave = 'mari_cartao_aviso';$a$,
       $b$into v_txt from public.config_mari_textos t where t.chave = 'mari_cartao_aviso';
          if public._venda_e_empresa(v_venda.id) then v_txt := replace(v_txt, 'sua biometria foi aprovada', 'seu pedido foi aprovado'); end if;   -- 0548$b$)
    ) v(fn, alvo, novo) where v.fn = f.fn loop
      n := (length(d) - length(replace(d, p.alvo, ''))) / length(p.alvo);
      if n <> 1 then raise exception '0548: % mudou (% vezes): %', f.fn, n, left(p.alvo, 90); end if;
      d := replace(d, p.alvo, p.novo);
    end loop;
    execute d;
  end loop;
end $m$;

commit;
