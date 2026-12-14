-- NIOGEN | supabase/migrations/0531_live2_form_le_pedidos_a_nio.sql | 13/12/2026 — Claude Code
-- Ricardo, 11/12 (P205): "Sim, preparar" — a linha "Aguardando retorno do form" da Live 2.0 segue a lista Pedidos à Nio.
-- Achado: a linha lia a ESPERA da conversa, que termina quando o cliente escreve ou quando a data passa. Nos dois casos o lembrete
-- sumia sem a Nio responder. E, sem a espera, voltava a linha "Conferir o endereço" pedindo uma liberação que já foi pedida.
-- Agora:
--   1. live2_fila, ramo (9): lê nio_pedidos em aberto (conversa ou venda). A linha fica até a resposta, o viável do portal ou a
--      Saída; com a data de conferir vencida, mostra "venceu". Os botões, a urgência e o "Já conferi ✓" (4 h) não mudam.
--      A pendência "confirmar viabilidade" que não é formulário (célula semi bloqueada) segue na Live como hoje.
--   2. live_conferir, item (u) da 0522: com pedido em aberto, "Conferir o endereço" não aparece.
-- Regra 20: (1) etapa, status, vez e prazo do lead não mudam; (2) o pedido vencido passa a ter quem olhe; (3) só leitura; (4) fonte
-- única: nio_pedidos; (5) sem número novo. Regra 19: tabela pequena, só os abertos. Cenário: X253.
begin;
set local lock_timeout = '8s';

do $m$
declare
  d     text;
  a_ini constant text := $t$    -- (9) 0464: formulário de viabilidade enviado à Nio (CEP e número) — conferir a resposta enquanto espera$t$;
  a_fim constant text := $t$    select vp.venda_id::text, null::uuid, vp.venda_id, 'nio', 'form', 'venda', vp.id::text, null::text,$t$;
  a_vp  constant text := $t$       and vp.motivo = 'viabilidade_confirmar' and vp.encerrada_em is null
       and vv0.status <> 'saida'$t$;
  a_u   constant text := $t$       and (c.espera_ate is null or c.espera_ate <= now())
       and c.rua_conferir_em is null and c.unidade_conferir_em is null   -- já têm a linha própria (0202 e 0233)$t$;
  novo  constant text := $t$    -- (9) 0531 (era 0464): formulário enviado à Nio, pela lista Pedidos à Nio — fica até a resposta, mesmo se o cliente escrever
    select coalesce(coalesce(np.venda_id, c.venda_id)::text, 'c:' || c.id::text), c.id, coalesce(np.venda_id, c.venda_id),
           'nio', 'form', case when coalesce(np.venda_id, c.venda_id) is null then 'conversa' else 'venda' end, null::text, null::text,
           format('📝 Aguardando retorno do form (%s) · enviado %s · conferir a resposta da Nio',
                  case np.tipo when 'mancha' then 'dentro da mancha da Nio' when 'unidade' then 'cadastro da unidade'
                               when 'endereco' then 'cadastro do endereço' else 'liberação da fachada, 200 m' end,
                  to_char(np.enviado_em at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI')),
           np.enviado_em, (np.conferir_em + 1)::timestamp at time zone 'America/Sao_Paulo', 2,
           jsonb_build_object('url', public._url_resposta_form(v_lk, np.cep, np.numero) /* 0465 */, 'baixa_h', coalesce((v_fm ->> 'baixa_horas')::int, 4)), 6
      from public.nio_pedidos np
      left join public.mari_conversas c on c.id = np.conversa_id
      left join public.vendas nv on nv.id = coalesce(np.venda_id, c.venda_id)
     where coalesce((v_fm ->> 'ligado')::boolean, true)
       and np.resposta is null
       and coalesce(c.funil_destino, 'em_andamento') = 'em_andamento'
       and not coalesce(c.nao_contatar, false)
       and coalesce(nv.status, '') <> 'saida'
    union all
$t$;
  i int;
  j int;
begin
  -- 1. live2_fila
  d := replace(pg_get_functiondef('public.live2_fila()'::regprocedure), E'\r\n', E'\n');
  if position('(9) 0531' in d) = 0 then
    if (length(d) - length(replace(d, a_ini, ''))) / length(a_ini) <> 1 or (length(d) - length(replace(d, a_fim, ''))) / length(a_fim) <> 1
       or (length(d) - length(replace(d, a_vp, ''))) / length(a_vp) <> 1 then
      raise exception '0531: live2_fila mudou — uma das âncoras do ramo (9) não foi achada uma vez só';
    end if;
    i := position(a_ini in d);
    j := position(a_fim in d);
    if j <= i or j - i > 2500 then raise exception '0531: live2_fila mudou — o ramo (9) não está onde se esperava'; end if;
    d := left(d, i - 1) || novo || substr(d, j);
    d := replace(d, a_vp, a_vp || E'\n       and not exists (select 1 from public.nio_pedidos np where np.resposta is null and np.venda_id = vp.venda_id)   -- 0531: já está acima');
    execute d;
  end if;

  -- 2. live_conferir
  d := replace(pg_get_functiondef('public.live_conferir()'::regprocedure), E'\r\n', E'\n');
  if position('0531' in d) = 0 then
    if (length(d) - length(replace(d, a_u, ''))) / length(a_u) <> 1 then
      raise exception '0531: live_conferir mudou — a condição de espera do item (u) não foi achada uma vez só';
    end if;
    d := replace(d, a_u, a_u || E'\n       and not exists (select 1 from public.nio_pedidos np where np.resposta is null and (np.conversa_id = c.id or np.venda_id = c.venda_id))   -- 0531: o formulário já foi');
    execute d;
  end if;

  if position('(9) 0531' in pg_get_functiondef('public.live2_fila()'::regprocedure)) = 0
     or position('0531' in pg_get_functiondef('public.live_conferir()'::regprocedure)) = 0 then
    raise exception '0531: uma das duas funções não recebeu a mudança';
  end if;
end $m$;

commit;
