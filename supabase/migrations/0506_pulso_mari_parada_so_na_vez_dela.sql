-- NIOGEN | 0506_pulso_mari_parada_so_na_vez_dela.sql | 07/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 07/12: "A Live acusa que ela está parada. Se estiver operando, precisa corrigir o alerta. Só pode acusar
-- vermelho/parado se realmente ela estiver parada".
-- Achado (07/12 ~12h30): a Mari respondia normal (12h07, 12h02, 11h57…), mas o elo Mari do pulso estava vermelho desde 9h45.
-- O vermelho "parada" conta quem está na v_mari_sem_resposta, e a visão (0420/0485) também lista quem está na VEZ DO TIME
-- (vez_do_time = true: Saída "pode voltar", o cliente escreveu, recebeu "já chamei o time" e a Mari cala por regra — 0383).
-- O alarme de silêncio já separa os dois ("é com o TIME"); o pulso não separava. Caso: L-1180, em Saída "Já tem pedido Nio
-- no CPF", escreveu às 9h51–9h54 e está esperando o TIME — a Live pintou "Mari parada". O incidente ainda mostrava "sem
-- crédito" (motivo de 9h45, quando a API ficou sem saldo): o nível continuou "parado" por outro motivo e o texto não muda.
-- Agora:
--   1. "esperando a Mari" (vermelho/amarelo do elo Mari, contagem, aviso da faixa) conta só quem NÃO está na vez do time;
--   2. alarme de silêncio aberto só pinta a Mari se for do tipo 'mari' e o cliente ainda estiver esperando a MARI;
--   3. quem espera o time aparece no detalhe do elo como texto ("N cliente(s) esperando o TIME — não é a Mari"), sem mudar a cor.
-- A parada de verdade continua vermelha: cliente na vez da Mari sem resposta há 5 min, sem crédito, erros seguidos, falha da API.
-- Regra 20: (1) nada muda em etapa/vez/prazo/alarme — só a leitura do pulso; (2) é ela mesma — o vermelho da Mari só com a
-- Mari parada; (3) sem gravação nova; (4) mesma fonte (v_mari_sem_resposta.vez_do_time); (5) o X228 é a conferência.

begin;

create or replace function pg_temp._remendar(p_fn regprocedure, p_marca text, p_velho text, p_novo text, p_vezes int default 1)
returns void language plpgsql as $r$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_marca in d) > 0 then return; end if;   -- já aplicado
  if (length(d) - length(replace(d, p_velho, ''))) / length(p_velho) <> p_vezes then
    raise exception '0506: % mudou — o trecho "%" não foi achado % vez(es)', p_fn, left(p_velho, 80), p_vezes;
  end if;
  execute replace(d, p_velho, p_novo);
  if position(p_marca in pg_get_functiondef(p_fn)) = 0 then raise exception '0506: o remendo não entrou em %', p_fn; end if;
end $r$;

-- 1. variável nova (quem espera o time)
select pg_temp._remendar('public.pulso_operacao()'::regprocedure, 'v_time_esp int; -- 0506',
  $v$v_alarme timestamptz;$v$,
  $v$v_alarme timestamptz; v_time_esp int; -- 0506$v$);

-- 2. "esperando a Mari" só fora da vez do time; quem espera o time, contado à parte
select pg_temp._remendar('public.pulso_operacao()'::regprocedure, '0506: só a vez da Mari',
  $v$select count(*), coalesce(max(minutos), 0) into v_esperando, v_espera_max from public.v_mari_sem_resposta;$v$,
  $v$select count(*), coalesce(max(minutos), 0) into v_esperando, v_espera_max from public.v_mari_sem_resposta
     where not coalesce(vez_do_time, false);   -- 0506: só a vez da Mari (vez do time não é a Mari parada)
    select count(*) into v_time_esp from public.v_mari_sem_resposta where coalesce(vez_do_time, false);$v$);

-- 3. alarme aberto só pinta a Mari se for dela e o cliente ainda esperar a Mari
select pg_temp._remendar('public.pulso_operacao()'::regprocedure, '0506: alarme da Mari',
  $v$select min(avisado_em) into v_alarme from public.mari_alarmes where resolvido_em is null and avisado_em is not null;$v$,
  $v$select min(a.avisado_em) into v_alarme from public.mari_alarmes a   -- 0506: alarme da Mari, com o cliente ainda na vez dela
     where a.resolvido_em is null and a.avisado_em is not null and a.tipo = 'mari'
       and exists (select 1 from public.v_mari_sem_resposta s where s.id = a.conversa_id and not coalesce(s.vez_do_time, false));$v$);

-- 4. quem espera o time vira texto no detalhe do elo (sem mudar a cor)
select pg_temp._remendar('public.pulso_operacao()'::regprocedure, '0506: esperando o TIME',
  $v$    if v_infra >= 3 and v_conex >= 3 and v_conex * 2 > v_infra then$v$,
  $v$    if v_time_esp > 0 then   -- 0506: esperando o TIME
      m_mot := m_mot || format('%s cliente(s) esperando o TIME (Saída: a Mari cala por regra) — não é a Mari parada', v_time_esp);
    end if;
    if v_infra >= 3 and v_conex >= 3 and v_conex * 2 > v_infra then$v$);

commit;
