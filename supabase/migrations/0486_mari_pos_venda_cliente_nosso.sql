-- NIOGEN | supabase/migrations/0486_mari_pos_venda_cliente_nosso.sql | 04/12/2026 — Claude Code / Opus 5.5
-- Prompt: docs/Prompt_mari_pos_venda_2_cliente_nosso_e_matriz_041226_1127.md (Drive) · pacote Mari pós-venda 2/4 · P167.
-- Ricardo, 04/12: "Ainda sinto-a muito crua quando o assunto é pós venda" · "Cliente nosso deve ser tratado igual" · downgrade
-- "temos que blindar nosso negócio e ser mais firme" · "Upgrade é apenas com a Nio" · fixo/adicionais só na compra · matriz: "Ok".
-- Medido antes: 23 clientes nossos com OS ou instalados; nenhum abriu conversa nova depois da OS (o risco é teórico).
-- O que entra (o banco; a fala é do n8n, que vem junto neste pacote):
--   1. _cliente_nosso(conversa): a venda NOSSA do cliente (OS aberta ou instalada, não cancelada) — pela venda da conversa, pelo
--      telefone (_tel_chave) ou pelo CPF que ele informou. Devolve só o que a Mari pode usar (status, forma, vencimento, plano).
--   2. _mari_recepciona(conversa, texto, mídia): a Mari atende o cliente nosso na vez do time quando a chave
--      config_regras.mari_pos_venda_recepcao está ligada (NASCE DESLIGADA — liga só com o n8n novo no ar), o sinal verde da 0485
--      (_mari_pode_recepcionar) está aceso e a mensagem não é só "ok/obrigado". Também o cliente nosso numa conversa nova.
--   3. mari_entrada__nucleo: com a recepção, NÃO vai a fala fixa da 0383 nem o "cliente instalado escreveu" da 0176; o turno fica
--      pendente, a conversa ganha a janela pos_venda_ate (15 min, renovada a cada mensagem) e o time recebe etiqueta pos-venda e
--      a nota "a Mari está atendendo" (uma vez a cada 2 h). O retorno ganha pos_venda_mari.
--   4. mari_consolidar aceita a janela; mari_contexto devolve pos_venda (a venda) dentro dela; o 2g (_mari_pode_falar_decide)
--      deixa passar o cliente nosso com o sinal verde (quem decide é o banco, no passo 3).
--   5. mari_handoff__nucleo: handoff da Mari dentro da janela = a conversa abre para o time com a nota do assunto (sem a fala fixa:
--      a Mari já se despediu), a janela fecha e pos_venda_time_em grava a chamada; o "refechar" pendente cai.
--   6. v_time_sem_resposta: a fala da Mari que chamou o time (tags.pos_venda_time) não conta como resposta — o alarme da vez do
--      time (0485) cobra o time.
--   7. conferencia_itens: item "Pós-venda com a Mari" (atendimentos e chamadas ao time nas últimas 24 h, e quem segue esperando).
-- Cinco regras (20): 1) o atendimento pós-venda tem dono — a Mari na janela, o time quando ela chama (com prazo, 0485);
-- 2) a janela fecha sozinha em 15 min ou no handoff; 3) nenhum status novo: pos_venda_ate/pos_venda_time_em são registros
-- gravados pelas funções do banco; 4) venda → vendas, conversa → mari_turnos/chatwoot_acoes; 5) item novo em conferencia_itens.
-- Tela Live: não muda. Cenário X203.

begin;
set local lock_timeout = '8s';

insert into public.config_regras (chave, valor, descricao) values
  ('mari_pos_venda_recepcao', 'false', 'Pós-venda (0486): a Mari atende o cliente nosso (OS ou instalado) na vez do time, pela matriz. Ligar SÓ com o n8n do pós-venda no ar'),
  ('mari_pos_venda_janela_min', '15', 'Pós-venda (0486): minutos da janela em que a Mari atende o cliente nosso depois da última mensagem dele')
on conflict (chave) do nothing;

