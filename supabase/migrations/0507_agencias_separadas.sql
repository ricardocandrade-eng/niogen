-- NIOGEN | supabase/migrations/0507_agencias_separadas.sql | 07/12/2026 — Claude Code (Fable 5.2)
-- Pedido do Ricardo, 07/12: liberar o NIOGEN para uma SEGUNDA agência de anúncios — "Cada agência verá apenas o seu painel e usarão
-- a mesma conta de anúncio da Dharma". Até aqui o banco conhecia "a agência", uma só: todo login de perfil agencia lia todas as
-- campanhas de dono 'agencia' (0406). Com dois logins de empresas diferentes, uma veria o custo e o resultado da outra.
--
-- O que muda:
--  (1) Tabela `agencias` (nasce com parceiro_id — regra 15). A que já existe entra como "Agência 1"; o nome se troca em
--      Configurações › Agência (o repo é público: nome de empresa não entra aqui). Só o admin lê; só agencia_salvar() grava.
--  (2) Vínculo: usuarios.agencia_id (de qual agência é o login) e meta_ads_campanhas_dono.agencia_id (de qual agência é a campanha).
--      `dono` segue 'dharma' | 'agencia' | nulo — o agente de tráfego (0408) e o pulso (0421) leem `dono` e não mudam.
--      O banco não aceita login de agência nem campanha de agência SEM agência: gatilho preenche quando só existe uma agência ativa
--      (o que mantém os cenários e a tela antigos funcionando) e recusa quando há mais de uma; um CHECK fecha a conta.
--  (3) O recorte: agencia_campanhas() passa a devolver só as campanhas da agência DO LOGIN. É a única porta: as 4 policies da Meta
--      e as 6 funções de tela já passam por ela. Para admin/backoffice (a prévia "Ver como a agência") existe agencia_campanhas(id):
--      nulo = todas as agências juntas (como era), ou só a agência pedida.
--  (4) As 6 funções de tela ganham p_agencia_id (padrão nulo) e o repassam — remendo sobre a versão no ar, sem reescrever os corpos.
--      A agência logada nunca escolhe: o parâmetro só vale para admin e backoffice.
--  (5) meta_ads_campanha_dono(campanha, dono, agência) e meta_ads_campanhas_lista() (com a agência de cada campanha).
--      Novas, só admin: agencias_lista() e agencia_salvar().
--  (6) A vigia agencia_leituras_indevidas() (item `agencia_leitura` da conferência) passa a acusar se agencia_campanhas() deixar
--      de separar por agência.
--
-- Regra 20: (1) não toca lead · (2) nenhum estado sem saída: login ou campanha de agência sem agência é recusado pelo banco na hora;
-- agência com login ou campanha não é desativada · (3) agência e dono mudam por função, só admin, com quem e quando · (4) fonte
-- única preservada: os números saem das mesmas funções, só o recorte ficou mais estreito · (5) sem item novo na conferência: o que
-- podia ficar errado é impedido por CHECK e gatilho, e a vigia que já existe ganhou a checagem da separação.
-- Regra 19: nenhuma view nova; agencia_campanhas() lê uma linha de usuarios a mais (medido no registro).
-- Cenário X229.
begin;

-- ───────────── (1) as agências ─────────────
create sequence if not exists public.agencias_seq;
create table if not exists public.agencias (
  id            text primary key default ('ag_' || nextval('public.agencias_seq')),
  parceiro_id   text not null default 'dharma',
  nome          text not null check (btrim(nome) <> ''),
  ativo         boolean not null default true,
  criada_em     timestamptz not null default now(),
  criada_por    uuid,
  alterada_em   timestamptz,
  alterada_por  uuid
);
comment on table public.agencias is '0507: agências de anúncios com login no NIOGEN. Cada uma vê só as campanhas marcadas para ela (meta_ads_campanhas_dono.agencia_id).';
create unique index if not exists agencias_nome_uq on public.agencias (parceiro_id, lower(btrim(nome)));
alter table public.agencias enable row level security;
drop policy if exists agencias_admin on public.agencias;
create policy agencias_admin on public.agencias for select to authenticated
  using (coalesce((select public.meu_perfil()), '') = 'admin');
revoke all on public.agencias from anon;
revoke insert, update, delete on public.agencias from authenticated;
revoke all on sequence public.agencias_seq from public, anon, authenticated;

insert into public.agencias (nome)
select 'Agência 1' where not exists (select 1 from public.agencias);

-- a única agência ativa, quando só existe uma (é o que deixa o pedido sem agência ser atendido sem adivinhar)
create or replace function public._agencia_unica()
returns text language sql stable security definer set search_path = public as $$
  select case when count(*) = 1 then min(id) end from public.agencias where ativo and parceiro_id = 'dharma'
$$;
revoke all on function public._agencia_unica() from public, anon, authenticated;

