-- id: X217
-- titulo: Troca de parceiro na ficha (0495): admin/backoffice passa venda "rua" para um parceiro ativo (vendida → conferência já aprovada; Qualificado → pendente) e troca entre parceiros, com motivo e evento; parceiro → rua e a edição direta continuam recusadas
-- tipo: atual
-- Ricardo, 04/12: "Põe a troca de parceiro na ficha" · rua→parceiro e entre parceiros · vendida entra já aprovada · admin e backoffice.

select sim.como('servico');
select sim.lead_com_venda('Duda X217') as c1 \gset
select sim.venda(:'c1') as v1 \gset
select sim.lead_com_venda('Edu X217') as c2 \gset
select sim.venda(:'c2') as v2 \gset
select id as par1 from public.parceiros where status = 'ativo' order by id limit 1 \gset
select id as par2 from public.parceiros where status = 'ativo' order by id offset 1 limit 1 \gset

-- v1 já vendida (aguardando instalação) como "rua"; v2 segue em Qualificado
set session_replication_role = replica;
update public.vendas set status = '2_aguardando_instalacao', origem = 'rua', parceiro_id = null, conferencia_status = null where id = :'v1';
update public.vendas set origem = 'rua', parceiro_id = null, conferencia_status = null where id = :'v2';
set session_replication_role = origin;
select sim.confere('montagem: duas vendas "rua", uma aguardando instalação e outra em Qualificado; dois parceiros ativos',
  (select count(*) = 2 from public.vendas where id in (:'v1', :'v2') and origem = 'rua' and parceiro_id is null)
  and :'par1' <> :'par2',
  (select string_agg(status || ' ' || coalesce(origem, '∅'), ' | ') from public.vendas where id in (:'v1', :'v2')));

select sim.como('vendedor');
select sim.confere('vendedor não troca o parceiro',
  sim.recusa(format('select public.venda_trocar_parceiro(%L, %L, %L)', :'v1', :'par1', 'teste')) is not null, '');

select sim.como('backoffice');
select sim.confere('sem motivo não troca',
  sim.recusa(format('select public.venda_trocar_parceiro(%L, %L, %L)', :'v1', :'par1', '  ')) is not null, '');
select sim.confere('parceiro vazio (voltar a "rua") é recusado',
  sim.recusa(format('select public.venda_trocar_parceiro(%L, null, %L)', :'v1', 'teste')) is not null, '');

select public.venda_trocar_parceiro(:'v1', :'par1', 'lançada como rua, é do parceiro') as r1 \gset
select sim.confere('vendida "rua" → parceiro: origem e parceiro trocados, conferência já aprovada (com autor), status igual',
  (select origem = 'parceiro_pap' and parceiro_id = :'par1' and conferencia_status = 'aprovada' and conferencia_por is not null
          and status = '2_aguardando_instalacao' from public.vendas where id = :'v1'),
  (select origem || ' ' || coalesce(conferencia_status, '∅') || ' ' || status from public.vendas where id = :'v1') || ' · ' || :'r1');
select sim.confere('a troca deixa o evento parceiro_trocado com o motivo',
  exists (select 1 from public.eventos_venda where venda_id = :'v1' and tipo = 'parceiro_trocado'
           and detalhe ->> 'de_origem' = 'rua' and detalhe ->> 'para_parceiro' = :'par1' and detalhe ->> 'motivo' = 'lançada como rua, é do parceiro'), '');

select public.venda_trocar_parceiro(:'v1', :'par2', 'era do outro parceiro');
select sim.confere('parceiro → outro parceiro: troca e mantém a conferência aprovada',
  (select parceiro_id = :'par2' and conferencia_status = 'aprovada' from public.vendas where id = :'v1')
  and (select count(*) = 2 from public.eventos_venda where venda_id = :'v1' and tipo = 'parceiro_trocado'), '');
select sim.confere('o mesmo parceiro de novo é recusado',
  sim.recusa(format('select public.venda_trocar_parceiro(%L, %L, %L)', :'v1', :'par2', 'de novo')) is not null, '');

select public.venda_trocar_parceiro(:'v2', :'par1', 'lançada como rua');
select sim.confere('em Qualificado: vira de parceiro com a conferência pendente e prazo, como na Nova venda',
  (select origem = 'parceiro_pap' and conferencia_status = 'pendente' and conferencia_prazo_ate is not null and status = '0_qualificado'
     from public.vendas where id = :'v2'),
  (select coalesce(conferencia_status, '∅') || ' ' || status from public.vendas where id = :'v2'));

-- fora da porta, nada muda: parceiro → rua e troca direta continuam recusadas pelo gatilho
select sim.como('servico');
select sim.confere('edição direta de origem/parceiro (fora da porta) é recusada',
  sim.recusa(format($q$update public.vendas set origem = 'rua', parceiro_id = null where id = %L$q$, :'v1')) is not null
  and sim.recusa(format($q$update public.vendas set parceiro_id = %L where id = %L$q$, :'par1', :'v1')) is not null, '');
