-- NIOGEN | 0508_pocket_retorno_e_prontas_por_grupo.sql | 07/12/2026 — Claude Code / Fable 5.2
-- Ricardo, 07/12: "o lead L-1230 é uma venda do parceiro Diego e ela foi negada na análise de crédito, mas no Pocket ela aparece
-- pro vendedor como 'Enviada'. Ele precisa ter o retorno com o status da venda no Niogen. Mas pode ser um retorno de forma mais
-- reduzida: cidade não atendida ou fachada não atendida = Sem viabilidade; crédito negado, independente do motivo = Negado.
-- Outra coisa que precisa retornar para ele é o tipo de aprovação: todas as formas de pagamento, só cartão, etc. Mas tudo precisa
-- ser muito simples" · "Não estou conseguindo dar baixa nas ativações, mesmo algumas vendas tendo dado saídas, elas continuam na
-- extensão para ativação" · "Sim, prepara".
--
-- Achado (07/12, produção):
--   1. parceiro_minhas_vendas (0115) decide o texto pela CONFERÊNCIA do parceiro; venda que entra pelo Pocket fica com a
--      conferência "pendente" o tempo todo (o time vai direto ao portal), então o parceiro lê "Enviada" com a viabilidade e o
--      crédito já gravados; na saída lê só "Cancelada". Casos: L-1230 (Diego, crédito negado) e L-1231 (fachada não atendida).
--   2. portal_prontas (0051) lista toda venda Qualificada sem número de pedido — também a sem viabilidade, a de crédito negado
--      e a que já foi ao portal e só espera a biometria do cliente (L-1123 e L-1133: conduzidas 3 vezes cada, sem sair da lista).
--
-- Agora:
--   1. Pocket — o texto sai do que a venda tem gravado; a conferência "pendente" só decide entre "Enviada" e "Estamos ligando"
--      enquanto não há viabilidade nem crédito. Rótulos novos: "Sem viabilidade" (viabilidade negativa, ou saída por cidade ou
--      fachada não atendida) · "Negado" (crédito negado, ou saída por crédito negado) · "Aprovado · todas as formas" ·
--      "Aprovado · só cartão". Depois do crédito seguem os de sempre (biometria, instalação, instalada, paga), e o tipo da
--      aprovação continua na linha de detalhe até instalar.
--   2. Extensão — portal_prontas deixa de trazer a venda sem viabilidade e a de crédito negado (voltam quando o time gravar
--      viável, ou trocar o titular) e ganha a coluna `grupo`: 'ativar' (dá para trabalhar no portal agora) ou 'aguardando'
--      (link da biometria enviado e não validado, ou pendência aberta que depende do cliente).
--
-- Regra 20: (1) etapa, status, destino, vez e prazo não mudam — as duas funções só leem; (2) ninguém fica parado: o que sai da
-- lista da extensão continua na Live 2.0 e na ficha, com a sua vez e o seu prazo; (3) nenhuma gravação nova; (4) mesma fonte
-- (vendas.nio_viab_resultado, credito_resultado, saida_motivo, biometria); (5) sem estado, tabela nem número novo — o X230 confere.
-- Regra 15: sem tabela nova. Regra 19: portal_prontas lê só `vendas` (4 linhas hoje); Pocket: a mesma consulta, sem leitura a mais.

begin;

-- ─────────── 1. Pocket: o retorno ao parceiro ───────────
create or replace function public.parceiro_minhas_vendas()
returns table (
  venda_id uuid, enviada_em timestamptz, mes date, primeiro_nome text, bairro text, cidade text, plano text,
  situacao text, status_texto text, detalhe text, precisa_de_voce boolean, pode_reenviar boolean,
  valor numeric, pontos numeric, recebe_em date, pago_em timestamptz)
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
         s.pg_vence, s.pg_pago
    from st s
   order by (s.sit = 'precisa') desc, s.criado_em desc
$$;

-- ─────────── 2. Extensão: só o que dá para ativar, em dois grupos ───────────
-- O tipo de retorno ganha a coluna `grupo`: a função é recriada (ninguém mais a chama no banco) e as permissões voltam iguais.
drop function public.portal_prontas();
create function public.portal_prontas()
returns table (venda_id uuid, cliente_nome text, bairro text, cidade text, plano_nome text, faltas text[], criado_em timestamptz, grupo text)
language sql stable set search_path = public as $$
  select v.id,
         v.cliente_nome,
         v.bairro,
         v.cidade,
         p.nome,
         array_remove(array[
           case when coalesce(btrim(v.cep), '') = '' then 'o CEP' end,
           case when coalesce(btrim(v.numero), '') = '' then 'o número' end,
           case when coalesce(btrim(v.ponto_referencia), '') = '' then 'a referência' end,
           case when coalesce(btrim(v.cliente_cpf_cnpj), '') = '' then 'o CPF/CNPJ' end,
           case when coalesce(btrim(v.cliente_whatsapp), '') = '' then 'o telefone' end,
           case when coalesce(btrim(v.cliente_email), '') = '' then 'o e-mail' end,
           case when v.plano_id is null then 'o plano' end,
           case when v.forma_pagamento is null then 'a forma de pagamento' end,
           case when coalesce(btrim(v.instalacao_preferencia), '') = '' then 'o período preferido' end
         ], null),
         v.criado_em,
         case when (coalesce(v.biometria_status, 'nao_enviada') = 'pendente'
                    or (v.biometria_link_enviado_em is not null and coalesce(v.biometria_status, 'nao_enviada') = 'nao_enviada'))
                   and v.biometria_dispensada_em is null
                then 'aguardando'
              when exists (select 1 from public.venda_pendencias pd
                            where pd.venda_id = v.id and pd.encerrada_em is null and pd.quem_destrava = 'cliente')
                then 'aguardando'
              else 'ativar' end
    from public.vendas v
    left join public.config_planos p on p.id = v.plano_id
   where public.meu_perfil() is not null
     and v.status = '0_qualificado'
     and coalesce(btrim(v.nio_pedido), '') = ''
     and coalesce(v.nio_viab_resultado, '') not in ('sem_viabilidade', 'indisponivel')
     and coalesce(v.credito_resultado, '') <> 'negado'
   order by v.criado_em
$$;
revoke execute on function public.portal_prontas() from public, anon;
grant execute on function public.portal_prontas() to authenticated, service_role;

commit;
