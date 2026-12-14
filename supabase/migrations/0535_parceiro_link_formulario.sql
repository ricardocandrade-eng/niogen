-- NIOGEN | supabase/migrations/0535_parceiro_link_formulario.sql | 14/12/2026 — Claude Code
-- Ricardo, 14/12: o parceiro Diego trabalha com vários vendedores, não quer digitar as vendas deles nem mandar o link dele (mostra a
-- comissão e os dados do Pocket). "Pode ser um link genérico, com link único, mas sem nome do vendedor" · "Ele teria apenas dois
-- links: o dele, com acesso a tudo e esse só de formulário para receber as vendas".
--
--   1. parceiro_form_links: um 2º link por parceiro (…/parceiro/venda.html?f=<chave>), em tabela SEPARADA da parceiro_links de
--      propósito: a chave do formulário nunca abre o Pocket (parceiro_link_usar não a enxerga) e a do Pocket não abre o formulário.
--   2. O próprio parceiro gera e troca, no Pocket (parceiro_form_link, parceiro_form_link_trocar). Trocar desativa o antigo na hora.
--   3. Quem abre o formulário não tem login. A edge function parceiro-formulario confere a chave e chama as funções parceiro_form_*
--      (só service role), que fazem a MESMA coisa do Pocket em nome do parceiro (parceiro_consultar_endereco, parceiro_planos,
--      parceiro_enviar_venda: nenhuma regra copiada) e devolvem só o que o vendedor pode ver — nunca comissão, id da venda ou nome
--      do parceiro.
--   4. Limite próprio de consultas de cobertura (config_parceiros.consultas_por_dia_form, 20): não gasta as do parceiro. Acabou →
--      a venda entra do mesmo jeito, "a confirmar" com pendência para o backoffice (0499); não trava venda (regra 17).
--
-- Regra 20: (1) a venda nasce igual à do Pocket: etapa, vez e prazo são os de parceiro_enviar_venda; (2) nenhum estado parado: o link
-- não vence, desligar o parceiro revoga (gatilho), suspenso não entra; (3) gerar, trocar e revogar só por função, com motivo; a venda
-- entra pela mesma porta, e o evento parceiro_enviou ganha via = formulario; (4) fonte única: as funções do Pocket; (5) sem item novo
-- na conferência: a venda já entra nas de hoje, e link ativo de parceiro desligado não entra (a porta exige parceiro ativo). X256.
-- Regra 15: parceiro_id na tabela, limite em config. Desempenho: sem impacto (leitura por chave única; nenhuma view).

begin;

create table public.parceiro_form_links (
  id              uuid primary key default gen_random_uuid(),
  parceiro_id     uuid not null references public.parceiros (id) on delete cascade,
  chave           text not null unique,
  criado_em       timestamptz not null default now(),
  revogado_em     timestamptz,
  revogado_motivo text,
  usos            int not null default 0,
  ultimo_uso_em   timestamptz,
  vendas          int not null default 0
);
create unique index parceiro_form_links_um_ativo on public.parceiro_form_links (parceiro_id) where revogado_em is null;
alter table public.parceiro_form_links enable row level security;
revoke all on public.parceiro_form_links from public, anon, authenticated;
comment on table public.parceiro_form_links is
  '0535 — link só de formulário do parceiro (…/parceiro/venda.html?f=<chave>), para os vendedores dele. Um ativo por parceiro. Não abre o Pocket. Só pelas funções parceiro_form_*.';

alter table public.config_parceiros
  add column consultas_por_dia_form int not null default 20 check (consultas_por_dia_form > 0);
comment on column public.config_parceiros.consultas_por_dia_form is
  '0535 — endereços diferentes por dia que o link de formulário de um parceiro consulta na Nio (à parte de consultas_por_dia). Acabou: a venda entra a confirmar.';
alter table public.parceiro_viab_consultas add column via_form boolean not null default false;

-- ─────────── 1. o parceiro, no Pocket ───────────
create function public._parceiro_form_json(l public.parceiro_form_links)
returns jsonb language sql stable set search_path = public as $$
  select case when l.id is null then null else jsonb_build_object(
    'chave', l.chave, 'criado_em', l.criado_em, 'usos', l.usos, 'ultimo_uso_em', l.ultimo_uso_em, 'vendas', l.vendas) end
$$;
revoke execute on function public._parceiro_form_json(public.parceiro_form_links) from public, anon, authenticated;

