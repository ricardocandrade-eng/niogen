-- NIOGEN | supabase/migrations/0514_aviso_mari_sem_saldo.sql | 10/12/2026 09h55 — Claude Code / Opus 5.5
-- Ricardo, 10/12 ~09h40, casos L-1299 e L-1301 ("Cliente digitou o CEP e a Mari logo encaminhou para o time") → "Sim, faz o alarme".
-- Causa: a API da Anthropic recusou por falta de saldo das 08h36 em diante; a Mari passou 4 leads ao time (92c76c3, conserto de 07/12)
-- e NINGUÉM foi avisado: o elo "mari" do Pulso já estava "parado" desde 23h de 09/12 (cliente esperando), então "sem crédito" não
-- abriu incidente novo (pulso_registrar só abre quando o nível muda) e não há push próprio para saldo. Mesmo buraco de 06/12 (P189).
-- O que muda:
--  (1) push_pendentes: aviso novo "mari_sem_credito" no celular do ADMIN enquanto _pulso_mari_sem_credito() acusar recusa por
--      saldo nas últimas 6 h sem resposta normal do Claude depois. Das 8h às 21h repete a cada hora (a chave é a hora); fora disso,
--      um só na madrugada e um só à noite. Diz desde quando, quantos clientes foram passados ao time e onde recarregar.
--      Remendo da versão no ar (pg_get_functiondef), só o bloco novo e a prioridade.
--  (2) _pulso_mari_sem_credito(): a frase de reserva "Só um instante, já chamei o nosso time" (gravada com modelo claude-*) não
--      conta como "o Claude voltou" — antes só a antiga "Tive uma instabilidade" era descontada.
--  (3) push_envios.gatilho aceita 'mari_sem_credito'.
-- Regra 15: sem tabela nova. Regra 20: (1) sem estado novo de lead — o handoff já é feito pela Mari (pedido_humano, com vez e prazo);
-- (2) ninguém parado em silêncio: a falta de saldo, que só pintava o Pulso, vira push com o que fazer; (3) nada grava estado;
-- (4) fonte única: mari_erros (o n8n grava o erro da API); (5) conferência: sem item novo — o aviso é o alarme, medido em push_envios.
-- Regras de ouro 2 e 10: nenhum evento novo na porta. Cenário X236. Desempenho: push_pendentes +1 leitura de mari_erros das
-- últimas 6 h (tabela pequena); nenhuma tela muda.
begin;

alter table public.push_envios drop constraint if exists push_envios_gatilho_check;
alter table public.push_envios add constraint push_envios_gatilho_check check (gatilho = any (array['venda_ativar', 'venda_ativar_parada',
  'campanha_nova', 'janela_24h', 'objecao', 'docs_vencendo', 'fatura_d5', 'm10_risco', 'mari_parada', 'teste', 'handoff_sem_resposta',
  'msg_falhou', 'mari_sem_credito']));

create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text, p_vezes int default 1)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> p_vezes then
    raise exception '0514: % mudou — o trecho "%" não foi achado % vez(es)', p_fn, left(p_velho, 80), p_vezes;
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0514: o remendo não entrou em %', p_fn; end if;
end $r$;

-- (2) a frase de reserva não é "o Claude voltou"
select pg_temp._remendar('public._pulso_mari_sem_credito()'::regprocedure, 'já chamei o nosso time%''',
  $v$t.texto not ilike 'Tive uma instabilidade%')$v$,
  $v$t.texto not ilike 'Tive uma instabilidade%'
                                and t.texto not ilike '%Só um instante, já chamei o nosso time%')$v$);

-- (1a) o aviso novo
select pg_temp._remendar('public.push_pendentes(text)'::regprocedure, '0514: Mari sem saldo',
  $v$  ), alvo as ($v$,
  $v$    union all
    -- 0514: Mari sem saldo na API (Ricardo, 10/12, L-1299/L-1301): a cada hora das 8h às 21h; fora disso, um na madrugada e um à noite
    select 'mari_sem_credito'::text,
           case when extract(hour from now() at time zone 'America/Sao_Paulo') < 8 then 'madrugada'
                when extract(hour from now() at time zone 'America/Sao_Paulo') >= 21 then 'noite'
                else to_char(now() at time zone 'America/Sao_Paulo', 'HH24') end,
           null::uuid, null::uuid, '🔴 Mari sem saldo na API',
           'Desde ' || to_char(sc.desde at time zone 'America/Sao_Paulo', 'HH24:MI') || ' a Anthropic recusa por falta de saldo · '
             || sc.n || ' cliente' || case when sc.n = 1 then '' else 's' end || ' passado' || case when sc.n = 1 then '' else 's' end
             || ' ao time. Recarregar em console.anthropic.com › Billing.',
           'pulso.html?de=push', true
      from (select public._pulso_mari_sem_credito() as ult) u
      cross join lateral (select min(e.created_at) as desde, count(distinct e.conversa_id)::int as n
                            from public.mari_erros e
                           where e.created_at > now() - interval '6 hours'
                             and (e.mensagem ilike '%credit balance%' or e.mensagem ilike '%billing%')) sc
     where u.ult is not null
  ), alvo as ($v$);

-- (1b) prioridade máxima na rodada
select pg_temp._remendar('public.push_pendentes(text)'::regprocedure, 'when ''mari_sem_credito'' then 0',
  $v$order by case e.gatilho when 'mari_parada' then 0$v$,
  $v$order by case e.gatilho when 'mari_sem_credito' then 0 when 'mari_parada' then 0$v$);

commit;
