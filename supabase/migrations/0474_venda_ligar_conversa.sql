-- NIOGEN | supabase/migrations/0474_venda_ligar_conversa.sql | 02/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 02/12/2026 (caso L-918 × L-728): a venda foi feita por fora e cadastrada pela gaveta Nova venda (L-918, sem conversa);
-- ela já conversava com a Mari desde 01/12 (L-728) e voltou a escrever no número da Mari. "E agora a lead mandou uma mensagem pro
-- telefone da Mari e ela foi 'cadastrada'" → "Sim, ligue".
-- O que havia: nenhum caminho para ligar uma conversa da Mari a uma venda que já existe. Venda sem conversa não manda ao cliente os avisos
-- da venda (OS gravada, dia da instalação, véspera, técnico a caminho — saem pela conversa) e o time via duas linhas para a mesma pessoa.
-- O que muda:
--   venda_ligar_conversa(venda, conversa, motivo) — casca da porta (evento ligar_conversa, anotado em porta_sombra) + núcleo, que numa
--   transação só: confere que é a mesma pessoa (o telefone da conversa é o WhatsApp da venda), que a conversa não tem venda, que a venda
--   não tem conversa e não está em Saída, e que a conversa não traz um crédito diferente do da venda (o espelho copiaria por cima);
--   grava mari_conversas.venda_id; traz para a venda a viabilidade "Viável" que o robô já leu na conversa (se a venda ainda não tem);
--   registra o evento conversa_ligada na venda e regrava o estado do lead (a linha antiga da venda sai — _lead_estado_gravar já faz).
--   Só admin ou backoffice (ou serviço, para o conserto de dados abaixo).
--   No fim: o caso L-728 → L-918, só se as duas existem e ainda estão soltas (a cópia do portão não tem a venda).
-- Regra 20: (1) nenhuma situação nova — o lead passa a ter a situação da venda; (2) ninguém parado: a conversa solta some, a venda ganha
-- o canal dos avisos; (3) muda por esta função, com autor e motivo (porta_sombra + eventos_venda); (4) fonte: conversa → NIOGEN, venda
-- → a Nio; (5) conferência: cenário X190 (liga, um lead só, viabilidade trazida, recusas) — R4 (um lead uma vez) e R14 no portão.
-- Desempenho: sem impacto em tela (função de clique). Guia: sem impacto até existir o botão (hoje é pedido ao Code/admin).

begin;
set local lock_timeout = '8s';

insert into public.config_evento (codigo, nome, funcao, quem, nota)
values ('ligar_conversa', 'Ligar a conversa da Mari à venda', 'venda_ligar_conversa', 'time',
        '0474: venda feita por fora (gaveta) e a mesma pessoa conversando com a Mari')
on conflict (codigo) do update set nome = excluded.nome, funcao = excluded.funcao, quem = excluded.quem, nota = excluded.nota;

insert into public.config_transicao (evento, de, para, aceito, frase, exige, nota)
select 'ligar_conversa', '*', array['*']::text[], true, null, null, '0474 ligar conversa: o lead fica com a situação da venda'
 where not exists (select 1 from public.config_transicao where evento = 'ligar_conversa' and de = '*');

