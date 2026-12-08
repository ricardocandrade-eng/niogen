-- NIOGEN | 0509_ativar_aviso_so_o_que_da_para_ativar.sql | 07/12/2026 — Claude Code / Fable 5.2
-- Ricardo, 07/12: "Alinha o aviso 'N para ativar' também".
-- A 0508 fez a lista da extensão trazer só o que dá para ativar; o aviso "⚡ N para ativar" (0477: pílula em toda tela e push ao
-- celular) seguia com a regra antiga — toda venda Qualificada, com os nove dados e sem nº de pedido. Contava, amarelava e
-- avermelhava a venda sem viabilidade (L-1016), a de crédito negado e a que já foi ao portal e só espera a biometria do
-- cliente (L-1133, "pronta" desde 07/12 10h).
-- Agora a regra do aviso é a mesma do grupo "ativar" da extensão:
--   1. _venda_pronta_portal(venda) deixa de valer para: viabilidade negativa · crédito negado · biometria enviada e não validada
--      (sem dispensa). Biometria validada → a venda volta a estar pronta, com a hora de agora (falta fechar o pedido).
--   2. _ativar_fila() também deixa fora a venda com pendência aberta que depende do cliente.
--   3. O carimbo pronta_portal_em das vendas que deixaram de estar prontas é zerado agora (senão a hora velha voltaria, já
--      vermelha, quando a biometria fosse validada).
-- Regra 20: (1) etapa, status, destino, vez e prazo não mudam — muda quem o aviso conta; (2) ninguém parado em silêncio: quem
-- sai do aviso segue na Live 2.0 e na ficha com a sua vez e o seu prazo (biometria: lembretes da 0462; pendência: revisar_em;
-- crédito negado: pendência "outro CPF" ou saída); (3) nenhuma gravação de estado — pronta_portal_em é carimbo derivado;
-- (4) mesma fonte da 0508 (vendas e venda_pendencias); (5) sem estado, tabela nem número novo — X231 confere.
-- Regra 19: _ativar_fila ganha um "not exists" por venda pronta (hoje 1 a 4 vendas) — sem impacto medido.

begin;

create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text, p_vezes int default 1)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> p_vezes then
    raise exception '0509: % mudou — o trecho "%" não foi achado % vez(es)', p_fn, left(p_velho, 80), p_vezes;
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0509: o remendo não entrou em %', p_fn; end if;
end $r$;

-- ─────────── 1. o que é "pronta para o portal" ───────────
create or replace function public._venda_pronta_portal(v public.vendas)
returns boolean language sql immutable set search_path = public as $$
  select v.status = '0_qualificado'
     and coalesce(btrim(v.nio_pedido), '') = ''
     and coalesce(btrim(v.cep), '') <> ''
     and coalesce(btrim(v.numero), '') <> ''
     and coalesce(btrim(v.ponto_referencia), '') <> ''
     and coalesce(btrim(v.cliente_cpf_cnpj), '') <> ''
     and coalesce(btrim(v.cliente_whatsapp), '') <> ''
     and coalesce(btrim(v.cliente_email), '') <> ''
     and v.plano_id is not null
     and v.forma_pagamento is not null
     and coalesce(btrim(v.instalacao_preferencia), '') <> ''
     -- 0509: a mesma regra do grupo "ativar" da extensão (0508)
     and coalesce(v.nio_viab_resultado, '') not in ('sem_viabilidade', 'indisponivel')
     and coalesce(v.credito_resultado, '') <> 'negado'
     and not ((coalesce(v.biometria_status, 'nao_enviada') = 'pendente'
               or (v.biometria_link_enviado_em is not null and coalesce(v.biometria_status, 'nao_enviada') = 'nao_enviada'))
              and v.biometria_dispensada_em is null)
$$;
revoke all on function public._venda_pronta_portal(public.vendas) from public, anon, authenticated;

-- ─────────── 2. a fila do aviso: fora a pendência que depende do cliente ───────────
select pg_temp._remendar('public._ativar_fila()'::regprocedure, '0509',
  'and public._venda_pronta_portal(v)',
  'and public._venda_pronta_portal(v)
       and not exists (select 1 from public.venda_pendencias pd   -- 0509
                        where pd.venda_id = v.id and pd.encerrada_em is null and pd.quem_destrava = ''cliente'')');

-- ─────────── 3. zera a hora velha de quem deixou de estar pronta ───────────
update public.vendas v set pronta_portal_em = null
 where v.pronta_portal_em is not null and v.status = '0_qualificado' and not public._venda_pronta_portal(v);

commit;
