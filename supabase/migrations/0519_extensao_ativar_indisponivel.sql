-- NIOGEN | supabase/migrations/0519_extensao_ativar_indisponivel.sql | 10/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 10/12 (depois da 0518): "Corrige também a lista da extensão e o aviso para ativar".
-- O que havia: a lista da extensão (portal_prontas, 0508) e o aviso "⚡ N para ativar" (_venda_pronta_portal, 0509) tiravam a
-- venda com viabilidade 'indisponivel' junto com a 'sem_viabilidade'. Mas 'indisponivel' é "o portal não decidiu" (0473: unidade
-- a confirmar, rua divergente, erro) — é justamente a venda que o time ativa no portal escolhendo a unidade (L-1305, "Loja 1").
-- Ela sumia da lista e do aviso, e o parceiro ainda lia "Sem viabilidade" (consertado na 0518).
-- Agora: só a viabilidade NEGATIVA ('sem_viabilidade') tira a venda da lista e do aviso. Remendo de uma linha em cada função;
-- o resto não muda (crédito negado e biometria esperando o cliente continuam fora / em "aguardando").
-- Venda já pronta e com 'indisponivel' sem carimbo ganha pronta_portal_em = agora (senão o aviso contaria desde a criação, já
-- vermelho). Hoje (10/12 14h) não há nenhuma.
-- Regra 20: (1) etapa, status, destino, vez e prazo não mudam — muda quem a lista e o aviso mostram; (2) ninguém parado: a venda
-- indisponível passa a ser vista onde o time ativa; (3) pronta_portal_em é carimbo derivado; (4) mesma fonte
-- (vendas.nio_viab_resultado); (5) sem estado novo — X241 confere. Regra 19: mesma consulta, sem impacto.

begin;
set local lock_timeout = '8s';

do $p$
declare fn regprocedure; d text;
        velho text := $v$coalesce(v.nio_viab_resultado, '') not in ('sem_viabilidade', 'indisponivel')$v$;
        novo  text := $v$coalesce(v.nio_viab_resultado, '') <> 'sem_viabilidade' /* 0519 */$v$;
begin
  foreach fn in array array['public.portal_prontas()'::regprocedure, 'public._venda_pronta_portal(public.vendas)'::regprocedure] loop
    d := pg_get_functiondef(fn);
    continue when position('/* 0519 */' in d) > 0;   -- já aplicado
    if (length(d) - length(replace(d, velho, ''))) / length(velho) <> 1 then
      raise exception '0519: % mudou — o trecho não foi achado 1 vez', fn;
    end if;
    execute replace(d, velho, novo);
    if position('/* 0519 */' in pg_get_functiondef(fn)) = 0 then raise exception '0519: o remendo não entrou em %', fn; end if;
  end loop;
end $p$;

update public.vendas v set pronta_portal_em = now()
 where v.status = '0_qualificado' and v.pronta_portal_em is null and v.nio_viab_resultado = 'indisponivel'
   and public._venda_pronta_portal(v);

commit;