create or replace function public.venda_ligar_conversa__nucleo(p_venda uuid, p_conversa uuid, p_motivo text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v   public.vendas;
  c   public.mari_conversas;
  tel_v text; tel_c text;
  viab boolean := false;
begin
  if not (coalesce(public.meu_perfil(), '') in ('admin', 'backoffice') or session_user <> 'authenticator'
          or coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role', '') = 'service_role') then
    raise exception 'Só admin ou backoffice liga a conversa à venda.' using errcode = '42501';
  end if;
  select * into v from public.vendas where id = p_venda for update;
  if not found then raise exception 'Venda não encontrada.' using errcode = 'P0001'; end if;
  select * into c from public.mari_conversas where id = p_conversa for update;
  if not found then raise exception 'Conversa não encontrada.' using errcode = 'P0001'; end if;
  if c.venda_id = v.id then
    return jsonb_build_object('ok', true, 'repetido', true, 'venda_id', v.id, 'conversa_id', c.id, 'resumo', 'a conversa já estava ligada a esta venda');
  end if;
  if c.venda_id is not null then raise exception 'Esta conversa já é de outra venda.' using errcode = 'P0001'; end if;
  if exists (select 1 from public.mari_conversas x where x.venda_id = v.id) then
    raise exception 'Esta venda já tem conversa.' using errcode = 'P0001';
  end if;
  if v.status = 'saida' then raise exception 'A venda está em Saída: reabra antes de ligar a conversa.' using errcode = 'P0001'; end if;
  -- a mesma pessoa: DDD + os 8 últimos dígitos (com ou sem 55, com ou sem o 9)
  tel_v := regexp_replace(coalesce(v.cliente_whatsapp, ''), '\D', '', 'g');
  tel_c := regexp_replace(coalesce(c.telefone, ''), '\D', '', 'g');
  tel_v := case when length(tel_v) >= 12 and left(tel_v, 2) = '55' then substr(tel_v, 3) else tel_v end;
  tel_c := case when length(tel_c) >= 12 and left(tel_c, 2) = '55' then substr(tel_c, 3) else tel_c end;
  tel_v := left(tel_v, 2) || right(tel_v, 8);
  tel_c := left(tel_c, 2) || right(tel_c, 8);
  if length(tel_v) <> 10 or tel_v <> tel_c then
    raise exception 'O telefone da conversa não é o WhatsApp da venda: confira se é a mesma pessoa.' using errcode = 'P0001';
  end if;
  if c.credito_resultado is not null and v.credito_resultado is not null and c.credito_resultado is distinct from v.credito_resultado then
    raise exception 'A conversa tem crédito diferente do da venda (% × %): confira antes de ligar.', c.credito_resultado, v.credito_resultado
      using errcode = 'P0001';
  end if;

  update public.mari_conversas set venda_id = v.id where id = c.id;
  -- a viabilidade Viável que o robô leu na conversa vale para a venda (mesmo endereço; a venda ainda sem a do portal)
  if coalesce(v.nio_viab_resultado, 'indisponivel') = 'indisponivel' and c.nio_viab_resultado = 'viavel' and v.status = '0_qualificado'
     and regexp_replace(coalesce(c.cep, ''), '\D', '', 'g') = regexp_replace(coalesce(v.cep, ''), '\D', '', 'g')
     and lower(btrim(coalesce(c.numero, ''))) = lower(btrim(coalesce(v.numero, ''))) then
    update public.vendas set nio_viab_resultado = 'viavel', nio_viab_origem = 'mari', nio_viab_em = coalesce(c.nio_viab_em, now()),
           nio_viab_velocidade = coalesce(c.nio_viab_velocidade, nio_viab_velocidade)
     where id = v.id;
    viab := true;
  end if;
  insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
  values (v.id, 'conversa_ligada', jsonb_strip_nulls(jsonb_build_object('conversa_id', c.id, 'lead_conversa', c.lead_numero,
          'lead_venda', v.lead_numero, 'viabilidade_trazida', viab, 'motivo', nullif(btrim(coalesce(p_motivo, '')), ''))), auth.uid());
  -- um lead só: o lead ligado fica com o lead_id da venda (v_lead_situacao). A linha da venda ganha a conversa (a gravação abaixo
  -- não mexe quando a situação não muda) e a linha solta da conversa sem venda sai.
  update public.lead_estado set conversa_id = c.id where venda_id = v.id;
  delete from public.lead_estado x where x.conversa_id = c.id and x.venda_id is distinct from v.id;
  perform public._lead_estado_gravar(c.id, v.id, 'ligar_conversa', 'venda_ligar_conversa');
  return jsonb_build_object('ok', true, 'venda_id', v.id, 'conversa_id', c.id, 'viabilidade_trazida', viab,
    'resumo', 'conversa L-' || c.lead_numero || ' ligada à venda L-' || v.lead_numero
              || case when viab then ' · viabilidade Viável da conversa trazida para a venda' else '' end);
end $f$;
revoke execute on function public.venda_ligar_conversa__nucleo(uuid, uuid, text) from public, anon, authenticated;

create or replace function public.venda_ligar_conversa(p_venda uuid, p_conversa uuid, p_motivo text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare r jsonb; v_a text;
begin
  -- 0474 (porta em sombra): só anota. O que o sistema faz está todo em venda_ligar_conversa__nucleo — edite LÁ, nunca aqui.
  if coalesce(current_setting('porta.dentro', true), '') <> '' then
    return public.venda_ligar_conversa__nucleo(p_venda, p_conversa, p_motivo);
  end if;
  perform public._porta_conferir('ligar_conversa', null::uuid, p_venda);
  perform set_config('porta.dentro', 'venda_ligar_conversa', true);
  perform set_config('porta.motivo', coalesce(p_motivo, ''), true);
  v_a := public._porta_situacao(null::uuid, p_venda);
  r := public.venda_ligar_conversa__nucleo(p_venda, p_conversa, p_motivo);
  perform set_config('porta.dentro', '', true);
  perform public._porta_anotar('ligar_conversa', 'venda_ligar_conversa', p_conversa, p_venda, v_a, r);
  perform set_config('porta.motivo', '', true);
  return r;
end $f$;
revoke execute on function public.venda_ligar_conversa(uuid, uuid, text) from public, anon, authenticated, service_role;
grant execute on function public.venda_ligar_conversa(uuid, uuid, text) to authenticated, service_role;

-- o caso de hoje: L-728 (conversa) → L-918 (venda), só se as duas existem e ainda estão soltas
do $$
declare v uuid; c uuid;
begin
  select id into v from public.vendas where lead_numero = 918;
  select id into c from public.mari_conversas where lead_numero = 728 and venda_id is null;
  if v is not null and c is not null and not exists (select 1 from public.mari_conversas where venda_id = v) then
    perform public.venda_ligar_conversa(v, c, 'caso L-918: venda feita por fora; a cliente conversava com a Mari no L-728 (Ricardo, 02/12: "Sim, ligue")');
  end if;
end $$;

commit;