alter table public.mari_conversas add column if not exists pos_venda_ate timestamptz;
alter table public.mari_conversas add column if not exists pos_venda_time_em timestamptz;
comment on column public.mari_conversas.pos_venda_ate is '0486: até quando a Mari atende o cliente nosso no pós-venda (janela de 15 min, renovada a cada mensagem dele)';
comment on column public.mari_conversas.pos_venda_time_em is '0486: quando a Mari, no pós-venda, chamou o time (handoff dentro da janela)';

-- ───────────────────────── 1. quem é cliente nosso ─────────────────────────
create or replace function public._cliente_nosso(p_conv public.mari_conversas)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $function$
  select jsonb_build_object(
           'venda_id', v.id,
           'situacao', case when v.instalado_em is not null then 'instalada' else 'os_aberta' end,
           'instalado_em', (v.instalado_em at time zone 'America/Sao_Paulo')::date,
           'instalacao_agendada_para', (v.instalacao_agendada_para at time zone 'America/Sao_Paulo')::date,
           'forma_pagamento', v.forma_pagamento,
           'vencimento_dia', v.vencimento_dia,
           'primeiro_vencimento', v.primeiro_vencimento,
           'plano', (select p.nome from public.config_planos p where p.id = v.plano_id),
           'valor_mensal', v.valor_mensal,
           'pela', case when v.id = p_conv.venda_id then 'conversa'
                        when public._tel_chave(v.cliente_whatsapp) = public._tel_chave(p_conv.telefone) then 'telefone' else 'cpf' end)
    from public.vendas v
   where p_conv.id is not null
     and coalesce(v.status, '') <> 'saida'
     and (v.nio_os is not null or v.instalado_em is not null)
     and v.cancelada_apos_instalar_em is null
     and (v.id = p_conv.venda_id
          or (coalesce(public._tel_chave(p_conv.telefone), '') <> '' and public._tel_chave(v.cliente_whatsapp) = public._tel_chave(p_conv.telefone))
          or (length(regexp_replace(coalesce(p_conv.dados ->> 'cpf', ''), '\D', '', 'g')) = 11
              and regexp_replace(coalesce(v.cliente_cpf_cnpj, ''), '\D', '', 'g') = regexp_replace(p_conv.dados ->> 'cpf', '\D', '', 'g')))
   order by coalesce(v.id = p_conv.venda_id, false) desc, coalesce(v.instalado_em, v.nio_os_em, v.criado_em) desc nulls last
   limit 1
$function$;
revoke all on function public._cliente_nosso(public.mari_conversas) from public, anon, authenticated;
grant execute on function public._cliente_nosso(public.mari_conversas) to service_role;
comment on function public._cliente_nosso(public.mari_conversas) is
  '0486: a venda nossa do cliente (OS aberta ou instalada, não cancelada), pela venda da conversa, telefone ou CPF; nulo se não é cliente nosso';

-- ───────────────────────── 1b. sinal verde (0485) sem contar mensagem automática ─────────────────────────
-- Achado no X203: a mensagem automática do backoffice ("Instalação agendada…", "Um cuidado 💚…", crédito, biometria) chega como
-- turno humano e como chatwoot_acoes "como humano" — e apagava o sinal verde de TODO cliente com OS. Só conta pessoa conversando:
-- o que foi escrito no NIOGEN (momento 'responder') e o que foi escrito direto no Chatwoot (turno humano sem ordem automática igual).
create or replace function public._mari_pode_recepcionar(p_conv public.mari_conversas)
returns boolean
language plpgsql
stable
set search_path to 'public'
as $function$
declare
  v_s text;
  v_vez_time boolean;
  v_ini timestamptz;
