-- NIOGEN | supabase/migrations/0563_parceiro_parte_na_instalacao.sql | 28/12/2026 — Claude Code (Opus 5.6)
-- Ricardo, 28/12: "Fiz um acordo de pagar uma parte da comissão ao parceiro quando instala e o restante quando a Nio paga."
-- Decisões dele no mesmo dia: vale para todos os parceiros · valor fixo de R$ 100 por venda · a 1ª parte é paga na sexta seguinte à
-- confirmação da instalação · só as instaladas daqui para a frente · se a Nio não pagar, a 1ª parte já paga fica com o parceiro.
-- O que muda:
--   1. config_parceiros.parte_instalacao_valor (R$ 100; vazio ou zero = desligado) e parte_instalacao_desde (1º dia de instalação que
--      entra; religar carimba o dia). Nada fixo no código (regra 15).
--   2. A comissão da venda nasce em dois lançamentos: 'comissao_instalacao' (a 1ª parte) e 'comissao' (o restante). Comissão menor ou
--      igual à 1ª parte sai inteira na 1ª. Venda que já tem comissão lançada nunca é dividida nem ganha parte a mais.
--   3. A 1ª parte tem data limite na sexta seguinte à confirmação e situação própria em v_parceiro_extrato: 'na_instalacao' = pode pagar
--      sem esperar o extrato e sem motivo de antecipação. Cancelada, inválida ou estornada na Nio antes de pagar: volta a exigir motivo.
--   4. O restante segue a regra de sempre: libera na Conciliação quando vem no extrato (0550) e antes disso só com motivo (0556).
--   5. O recálculo do calendário não mexe na data da 1ª parte.
--   6. Pocket: o parceiro vê as duas partes no extrato e em Minhas vendas; o resumo conta a venda uma vez.
-- Regra 20: (1) etapa, vez e prazo do lead não mudam; (2) a 1ª parte nasce com data limite e, vencida, entra no item
-- 'parceiro_pagamento' da conferência; (3) só por função, com autor; (4) instalação = a Nio, "veio no extrato" = o extrato;
-- (5) sem item novo: 'parceiro_sem_comissao', 'parceiro_pagamento' e 'parceiro_liberar' já cobrem os dois lançamentos.
-- Ouro 10: nenhum evento na porta. Regra 19: nenhuma view da Live; v_parceiro_extrato ganha um ramo no CASE.
-- Medir em 7 dias: 1ªs partes pagas até a data limite. Cenário: X282.
begin;
set local lock_timeout = '8s';

-- ───────────────────────── 1. configuração ─────────────────────────
alter table public.config_parceiros
  add column if not exists parte_instalacao_valor numeric(10, 2) check (parte_instalacao_valor >= 0),
  add column if not exists parte_instalacao_desde date;
comment on column public.config_parceiros.parte_instalacao_valor is
  '0563: R$ da comissão pagos na instalação confirmada; o restante sai quando a Nio paga. Vazio ou zero = comissão inteira quando a Nio paga.';
comment on column public.config_parceiros.parte_instalacao_desde is
  '0563: instalações a partir deste dia entram na regra. Carimbado pelo banco quando a regra é ligada.';

create or replace function public.config_parceiros_parte()
returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(new.parte_instalacao_valor, 0) > 0 and coalesce(old.parte_instalacao_valor, 0) = 0 then
    new.parte_instalacao_desde := (now() at time zone 'America/Sao_Paulo')::date;
  end if;
  return new;
end;
$$;
revoke execute on function public.config_parceiros_parte() from public, anon, authenticated;
drop trigger if exists config_parceiros_parte on public.config_parceiros;
create trigger config_parceiros_parte before update of parte_instalacao_valor on public.config_parceiros
  for each row execute function public.config_parceiros_parte();

update public.config_parceiros set parte_instalacao_valor = 100;
update public.config_parceiros set parte_instalacao_desde = '2026-12-28';   -- o dia do acordo, não o da publicação

-- ───────────────────────── 2. os dois lançamentos ─────────────────────────
alter table public.parceiro_pagamentos drop constraint parceiro_pagamentos_tipo_check;
alter table public.parceiro_pagamentos add constraint parceiro_pagamentos_tipo_check
  check (tipo in ('comissao', 'comissao_instalacao', 'incentivo_quinzenal', 'premio_degrau', 'bonus_boas_vindas', 'largada_abatimento'));

