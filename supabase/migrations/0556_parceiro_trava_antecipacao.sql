-- NIOGEN | supabase/migrations/0556_parceiro_trava_antecipacao.sql | 16/12/2026 — Claude Code (Opus 5.5)
-- Pedido de 16/12: pagamento de parceiro só do que foi liberado pelo extrato, salvo antecipação confirmada; e comprovante não se repete.
-- O que muda:
--   1. parceiro_pagamentos ganha antecipado_motivo.
--   2. Trava no gatilho parceiro_pagamentos_antes: lançamento ligado a uma venda só vira "pago" se a situação em v_parceiro_extrato
--      for "liberado" ou se houver motivo de antecipação. Lançamento sem venda (ajuda de custo) fica fora: não vem no extrato.
--   3. parceiro_pagar ganha p_antecipar_motivo, diz quais vendas estão fora e grava o evento parceiro_antecipado na venda.
--   4. parceiro_comprovante_repetido(caminho): pagamentos já feitos com o mesmo arquivo (mesmo caminho ou mesmo conteúdo).
--      parceiro_pagar recusa comprovante repetido.
--   5. A sessão de usuário deixa de gravar direto em parceiro_pagamentos: só pelas funções do banco (todas security definer).
-- Regra 20: (1) etapa, vez e prazo do lead não mudam; (2) o lançamento não pago segue com a data limite e os alertas de antes;
-- (3) só por função, com motivo e autor; (4) "veio no extrato" continua na v_parceiro_extrato; (5) sem item novo na conferência:
-- o banco não deixa nascer pagamento fora da regra, e a antecipada que não vier no extrato já aparece como falta na Conciliação.
-- Regra 15: nada fixo. Regra 19: uma leitura da view por lançamento, só no clique de pagar.
-- Cenário: X275 (e X254, X269 ajustados).
begin;
set local lock_timeout = '8s';

alter table public.parceiro_pagamentos add column if not exists antecipado_motivo text;
comment on column public.parceiro_pagamentos.antecipado_motivo is
  '0556: por que foi pago sem estar liberado pelo extrato da Nio. Vazio = pago depois de liberado, sem venda, ou anterior à 0556.';

-- ───────────────────────── 1. a trava ─────────────────────────
create or replace function public.parceiro_pagamentos_antes()
returns trigger language plpgsql set search_path = public as $$
declare
  p public.parceiros%rowtype;
begin
  if tg_op = 'DELETE' then
    if old.status = 'pago' then
      raise exception 'Pagamento já feito não se apaga.' using errcode = 'P0001';
    end if;
    return old;
  end if;

  select * into p from public.parceiros where id = new.parceiro_id;

  if tg_op = 'INSERT' then
    if new.status <> 'previsto' then
      raise exception 'Pagamento nasce "previsto".' using errcode = 'P0001';
    end if;
    new.pix_chave_snapshot := coalesce(new.pix_chave_snapshot, p.pix_chave);
    return new;
  end if;

  if old.status = 'pago' then
    raise exception 'Pagamento já feito não se altera.' using errcode = 'P0001';
  end if;
  if new.status = 'pago' then
    if p.pix_titular_conferido_em is null then
      raise exception 'Pagamento barrado: o titular da chave Pix do parceiro ainda não foi conferido (mesmo CPF).' using errcode = 'P0001';
    end if;
    -- 0556: venda só é paga liberada pelo extrato, ou antecipada com motivo
    new.antecipado_motivo := nullif(btrim(new.antecipado_motivo), '');
    if new.venda_id is null
       or exists (select 1 from public.v_parceiro_extrato e where e.pagamento_id = new.id and e.situacao = 'liberado') then
      new.antecipado_motivo := null;
    elsif new.antecipado_motivo is null then
      raise exception 'Pagamento barrado: a venda não está liberada pelo extrato da Nio. Para pagar antes, confirme a antecipação e escreva o motivo.' using errcode = 'P0001';
    end if;
    new.pago_em            := coalesce(new.pago_em, now());
    new.pago_por           := coalesce(auth.uid(), new.pago_por);
    new.pix_chave_snapshot := p.pix_chave;
  end if;
  return new;
end;
$$;

-- ───────────────────────── 2. comprovante repetido ─────────────────────────
create or replace function public.parceiro_comprovante_repetido(p_comprovante text)
returns setof bigint language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'Só o admin confere comprovante de parceiro.' using errcode = '42501';
  end if;
  return query select g.id from public.parceiro_pagamentos g where g.status = 'pago' and g.comprovante_path = p_comprovante;
  -- mesmo conteúdo com outro nome: a etiqueta (eTag) que o armazenamento calcula do arquivo, junto com o tamanho
  if to_regclass('storage.objects') is not null then
    return query execute $q$
      select g.id
        from storage.objects n
        join storage.objects o on o.bucket_id = n.bucket_id and o.name <> n.name
                              and o.metadata ->> 'eTag' = n.metadata ->> 'eTag' and o.metadata ->> 'size' = n.metadata ->> 'size'
        join public.parceiro_pagamentos g on g.comprovante_path = o.name and g.status = 'pago'
       where n.bucket_id = 'comprovantes_parceiros' and n.name = $1$q$ using p_comprovante;
  end if;
end;
$$;
comment on function public.parceiro_comprovante_repetido(text) is
  '0556: pagamentos de parceiro já feitos com este comprovante (mesmo caminho ou mesmo conteúdo). Só admin; só lê.';
