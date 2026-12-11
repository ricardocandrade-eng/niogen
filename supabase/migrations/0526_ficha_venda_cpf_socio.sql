-- NIOGEN | supabase/migrations/0526_ficha_venda_cpf_socio.sql | 11/12/2026 — Claude Code
-- Pedido do Ricardo (11/12): CPF do sócio no Editar da ficha ("Sim, na ficha").
-- A ficha lê a venda pela ficha_venda (0283), que só devolve as colunas da lista extra_cols. A 0525 criou vendas.cliente_cpf_socio e
-- não a pôs nessa lista: o número era gravado, mas a ficha não o recebia. Aqui entra a coluna na lista (remendo por texto; o resto
-- igual à função que está no ar).
-- Regra 20: só leitura de um dado de cadastro; nenhuma etapa, status, vez ou prazo; nada novo a conferir (cenário X248).
-- Quem vê: o mesmo de antes (a função lê vendas com as permissões que já tinha). Desempenho: uma coluna a mais na mesma leitura.
begin;

do $p$
declare
  d text := replace(pg_get_functiondef('public.ficha_venda(uuid)'::regprocedure), E'\r\n', E'\n');
  velho text := $t$'credito_origem'];$t$;
  novo  text := $t$'credito_origem', 'cliente_cpf_socio'];$t$;
begin
  if position('cliente_cpf_socio' in d) > 0 then raise exception '0526: ficha_venda já devolve cliente_cpf_socio'; end if;
  if (length(d) - length(replace(d, velho, ''))) / length(velho) <> 1 then
    raise exception '0526: ficha_venda mudou (esperava 1 fim da lista extra_cols)';
  end if;
  execute replace(d, velho, novo);
end;
$p$;

commit;