-- o link ativo do parceiro logado; p_criar = gera se ainda não houver
create function public.parceiro_form_link(p_criar boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare par public.parceiros := public.parceiro_ativo_ou_erro(); l public.parceiro_form_links;
begin
  select * into l from public.parceiro_form_links where parceiro_id = par.id and revogado_em is null;
  if l.id is null and p_criar then
    insert into public.parceiro_form_links (parceiro_id, chave) values (par.id, public._parceiro_link_nova_chave())
    on conflict (parceiro_id) where revogado_em is null do nothing;   -- dois toques no botão
    select * into l from public.parceiro_form_links where parceiro_id = par.id and revogado_em is null;
  end if;
  return public._parceiro_form_json(l);
end $$;
revoke execute on function public.parceiro_form_link(boolean) from public, anon;
grant execute on function public.parceiro_form_link(boolean) to authenticated;

create function public.parceiro_form_link_trocar()
returns jsonb language plpgsql security definer set search_path = public as $$
declare par public.parceiros := public.parceiro_ativo_ou_erro();
begin
  update public.parceiro_form_links set revogado_em = now(), revogado_motivo = 'trocado pelo parceiro no Pocket'
   where parceiro_id = par.id and revogado_em is null;
  return public.parceiro_form_link(true);
end $$;
revoke execute on function public.parceiro_form_link_trocar() from public, anon;
grant execute on function public.parceiro_form_link_trocar() to authenticated;

create function public.parceiros_revoga_form_link()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'desligado' and old.status is distinct from 'desligado' then
    update public.parceiro_form_links set revogado_em = now(), revogado_motivo = 'parceiro desligado'
     where parceiro_id = new.id and revogado_em is null;
  end if;
  return null;
end $$;
revoke execute on function public.parceiros_revoga_form_link() from public, anon, authenticated;
create trigger parceiros_revoga_form_link after update of status on public.parceiros
  for each row execute function public.parceiros_revoga_form_link();

-- ─────────── 2. o formulário (só a edge function parceiro-formulario) ───────────
-- de quem é a chave: link ativo, parceiro ativo, com login e com o termo vigente aceito. Null = o link não vale. p_conta = conta a abertura.
create function public.parceiro_form_quem(p_chave text, p_conta boolean default false)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_par uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Só o serviço confere o link do formulário.' using errcode = '42501';
  end if;
  select l.id, p.id into v_id, v_par
    from public.parceiro_form_links l
    join public.parceiros p on p.id = l.parceiro_id and p.status = 'ativo' and p.auth_user_id is not null
    cross join public.config_parceiros c
   where l.chave = p_chave and l.revogado_em is null
     and (c.termo_versao_vigente is null
          or exists (select 1 from public.parceiro_aceites a where a.parceiro_id = p.id and a.versao = c.termo_versao_vigente));
  if v_id is not null and p_conta then
    update public.parceiro_form_links set usos = usos + 1, ultimo_uso_em = now() where id = v_id;
  end if;
  return v_par;
end $$;
revoke execute on function public.parceiro_form_quem(text, boolean) from public, anon, authenticated;
grant execute on function public.parceiro_form_quem(text, boolean) to service_role;

-- daqui até parceiro_uid_devolver, a transação age como o login do parceiro (as funções do Pocket perguntam por auth.uid()).
-- Interna: só as três funções abaixo chamam. Devolve o que havia antes.
create function public._parceiro_form_como(p_chave text)
returns text[] language plpgsql security definer set search_path = public as $$
declare
  v_par uuid := public.parceiro_form_quem(p_chave);   -- porta: só service_role
  v_uid text;
  antes text[] := array[coalesce(current_setting('request.jwt.claims', true), ''), coalesce(current_setting('request.jwt.claim.sub', true), '')];
begin
  if v_par is null then raise exception 'Este link não vale mais.' using errcode = 'P0001'; end if;
  select auth_user_id::text into v_uid from public.parceiros where id = v_par;
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', v_uid)::text, true);
  perform set_config('request.jwt.claim.sub', v_uid, true);
  return antes;
end $$;
revoke execute on function public._parceiro_form_como(text) from public, anon, authenticated;

create function public.parceiro_form_consultar(p_chave text, p_cep text, p_numero text, p_complemento text, p_cidade text, p_uf text, p_bairro text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare antes text[]; r jsonb;
begin
  if coalesce(auth.role(), '') <> 'service_role' then raise exception 'Só o formulário do parceiro.' using errcode = '42501'; end if;
  antes := public._parceiro_form_como(p_chave);
  r := public.parceiro_consultar_endereco(p_cep, p_numero, p_complemento, p_cidade, p_uf, p_bairro);
  perform public.parceiro_uid_devolver(antes);
  return jsonb_build_object('pode_seguir', r -> 'pode_seguir', 'cobertura', r -> 'cobertura', 'mensagem', r -> 'mensagem');
end $$;
revoke execute on function public.parceiro_form_consultar(text, text, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.parceiro_form_consultar(text, text, text, text, text, text, text) to service_role;

-- os planos da cidade SEM a comissão (lista fechada de campos: coluna nova na parceiro_planos não vaza sozinha)
create function public.parceiro_form_planos(p_chave text, p_cidade text, p_uf text, p_bairro text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare antes text[]; r jsonb;
begin
  if coalesce(auth.role(), '') <> 'service_role' then raise exception 'Só o formulário do parceiro.' using errcode = '42501'; end if;
  antes := public._parceiro_form_como(p_chave);
  select coalesce(jsonb_agg(jsonb_build_object('plano_id', x.plano_id, 'nome_curto', x.nome_curto, 'portfolio', x.portfolio,
           'segmentos', x.segmentos, 'formas', x.formas, 'preco', x.preco, 'preco_cartao', x.preco_cartao)
           order by x.portfolio desc, x.preco), '[]'::jsonb)
    into r from public.parceiro_planos(p_cidade, p_uf, p_bairro) x;
  perform public.parceiro_uid_devolver(antes);
  return r;
end $$;
revoke execute on function public.parceiro_form_planos(text, text, text, text) from public, anon, authenticated;
grant execute on function public.parceiro_form_planos(text, text, text, text) to service_role;

create function public.parceiro_form_enviar(p_chave text, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare antes text[]; r jsonb;
begin
  if coalesce(auth.role(), '') <> 'service_role' then raise exception 'Só o formulário do parceiro.' using errcode = '42501'; end if;
  antes := public._parceiro_form_como(p_chave);
  r := public.parceiro_enviar_venda(p);
  update public.eventos_venda set detalhe = detalhe || '{"via":"formulario"}'::jsonb
   where venda_id = (r ->> 'venda_id')::uuid and tipo = 'parceiro_enviou';
  update public.parceiro_form_links set vendas = vendas + 1 where chave = p_chave;
  perform public.parceiro_uid_devolver(antes);
  return jsonb_build_object('mensagem', r -> 'mensagem');
end $$;
revoke execute on function public.parceiro_form_enviar(text, jsonb) from public, anon, authenticated;
grant execute on function public.parceiro_form_enviar(text, jsonb) to service_role;

-- ─────────── 3. limite próprio: as funções da 0500 ganham p_form (padrão false = o Pocket, igual a hoje) ───────────
drop function public.parceiro_viab_cota(uuid, text, text);
create function public.parceiro_viab_cota(p_parceiro uuid, p_cep text, p_numero text, p_form boolean default false)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  ini   timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  lim   int := coalesce((select case when p_form then consultas_por_dia_form else consultas_por_dia end from public.config_parceiros limit 1), 20);
  cep_n text := regexp_replace(coalesce(p_cep, ''), '\D', '', 'g');
  num_n text := lower(btrim(coalesce(p_numero, '')));
  usadas int;
  repete boolean;
begin
  -- porta no próprio corpo: a edge function (service_role), o admin ou o backoffice
  if coalesce(auth.role(), '') <> 'service_role' and coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só a consulta do Pocket lê a cota.' using errcode = '42501';
  end if;
  select count(distinct (c.cep, lower(c.numero))), coalesce(bool_or(c.cep = cep_n and lower(c.numero) = num_n), false)
    into usadas, repete
    from public.parceiro_viab_consultas c
   where c.parceiro_ref = p_parceiro and c.criado_em >= ini and c.via_form = coalesce(p_form, false);
  return jsonb_build_object('usadas', usadas, 'limite', lim, 'repete', repete, 'pode', repete or usadas < lim);
end $$;
revoke execute on function public.parceiro_viab_cota(uuid, text, text, boolean) from public, anon, authenticated;
grant execute on function public.parceiro_viab_cota(uuid, text, text, boolean) to service_role;

drop function public.parceiro_viab_registrar(uuid, text, text, text, jsonb, jsonb);
create function public.parceiro_viab_registrar(p_parceiro uuid, p_cep text, p_numero text, p_complemento text,
                                               p_dfv jsonb, p_geo jsonb, p_form boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  cep_n text := regexp_replace(coalesce(p_cep, ''), '\D', '', 'g');
  num_n text := btrim(coalesce(p_numero, ''));
  v_m   jsonb;
  v_r   jsonb;
  v_id  bigint;
  v_lat float8; v_lon float8;
  v_cota jsonb;
begin
  -- porta no próprio corpo (conferência 0362/0406): só a service_role das edge functions parceiro-viabilidade e parceiro-formulario
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Só a consulta do Pocket grava.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.parceiros where id = p_parceiro and status = 'ativo') then
    raise exception 'Parceiro não está ativo.' using errcode = 'P0001';
  end if;
  if length(cep_n) <> 8 or num_n = '' then
    raise exception 'Informe CEP e número.' using errcode = 'P0001';
  end if;
  v_cota := public.parceiro_viab_cota(p_parceiro, cep_n, num_n, p_form);   -- 0500, 0535
  if not (v_cota ->> 'pode')::boolean then
    raise exception 'Limite de % consultas por dia atingido.', v_cota ->> 'limite' using errcode = 'P0001';
  end if;
  if p_dfv ->> 'viabilidade' is not null and p_dfv ->> 'viabilidade' <> 'viavel'
     and coalesce((p_dfv ->> 'total_fachadas_no_cep')::int, 0) = 0
     and p_geo is not null and jsonb_typeof(p_geo) = 'object'
     and coalesce((select (valor ->> 'ligado')::boolean from public.config_regras where chave = 'mancha'), true) then
    begin v_lat := (p_geo ->> 'lat')::float8; v_lon := (p_geo ->> 'lon')::float8; exception when others then v_lat := null; end;
    v_m := public._mancha_ponto(v_lat, v_lon);
  end if;
  v_r := public._pocket_viab_veredito(p_dfv, v_m);
  insert into public.parceiro_viab_consultas (parceiro_ref, cep, numero, complemento, dfv, geo, mancha, veredito, motivo, via_form)
  values (p_parceiro, cep_n, num_n, nullif(btrim(coalesce(p_complemento, '')), ''), p_dfv, p_geo, v_m, v_r ->> 'veredito', v_r ->> 'motivo', coalesce(p_form, false))
  returning id into v_id;
  return v_r || jsonb_build_object('consulta_id', v_id,
    'cota', jsonb_build_object('usadas', (v_cota ->> 'usadas')::int + case when (v_cota ->> 'repete')::boolean then 0 else 1 end,
                               'limite', (v_cota ->> 'limite')::int));
end $$;
revoke execute on function public.parceiro_viab_registrar(uuid, text, text, text, jsonb, jsonb, boolean) from public, anon, authenticated;
grant execute on function public.parceiro_viab_registrar(uuid, text, text, text, jsonb, jsonb, boolean) to service_role;

-- a gaveta do parceiro (parceiros.html): "hoje" segue sendo só o Pocket, contra o limite dele; o formulário vem à parte
do $p$
declare
  d text := replace(pg_get_functiondef('public.parceiro_viab_resumo(uuid, int)'::regprocedure), E'\r\n', E'\n');
  velho text := 'where c.parceiro_ref = p_parceiro and c.criado_em >= ini),';
  novo  text := 'where c.parceiro_ref = p_parceiro and c.criado_em >= ini and not c.via_form),
    ''form_hoje'', (select count(distinct (c.cep, lower(c.numero))) from public.parceiro_viab_consultas c where c.parceiro_ref = p_parceiro and c.criado_em >= ini and c.via_form),
    ''form_limite_dia'', coalesce((select consultas_por_dia_form from public.config_parceiros limit 1), 20),
    ''form_vendas'', (select coalesce(sum(f.vendas), 0) from public.parceiro_form_links f where f.parceiro_id = p_parceiro),';
begin
  if (length(d) - length(replace(d, velho, ''))) / length(velho) <> 1 then
    raise exception '0535: parceiro_viab_resumo mudou (esperava 1 trecho do "hoje")';
  end if;
  execute replace(d, velho, novo);
end $p$;

commit;
