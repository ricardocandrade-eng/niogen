-- NIOGEN | supabase/migrations/0553_nfse_cancelada.sql | 16/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 16/12: "a nota que emiti ontem já cancelei no site da receita. Preciso reemitir com o código certo".
-- Até aqui pedido com NF de produção não emitia outra nunca, nem com a nota cancelada na Receita.
--   1. nfse_emissoes ganha a situação 'cancelada' (com quando, motivo e quem registrou).
--   2. nfse_emissao_cancelar(id, motivo, cancelada_em) — a porta (admin ou serviço): registra o cancelamento que JÁ foi feito na
--      Receita (não cancela nada lá), recusa pedido já pago e tira a NF do pedido em nio_ciclo_nf, que volta a "NF a emitir".
--      nfse_emissao_pedir não muda: 'cancelada' não está na lista que barra, e o nº da DPS segue adiante (nunca repete).
--   3. Registra o cancelamento da NF nº 3 (DPS série 1 nº 2, pedido 4500166710), conferido na Sefin (evento 101101, 16/12 14h57).
-- Regra 20: (1) sem estado de lead · (2) pedido sem NF é cobrado pelo item "NF e pagamento do ciclo" da conferência · (3) só por
-- função, com motivo e autor · (4) o cancelamento vem da Receita; o NIOGEN registra · (5) itens nf do ciclo e nfse_emissao já cobrem.
begin;

alter table public.nfse_emissoes add column if not exists cancelada_em timestamptz;
alter table public.nfse_emissoes add column if not exists cancelada_motivo text;
alter table public.nfse_emissoes add column if not exists cancelada_por uuid;
alter table public.nfse_emissoes drop constraint if exists nfse_emissoes_situacao_check;
alter table public.nfse_emissoes add constraint nfse_emissoes_situacao_check
  check (situacao in ('pedida', 'emitida', 'enviada', 'erro_emissao', 'erro_email', 'cancelada'));

create or replace function public.nfse_emissao_cancelar(p_id uuid, p_motivo text, p_cancelada_em timestamptz default now())
returns void language plpgsql security definer set search_path = public as $$
declare e public.nfse_emissoes;
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' and auth.role() is distinct from 'service_role' then
    raise exception 'Só admin registra cancelamento de NF.' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_motivo, '')), '') is null then raise exception 'Informe o motivo do cancelamento.'; end if;
  select * into e from public.nfse_emissoes where id = p_id for update;
  if e.id is null then raise exception 'Emissão % não encontrada.', p_id; end if;
  if e.situacao not in ('emitida', 'enviada', 'erro_email') then
    raise exception 'Só nota emitida pode ser marcada como cancelada (esta está "%").', e.situacao;
  end if;
  if p_cancelada_em is null or p_cancelada_em > now() or p_cancelada_em < e.emitida_em then
    raise exception 'Data do cancelamento inválida.';
  end if;
  if e.ambiente = 'producao' and exists (select 1 from public.nio_ciclo_nf f where f.parceiro_id = e.parceiro_id
       and f.documento_compras = e.documento_compras and f.item = e.item and f.pago_em is not null) then
    raise exception 'Este pedido já tem pagamento registrado: a NF não muda mais.';
  end if;
  update public.nfse_emissoes set situacao = 'cancelada', cancelada_em = p_cancelada_em, cancelada_motivo = btrim(p_motivo),
         cancelada_por = auth.uid(), atualizada_em = now() where id = e.id;
  if e.ambiente = 'producao' then
    -- só solta a NF do pedido se ela ainda for ESTA nota
    update public.nio_ciclo_nf f set nf_numero = null, nf_emitida_em = null, nf_enviada_em = null,
           nf_registrada_por = auth.uid(), nf_registrada_em = now(),
           obs = format('NF nº %s cancelada na Receita: %s (chave %s)', e.n_nfse, btrim(p_motivo), coalesce(e.chave, '?'))
     where f.parceiro_id = e.parceiro_id and f.documento_compras = e.documento_compras and f.item = e.item and f.nf_numero = e.n_nfse;
  end if;
end;
$$;
revoke all on function public.nfse_emissao_cancelar(uuid, text, timestamptz) from public, anon;
grant execute on function public.nfse_emissao_cancelar(uuid, text, timestamptz) to authenticated, service_role;

-- a NF nº 3, já cancelada pelo Ricardo no site da Receita
do $m$
declare v uuid;
begin
  select id into v from public.nfse_emissoes where ambiente = 'producao' and situacao in ('emitida', 'enviada', 'erro_email')
    and chave = '31367022266608503000152000000000000326127258599134';
  if v is null then raise notice '0553: NF nº 3 não está aqui ou já está cancelada — nada a fazer'; return; end if;
  perform set_config('request.jwt.claims', '{"role": "service_role"}', true);
  perform set_config('request.jwt.claim.role', 'service_role', true);
  perform public.nfse_emissao_cancelar(v, 'código de tributação errado (10.01.01); reemitir com 10.09.01/002 — cancelada pelo Ricardo no site da Receita',
                                       '2026-12-16 14:57:52-03');
end $m$;

commit;
