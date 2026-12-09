-- NIOGEN | 0512_pocket_vendas_nome_datas.sql | 09/12/2026 — Claude Code / Fable 5.2
-- Ricardo, 09/12: "Na lista de vendas do parceiro pap, pode aparecer o nome completo do cliente e não precisa aparecer o bairro.
-- Coloque pequeno também, a data da venda e a data da instalação. E no topo, o total de vendas, mostra o total de vendas
-- realizadas, instaladas, agendadas e canceladas".
-- parceiro_minhas_vendas (0508) ganha quatro colunas no fim: cliente_nome (o nome completo — o parceiro é quem cadastrou o cliente;
-- antes vinha só o primeiro nome), venda_em (o dia em que ele enviou), instalada_em (o dia em que instalou) e agendada_para
-- (o dia marcado, enquanto não instala) — as três em dia de Brasília. Os totais do topo são contados na tela, sobre a mesma
-- lista. Nada mais muda: as regras do texto do status são as da 0508, copiadas sem alteração.
-- O tipo de retorno muda, então a função é recriada; quem a chama no banco (parceiro_resumo, plpgsql) lê as colunas antigas.
-- Regra 20: (1)–(3) só leitura, nenhum estado; (4) mesma fonte (vendas); (5) sem número novo no banco — X234 confere.
-- Regra 19: a mesma consulta, quatro colunas a mais da linha já lida — sem impacto.

begin;

drop function public.parceiro_minhas_vendas();
create function public.parceiro_minhas_vendas()
returns table (
  venda_id uuid, enviada_em timestamptz, mes date, primeiro_nome text, bairro text, cidade text, plano text,
  situacao text, status_texto text, detalhe text, precisa_de_voce boolean, pode_reenviar boolean,
  valor numeric, pontos numeric, recebe_em date, pago_em timestamptz,
  cliente_nome text, venda_em date, instalada_em date, agendada_para date)