revoke execute on function public.parceiro_comprovante_repetido(text) from public, anon;
grant execute on function public.parceiro_comprovante_repetido(text) to authenticated;

-- ───────────────────────── 3. marcar pago ─────────────────────────
drop function if exists public.parceiro_pagar(bigint[], text);
create or replace function public.parceiro_pagar(p_ids bigint[], p_comprovante text default null, p_antecipar_motivo text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  hoje   date := (now() at time zone 'America/Sao_Paulo')::date;
  motivo text := nullif(btrim(p_antecipar_motivo), '');
  ids    bigint[];
  fora   bigint[];
  quais  text;
  n      int;
  n_prev int;
  n_parc int;
  quem   uuid;
  total  numeric;
  antes  int;
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'Só o admin marca pagamento de parceiro.' using errcode = '42501';
  end if;
  select array_agg(distinct x) into ids from unnest(p_ids) x where x is not null;
  if coalesce(cardinality(ids), 0) = 0 then
    raise exception 'Escolha ao menos um lançamento para pagar.' using errcode = 'P0001';
  end if;
  perform 1 from public.parceiro_pagamentos where id = any(ids) order by id for update;
  select count(*), count(*) filter (where status = 'previsto'), count(distinct parceiro_id), (array_agg(parceiro_id))[1], sum(valor),
         count(*) filter (where vence_em is null or vence_em > hoje)
    into n, n_prev, n_parc, quem, total, antes
    from public.parceiro_pagamentos where id = any(ids);
  if n <> cardinality(ids) or n_prev <> n then
    raise exception 'Algum lançamento já foi pago ou cancelado. Atualize a tela.' using errcode = 'P0001';
  end if;
  if n_parc <> 1 then
    raise exception 'Pague um parceiro de cada vez (um Pix, um comprovante).' using errcode = 'P0001';
  end if;
  -- o abatimento da largada anda junto com a comissão da mesma venda: pagar só a comissão pagaria a mais
  if exists (select 1 from public.parceiro_pagamentos c
               join public.parceiro_pagamentos a on a.venda_id = c.venda_id and a.tipo = 'largada_abatimento' and a.status = 'previsto'
              where c.id = any(ids) and c.tipo = 'comissao' and a.id <> all(ids)) then
    raise exception 'Inclua o abatimento da largada da mesma venda.' using errcode = 'P0001';
  end if;
  if total > 0 and coalesce(btrim(p_comprovante), '') = '' then
    raise exception 'Anexe o comprovante do Pix antes de marcar como pago.' using errcode = 'P0001';
  end if;
  if coalesce(btrim(p_comprovante), '') <> '' and p_comprovante not like quem::text || '/%' then
    raise exception 'O comprovante não é deste parceiro.' using errcode = 'P0001';
  end if;

  -- 0556: o que não está liberado pelo extrato só com a antecipação confirmada (o gatilho barra de novo, por garantia)
  select array_agg(e.pagamento_id), string_agg(distinct coalesce('L-' || e.lead_numero::text, 'venda sem número'), ', ')
    into fora, quais
    from public.v_parceiro_extrato e
   where e.pagamento_id = any(ids) and e.situacao <> 'liberado';
  if fora is not null and motivo is null then
    raise exception 'Não liberada pelo extrato da Nio: %. Libere na Conciliação ou confirme a antecipação com o motivo.', quais using errcode = 'P0001';
  end if;
  if fora is not null and length(motivo) < 5 then
    raise exception 'Escreva o motivo da antecipação.' using errcode = 'P0001';
  end if;
  if coalesce(btrim(p_comprovante), '') <> '' and exists (select 1 from public.parceiro_comprovante_repetido(btrim(p_comprovante))) then
    raise exception 'Este comprovante já foi usado em outro pagamento. Confira se o Pix não é o mesmo.' using errcode = 'P0001';
  end if;

  if fora is not null then
    insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
    select e.venda_id, 'parceiro_antecipado',
           jsonb_build_object('parceiro_id', e.parceiro_id, 'valor', sum(e.valor), 'motivo', motivo, 'situacao', min(e.situacao)), auth.uid()
      from public.v_parceiro_extrato e where e.pagamento_id = any(fora)
     group by e.venda_id, e.parceiro_id;
  end if;

  -- o gatilho parceiro_pagamentos_antes confere o titular do Pix e a liberação, e carimba quem e quando
  update public.parceiro_pagamentos
     set status = 'pago',
         comprovante_path = nullif(btrim(p_comprovante), ''),
         antecipado_motivo = case when id = any(fora) then motivo end,
         competencia = case when vence_em is null and tipo <> 'premio_degrau' then date_trunc('month', hoje)::date else competencia end,
         vence_em = coalesce(vence_em, hoje)
   where id = any(ids);

  return jsonb_build_object('pagos', n, 'total', total, 'antes_da_data', antes, 'antecipados', coalesce(cardinality(fora), 0), 'parceiro_id', quem);
end;
$$;
comment on function public.parceiro_pagar(bigint[], text, text) is
  '0556: marca pago (um parceiro, um comprovante que não se repete). Venda não liberada pelo extrato exige o motivo da antecipação. Só admin.';
revoke execute on function public.parceiro_pagar(bigint[], text, text) from public, anon;
grant execute on function public.parceiro_pagar(bigint[], text, text) to authenticated;

-- ───────────────────────── 4. uma porta só ─────────────────────────
revoke insert, update, delete, truncate on public.parceiro_pagamentos from authenticated, anon;

notify pgrst, 'reload schema';
commit;