-- Lança a 1ª parte (se a regra vale para a venda) e devolve o que falta lançar como 'comissao'.
create or replace function public._parceiro_parte_instalacao(p_venda uuid, p_valor numeric)
returns numeric language plpgsql security definer set search_path = public as $$
declare
  cfg   public.config_parceiros%rowtype;
  v     public.vendas%rowtype;
  parte numeric;
  vence date;
begin
  if coalesce(p_valor, 0) <= 0 then return p_valor; end if;
  -- já dividida: o restante nasceu junto, não há mais nada a lançar
  if exists (select 1 from public.parceiro_pagamentos where venda_id = p_venda and tipo = 'comissao_instalacao') then return 0; end if;
  -- comissão já lançada inteira (antes da regra): fica como está
  if exists (select 1 from public.parceiro_pagamentos where venda_id = p_venda and tipo = 'comissao') then return p_valor; end if;
  select * into cfg from public.config_parceiros;
  select * into v from public.vendas where id = p_venda;
  if coalesce(cfg.parte_instalacao_valor, 0) <= 0 or cfg.parte_instalacao_desde is null
     or (v.instalado_em at time zone 'America/Sao_Paulo')::date < cfg.parte_instalacao_desde then
    return p_valor;
  end if;
  parte := least(cfg.parte_instalacao_valor, p_valor);
  vence := public.parceiro_sexta_de((now() at time zone 'America/Sao_Paulo')::date);
  insert into public.parceiro_pagamentos (parceiro_id, tipo, venda_id, competencia, valor, vence_em)
  values (v.parceiro_id, 'comissao_instalacao', v.id, date_trunc('month', vence)::date, parte, vence);
  return p_valor - parte;
end;
$$;
comment on function public._parceiro_parte_instalacao(uuid, numeric) is
  '0563: lança a 1ª parte da comissão (na instalação) e devolve o restante. Só parceiro_lancar_instalacao chama.';
revoke execute on function public._parceiro_parte_instalacao(uuid, numeric) from public, anon, authenticated;

-- O que o parceiro lê em Minhas vendas enquanto espera o restante.
create or replace function public._parceiro_parte_texto(p_venda uuid)
returns text language sql stable security definer set search_path = public as $$
  select '1ª parte: R$ ' || replace(to_char(g.valor, 'FM999990.00'), '.', ',')
         || case when g.status = 'pago' then ', paga em ' || to_char(g.pago_em at time zone 'America/Sao_Paulo', 'DD/MM')
                 else ' até ' || to_char(g.vence_em, 'DD/MM') end
         || case when exists (select 1 from public.parceiro_pagamentos c where c.venda_id = g.venda_id and c.tipo = 'comissao' and c.status = 'previsto')
                 then '. O restante sai quando a Nio pagar.' else '.' end
    from public.parceiro_pagamentos g
   where g.venda_id = p_venda and g.tipo = 'comissao_instalacao' and g.status <> 'cancelado'
$$;
revoke execute on function public._parceiro_parte_texto(uuid) from public, anon, authenticated;

-- ───────────────────────── 3. situação de cada lançamento × extrato ─────────────────────────
create or replace view public.v_parceiro_extrato with (security_invoker = true) as
with ext as (
  select c.venda_id,
         min(c.ciclo) filter (where c.tipo = 'extrato_comissao') as ciclo,   -- a quinzena em que a comissão veio
         sum(c.valor) as liquido                                             -- tudo o que a Nio pagou e tirou desta venda
    from public.comissao_lancamentos c
   where c.origem = 'extrato' and c.venda_id is not null
   group by c.venda_id
)
select g.id as pagamento_id, g.parceiro_id, p.nome as parceiro_nome, g.venda_id, v.lead_numero, v.cliente_nome, v.instalado_em,
       g.tipo, g.valor, g.vence_em, g.status, g.pago_em, g.liberado_em, g.liberado_ciclo,
       e.ciclo as extrato_ciclo, e.liquido as nio_pagou,
       case
         when g.status = 'pago' then 'pago'
         when v.nio_venda_valida is false or public.osab_cancelada(v.nio_situacao) then 'cancelada_na_nio'
         when g.tipo = 'comissao_instalacao' and (e.ciclo is null or e.liquido > 0) then 'na_instalacao'   -- 0563: não espera o extrato
         when e.ciclo is null then case when g.liberado_em is null then 'nao_veio' else 'saiu_do_extrato' end
         when e.liquido <= 0 then 'estornada'
         when g.liberado_em is not null then 'liberado'
         else 'a_liberar'
       end as situacao
  from public.parceiro_pagamentos g
  join public.parceiros p on p.id = g.parceiro_id
  join public.vendas v on v.id = g.venda_id
  left join ext e on e.venda_id = g.venda_id
 where g.status <> 'cancelado';
