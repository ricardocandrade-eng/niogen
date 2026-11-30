-- NIOGEN | supabase/migrations/0451_lead_trocar_titular.sql | 30/11/2026 — Claude Code (Opus 5.5)
-- Caso L-596 (Ricardo, 30/11): crédito negado no CPF de quem conversa; o time pediu outro CPF e o cliente mandou o de uma parente.
-- O lead não era venda, e "Trocar o titular" só existia na ficha da VENDA (venda_trocar_titular, 0210). Para trocar, o time tinha de
-- dar "Virar venda" no nome de quem conversa e só depois trocar — e o Virar venda, sem a elegibilidade gravada, nem passava.
-- Ricardo, 30/11 ("Sim, faz"): "Trocar o titular" também na ficha do lead — vira venda e troca num passo só.
--  lead_trocar_titular(conversa, nome, cpf, relação, motivo, crédito) — casca da porta (evento trocar_titular, a mesma linha da
--  tabela: Saída recusa, "Use Reabrir primeiro") + núcleo, que numa transação só:
--   1) confere os dados do titular novo ANTES de abrir a venda (mesmas regras da venda) e exige o crédito dele aprovado
--      (aprovado ou só cartão): sem crédito aprovado no CPF novo não há venda para abrir;
--   2) com a elegibilidade vazia e o crédito novo aprovado, grava 'ok' (como o Virar venda faz com o crédito aprovado, 0353);
--   3) abre a venda pelo núcleo do Virar venda (as mesmas travas: plano, nome, endereço, área, duplicidade);
--   4) troca o titular pelo núcleo da venda (titular anterior, contato, evento titular_trocado, pendência "outro CPF" fecha).
--  Lead que já é venda: recusa e manda para a ficha da venda.
-- Regra 20: (1) nenhuma situação nova — o lead vira venda como no Virar venda; (2) ninguém parado: é o caminho que faltava para
-- o lead com crédito negado e outro CPF aprovado; (3) muda pela função do banco, com autor e eventos (virou_venda_niogen e
-- titular_trocado); (4) fonte: o crédito que o time leu no portal; (5) nenhum número novo. Cenário X171.
-- Desempenho: sem impacto em tela (função de clique).

begin;
set local lock_timeout = '8s';

create or replace function public.lead_trocar_titular__nucleo(p_conversa uuid, p_nome text, p_cpf text, p_relacao text,
  p_motivo text default null, p_credito text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  c    public.mari_conversas;
  doc  text := public._so_digitos(p_cpf);
  nome text := upper(btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g')));
  quem text;
  r    jsonb;
  t    jsonb;
begin
  perform public._porta_conferir('trocar_titular', p_conversa, null::uuid);
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice troca o titular.' using errcode = '42501';
  end if;
  select * into c from public.mari_conversas where id = p_conversa for update;
  if not found then raise exception 'Conversa não encontrada.' using errcode = 'P0001'; end if;
  if c.venda_id is not null then
    raise exception 'Este lead já é venda: troque o titular na ficha da venda (bloco Cliente e contato).' using errcode = 'P0001';
  end if;
  -- os dados do titular novo, conferidos antes de abrir a venda (as mesmas regras do núcleo da venda)
  if not public._cpf_ok(doc) then raise exception 'CPF do novo titular inválido (confira os dígitos).' using errcode = 'P0001'; end if;
  if length(nome) < 5 or nome !~ ' ' then raise exception 'Nome completo do novo titular (como saiu na Receita).' using errcode = 'P0001'; end if;
  if length(btrim(coalesce(p_relacao, ''))) < 2 then
    raise exception 'Diga o parentesco do titular com quem conversa (pai, mãe, filho, cônjuge…).' using errcode = 'P0001';
  end if;
  if coalesce(p_credito, '') not in ('aprovado', 'so_cartao') then
    raise exception 'Consulte o crédito no CPF do novo titular antes: o lead só vira venda com o crédito dele aprovado (ou só no cartão).' using errcode = 'P0001';
  end if;
  if public._so_digitos(c.dados ->> 'cpf') = doc then
    raise exception 'Esse já é o CPF deste lead: use o Virar venda.' using errcode = 'P0001';
  end if;

  quem := coalesce((select u.nome from public.usuarios u where u.id = auth.uid()), 'alguém do time');
  if c.elegibilidade is null then
    update public.mari_conversas set elegibilidade = 'ok' where id = c.id;
    insert into public.mari_turnos (conversa_id, papel, texto, pendente)
    values (c.id, 'sistema', '[elegibilidade confirmada pelo crédito aprovado no CPF do novo titular — lead conduzido pelo time (' || quem || ')]', false);
  end if;

  r := public.lead_virar_venda__nucleo(p_conversa);
  t := public.venda_trocar_titular__nucleo((r ->> 'venda_id')::uuid, p_nome, p_cpf, p_relacao, p_motivo, p_credito);
  insert into public.mari_turnos (conversa_id, papel, texto, pendente)
  values (c.id, 'sistema', '[titular trocado para ' || nome || ' (' || btrim(p_relacao) || ') ao virar venda — por ' || quem || ']', false);
  return jsonb_build_object('ok', true, 'venda_id', r ->> 'venda_id', 'titular', t ->> 'titular', 'contato', t ->> 'contato');
end $f$;
revoke execute on function public.lead_trocar_titular__nucleo(uuid, text, text, text, text, text) from public, anon, authenticated;

create or replace function public.lead_trocar_titular(p_conversa uuid, p_nome text, p_cpf text, p_relacao text,
  p_motivo text default null, p_credito text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare r jsonb; v_c uuid; v_a text;
begin
  -- 0451 (porta em sombra): só anota. O que o sistema faz está todo em lead_trocar_titular__nucleo — edite LÁ, nunca aqui.
  if coalesce(current_setting('porta.dentro', true), '') <> '' then
    return public.lead_trocar_titular__nucleo(p_conversa, p_nome, p_cpf, p_relacao, p_motivo, p_credito);
  end if;
  perform set_config('porta.dentro', 'lead_trocar_titular', true);
  v_c := p_conversa;
  v_a := public._porta_situacao(v_c, null::uuid);
  r := public.lead_trocar_titular__nucleo(p_conversa, p_nome, p_cpf, p_relacao, p_motivo, p_credito);
  perform set_config('porta.dentro', '', true);
  perform public._porta_anotar('trocar_titular', 'lead_trocar_titular', v_c, null::uuid, v_a, r);
  return r;
end $f$;
revoke execute on function public.lead_trocar_titular(uuid, text, text, text, text, text) from public, anon, authenticated, service_role;
grant execute on function public.lead_trocar_titular(uuid, text, text, text, text, text) to authenticated, service_role;

update public.config_evento set nota = concat_ws(' · ', nullif(nota, ''), '0451: no lead sem venda, lead_trocar_titular (vira venda e troca)')
 where codigo = 'trocar_titular' and coalesce(nota, '') not like '%0451%';

commit;