-- ───────────── (2) o vínculo ─────────────
alter table public.usuarios add column if not exists agencia_id text references public.agencias (id);
alter table public.meta_ads_campanhas_dono add column if not exists agencia_id text references public.agencias (id);
comment on column public.usuarios.agencia_id is '0507: de qual agência é o login (só perfil agencia; nos outros perfis é nulo).';
comment on column public.meta_ads_campanhas_dono.agencia_id is '0507: de qual agência é a campanha (só dono agencia).';

update public.usuarios set agencia_id = public._agencia_unica() where perfil = 'agencia' and agencia_id is null;
update public.meta_ads_campanhas_dono set agencia_id = public._agencia_unica() where dono = 'agencia' and agencia_id is null;

create or replace function public._agencia_vinculo_usuario()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.perfil is distinct from 'agencia' then
    new.agencia_id := null;
    return new;
  end if;
  if new.agencia_id is null then new.agencia_id := public._agencia_unica(); end if;
  if new.agencia_id is null then
    raise exception 'Diga de qual agência é este login (Configurações › Equipe).' using errcode = '23514';
  end if;
  if (tg_op = 'INSERT' or new.agencia_id is distinct from old.agencia_id or (new.ativo and not old.ativo))
     and not exists (select 1 from public.agencias a where a.id = new.agencia_id and a.ativo) then
    raise exception 'Agência não encontrada ou desativada.' using errcode = '23514';
  end if;
  return new;
end $$;
revoke all on function public._agencia_vinculo_usuario() from public, anon, authenticated;
drop trigger if exists agencia_vinculo on public.usuarios;
create trigger agencia_vinculo before insert or update on public.usuarios for each row execute function public._agencia_vinculo_usuario();

create or replace function public._agencia_vinculo_campanha()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.dono is distinct from 'agencia' then
    new.agencia_id := null;
    return new;
  end if;
  if new.agencia_id is null then new.agencia_id := public._agencia_unica(); end if;
  if new.agencia_id is null then
    raise exception 'Diga de qual agência é a campanha (Configurações › Agência).' using errcode = '23514';
  end if;
  if (tg_op = 'INSERT' or new.agencia_id is distinct from old.agencia_id)
     and not exists (select 1 from public.agencias a where a.id = new.agencia_id and a.ativo) then
    raise exception 'Agência não encontrada ou desativada.' using errcode = '23514';
  end if;
  return new;
end $$;
revoke all on function public._agencia_vinculo_campanha() from public, anon, authenticated;
drop trigger if exists agencia_vinculo on public.meta_ads_campanhas_dono;
create trigger agencia_vinculo before insert or update on public.meta_ads_campanhas_dono for each row execute function public._agencia_vinculo_campanha();

alter table public.usuarios drop constraint if exists usuarios_agencia_check;
alter table public.usuarios add constraint usuarios_agencia_check
  check ((perfil = 'agencia') = (agencia_id is not null));
alter table public.meta_ads_campanhas_dono drop constraint if exists meta_ads_campanhas_dono_agencia_check;
alter table public.meta_ads_campanhas_dono add constraint meta_ads_campanhas_dono_agencia_check
  check ((coalesce(dono, '') = 'agencia') = (agencia_id is not null));

-- ───────────── (3) o recorte por agência ─────────────
-- a agência do login (nulo para quem não é agência, para login sem acesso e para agência desativada)
create or replace function public.minha_agencia()
returns text language sql stable security definer set search_path = public as $$
  select u.agencia_id from public.usuarios u join public.agencias a on a.id = u.agencia_id and a.ativo
   where u.id = auth.uid() and u.ativo and u.perfil = 'agencia'
$$;
revoke all on function public.minha_agencia() from public, anon, authenticated;

-- A agência logada recebe SEMPRE só as campanhas dela (p_agencia_id é ignorado). Admin e backoffice: nulo = as de todas as
-- agências; com id = só as daquela (a prévia "Ver como a agência").
create or replace function public.agencia_campanhas(p_agencia_id text)
returns setof text language sql stable security definer set search_path = public as $$
  select d.campanha_id from public.meta_ads_campanhas_dono d
   where d.dono = 'agencia'
     and case when (select public.sou_agencia()) then d.agencia_id = (select public.minha_agencia())
              when coalesce((select public.meu_perfil()), '') in ('admin', 'backoffice') then p_agencia_id is null or d.agencia_id = p_agencia_id
              else false end
$$;
revoke all on function public.agencia_campanhas(text) from public, anon;
grant execute on function public.agencia_campanhas(text) to authenticated;

-- a de sempre (é a que as 4 policies da Meta chamam): mesma regra, sem escolher agência
create or replace function public.agencia_campanhas()
returns setof text language sql stable security definer set search_path = public as $$
  select public.agencia_campanhas(null::text)