comment on view public.v_parceiro_extrato is
  '0550/0563: lançamento de parceiro × extrato da Nio. situacao: a_liberar · liberado · na_instalacao (1ª parte, paga sem esperar o extrato) · pago · nao_veio · estornada · cancelada_na_nio · saiu_do_extrato.';

-- ───────────────────────── 4. as funções que já existem ─────────────────────────
-- troca um trecho da função em produção; se ele não estiver lá o número certo de vezes, a migration inteira volta
create function pg_temp.troca(p_f text, p_de text, p_pra text, p_n int default 1) returns void language plpgsql as $$
declare
  d text := replace(pg_get_functiondef(('public.' || p_f)::regprocedure), E'\r\n', E'\n');
  n int  := (length(d) - length(replace(d, p_de, ''))) / length(p_de);
begin
  if n <> p_n then
    raise exception '0563: % mudou — achei % vez(es), esperava %: %', p_f, n, p_n, left(p_de, 80);
  end if;
  execute replace(d, p_de, p_pra);
end;
$$;

do $do$
begin
  -- lançamento
  perform pg_temp.troca('parceiro_lancar_instalacao(uuid)',
    '  valor := public.parceiro_comissao_valor(p.id, v.plano_id);',
    $n$  -- 0563: a 1ª parte (na instalação) sai aqui; "valor" fica com o restante
  valor := public._parceiro_parte_instalacao(v.id, public.parceiro_comissao_valor(p.id, v.plano_id));
  select count(*) into n from public.parceiro_pagamentos x where x.venda_id = v.id and x.tipo = 'comissao_instalacao' and x.criado_em = now();
  n_pag := n_pag + n;$n$);
  perform pg_temp.troca('parceiro_lancar_instalacao(uuid)',
    $o$elsif not exists (select 1 from public.eventos_venda where venda_id = v.id and tipo = 'parceiro_sem_comissao') then$o$,
    $n$elsif not exists (select 1 from public.parceiro_pagamentos x where x.venda_id = v.id and x.tipo = 'comissao_instalacao')
        and not exists (select 1 from public.eventos_venda where venda_id = v.id and tipo = 'parceiro_sem_comissao') then$n$);
  perform pg_temp.troca('parceiro_lancar_instalacao(uuid)',
    $o$x.tipo = 'comissao' and x.venda_id <> v.id$o$, $n$x.tipo in ('comissao', 'comissao_instalacao') and x.venda_id <> v.id$n$);

  -- pagar: a 1ª parte não é antecipação
  perform pg_temp.troca('parceiro_pagar(bigint[],text,text)',
    $o$e.situacao <> 'liberado'$o$, $n$e.situacao not in ('liberado', 'na_instalacao')$n$);
  perform pg_temp.troca('parceiro_pagamentos_antes()',
    $o$e.situacao = 'liberado'$o$, $n$e.situacao in ('liberado', 'na_instalacao')$n$);

  -- liberar pelo extrato: a 1ª parte em aberto não impede liberar o restante
  perform pg_temp.troca('parceiro_liberar(uuid[])',
    $o$e.situacao not in ('a_liberar', 'liberado', 'pago')$o$, $n$e.situacao not in ('a_liberar', 'liberado', 'pago', 'na_instalacao')$n$);

  -- calendário: a data da 1ª parte não vem do ciclo
  perform pg_temp.troca('parceiro_recalcular_vencimentos()',
    $o$where g.status = 'previsto'$o$, $n$where g.status = 'previsto' and g.tipo <> 'comissao_instalacao'$n$);

  -- conferência: venda paga inteira na 1ª parte não é "sem comissão"
  perform pg_temp.troca('conferencia_itens(text)',
    $o$where g.venda_id = v.id and g.tipo = 'comissao')$o$, $n$where g.venda_id = v.id and g.tipo in ('comissao', 'comissao_instalacao'))$n$);

  -- Pocket
  perform pg_temp.troca('parceiro_minhas_vendas()',
    $o$where g.venda_id = v.id and g.tipo = 'comissao')$o$,
    $n$where g.venda_id = v.id and g.tipo in ('comissao', 'comissao_instalacao') order by g.tipo limit 1)$n$, 3);
  perform pg_temp.troca('parceiro_minhas_vendas()',
    $o$when 'cancelada' then 'A venda não seguiu.'$o$,
    $n$when 'cancelada' then 'A venda não seguiu.'
           when 'instalada' then public._parceiro_parte_texto(s.id)   -- 0563$n$);
  perform pg_temp.troca('parceiro_meus_pagamentos()',
    $o$case g.tipo when 'comissao' then 'Comissão'$o$,
    $n$case g.tipo when 'comissao_instalacao' then '1ª parte da comissão'
                     when 'comissao' then case when exists (select 1 from public.parceiro_pagamentos x where x.venda_id = g.venda_id
                       and x.tipo = 'comissao_instalacao' and x.status <> 'cancelado') then 'Restante da comissão' else 'Comissão' end$n$);
  perform pg_temp.troca('parceiro_resumo()',
    $o$count(*) filter (where g.tipo = 'comissao') as vendas into prox$o$,
    $n$count(distinct g.venda_id) filter (where g.tipo in ('comissao', 'comissao_instalacao')) as vendas,
         bool_or(g.tipo = 'comissao_instalacao') as tem_parte into prox$n$);
  perform pg_temp.troca('parceiro_resumo()',
    $o$'instalacoes_de', ciclo.instalacoes_de, 'instalacoes_ate', ciclo.instalacoes_ate) end$o$,
    $n$'tem_parte', prox.tem_parte, 'instalacoes_de', case when not prox.tem_parte then ciclo.instalacoes_de end,
        'instalacoes_ate', case when not prox.tem_parte then ciclo.instalacoes_ate end) end$n$);
  perform pg_temp.troca('parceiro_resumo()',
    $o$'contato_whatsapp',$o$,
    $n$'parte_instalacao', nullif(cfg.parte_instalacao_valor, 0),
    'contato_whatsapp',$n$);
  -- cadastro público: só diz que a regra existe; o valor aparece depois de aprovado
  perform pg_temp.troca('parceiro_programa()',
    $o$select case when not c.incentivos_ativos$o$,
    $n$select jsonb_build_object('parte_na_instalacao', coalesce(c.parte_instalacao_valor, 0) > 0) || case when not c.incentivos_ativos$n$);
