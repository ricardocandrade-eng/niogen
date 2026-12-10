-- id: X238
-- titulo: Crédito aprovado pelo time (ficha ou extensão) numa venda de parceiro em Qualificado aprova junto a conferência pendente, com autor e evento; pendente não aprova, e conferência devolvida não é atropelada (0516)
-- tipo: atual
-- Caso L-1302 (Ricardo, 10/12): venda do parceiro Diego Infinity conduzida pela extensão; viabilidade, crédito e biometria gravaram,
-- mas a OS foi recusada ("a conferência de qualidade precisa estar aprovada antes de passar de Qualificado") e o botão de
-- aprovar fica na ficha, escondido. Ricardo: "Aprovar com o crédito".

select sim.como('servico');
select sim.lead_com_venda('Ari X238') as c1 \gset
select sim.venda(:'c1') as v1 \gset
select sim.lead_com_venda('Bel X238') as c2 \gset
select sim.venda(:'c2') as v2 \gset
select sim.lead_com_venda('Cid X238') as c3 \gset
select sim.venda(:'c3') as v3 \gset
select sim.lead_com_venda('Dora X238') as c4 \gset
select sim.venda(:'c4') as v4 \gset
select id as par from public.parceiros where status = 'ativo' order by id limit 1 \gset

-- v1, v2, v3 viram de parceiro em Qualificado (conferência pendente, como na Nova venda); v4 segue "rua"
select sim.como('backoffice');
select public.venda_trocar_parceiro(:'v1', :'par', 'X238');
select public.venda_trocar_parceiro(:'v2', :'par', 'X238');
select public.venda_trocar_parceiro(:'v3', :'par', 'X238');
select sim.como('servico');
set session_replication_role = replica;
update public.vendas set conferencia_status = 'devolvida', conferencia_motivo = 'sem_cobertura' where id = :'v3';
update public.vendas set origem = 'rua', parceiro_id = null, conferencia_status = null where id = :'v4';
set session_replication_role = origin;
select sim.confere('montagem: três vendas de parceiro em Qualificado (duas pendentes, uma devolvida) e uma "rua"',
  (select count(*) = 2 from public.vendas where id in (:'v1', :'v2') and origem = 'parceiro_pap' and conferencia_status = 'pendente' and status = '0_qualificado')
  and (select conferencia_status = 'devolvida' from public.vendas where id = :'v3')
  and (select origem = 'rua' and conferencia_status is null from public.vendas where id = :'v4'),
  (select string_agg(coalesce(origem, '∅') || ' ' || coalesce(conferencia_status, '∅') || ' ' || status, ' | ') from public.vendas where id in (:'v1', :'v2', :'v3', :'v4')));

select sim.como('backoffice');
select public.backoffice_momento(:'v1', 'credito', '{"resultado":"aprovado","origem":"extensao"}')::text as r1 \gset
select sim.confere('crédito aprovado (extensão) aprova a conferência pendente, com autor e hora, e a venda segue em Qualificado',
  (select conferencia_status = 'aprovada' and conferencia_por is not null and conferencia_em is not null and status = '0_qualificado'
     from public.vendas where id = :'v1'),
  (select coalesce(conferencia_status, '∅') || ' por ' || coalesce(conferencia_por::text, '∅') || ' ' || status from public.vendas where id = :'v1') || ' · ' || :'r1');
select sim.confere('fica o evento da conferência (pendente → aprovada) dizendo que foi com o crédito',
  exists (select 1 from public.eventos_venda where venda_id = :'v1' and tipo = 'conferencia'
           and detalhe ->> 'de' = 'pendente' and detalhe ->> 'para' = 'aprovada' and detalhe ->> 'obs' like '%crédito%'), '');
select sim.confere('a resposta do botão diz que a conferência foi aprovada', :'r1' like '%conferência do parceiro aprovada%', :'r1');

select public.backoffice_momento(:'v2', 'credito', '{"resultado":"pendente"}');
select sim.confere('crédito pendente não aprova a conferência',
  (select conferencia_status = 'pendente' from public.vendas where id = :'v2'),
  (select conferencia_status from public.vendas where id = :'v2'));

select public.backoffice_momento(:'v3', 'credito', '{"resultado":"so_cartao"}');
select sim.confere('conferência devolvida ao parceiro não é atropelada pelo crédito',
  (select conferencia_status = 'devolvida' from public.vendas where id = :'v3'),
  (select conferencia_status from public.vendas where id = :'v3'));

select public.backoffice_momento(:'v4', 'credito', '{"resultado":"aprovado"}');
select sim.confere('venda "rua" não ganha conferência',
  (select conferencia_status is null from public.vendas where id = :'v4'),
  (select coalesce(conferencia_status, '∅') from public.vendas where id = :'v4'));
select sim.fila_rodar();
