-- 0497 — Link fixo do parceiro no Pocket (Ricardo, 05/12/2026: "Sim, link fixo")
-- Caso: o acesso ao Pocket era um link mágico do Supabase de uso único e 1 h (0115, edge function parceiro-acesso). Os parceiros
-- se perdiam: o link abre no navegador do WhatsApp, a sessão fica presa lá, e ao abrir o Chrome/ícone o link já tinha sido usado
-- ("Este link não vale mais"); ou passava da 1 h. O NIOGEN não guardava o link (só a hora), então todo "perdi" pedia um novo.
--
-- Agora cada parceiro tem UM link fixo (…/parceiro/?c=<chave>), guardado aqui, que o admin reenvia quando quiser. Cada vez que
-- o parceiro abre o link, a edge function parceiro-acesso confere a chave (parceiro_link_usar) e gera na hora uma sessão nova
-- (o mesmo link mágico de antes, mas consumido pelo próprio Pocket, nunca visto pelo parceiro). Funciona em qualquer navegador
-- e aparelho, sem prazo. O Pocket também guarda a chave no aparelho para reentrar sozinho se a sessão cair.
--
-- Segurança: a chave é um segredo de acesso (256 bits aleatórios). Fica numa tabela própria, sem política de RLS — ninguém lê
-- direto; só o admin pelas funções abaixo (o backoffice, que lê `parceiros`, não vê a chave). Trocar o link revoga o anterior,
-- com motivo e autor. Desligar o parceiro revoga sozinho. Suspenso: a chave fica, mas não entra (só entra parceiro ativo).
--
-- Cinco regras (regra 20):
--   1. Não toca em lead: é o acesso do parceiro ao Pocket. Do link, sempre se sabe se está ativo, desde quando, usos e último uso.
--   2. Nenhum estado parado: o link ativo não vence; desligar o parceiro revoga na hora (gatilho parceiros_revoga_link).
--   3. Gerar, trocar e revogar só por função do banco, com autor (e motivo na troca/revogação). A tela não grava a tabela.
--   4. Fonte única: o link vale o que está aqui; o login do Supabase é só o meio.
--   5. Sem item novo na conferência: o único estado que poderia ficar errado (link ativo de parceiro desligado) é fechado pelo
--      gatilho e, mesmo se escapasse, não entra (parceiro_link_usar exige parceiro ativo). Cenário X219 cobre os dois.
-- Desempenho: sem impacto (uma linha por parceiro; leitura por chave única ou por parceiro, na abertura da gaveta).
-- Cenário: X219.

begin;

create table if not exists public.parceiro_links (
  id              uuid primary key default gen_random_uuid(),
  parceiro_id     uuid not null references public.parceiros (id) on delete cascade,
  chave           text not null unique,
  criado_em       timestamptz not null default now(),
  criado_por      uuid references public.usuarios (id),
  revogado_em     timestamptz,
  revogado_por    uuid references public.usuarios (id),
  revogado_motivo text,
  usos            int not null default 0,
  ultimo_uso_em   timestamptz
);
create unique index if not exists parceiro_links_um_ativo on public.parceiro_links (parceiro_id) where revogado_em is null;
alter table public.parceiro_links enable row level security;
revoke all on public.parceiro_links from public, anon, authenticated;
comment on table public.parceiro_links is
  '0497 — link fixo do parceiro no Pocket (…/parceiro/?c=<chave>). Um ativo por parceiro. Sem RLS de leitura: só pelas funções parceiro_link_*.';

-- chave: 64 hexadecimais de dois uuid v4 (≈ 244 bits aleatórios), sem depender do pgcrypto
create or replace function public._parceiro_link_nova_chave()
returns text language sql volatile set search_path = public as $$
  select replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')
$$;
revoke execute on function public._parceiro_link_nova_chave() from public, anon, authenticated;

create or replace function public._parceiro_link_json(l public.parceiro_links)
returns jsonb language sql stable set search_path = public as $$
  select case when l.id is null then null else jsonb_build_object(
    'chave', l.chave, 'criado_em', l.criado_em, 'criado_por', l.criado_por, 'usos', l.usos, 'ultimo_uso_em', l.ultimo_uso_em) end
$$;
revoke execute on function public._parceiro_link_json(public.parceiro_links) from public, anon, authenticated;

-- revoga o link ativo (sem erro se não houver). Interna: usada pela troca e pelo gatilho do desligamento.
create or replace function public._parceiro_link_revogar(p_parceiro uuid, p_motivo text)
returns void language sql security definer set search_path = public as $$
  update public.parceiro_links
     set revogado_em = now(), revogado_por = auth.uid(), revogado_motivo = p_motivo
   where parceiro_id = p_parceiro and revogado_em is null
$$;
revoke execute on function public._parceiro_link_revogar(uuid, text) from public, anon, authenticated;

