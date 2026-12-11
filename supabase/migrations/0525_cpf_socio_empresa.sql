-- NIOGEN | supabase/migrations/0525_cpf_socio_empresa.sql | 11/12/2026 — Claude Code
-- Pedido do Ricardo (11/12): "Planos para empresas, não precisam de biometria, mas precisa do CPF do sócio" · "Pode criar o campo
-- CPF do sócio no Pocket". No portal da Nio, venda com CNPJ pede, na mesma Etapa 3, o CPF do sócio (botão "CPF" ao lado do CNPJ).
--   1. vendas.cliente_cpf_socio: o CPF (11 números) do sócio que responde pela empresa, quando a venda é MEI ou Empresa. Até aqui
--      ele ia como texto na observação do Pocket ou no post-it da Nova venda; a coluna própria deixa a ficha mostrar e, depois
--      (P203), a extensão digitar no portal.
--   2. parceiro_enviar_venda (remendo por texto, o resto igual à produção — versão da 0511): MEI/Empresa exige CPF do sócio válido;
--      Pessoa ignora o campo. Grava p ->> 'cliente_cpf_socio'.
-- O "empresa não precisa de biometria" NÃO entra aqui: muda regra do contrato (regras 1 e 12) e espera a decisão do Ricardo (P203).
-- Regra 20: (1) nenhuma etapa, status, vez ou prazo novo — a venda nasce como antes; (2) nenhum estado novo; (3) não muda estado:
-- só um dado do cadastro, pela mesma porta (parceiro_enviar_venda); (4) fonte única: o CPF do sócio é dado do cadastro do NIOGEN,
-- que vai ao portal da Nio; (5) sem número novo para conferir: a regra é uma validação na porta, provada pelo cenário X247.
-- Regra 15: sem tabela nova (coluna em vendas, que já tem parceiro_id). Desempenho: uma coluna nula e um teste a mais no envio;
-- nenhuma view, função de tela ou consulta nova.
begin;

alter table public.vendas add column if not exists cliente_cpf_socio text;
alter table public.vendas drop constraint if exists vendas_cliente_cpf_socio_chk;
alter table public.vendas add constraint vendas_cliente_cpf_socio_chk check (cliente_cpf_socio is null or cliente_cpf_socio ~ '^[0-9]{11}$');
comment on column public.vendas.cliente_cpf_socio is
  '0525 (Ricardo 11/12): CPF do sócio da empresa (venda MEI/Empresa). O portal da Nio pede junto com o CNPJ na Etapa 3.';

do $p$
declare
  d text := pg_get_functiondef('public.parceiro_enviar_venda(jsonb)'::regprocedure);
  -- (a) a variável
  v_velho text := $t$  seg    text := coalesce(nullif(p ->> 'segmento', ''), 'PF');$t$;
  v_novo  text := $t$  seg    text := coalesce(nullif(p ->> 'segmento', ''), 'PF');
  socio  text := regexp_replace(coalesce(p ->> 'cliente_cpf_socio', ''), '\D', '', 'g');   -- 0525$t$;
  -- (b) a validação, logo depois da do CNPJ
  c_velho text := $t$    raise exception 'Para empresa, escreva o CNPJ.' using errcode = 'P0001';
  end if;$t$;
  c_novo  text := $t$    raise exception 'Para empresa, escreva o CNPJ.' using errcode = 'P0001';
  end if;
  -- 0525: empresa (MEI ou Empresa) leva o CPF do sócio — o portal da Nio pede junto com o CNPJ. Pessoa não usa o campo.
  if seg in ('MEI', 'NMEI') and not (length(socio) = 11 and public.mari_cpf_valido(socio)) then
    raise exception 'Escreva o CPF do sócio da empresa. Confira os números.' using errcode = 'P0001';
  end if;
  if seg = 'PF' then socio := ''; end if;$t$;
  -- (c) a coluna e o valor no insert
  i_velho text := 'dfv_viabilidade, dfv_origem, dfv_classificacao, ponto_referencia)';
  i_novo  text := 'dfv_viabilidade, dfv_origem, dfv_classificacao, ponto_referencia, cliente_cpf_socio)';
  r_velho text := $t$left(nullif(btrim(coalesce(p ->> 'ponto_referencia', '')), ''), 200))$t$;
  r_novo  text := $t$left(nullif(btrim(coalesce(p ->> 'ponto_referencia', '')), ''), 200), nullif(socio, ''))$t$;
  conta int;
begin
  d := replace(d, E'\r\n', E'\n');   -- corpo gravado com CRLF não quebra os trechos de várias linhas (só muda o fim de linha)
  if position('cliente_cpf_socio' in d) > 0 then raise exception '0525: parceiro_enviar_venda já tem cliente_cpf_socio'; end if;
  for conta in select (length(d) - length(replace(d, x, ''))) / length(x) from unnest(array[v_velho, c_velho, i_velho, r_velho]) x loop
    if conta <> 1 then raise exception '0525: parceiro_enviar_venda mudou (um dos trechos não aparece exatamente 1 vez)'; end if;
  end loop;
  d := replace(replace(replace(replace(d, v_velho, v_novo), c_velho, c_novo), i_velho, i_novo), r_velho, r_novo);
  execute d;
end;
$p$;

commit;