language sql stable security definer set search_path = public as $$
  with base as (
    select v.*,
           coalesce(pl.nome_curto, pl.nome) as plano_txt,
           (v.status in ('3_instalado', '4_ativo_provisorio', '5_comissao_firme') and v.nio_situacao = 'Concluído'
              and v.nio_venda_valida is true and v.instalado_em is not null) as confirmada,
           (select g.status   from public.parceiro_pagamentos g where g.venda_id = v.id and g.tipo = 'comissao') as pg_status,
           (select g.vence_em from public.parceiro_pagamentos g where g.venda_id = v.id and g.tipo = 'comissao') as pg_vence,
           (select g.pago_em  from public.parceiro_pagamentos g where g.venda_id = v.id and g.tipo = 'comissao') as pg_pago,
           (select count(*) from public.contatos_cliente c where c.venda_id = v.id and c.toque in ('CONF_ATENDEU', 'CONF_SEM_RESPOSTA')
               and c.em >= coalesce((select max(e.criado_em) from public.eventos_venda e where e.venda_id = v.id and e.tipo = 'conferencia'
                                      and e.detalhe ->> 'para' = 'pendente'), v.criado_em)) as tentativas,
           case v.credito_resultado when 'aprovado' then 'todas as formas' when 'so_cartao' then 'só cartão' end as cred_txt
      from public.vendas v
      left join public.config_planos pl on pl.id = v.plano_id
     where v.parceiro_id = public.parceiro_atual()
  ), st as (
    select b.*,
      case
        when b.parceiro_indevida                         then 'nao_aprovada'
        when b.conferencia_status = 'reprovada'          then 'nao_aprovada'
        when b.conferencia_status = 'devolvida'          then 'precisa'
        -- saída: o motivo, reduzido (0508)
        when b.status = 'saida' and (b.saida_motivo in ('cidade_nao_atendida', 'fachada_nao_atendida')
               or (b.saida_motivo is null and b.nio_viab_resultado in ('sem_viabilidade', 'indisponivel'))) then 'sem_viabilidade'
        when b.status = 'saida' and (b.saida_motivo = 'credito_negado'
               or (b.saida_motivo is null and b.credito_resultado = 'negado')) then 'negado'
        when b.status = 'saida'                          then 'cancelada'
        when b.confirmada and b.pg_status = 'pago'       then 'paga'
        when b.status in ('3_instalado', '4_ativo_provisorio', '5_comissao_firme') then 'instalada'
        when b.instalacao_agendada_para is not null      then 'instalacao'
        -- venda aberta: o que o time já gravou vale mais que a conferência "pendente" (0508)
        when b.status = '0_qualificado' and b.credito_resultado = 'negado' then 'negado'
        when b.status = '0_qualificado' and coalesce(btrim(b.nio_pedido), '') = ''
             and b.nio_viab_resultado in ('sem_viabilidade', 'indisponivel') then 'sem_viabilidade'
        when b.status = '0_qualificado' and b.cred_txt is not null
             and coalesce(b.biometria_status, 'nao_enviada') = 'nao_enviada' and b.biometria_link_enviado_em is null then 'aprovado'
        when b.conferencia_status = 'pendente' and b.cred_txt is null and coalesce(btrim(b.nio_pedido), '') = ''
             then case when b.tentativas > 0 then 'ligando' else 'enviada' end
        when coalesce(b.biometria_status, 'nao_enviada') <> 'validada' then 'biometria'
        else 'agendando' end as sit
      from base b
  )
  select s.id, s.criado_em, date_trunc('month', s.criado_em at time zone 'America/Sao_Paulo')::date,
         split_part(btrim(s.cliente_nome), ' ', 1), s.bairro, s.cidade, s.plano_txt, s.sit,
         case s.sit
           when 'nao_aprovada'    then 'Não aprovada'
           when 'precisa'         then 'Precisa de você'
           when 'sem_viabilidade' then 'Sem viabilidade'
           when 'negado'          then 'Negado'
           when 'aprovado'        then 'Aprovado · ' || s.cred_txt
           when 'cancelada'       then 'Cancelada'
           when 'enviada'         then 'Enviada'
           when 'ligando'         then 'Estamos ligando para o cliente'
           when 'paga'            then 'Paga'
           when 'instalada'       then case when s.pg_vence is not null then 'Instalada · recebe ' || to_char(s.pg_vence, 'DD/MM')
                                            when s.confirmada then 'Instalada · data a confirmar'
                                            else 'Instalada' end
           when 'instalacao'      then 'Instalação ' || to_char(s.instalacao_agendada_para at time zone 'America/Sao_Paulo', 'DD/MM')
           when 'biometria'       then 'Esperando biometria'
           else 'Agendando a instalação' end,
         case s.sit
           when 'nao_aprovada' then case when s.parceiro_indevida then 'Venda fora das regras do programa.' else public.parceiro_motivo_texto(s.conferencia_motivo) end
           when 'precisa' then case s.conferencia_motivo
               when 'cliente_nao_atende' then 'Ligamos ' || greatest(s.tentativas, 1) || ' vez(es) e o cliente não atendeu. Peça para ele atender a nossa ligação.'
               when 'dados_divergentes'  then 'Os dados não bateram. Confira com o cliente.'
               when 'cliente_nao_confirmou' then 'O cliente não confirmou. Fale com ele.'
               else public.parceiro_motivo_texto(s.conferencia_motivo) end
           when 'cancelada' then 'A venda não seguiu.'
           when 'paga'      then 'Pago em ' || to_char(s.pg_pago at time zone 'America/Sao_Paulo', 'DD/MM') || '.'
           -- o tipo da aprovação acompanha a venda até instalar (0508)
           when 'biometria'  then case when s.cred_txt is not null then 'Aprovado · ' || s.cred_txt end
           when 'agendando'  then case when s.cred_txt is not null then 'Aprovado · ' || s.cred_txt end
           when 'instalacao' then case when s.cred_txt is not null then 'Aprovado · ' || s.cred_txt end
           else null end,
         s.sit = 'precisa',
         s.sit = 'precisa' and s.status = '0_qualificado',
         case when s.sit in ('nao_aprovada', 'cancelada', 'sem_viabilidade', 'negado') then null else public.parceiro_comissao_valor(s.parceiro_id, s.plano_id) end,
         coalesce((select sum(x.pontos) from public.pontos_lancamentos x where x.venda_id = s.id), 0),
         s.pg_vence, s.pg_pago,
         -- 0512: nome completo, dia da venda, dia em que instalou e dia agendado (dias de Brasília)
         nullif(btrim(s.cliente_nome), ''),
         (s.criado_em at time zone 'America/Sao_Paulo')::date,
         (s.instalado_em at time zone 'America/Sao_Paulo')::date,
         case when s.sit in ('instalacao', 'biometria', 'agendando', 'aprovado')
              then (s.instalacao_agendada_para at time zone 'America/Sao_Paulo')::date end
    from st s
   order by (s.sit = 'precisa') desc, s.criado_em desc
$$;

revoke execute on function public.parceiro_minhas_vendas() from public, anon;
grant execute on function public.parceiro_minhas_vendas() to authenticated, service_role;

commit;