-- admin: o link ativo do parceiro (null se não houver). Não cria.
create or replace function public.parceiro_link_ver(p_parceiro uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.parceiro_links;
begin
  -- porta de perfil no próprio corpo (a conferência 0362/0406 procura meu_perfil/auth.role() em cada função que grava)
  if coalesce(auth.role(), '') <> 'service_role' and coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'Só o admin mexe no link do parceiro.' using errcode = '42501';
  end if;
  select * into l from public.parceiro_links where parceiro_id = p_parceiro and revogado_em is null;
  return public._parceiro_link_json(l);
end;
$$;
revoke execute on function public.parceiro_link_ver(uuid) from public, anon;
grant execute on function public.parceiro_link_ver(uuid) to authenticated, service_role;

-- admin: devolve o link ativo; se não houver, cria. Só para parceiro ativo.
create or replace function public.parceiro_link_garantir(p_parceiro uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare st text; l public.parceiro_links;
begin
  -- porta de perfil no próprio corpo (a conferência 0362/0406 procura meu_perfil/auth.role() em cada função que grava)
  if coalesce(auth.role(), '') <> 'service_role' and coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'Só o admin mexe no link do parceiro.' using errcode = '42501';
  end if;
  select status into st from public.parceiros where id = p_parceiro for update;
  if st is null then raise exception 'Parceiro não encontrado.'; end if;
  if st <> 'ativo' then raise exception 'Aprove (ou reative) o parceiro antes de enviar o link.'; end if;
  select * into l from public.parceiro_links where parceiro_id = p_parceiro and revogado_em is null;
  if l.id is null then
    insert into public.parceiro_links (parceiro_id, chave, criado_por)
    values (p_parceiro, public._parceiro_link_nova_chave(), auth.uid())
    returning * into l;
  end if;
  return public._parceiro_link_json(l);
end;
$$;
revoke execute on function public.parceiro_link_garantir(uuid) from public, anon;
grant execute on function public.parceiro_link_garantir(uuid) to authenticated, service_role;

-- admin: troca o link (o antigo para de entrar na hora), com motivo. Devolve o novo.
create or replace function public.parceiro_link_trocar(p_parceiro uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare st text; l public.parceiro_links;
begin
  -- porta de perfil no próprio corpo (a conferência 0362/0406 procura meu_perfil/auth.role() em cada função que grava)
  if coalesce(auth.role(), '') <> 'service_role' and coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'Só o admin mexe no link do parceiro.' using errcode = '42501';
  end if;
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'Diga o motivo da troca do link.'; end if;
  select status into st from public.parceiros where id = p_parceiro for update;
  if st is null then raise exception 'Parceiro não encontrado.'; end if;
  if st <> 'ativo' then raise exception 'Só parceiro ativo recebe link novo.'; end if;
  perform public._parceiro_link_revogar(p_parceiro, btrim(p_motivo));
  insert into public.parceiro_links (parceiro_id, chave, criado_por)
  values (p_parceiro, public._parceiro_link_nova_chave(), auth.uid())
  returning * into l;
  return public._parceiro_link_json(l);
end;
$$;
revoke execute on function public.parceiro_link_trocar(uuid, text) from public, anon;
grant execute on function public.parceiro_link_trocar(uuid, text) to authenticated, service_role;

-- serviço (edge function parceiro-acesso): a chave vale? Devolve o parceiro e conta o uso; null se não vale.
create or replace function public.parceiro_link_usar(p_chave text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_parc uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Só o serviço confere o link do parceiro.' using errcode = '42501';
  end if;
  if p_chave is null or p_chave !~ '^[0-9a-f]{64}$' then return null; end if;
  select l.id, l.parceiro_id into v_id, v_parc
    from public.parceiro_links l join public.parceiros p on p.id = l.parceiro_id
   where l.chave = p_chave and l.revogado_em is null and p.status = 'ativo';
  if v_id is null then return null; end if;
  update public.parceiro_links set usos = usos + 1, ultimo_uso_em = now() where id = v_id;
  return v_parc;
end;
$$;
revoke execute on function public.parceiro_link_usar(text) from public, anon, authenticated;
grant execute on function public.parceiro_link_usar(text) to service_role;

-- desligou o parceiro → o link é revogado na hora (suspenso não: a chave fica, mas não entra enquanto não for ativo)
create or replace function public.parceiros_revoga_link()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'desligado' and old.status is distinct from 'desligado' then
    perform public._parceiro_link_revogar(new.id, 'parceiro desligado' || coalesce(': ' || nullif(btrim(new.status_motivo), ''), ''));
  end if;
  return null;
end;
$$;
revoke execute on function public.parceiros_revoga_link() from public, anon, authenticated;
drop trigger if exists parceiros_revoga_link on public.parceiros;
create trigger parceiros_revoga_link after update of status on public.parceiros
  for each row execute function public.parceiros_revoga_link();

commit;
