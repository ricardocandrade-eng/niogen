-- NIOGEN | supabase/migrations/0518_pocket_indisponivel_nao_e_sem_viabilidade.sql | 10/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 10/12 (print do Pocket, L-1305): "quando o parceiro pap envia a venda pelo pocket e ele consulta o status, antes que eu
-- tenha ativado a venda, ela aparece como 'sem viabilidade' pra ele. A venda apenas não foi instalada."
-- Achado (produção): a L-1305 nasceu às 12h35 com DFV viável. Às 12h36 o robô do portal (0473) leu "viável", mas o endereço tem
-- unidades ("Loja 1") e o portal pediu o complemento → o robô gravou nio_viab_resultado = 'indisponivel' ("o portal não decidiu:
-- o time confere"). A 0508/0512 lê 'indisponivel' como "Sem viabilidade" — o parceiro viu "Sem viabilidade" numa venda viável,
-- que o Ricardo ativou às 13h31.
-- Agora: no Pocket, só a viabilidade NEGATIVA do portal ('sem_viabilidade') vira "Sem viabilidade". 'indisponivel' segue o
-- caminho normal ("Enviada" / "Estamos ligando" / "Aprovado…"). Na saída sem motivo, 'indisponivel' vira "Cancelada".
-- Remendo das duas linhas de parceiro_minhas_vendas (0512); o resto da função não muda. A lista da extensão e o aviso "para ativar"
-- (0508/0509) não mudam nesta migration.
-- Regra 20: (1)–(3) só leitura, nenhum estado; (4) mesma fonte (vendas.nio_viab_resultado); (5) sem número novo — X240 confere.
-- Regra 19: a mesma consulta, sem impacto.

begin;
set local lock_timeout = '8s';

do $p$
declare d text := pg_get_functiondef('public.parceiro_minhas_vendas()'::regprocedure);
        velho text := $v$nio_viab_resultado in ('sem_viabilidade', 'indisponivel')$v$;
        novo  text := $v$nio_viab_resultado = 'sem_viabilidade' /* 0518 */$v$;
begin
  if position('/* 0518 */' in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, velho, ''))) / length(velho) <> 2 then
    raise exception '0518: parceiro_minhas_vendas mudou — o trecho não foi achado 2 vezes';
  end if;
  execute replace(d, velho, novo);
  if position('/* 0518 */' in pg_get_functiondef('public.parceiro_minhas_vendas()'::regprocedure)) = 0 then
    raise exception '0518: o remendo não entrou';
  end if;
end $p$;

commit;