begin
  if p_conv.id is null or coalesce(p_conv.canal, '') <> 'whatsapp' then return false; end if;
  if coalesce(p_conv.nao_contatar, false) or coalesce(p_conv.quadro_encerrada_motivo, '') = 'suporte_nio'
     or coalesce(p_conv.funil_destino, '') in ('ja_cliente_nio', 'teste_duplicada') then return false; end if;
  if p_conv.chatwoot_agente is not null or coalesce(p_conv.humano_atribuido, false) then return false; end if;
  if coalesce(p_conv.chatwoot_status, 'open') = 'resolved' then return false; end if;
  v_s := public._porta_situacao(p_conv.id, null::uuid);
  v_vez_time := p_conv.status = 'handoff_realizado'
             or coalesce(p_conv.funil_destino, '') = 'instalada'
             or (p_conv.status = 'ativo' and v_s in ('qualificado_os', 'instalacao_agendar', 'instalacao_aguardando', 'instalacao_pendencia'));
  if not v_vez_time then return false; end if;
  v_ini := greatest(coalesce(p_conv.handoff_em, '-infinity'), coalesce(p_conv.funil_destino_em, '-infinity'),
                    coalesce((p_conv.ciclo_anterior ->> 'encerrado_em')::timestamptz, '-infinity'));
  return not exists (select 1 from public.mari_turnos t
                      where t.conversa_id = p_conv.id and t.papel = 'humano' and t.created_at > v_ini
                        and coalesce(t.tags ->> 'backoffice', '') = ''
                        -- 0486: eco de mensagem automática do backoffice (mesmo começo de texto, até 15 min depois da ordem)
                        and not exists (select 1 from public.chatwoot_acoes a
                                         where a.conversa_id = p_conv.id and a.tipo = 'mensagem' and coalesce(a.momento, '') <> 'responder'
                                           and a.criada_em between t.created_at - interval '15 minutes' and t.created_at + interval '1 minute'
                                           and left(btrim(coalesce(a.payload ->> 'content', '')), 40) = left(btrim(coalesce(t.texto, '')), 40)))
     and not exists (select 1 from public.chatwoot_acoes a
                      where a.conversa_id = p_conv.id and a.tipo = 'mensagem' and a.payload ->> 'como' = 'humano'
                        and coalesce(a.momento, '') = 'responder'
                        and a.status in ('pendente', 'executando', 'feita') and a.criada_em > v_ini);
end;
$function$;
revoke all on function public._mari_pode_recepcionar(public.mari_conversas) from public, anon, authenticated;
grant execute on function public._mari_pode_recepcionar(public.mari_conversas) to service_role;
comment on function public._mari_pode_recepcionar(public.mari_conversas) is
  '0485/0486: a Mari pode atender na vez do time (nenhuma pessoa conversou no episódio — mensagem automática do backoffice não conta —, ninguém atribuído). Usada pela recepção do pós-venda (0486).';

-- ───────────────────────── 2. a Mari recepciona? ─────────────────────────
create or replace function public._mari_recepciona(p_conv public.mari_conversas, p_texto text, p_midia jsonb default null)
returns boolean
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  c public.mari_conversas := p_conv;
  n text;
