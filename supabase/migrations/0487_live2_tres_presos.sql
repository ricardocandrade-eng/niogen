-- NIOGEN | supabase/migrations/0487_live2_tres_presos.sql | 04/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 04/12: "Tem 9 leads na Live 2.0 que quero que avalie. Todos foram tratados e não consigo tirá-los da Live" → avaliação
-- (8 na fila; 3 presos por defeito) → "Sim, consertar". Três consertos, nenhum na tela:
--   1. "Pediu para remarcar" sem fim pela Nio (casos L-918 Juliana e Bruno): o status 'remarcar' da v_leads só terminava com o
--      clique Agendar/OS (evento backoffice 'agendar'/'os_agendar'). Desde a 0480 quem remarca é o CLIENTE, pela Nio; a leitura do
--      operador grava a nova data na venda (evento 'agendamento', gatilho da 0001) e o cliente até confirma ("Confirmo"), mas o lead
--      ficava em "agendar instalação" com a vez do time e o prazo vencido. Agora o 'remarcar' termina também com uma data nova
--      gravada depois do pedido (evento 'agendamento', venha do time ou da Nio). Os 2 trechos iguais da v_leads (status e base_em).
--   2. Conversa marcada teste_duplicada ainda gerava "Cliente escreveu · responder" na v_jornada_base (a situação já era
--      saida_definitiva desde a lead_situacao). O ramo das conversas deixa de fora as teste_duplicada, como já deixa os números
--      5500000000 da bateria. A conferência de cobertura da Live 2.0 (live2_cobertura_conferir) ganha o mesmo filtro, para a
--      conversa não virar "furo" ao sair da fila (o X121 do portão pegou na 1ª rodada).
--   3. lead_estado órfão: venda apagada (mari_zerar apaga venda de teste, 0063) deixava a situação gravada para trás — a Live
--      mostrava "Rodar o crédito" de um "Cliente" sem venda nem conversa, sem botão que funcionasse. Apaga o órfão (1 hoje) e
--      liga lead_estado a vendas e a mari_conversas com ON DELETE CASCADE: apagou a venda ou a conversa, a situação vai junto.
-- Remendo das views por pg_get_viewdef (padrão da 0462/0482), conferindo a contagem exata do trecho; as opções da view (reloptions)
-- são repostas. Mesmas colunas, mesmos tipos.
-- Cinco regras (20): 1) cada lead segue com etapa · situação · destino · vez · prazo — os dois do remarcar voltam a
-- "aguardando instalação" (vez da Nio, prazo = a visita); 2) ninguém parado: a saída automática do remarcar passa a existir (a data
-- nova da Nio); 3) a situação continua gravada pela _lead_estado_gravar (o tick do fim recalcula as divergências); 4) fonte: a data
-- da visita é da Nio (operador/OSAB), como já era; 5) sem estado, tabela ou número novo — a divergência gravada × calculada já tem
-- conferência (v_lead_estado_divergencias) e o órfão passa a ser impossível pela chave estrangeira. Cenário X204.
-- Desempenho: um OR a mais numa subconsulta por venda já existente na v_leads; um filtro a mais nas conversas da v_jornada_base
-- (menos linhas); a chave estrangeira não pesa na leitura. Medido antes/depois no registro.

begin;

-- 1. v_leads: o "remarcar" termina com data nova gravada depois do pedido
do $m$
declare
  v_def  text := pg_get_viewdef('public.v_leads'::regclass);
  v_opt  text := (select array_to_string(reloptions, ', ') from pg_class where oid = 'public.v_leads'::regclass);
  v_alvo text := $a$(ea.tipo = 'backoffice'::text) AND ((ea.detalhe ->> 'momento'::text) = ANY (ARRAY['agendar'::text, 'os_agendar'::text]))$a$;
  v_novo text := $a$(((ea.tipo = 'backoffice'::text) AND ((ea.detalhe ->> 'momento'::text) = ANY (ARRAY['agendar'::text, 'os_agendar'::text]))) OR (ea.tipo = 'agendamento'::text))$a$;
