-- 0500 — Pocket: limite de consultas de cobertura por parceiro por dia + "viáveis que não viraram venda" (Ricardo, 05/12/2026:
-- "Precisamos agora limitar o número de consultas por dia por vendedor, para evitar que usem para outros fins. E se possível,
-- registrar os que deram viável e não seguiram com a venda").
--
-- O que muda:
--   1. config_parceiros.consultas_por_dia (padrão 20, editável em Configurações › Parceiros): endereços DIFERENTES que o parceiro
--      pode consultar no "Ver se tem Nio" por dia (dia de Brasília). Repetir um endereço já consultado hoje não gasta.
--   2. parceiro_viab_cota(parceiro, cep, número): quantas usou, o limite e se pode — a edge function parceiro-viabilidade pergunta ANTES
--      de ir ao DFV (passou do limite = nem chama o DFV). parceiro_viab_registrar confere de novo (defesa no banco).
--   3. parceiro_viab_resumo(parceiro, dias): para a gaveta do parceiro (admin e backoffice) — consultas, verdes, amarelos, vermelhos,
--      quantos endereços viraram venda e a LISTA dos viáveis (verde) que não viraram venda do parceiro. "Virou venda" = venda do
--      Pocket deste parceiro no mesmo CEP e número, enviada a partir da consulta (até 30 dias depois). Nada é gravado: a consulta já
--      está em parceiro_viab_consultas (0499); o resumo é uma leitura.
-- O limite não impede enviar venda: sem consulta, o envio continua amarelo (0499) e o DFV não é revelado.
-- Cinco regras (regra 20): (1) nenhuma situação nova; (2) nada parado — o limite zera na virada do dia; (3) a consulta continua gravada
-- só pela edge function; (4) fonte: parceiro_viab_consultas e vendas; (5) cenário X222. Regra 15: o limite em config_parceiros.
-- Desempenho: uma contagem pelo índice (parceiro_ref, cep, numero, criado_em) por consulta; o resumo lê ≤ 30 dias de um parceiro.

begin;

alter table public.config_parceiros
  add column if not exists consultas_por_dia int not null default 20 check (consultas_por_dia > 0);
comment on column public.config_parceiros.consultas_por_dia is
  '0500 — endereços diferentes que cada parceiro pode consultar por dia no "Ver se tem Nio" do Pocket (repetir o mesmo endereço não gasta)';

create index if not exists parceiro_viab_consultas_dia on public.parceiro_viab_consultas (parceiro_ref, criado_em desc);

-- quantas consultas (endereços diferentes) o parceiro já fez hoje e se este endereço ainda cabe
create or replace function public.parceiro_viab_cota(p_parceiro uuid, p_cep text, p_numero text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  ini   timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  lim   int := coalesce((select consultas_por_dia from public.config_parceiros limit 1), 20);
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
   where c.parceiro_ref = p_parceiro and c.criado_em >= ini;
  return jsonb_build_object('usadas', usadas, 'limite', lim, 'repete', repete, 'pode', repete or usadas < lim);
end $$;
revoke execute on function public.parceiro_viab_cota(uuid, text, text) from public, anon, authenticated;
grant execute on function public.parceiro_viab_cota(uuid, text, text) to service_role;

-- registrar confere a cota (o resto é o da 0499)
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
  v_cota jsonb;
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
  v_cota := public.parceiro_viab_cota(p_parceiro, cep_n, num_n);   -- 0500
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
  insert into public.parceiro_viab_consultas (parceiro_ref, cep, numero, complemento, dfv, geo, mancha, veredito, motivo)
  values (p_parceiro, cep_n, num_n, nullif(btrim(coalesce(p_complemento, '')), ''), p_dfv, p_geo, v_m, v_r ->> 'veredito', v_r ->> 'motivo')
  returning id into v_id;
  return v_r || jsonb_build_object('consulta_id', v_id,
    'cota', jsonb_build_object('usadas', (v_cota ->> 'usadas')::int + case when (v_cota ->> 'repete')::boolean then 0 else 1 end,
                               'limite', (v_cota ->> 'limite')::int));
end $$;
revoke execute on function public.parceiro_viab_registrar(uuid, text, text, text, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.parceiro_viab_registrar(uuid, text, text, text, jsonb, jsonb) to service_role;

-- resumo para a gaveta do parceiro: o que consultou e os viáveis que não viraram venda
create or replace function public.parceiro_viab_resumo(p_parceiro uuid, p_dias int default 30)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  d   int := least(greatest(coalesce(p_dias, 30), 1), 90);
  ini timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  r   jsonb;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice.' using errcode = '42501';
  end if;
  with ult as (   -- a última consulta de cada endereço no período
    select distinct on (c.cep, lower(c.numero)) c.*
      from public.parceiro_viab_consultas c
     where c.parceiro_ref = p_parceiro and c.criado_em >= now() - make_interval(days => d)
     order by c.cep, lower(c.numero), c.criado_em desc
  ), x as (
    select u.*, exists (select 1 from public.vendas v
                         where v.parceiro_id = p_parceiro and v.origem = 'parceiro_pap'
                           and regexp_replace(coalesce(v.cep, ''), '\D', '', 'g') = u.cep
                           and lower(btrim(coalesce(v.numero, ''))) = lower(u.numero)
                           and v.criado_em >= (select min(c2.criado_em) from public.parceiro_viab_consultas c2
                                                where c2.parceiro_ref = p_parceiro and c2.cep = u.cep and lower(c2.numero) = lower(u.numero)
                                                  and c2.criado_em >= now() - make_interval(days => d)) - interval '1 hour'
                           and v.criado_em <= u.criado_em + interval '30 days') as virou_venda
      from ult u
  )
  select jsonb_build_object(
    'dias', d,
    'limite_dia', coalesce((select consultas_por_dia from public.config_parceiros limit 1), 20),
    'hoje', (select count(distinct (c.cep, lower(c.numero))) from public.parceiro_viab_consultas c where c.parceiro_ref = p_parceiro and c.criado_em >= ini),
    'consultas', (select count(*) from public.parceiro_viab_consultas c where c.parceiro_ref = p_parceiro and c.criado_em >= now() - make_interval(days => d)),
    'enderecos', (select count(*) from x),
    'verdes', (select count(*) from x where veredito = 'verde'),
    'amarelos', (select count(*) from x where veredito = 'amarelo'),
    'vermelhos', (select count(*) from x where veredito = 'vermelho'),
    'viraram_venda', (select count(*) from x where virou_venda),
    'viaveis_sem_venda', (select count(*) from x where veredito = 'verde' and not virou_venda),
    'lista', coalesce((select jsonb_agg(jsonb_build_object('em', criado_em, 'cep', cep, 'numero', numero, 'complemento', complemento,
                                                           'logradouro', dfv ->> 'logradouro', 'bairro', dfv ->> 'bairro')
                                        order by criado_em desc)
                         from (select * from x where veredito = 'verde' and not virou_venda order by criado_em desc limit 50) s), '[]'::jsonb))
    into r;
  return r;
end $$;
revoke execute on function public.parceiro_viab_resumo(uuid, int) from public, anon;
grant execute on function public.parceiro_viab_resumo(uuid, int) to authenticated;

commit;