end;
$do$;

-- ───────────────────────── 5. o que instalou entre o acordo e a publicação ─────────────────────────
-- Ricardo, 29/12: "Pode publicar", com o L-1607 (instalada em 29/12, lançada inteira) dividido. O total de cada venda não muda.
do $do$
declare
  r     record;
  parte numeric := (select parte_instalacao_valor from public.config_parceiros);
  vence date;
begin
  for r in
    select g.* from public.parceiro_pagamentos g
      join public.vendas v on v.id = g.venda_id
     where g.tipo = 'comissao' and g.status = 'previsto' and g.liberado_em is null and g.valor > parte
       and (v.instalado_em at time zone 'America/Sao_Paulo')::date >= (select parte_instalacao_desde from public.config_parceiros)
       and not exists (select 1 from public.parceiro_pagamentos x where x.venda_id = g.venda_id and x.tipo = 'comissao_instalacao')
     for update of g
  loop
    vence := public.parceiro_sexta_de((r.criado_em at time zone 'America/Sao_Paulo')::date);
    update public.parceiro_pagamentos set valor = r.valor - parte where id = r.id;
    insert into public.parceiro_pagamentos (parceiro_id, tipo, venda_id, competencia, valor, vence_em)
    values (r.parceiro_id, 'comissao_instalacao', r.venda_id, date_trunc('month', vence)::date, parte, vence);
    if (select sum(valor) from public.parceiro_pagamentos where venda_id = r.venda_id and tipo in ('comissao', 'comissao_instalacao')) <> r.valor then
      raise exception '0563: a divisão mudou o total da venda %', r.venda_id;
    end if;
  end loop;
end;
$do$;

commit;