begin
  if position($a$OR (ea.tipo = 'agendamento'::text)$a$ in v_def) > 0 then return; end if;   -- já aplicada
  if (length(v_def) - length(replace(v_def, v_alvo, ''))) / length(v_alvo) <> 2 then
    raise exception '0487: v_leads não tem exatamente dois trechos do fim do remarcar';
  end if;
  execute 'create or replace view public.v_leads' || coalesce(' with (' || v_opt || ')', '') || ' as ' || replace(v_def, v_alvo, v_novo);
end $m$;

-- 2. v_jornada_base: conversa teste_duplicada não vira tarefa
do $m$
declare
  v_def  text := pg_get_viewdef('public.v_jornada_base'::regclass, true);
  v_opt  text := (select array_to_string(reloptions, ', ') from pg_class where oid = 'public.v_jornada_base'::regclass);
  v_alvo text := $a$WHERE c_1.canal = 'whatsapp'::text AND COALESCE(c_1.telefone, ''::text) !~~ '5500000000%'::text$a$;
  v_novo text := $a$WHERE c_1.canal = 'whatsapp'::text AND COALESCE(c_1.telefone, ''::text) !~~ '5500000000%'::text AND COALESCE(c_1.funil_destino, ''::text) <> 'teste_duplicada'::text$a$;
begin
  if position($a$<> 'teste_duplicada'::text$a$ in v_def) > 0 then return; end if;   -- já aplicada
  if (length(v_def) - length(replace(v_def, v_alvo, ''))) / length(v_alvo) <> 1 then
    raise exception '0487: v_jornada_base não tem exatamente um filtro das conversas';
  end if;
  execute 'create or replace view public.v_jornada_base' || coalesce(' with (' || v_opt || ')', '') || ' as ' || replace(v_def, v_alvo, v_novo);
end $m$;

-- 2b. a conferência de cobertura da Live 2.0 também deixa a teste_duplicada de fora — senão ela vira "furo" (cliente esperando
--     fora da fila) assim que sai da fila (portão: X121 pegou)
do $m$
declare
  d      text := pg_get_functiondef('public.live2_cobertura_conferir()'::regprocedure);
  v_alvo text := $a$where c.cliente_esperando and not c.encerrada and coalesce(c.esperando_min, 0) >= v_min;$a$;
  v_novo text := $a$where c.cliente_esperando and not c.encerrada and coalesce(c.esperando_min, 0) >= v_min
     and not exists (select 1 from public.mari_conversas m where m.id = c.id and m.funil_destino = 'teste_duplicada');   -- 0487$a$;
begin
  if position('-- 0487' in d) > 0 then return; end if;   -- já aplicada
  if (length(d) - length(replace(d, v_alvo, ''))) / length(v_alvo) <> 1 then
    raise exception '0487: live2_cobertura_conferir não tem exatamente um filtro das conversas esperando';
  end if;
  execute replace(d, v_alvo, v_novo);
end $m$;
-- o furo que já estiver aberto para uma teste_duplicada fecha agora
update public.live2_furos f set fechado_em = now()
 where f.fechado_em is null
   and exists (select 1 from public.mari_conversas m where m.id = f.conversa_id and m.funil_destino = 'teste_duplicada');

-- 3. lead_estado sem órfão: apaga os de hoje e amarra às duas tabelas
delete from public.lead_estado e
 where (e.venda_id is not null and not exists (select 1 from public.vendas v where v.id = e.venda_id))
    or (e.conversa_id is not null and not exists (select 1 from public.mari_conversas c where c.id = e.conversa_id));

alter table public.lead_estado drop constraint if exists lead_estado_venda_fk;
alter table public.lead_estado add constraint lead_estado_venda_fk
  foreign key (venda_id) references public.vendas (id) on delete cascade;
alter table public.lead_estado drop constraint if exists lead_estado_conversa_fk;
alter table public.lead_estado add constraint lead_estado_conversa_fk
  foreign key (conversa_id) references public.mari_conversas (id) on delete cascade;
create index if not exists lead_estado_venda on public.lead_estado (venda_id);
create index if not exists lead_estado_conversa on public.lead_estado (conversa_id);

-- os leads que mudaram de situação com as regras novas são regravados agora (o tick do _porta_prazos faria no próximo minuto)
select public._lead_estado_tick(now());

commit;
