-- id: X243
-- titulo: A escada só passa de Viabilidade com o "viável" do portal, e passa assim que ele chega (10/12, L-1308 e L-1307); status, vez e situação não mudam (0521)
-- tipo: atual
select sim.lead_pronto('Lia X243') as c \gset
select sim._servico();
-- partida: portal viável e o cliente viu os planos = Pré-qualificado
update public.mari_conversas set funil_etapa = 'viu_planos' where id = :'c';
select sim.confere('partida: viu os planos com o portal viável = Pré-qualificado',
  (select funil_etapa from public.mari_conversas where id = :'c') = 'viu_planos' and sim.lead_de(:'c') ->> 'etapa' = 'pre_qualificado', sim.lead_de(:'c')::text);
select coalesce(sim.lead_de(:'c') ->> 'status', '') as st0, coalesce(sim.lead_de(:'c') ->> 'vez', '') as vez0 \gset
select coalesce((select situacao from public.v_lead_situacao where conversa_id = :'c'), '') as sit0 \gset

-- L-1308: viu os planos, o DFV diz 200 m e o portal respondeu "sem viabilidade"
update public.mari_conversas set cobertura_decisao = 'elegivel_200m', nio_viab_resultado = 'sem_viabilidade' where id = :'c';
select sim.confere('viu os planos e o portal disse não: a escada fica em Viabilidade',
  (select funil_etapa from public.mari_conversas where id = :'c') = 'viu_planos' and sim.lead_de(:'c') ->> 'etapa' = 'viabilidade', sim.lead_de(:'c')::text);
select sim.confere('…e o status, a vez e a situação são os de antes (a Live não muda)',
  coalesce(sim.lead_de(:'c') ->> 'status', '') = :'st0' and coalesce(sim.lead_de(:'c') ->> 'vez', '') = :'vez0'
  and coalesce((select situacao from public.v_lead_situacao where conversa_id = :'c'), '') = :'sit0',
  :'st0' || ' · ' || :'vez0' || ' · ' || :'sit0' || ' → ' || sim.lead_de(:'c')::text);

-- o portal não decidiu ("indisponível") ou ainda nem foi consultado: também é Viabilidade
update public.mari_conversas set nio_viab_resultado = 'indisponivel' where id = :'c';
select sim.confere('portal indisponível: Viabilidade', sim.lead_de(:'c') ->> 'etapa' = 'viabilidade', sim.lead_de(:'c')::text);
update public.mari_conversas set nio_viab_resultado = null, nio_viab_em = null, cobertura_decisao = null where id = :'c';
select sim.confere('portal nunca consultado: Viabilidade', sim.lead_de(:'c') ->> 'etapa' = 'viabilidade', sim.lead_de(:'c')::text);

-- o "viável" chega: sobe para Pré-qualificado
update public.mari_conversas set nio_viab_resultado = 'viavel', nio_viab_em = now() where id = :'c';
select sim.confere('o viável chegou: Pré-qualificado', sim.lead_de(:'c') ->> 'etapa' = 'pre_qualificado', sim.lead_de(:'c')::text);

-- o inverso (L-1307): tem CEP, ainda não viu os planos
select sim.lead_novo('Ivo X243') as c2 \gset
select sim._servico();
update public.mari_conversas set cep = '36010000', numero = '10', cidade = 'Juiz de Fora', uf = 'MG', dentro_area = true, funil_etapa = 'viavel' where id = :'c2';
select sim.confere('tem CEP e o portal ainda não respondeu: Viabilidade',
  (select funil_etapa from public.mari_conversas where id = :'c2') = 'viavel' and sim.lead_de(:'c2') ->> 'etapa' = 'viabilidade', sim.lead_de(:'c2')::text);
select coalesce(sim.lead_de(:'c2') ->> 'status', '') as st2, coalesce(sim.lead_de(:'c2') ->> 'vez', '') as vez2 \gset
update public.mari_conversas set nio_viab_resultado = 'viavel', nio_viab_em = now() where id = :'c2';
select sim.confere('o portal disse viável antes de o cliente ver os planos: Viabilidade feita, a escada vai a Pré-qualificado',
  sim.lead_de(:'c2') ->> 'etapa' = 'pre_qualificado', sim.lead_de(:'c2')::text);
select sim.confere('…com o status e a vez de antes',
  coalesce(sim.lead_de(:'c2') ->> 'status', '') = :'st2' and coalesce(sim.lead_de(:'c2') ->> 'vez', '') = :'vez2', :'st2' || ' · ' || :'vez2' || ' → ' || sim.lead_de(:'c2')::text);

-- sem CEP: Atendimento
select sim.lead_novo('Ana X243') as c3 \gset
select sim.confere('sem CEP: Atendimento', sim.lead_de(:'c3') ->> 'etapa' = 'atendimento', sim.lead_de(:'c3')::text);

-- o que já valia continua: Qualificado só pelos 200 m pede conferir, vez do time (B5)
select sim.lead_com_venda('Tom X243') as c4 \gset
select sim._servico();
update public.mari_conversas set cobertura_decisao = 'elegivel_200m', nio_viab_resultado = 'sem_viabilidade' where id = :'c4';
update public.vendas set nio_viab_resultado = 'sem_viabilidade' where id = sim.venda(:'c4');
select sim.confere('qualificado só pelos 200 m: Viabilidade, conferir 200 m, vez do time',
  sim.lead_de(:'c4') ->> 'etapa' = 'viabilidade' and sim.lead_de(:'c4') ->> 'status' = 'conferir_200m' and sim.lead_de(:'c4') ->> 'vez' = 'time', sim.lead_de(:'c4')::text);