begin
  if not coalesce((select (valor #>> '{}')::boolean from public.config_regras where chave = 'mari_pos_venda_recepcao'), false) then return false; end if;
  if c.id is null or coalesce(c.canal, '') <> 'whatsapp' or coalesce(c.telefone, '') like '5500000000%' then return false; end if;
  if public._mari_optout(p_texto) or public._mari_pos_handoff(c) then return false; end if;
  -- "ok", "obrigado", "tudo certo" sozinhos não pedem atendimento (com mídia, sim)
  n := public._ind_norm(p_texto);
  if p_midia is null and (public._saida_so_confirmacao(p_texto) or public._norm_resposta(p_texto) in ('confirmo', 'tudo certo')
                          or (length(n) <= 40 and n ~ '(obrigad|agradec|valeu|vlw)' and coalesce(p_texto, '') !~ '\?')) then
    return false;
  end if;
  -- o fluxo da indicação / pós-instalação (0176, 0303) já tratou esta mensagem
  if exists (select 1 from public.pos_instalacao x where x.conversa_id = c.id and x.tratado_em = now())
     or exists (select 1 from public.indicacao_pedidos x where x.conversa_id = c.id and x.tratado_em = now()) then return false; end if;
  if public._cliente_nosso(c) is null then return false; end if;
  -- a Mari já chamou o time neste episódio (12 h): a vez é do time, cobrado pelo alarme (0485)
  if c.pos_venda_time_em > now() - interval '12 hours' then return false; end if;
  -- o cliente escrevendo reabre a conversa no Chatwoot: "resolvida" não segura a recepção
  c.chatwoot_status := 'open';
  if public._mari_pode_recepcionar(c) then return true; end if;
  -- o cliente nosso numa conversa nova (a venda está em outra conversa): ativa, sem venda, ninguém atribuído
  return c.status = 'ativo' and coalesce(c.funil_destino, 'em_andamento') = 'em_andamento' and c.venda_id is null
     and c.chatwoot_agente is null and not coalesce(c.humano_atribuido, false) and not coalesce(c.nao_contatar, false);
end;
$function$;
revoke all on function public._mari_recepciona(public.mari_conversas, text, jsonb) from public, anon, authenticated;
grant execute on function public._mari_recepciona(public.mari_conversas, text, jsonb) to service_role;

-- abre (ou renova) a janela e marca a conversa com a etiqueta pos-venda (uma vez a cada 2 h); a nota vai a cada resposta (gatilho abaixo)
create or replace function public._mari_pos_venda_recepcao(p_conversa uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare c public.mari_conversas; g uuid := gen_random_uuid();
begin
  update public.mari_conversas
     set pos_venda_ate = now() + make_interval(mins => coalesce((select (valor #>> '{}')::int from public.config_regras where chave = 'mari_pos_venda_janela_min'), 15))
   where id = p_conversa
  returning * into c;
  -- a fala anterior pode ter deixado um "refechar" marcado: o cliente está sendo atendido
  update public.chatwoot_acoes set status = 'cancelada'
   where conversa_id = p_conversa and tipo = 'resolver' and momento = 'refechar' and status = 'pendente';
  if c.id is null or coalesce(c.chatwoot_conversation_id, '') = '' then return; end if;
  if exists (select 1 from public.chatwoot_acoes a where a.conversa_id = c.id and a.momento = 'pos_venda_mari' and a.criada_em > now() - interval '2 hours') then return; end if;
  perform public._bo_enfileirar(g, 1, 'pos_venda_mari', c.venda_id, c, 'etiquetas', jsonb_build_object('add', jsonb_build_array('pos-venda')));
exception when others then
  insert into public.mari_erros (conversa_id, no_n8n, mensagem) values (p_conversa, '_mari_pos_venda_recepcao', sqlerrm);
end;
$function$;
revoke all on function public._mari_pos_venda_recepcao(uuid) from public, anon, authenticated;
grant execute on function public._mari_pos_venda_recepcao(uuid) to service_role;

-- toda resposta da Mari no pós-venda vira nota curta ao time: o assunto e o que ela disse (quem abrir a conversa vê que o cliente
-- já foi atendido). Gatilho em mari_turnos, só para a fala da Mari com tags.pos_venda (o 7 · Extrair grava no modo pós-venda).
create or replace function public._trg_mari_pos_venda_nota()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  c public.mari_conversas;
  v_ass text := coalesce(nullif(new.tags #>> '{pos_venda,assunto}', ''), 'outro');
  v_rot text;
begin
  select * into c from public.mari_conversas where id = new.conversa_id;
  if c.id is null or coalesce(c.canal, '') <> 'whatsapp' or coalesce(c.chatwoot_conversation_id, '') = '' or coalesce(c.telefone, '') like '5500000000%' then
    return null;
  end if;
  v_rot := case v_ass when 'fatura' then '2ª via / fatura' when 'suporte' then 'suporte técnico' when 'downgrade' then 'quer plano menor'
                      when 'upgrade' then 'quer plano maior' when 'adicional' then 'adicional depois da compra' when 'produto' then 'dúvida de produto'
                      when 'pedido_os' then 'pedido / OS / visita' when 'elogio' then 'elogio' else 'outro assunto' end;
  perform public._bo_enfileirar(gen_random_uuid(), 1, 'pos_venda_mari', c.venda_id, c, 'nota', jsonb_build_object('content',
    '🏠 Pós-venda · a Mari respondeu (' || v_rot
    || case when coalesce((new.tags #>> '{pos_venda,travou}')::boolean, false) then ' · o cliente travou' else '' end || '): «'
    || left(regexp_replace(coalesce(new.texto, ''), '\s+', ' ', 'g'), 280) || '»'));
  return null;
exception when others then
  insert into public.mari_erros (conversa_id, no_n8n, mensagem) values (new.conversa_id, '_trg_mari_pos_venda_nota', sqlerrm);
  return null;
end;
$function$;
revoke all on function public._trg_mari_pos_venda_nota() from public, anon, authenticated;
drop trigger if exists mari_turnos_pos_venda_nota on public.mari_turnos;
create trigger mari_turnos_pos_venda_nota after insert on public.mari_turnos
  for each row when (new.papel = 'mari' and new.tags ? 'pos_venda')
  execute function public._trg_mari_pos_venda_nota();

-- textos da matriz (regra 15: em config_mari_textos, não fixos no prompt). O 5b manda ao modelo no modo pós-venda.
insert into public.config_mari_textos (chave, texto) values
  ('pos_venda_fatura', 'A 2ª via sai de 3 jeitos: pelo App Nio, pelo WhatsApp da Nio (21) 3605-1000 ou pelo site https://negociacao.niointernet.com.br/negociar/'),
  ('pos_venda_suporte', 'O suporte da Nio resolve na hora: pelo App Nio ou pelo WhatsApp da Nio (21) 3605-1000'),
  ('pos_venda_ajuda', 'Se travar em algum passo, me conta aqui que a gente te ajuda 😊'),
  ('pos_venda_downgrade', 'Não é possível mudar para um plano menor. O seu plano tem preço fixo até janeiro de 2030, sem reajuste'),
  ('pos_venda_upgrade', 'A mudança para um plano maior é direto com a Nio: pelo App Nio ou pelo WhatsApp da Nio (21) 3605-1000'),
  ('pos_venda_adicional', 'O adicional (fixo, Wi-Fi Total e outros) só entra junto com a contratação da internet; depois dela não é possível incluir, nem pela Nio')
on conflict (chave) do nothing;

-- ───────────────────────── remendos (texto conferido uma vez só em cada função) ─────────────────────────
create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> 1 then
    raise exception '0486: % mudou — o trecho "%" não foi achado uma vez só', p_fn, left(p_velho, 80);
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0486: o remendo não entrou em %', p_fn; end if;
end $r$;

-- 3. mari_entrada__nucleo
select pg_temp._remendar('public.mari_entrada__nucleo(text,text,text,text,text,text,jsonb)'::regprocedure, 'v_rec boolean := false;   -- 0486',
  'v_fv_sair boolean := false;',
  'v_fv_sair boolean := false;
  v_rec boolean := false;   -- 0486: pós-venda — a Mari recepciona o cliente nosso na vez do time');
select pg_temp._remendar('public.mari_entrada__nucleo(text,text,text,text,text,text,jsonb)'::regprocedure, 'v_rec := not v_cob and public._mari_recepciona',
  'if not v_cob and coalesce(v_conv.canal, '''') = ''whatsapp''',
  '-- 0486 (pós-venda 2/4): cliente nosso na vez do time, ninguém do time falou no episódio, chave ligada → a Mari atende pela
  -- matriz (sem a fala fixa abaixo); o time é avisado e entra quando ela chamar (mari_handoff) ou quando assumir
  v_rec := not v_cob and public._mari_recepciona(v_conv, p_texto, p_midia);
  if not v_rec and not v_cob and coalesce(v_conv.canal, '''') = ''whatsapp''');
select pg_temp._remendar('public.mari_entrada__nucleo(text,text,text,text,text,text,jsonb)'::regprocedure, 'or (v_rec and not v_opt), public._midia_ok',
  '(v_conv.status = ''ativo'' or v_pos) and not v_opt and not v_posv and not v_sil, public._midia_ok(p_midia));',
  '((v_conv.status = ''ativo'' or v_pos) and not v_opt and not v_posv and not v_sil) or (v_rec and not v_opt), public._midia_ok(p_midia));');
select pg_temp._remendar('public.mari_entrada__nucleo(text,text,text,text,text,text,jsonb)'::regprocedure, 'perform public._mari_pos_venda_recepcao(v_conv.id)',
  'if v_posv and not v_opt then perform public._mari_pos_venda(v_conv.id); end if;',
  'if v_posv and not v_opt and not v_rec then perform public._mari_pos_venda(v_conv.id); end if;
  if v_rec and not v_opt then perform public._mari_pos_venda_recepcao(v_conv.id); end if;   -- 0486');
select pg_temp._remendar('public.mari_entrada__nucleo(text,text,text,text,text,text,jsonb)'::regprocedure, '''pos_venda_mari'', v_rec and not v_opt',
  '''silencio'', (v_conv.status <> ''ativo'' and not v_pos) or v_opt or v_posv or v_sil,',
  '''silencio'', not (v_rec and not v_opt) and ((v_conv.status <> ''ativo'' and not v_pos) or v_opt or v_posv or v_sil),
    ''pos_venda_mari'', v_rec and not v_opt,   -- 0486');

-- 4. consolidar, contexto, 2g
select pg_temp._remendar('public.mari_consolidar(uuid,timestamptz,integer)'::regprocedure, 'pos_venda_ate > now()',
  'if v_conv.status <> ''ativo'' and not public._mari_pos_handoff(v_conv) then',
  'if v_conv.status <> ''ativo'' and not public._mari_pos_handoff(v_conv) and not coalesce(v_conv.pos_venda_ate > now(), false) then   -- 0486: janela do pós-venda');
select pg_temp._remendar('public.mari_contexto(uuid,text,text,text,jsonb)'::regprocedure, '''pos_venda'', case when v_conv.pos_venda_ate',
  '''planos'', coalesce(v_planos, ''[]''::jsonb),',
  '''planos'', coalesce(v_planos, ''[]''::jsonb),
    -- 0486: na janela do pós-venda, a venda do cliente (o 5b monta o modo pós-venda com ela)
    -- (conversa do portão da Mari, canal teste: a venda simulada vem em dados.pos_venda_teste — nenhuma venda falsa na produção)
    ''pos_venda'', case when v_conv.pos_venda_ate > now() then coalesce(public._cliente_nosso(v_conv),
                        case when v_conv.canal = ''teste'' and jsonb_typeof(v_conv.dados -> ''pos_venda_teste'') = ''object'' then v_conv.dados -> ''pos_venda_teste'' end) end,');
select pg_temp._remendar('public._mari_pode_falar_decide(text,text,text)'::regprocedure, '0486: cliente nosso',
  '  if time_dono and not janela then',
  '  -- 0486: cliente nosso com o sinal verde do pós-venda (chave ligada) → passa; o mari_entrada decide se a Mari atende
  if coalesce((select (valor #>> ''{}'')::boolean from public.config_regras where chave = ''mari_pos_venda_recepcao''), false)
     and public._cliente_nosso(c) is not null then
    declare c2 public.mari_conversas := c;
    begin
      c2.chatwoot_status := ''open'';
      if public._mari_pode_recepcionar(c2) then
        return jsonb_build_object(''pode'', true, ''motivo'', ''0486: cliente nosso — pós-venda (o banco decide)'', ''situacao'', s);
      end if;
    end;
  end if;
  if time_dono and not janela then');

-- 5. handoff dentro da janela do pós-venda
select pg_temp._remendar('public.mari_handoff__nucleo(uuid,text,jsonb)'::regprocedure, '0486: handoff da Mari no pós-venda',
  '  -- Guard-rail 10: não repetir handoff.',
  '  -- 0486: handoff da Mari no pós-venda (janela aberta) = a conversa abre para o time com a nota do assunto; sem fala fixa
  -- (a Mari já se despediu), sem mudar a situação nem a venda. O alarme da vez do time (0485) cobra a resposta.
  if c.pos_venda_ate is not null and c.pos_venda_ate > now() - interval ''2 minutes'' then
    update public.mari_conversas set pos_venda_ate = null, pos_venda_time_em = now(), processando_ate = null where id = c.id;
    update public.chatwoot_acoes set status = ''cancelada''
     where conversa_id = c.id and tipo = ''resolver'' and momento = ''refechar'' and status = ''pendente'';
    insert into public.mari_turnos (conversa_id, papel, texto, pendente)
    values (c.id, ''sistema'', ''[pós-venda: a Mari chamou o time ('' || coalesce(p_motivo, ''-'') || '', 0486)]'', false);
    perform public._porta_projetar(c.id, ''pos_venda_mari'',
      ''🙋 Pós-venda — a Mari atendeu e chamou o time ('' || coalesce(p_motivo, ''-'') || ''). ''
      || coalesce(nullif(btrim(coalesce(l ->> ''briefing'', l #>> ''{yaml,briefing_humano}'')), ''''), ''Ler a conversa.'')
      || E''\nResponder por aqui: o cliente já sabe que o time vai falar com ele.'', ''open'');
    return jsonb_build_object(''ok'', true, ''pos_venda'', true, ''venda_id'', c.venda_id);
  end if;

  -- Guard-rail 10: não repetir handoff.');

-- 6. alarme da vez do time: a chamada da Mari não é resposta
create or replace view public.v_time_sem_resposta with (security_invoker = true) as
with cfg as (
  select coalesce((select (valor #>> '{}')::boolean from public.config_regras where chave = 'alarme_time_ligado'), true) as ligado
), base as (
  select c.id, c.chatwoot_conversation_id, c.nome_contato, c.dispensada_em,
         coalesce(c.funil_destino, 'em_andamento') not in ('em_andamento', 'instalada') as em_saida,
         greatest(
           (select max(t.created_at) from public.mari_turnos t
             where t.conversa_id = c.id and (t.papel = 'humano' or (t.papel = 'mari' and coalesce(t.tags ->> 'backoffice', '') = ''
                                                          -- 0486: a Mari que chamou o time no pós-venda não respondeu pelo time
                                                          and coalesce(t.tags ->> 'pos_venda_time', '') = ''))),
           (select max(a.criada_em) from public.chatwoot_acoes a
             where a.conversa_id = c.id and a.tipo = 'mensagem' and a.payload ->> 'como' = 'humano'
               and a.status in ('pendente', 'executando', 'feita'))) as ult_resp
    from public.mari_conversas c
   where c.ultima_msg_lead_at > now() - interval '72 hours'
     and coalesce(c.canal, '') = 'whatsapp' and c.telefone not like '5500000000%'
     and coalesce(c.quadro_encerrada_motivo, '') <> 'suporte_nio'
     and not coalesce(c.nao_contatar, false)
     and coalesce(c.funil_destino, '') not in ('ja_cliente_nio', 'teste_duplicada')
), pend as (
  select b.*,
         (select min(t.created_at) from public.mari_turnos t
           where t.conversa_id = b.id and t.papel = 'lead' and t.created_at > coalesce(b.ult_resp, '-infinity')) as desde,
         (select t.texto from public.mari_turnos t
           where t.conversa_id = b.id and t.papel = 'lead' order by t.created_at desc, t.id desc limit 1) as ult_fala,
         exists (select 1 from public.mari_turnos t
                  where t.conversa_id = b.id and t.papel = 'lead' and t.created_at > coalesce(b.ult_resp, '-infinity')
                    and (t.midia is not null
                         or not (public._saida_so_confirmacao(t.texto) or public._norm_resposta(t.texto) in ('confirmo', 'tudo certo')
                                 -- agradecimento curto sem pergunta ("Ok obrigado msm", "Muito obrigada pela atenção"): medido em 04/12
                                 or (length(public._ind_norm(t.texto)) <= 40 and public._ind_norm(t.texto) ~ '(obrigad|agradec|valeu|vlw)'
                                     and coalesce(t.texto, '') !~ '\?')
                                 or (b.em_saida and public._saida_so_negacao(t.texto))))) as tem_assunto
    from base b
)
select p.id, p.chatwoot_conversation_id,
       split_part(btrim(coalesce(nullif(p.nome_contato, ''), 'Contato')), ' ', 1) as nome,
       public.mari_mascarar_fala(p.ult_fala) as ultima_fala,
       p.desde,
       public._alarme_time_vence(p.desde) as vence_em,
       floor(extract(epoch from (now() - p.desde)) / 60)::int as minutos,
       'dharma'::text as parceiro_id
  from pend p, cfg
 where cfg.ligado and p.desde is not null and p.tem_assunto
   and public._alarme_time_vence(p.desde) <= now()
   and not (p.dispensada_em is not null and p.dispensada_em >= p.desde)
   and not exists (select 1 from public.v_mari_sem_resposta m where m.id = p.id);
comment on view public.v_time_sem_resposta is
  '0485/0486: cliente esperando o time — escreveu, ninguém respondeu (pessoa ou Mari conversando; a Mari que chamou o time no pós-venda não conta) e o prazo (15 min na janela 9h–21h) venceu.';
revoke all on public.v_time_sem_resposta from anon;
grant select on public.v_time_sem_resposta to authenticated, service_role;

-- 7. conferência diária
do $$
declare d text := pg_get_functiondef('public.conferencia_itens'::regproc);
  marca text := $m$'codigo', 'pos_venda_mari'$m$;
  bloco text := $b$
  -- 0486 — pós-venda com a Mari (24 h): respostas dela no modo pós-venda, quantas viraram chamada ao time, quantas tiveram fala de
  -- pessoa do time ANTES no mesmo dia (sobreposição — tem de dar zero) e quem ela chamou que segue esperando o time
  select count(*) into n
    from public.mari_turnos t where t.papel = 'mari' and t.tags ? 'pos_venda' and t.created_at > now() - interval '24 hours';
  select count(*) into n2
    from public.mari_turnos t
   where t.papel = 'mari' and t.tags ? 'pos_venda' and t.created_at > now() - interval '24 hours'
     and exists (select 1 from public.mari_turnos h
                  where h.conversa_id = t.conversa_id and h.papel = 'humano' and h.created_at < t.created_at and h.created_at > t.created_at - interval '24 hours'
                    and coalesce(h.tags ->> 'backoffice', '') = ''
                    and not exists (select 1 from public.chatwoot_acoes a
                                     where a.conversa_id = h.conversa_id and a.tipo = 'mensagem' and coalesce(a.momento, '') <> 'responder'
                                       and a.criada_em between h.created_at - interval '15 minutes' and h.created_at + interval '1 minute'
                                       and left(btrim(coalesce(a.payload ->> 'content', '')), 40) = left(btrim(coalesce(h.texto, '')), 40))
                    and h.created_at > coalesce((select max(x.pos_venda_time_em) from public.mari_conversas x where x.id = t.conversa_id and x.pos_venda_time_em < t.created_at), '-infinity'));
  select string_agg(coalesce(nullif(btrim(c.nome_contato), ''), 'Contato') || ' #' || coalesce(c.chatwoot_conversation_id, '?'), ', ')
    into ex
    from public.mari_conversas c
   where c.pos_venda_time_em > now() - interval '24 hours'
     and exists (select 1 from public.v_time_sem_resposta x where x.id = c.id);
  it := it || jsonb_build_object('codigo', 'pos_venda_mari', 'nome', 'Pós-venda com a Mari',
    'nivel', case when n2 > 0 then 'erro' when ex is not null then 'atencao' else 'ok' end, 'n', n,
    'texto', case when n = 0 then 'nenhuma resposta da Mari a cliente nosso nas últimas 24 h'
                  else format('%s resposta(s) da Mari a cliente nosso; %s chamada(s) ao time; sobreposição com o time: %s%s', n,
                              (select count(*) from public.mari_conversas c where c.pos_venda_time_em > now() - interval '24 hours'), n2,
                              case when ex is not null then '; esperando o time: ' || left(ex, 100) else '' end) end,
    'fazer', case when n2 > 0 then 'A Mari falou depois de uma pessoa do time: abrir a conversa e avisar o Claude Code (trava humano_falou).'
                  when ex is not null then 'Responder no Chatwoot quem a Mari chamou.'
                  when n > 0 then 'Ler 2 ou 3 conversas por amostra (etiqueta pos-venda) e conferir a matriz.' end);

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0486: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', bloco);
  execute d;
  if position(marca in pg_get_functiondef('public.conferencia_itens'::regproc)) = 0 then
    raise exception '0486: o item "Pós-venda com a Mari" não entrou na conferencia_itens';
  end if;
end $$;

notify pgrst, 'reload schema';

commit;