$$;

-- ───────────── (4) as funções de tela repassam a agência da prévia ─────────────
-- Remendo sobre a versão no ar (os corpos são mexidos por várias migrations): só a assinatura ganha p_agencia_id e as chamadas a
-- agencia_campanhas() passam a levá-lo. Chamada antiga (sem o parâmetro) continua valendo.
do $$
declare
  nomes text[] := array['meta_ads_dia', 'meta_ads_resultado', 'meta_ads_motivos_saida', 'meta_ads_graficos', 'meta_ads_atendimento', 'funil_anuncio_destino'];
  f record; d text; feitas int := 0;
begin
  for f in
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) as args
      from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any (nomes) order by p.proname
  loop
    d := pg_get_functiondef(f.oid);
    if position('p_agencia_id' in d) > 0 then feitas := feitas + 1; continue; end if;
    if regexp_count(d, 'p_agencia boolean DEFAULT false\)') <> 1 or position('agencia_campanhas()' in d) = 0 then
      raise exception '0507: % mudou — refazer o repasse da agência a partir da versão no ar', f.proname;
    end if;
    d := replace(d, 'p_agencia boolean DEFAULT false)', 'p_agencia boolean DEFAULT false, p_agencia_id text DEFAULT NULL::text)');
    d := replace(d, 'agencia_campanhas()', 'agencia_campanhas(p_agencia_id)');
    -- Achado do cenário X229: a lista 'campanhas' do funil (0501) devolvia o nome de TODAS as campanhas da conta a quem tem o
    -- recorte (a agência lia o nome das campanhas da Dharma — e leria o das outras agências). Passa a seguir o mesmo recorte.
    if f.proname = 'funil_anuncio_destino' then
      if regexp_count(d, 'from public\.meta_ads_anuncios where campanha_id is not null') <> 1 then
        raise exception '0507: funil_anuncio_destino mudou — refazer o recorte da lista de campanhas a partir da versão no ar';
      end if;
      d := replace(d, 'from public.meta_ads_anuncios where campanha_id is not null',
                      'from public.meta_ads_anuncios where campanha_id is not null and (not v_ag or campanha_id in (select public.agencia_campanhas(p_agencia_id)))');
    end if;
    execute format('drop function public.%I(%s)', f.proname, f.args);
    execute d;
    execute format('revoke all on function public.%I(%s, text) from public, anon', f.proname, regexp_replace(f.args, '\mp_\w+ ', '', 'g'));
    execute format('grant execute on function public.%I(%s, text) to authenticated', f.proname, regexp_replace(f.args, '\mp_\w+ ', '', 'g'));
    feitas := feitas + 1;
  end loop;
  if feitas <> array_length(nomes, 1) then
    raise exception '0507: esperava % funções de tela da agência, achei %', array_length(nomes, 1), feitas;
  end if;
end $$;

-- ───────────── (5) Configurações › Agência (só admin) ─────────────
drop function if exists public.meta_ads_campanha_dono(text, text);
create or replace function public.meta_ads_campanha_dono(p_campanha text, p_dono text, p_agencia_id text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.meta_ads_campanhas_dono; v_ag text;
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then raise exception 'Só o admin decide de quem é a campanha.' using errcode = '42501'; end if;
  if p_dono is null or p_dono not in ('dharma', 'agencia') then raise exception 'Dono deve ser dharma ou agencia.' using errcode = '22023'; end if;
  if p_dono = 'agencia' then
    v_ag := coalesce(nullif(btrim(p_agencia_id), ''), public._agencia_unica());
    if v_ag is null then raise exception 'Diga de qual agência é a campanha.' using errcode = '22023'; end if;
    if not exists (select 1 from public.agencias a where a.id = v_ag and a.ativo) then
      raise exception 'Agência não encontrada ou desativada.' using errcode = '22023';
    end if;
  end if;
  update public.meta_ads_campanhas_dono set dono = p_dono, agencia_id = v_ag, classificada_em = now(), classificada_por = auth.uid()
   where campanha_id = p_campanha returning * into r;
  if r.campanha_id is null then raise exception 'Campanha % não encontrada.', p_campanha using errcode = 'P0002'; end if;
  return to_jsonb(r) || jsonb_build_object('agencia_nome', (select a.nome from public.agencias a where a.id = r.agencia_id));
end $$;
revoke all on function public.meta_ads_campanha_dono(text, text, text) from public, anon;
grant execute on function public.meta_ads_campanha_dono(text, text, text) to authenticated;

create or replace function public.meta_ads_campanhas_lista()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then raise exception 'Só o admin.' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by (x.dono is null) desc, x.ultimo_dia desc nulls last, x.campanha_nome) from (
    select d.campanha_id, d.campanha_nome, d.dono, d.agencia_id, g.nome as agencia_nome, d.vista_em, d.classificada_em,
           u.nome as classificada_por, d.avisada_em,
           (d.campanha_nome ~* '^AG_') as parece_agencia,
           coalesce((select sum(m.gasto) from public.meta_ads_diario m where m.campanha_id = d.campanha_id
                      and m.dia > (now() at time zone 'America/Sao_Paulo')::date - 7), 0) as gasto_7d,
           coalesce((select sum(m.gasto) from public.meta_ads_diario m where m.campanha_id = d.campanha_id), 0) as gasto_total,
           (select max(m.dia) from public.meta_ads_diario m where m.campanha_id = d.campanha_id and m.gasto > 0) as ultimo_dia,
           (select count(distinct a.ad_id) from public.meta_ads_anuncios a where a.campanha_id = d.campanha_id and a.status_efetivo = 'ACTIVE') as anuncios_ativos
      from public.meta_ads_campanhas_dono d
      left join public.usuarios u on u.id = d.classificada_por
      left join public.agencias g on g.id = d.agencia_id) x), '[]'::jsonb);
end $$;

create or replace function public.agencias_lista()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then raise exception 'Só o admin.' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.ativo desc, x.criada_em, x.id) from (
    select a.id, a.nome, a.ativo, a.criada_em,
           (select count(*)::int from public.usuarios u where u.agencia_id = a.id and u.ativo) as logins,
           (select count(*)::int from public.meta_ads_campanhas_dono d where d.agencia_id = a.id) as campanhas
      from public.agencias a where a.parceiro_id = 'dharma') x), '[]'::jsonb);
end $$;
revoke all on function public.agencias_lista() from public, anon;
grant execute on function public.agencias_lista() to authenticated;

-- p_id nulo = agência nova. Desativar só sem login com acesso e sem campanha (senão alguém ficaria olhando uma tela vazia sem aviso).
create or replace function public.agencia_salvar(p_id text, p_nome text, p_ativo boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.agencias; v_nome text := nullif(btrim(coalesce(p_nome, '')), '');
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then raise exception 'Só o admin cadastra agência.' using errcode = '42501'; end if;
  if v_nome is null then raise exception 'A agência precisa de um nome.' using errcode = '22023'; end if;
  if exists (select 1 from public.agencias a where a.parceiro_id = 'dharma' and lower(btrim(a.nome)) = lower(v_nome) and a.id is distinct from p_id) then
    raise exception 'Já existe uma agência com esse nome.' using errcode = '23505';
  end if;
  if p_id is null then
    insert into public.agencias (nome, ativo, criada_por) values (v_nome, true, auth.uid()) returning * into r;
    return to_jsonb(r);
  end if;
  if not coalesce(p_ativo, true) and (
       exists (select 1 from public.usuarios u where u.agencia_id = p_id and u.ativo)
       or exists (select 1 from public.meta_ads_campanhas_dono d where d.agencia_id = p_id)) then
    raise exception 'Antes de desativar, tire o acesso dos logins desta agência (Equipe) e passe as campanhas dela para outro dono.' using errcode = '23514';
  end if;
  update public.agencias set nome = v_nome, ativo = coalesce(p_ativo, true), alterada_em = now(), alterada_por = auth.uid()
   where id = p_id and parceiro_id = 'dharma' returning * into r;
  if r.id is null then raise exception 'Agência não encontrada.' using errcode = 'P0002'; end if;
  return to_jsonb(r);
end $$;
revoke all on function public.agencia_salvar(text, text, boolean) from public, anon;
grant execute on function public.agencia_salvar(text, text, boolean) to authenticated;

-- ───────────── (6) a vigia acusa se a separação por agência sumir ─────────────
do $$
declare d text := pg_get_functiondef('public.agencia_leituras_indevidas'::regproc);
begin
  if position('deixou de separar por agência' in d) > 0 then return; end if;
  if regexp_count(d, '\r?\n\s*return to_jsonb\(achados\);') <> 1 then
    raise exception '0507: agencia_leituras_indevidas mudou — refazer a checagem da separação a partir da versão no ar';
  end if;
  d := regexp_replace(d, '(\r?\n)(\s*)return to_jsonb\(achados\);', $r$\1\2-- 0507: cada agência só lê as campanhas dela
\2if position('public.minha_agencia()' in (select p.prosrc from pg_proc p where p.oid = 'public.agencia_campanhas(text)'::regprocedure)) = 0
\2   or position('agencia_campanhas(null::text)' in (select p.prosrc from pg_proc p where p.oid = 'public.agencia_campanhas()'::regprocedure)) = 0 then
\2  achados := achados || 'agencia_campanhas() deixou de separar por agência (uma agência veria campanha de outra)'::text;
\2end if;\1\2return to_jsonb(achados);$r$);
  execute d;
end $$;

notify pgrst, 'reload schema';

commit;
