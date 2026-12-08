-- id: X231
-- titulo: Aviso "N para ativar" (0509): sai do aviso a venda sem viabilidade, a de crédito negado, a que espera a biometria do cliente e a que tem pendência do cliente; biometria validada volta com a hora de agora
-- tipo: atual
-- Ricardo, 07/12: "Alinha o aviso 'N para ativar' também" (mesma regra do grupo "ativar" da extensão, 0508).

select sim.lead_com_venda('Lia Prado X231') as c \gset
select sim._servico();
update public.vendas
   set cep = '36010000', numero = '231', ponto_referencia = 'perto da praça', cliente_cpf_cnpj = coalesce(nullif(btrim(cliente_cpf_cnpj), ''), '52998224725'),
       cliente_whatsapp = coalesce(nullif(btrim(cliente_whatsapp), ''), '5532990002310'), cliente_email = 'lia.x231@exemplo.com',
       plano_id = (select id from public.config_planos order by id limit 1), forma_pagamento = 'boleto', instalacao_preferencia = 'manhã',
       nio_pedido = null, nio_viab_resultado = 'viavel', credito_resultado = 'aprovado', biometria_status = 'nao_enviada',
       biometria_link_enviado_em = null, biometria_dispensada_em = null
 where id = sim.venda(:'c');

create or replace function pg_temp.no_aviso(p_venda uuid) returns boolean language plpgsql as $f$
declare a jsonb; r boolean;
begin
  perform sim.como('backoffice');
  a := public.ativar_aviso();
  r := exists (select 1 from jsonb_array_elements(a -> 'prontas') x where x ->> 'venda_id' = p_venda::text);
  perform sim._servico();
  return r;
end $f$;

select sim.confere('viável, crédito aprovado e dados completos: está no aviso, com a hora de pronta',
  pg_temp.no_aviso(sim.venda(:'c')) and (select pronta_portal_em is not null from public.vendas where id = sim.venda(:'c')), '');

-- 1) sem viabilidade
update public.vendas set nio_viab_resultado = 'sem_viabilidade' where id = sim.venda(:'c');
select sim.confere('sem viabilidade: sai do aviso e perde a hora de pronta',
  not pg_temp.no_aviso(sim.venda(:'c')) and (select pronta_portal_em is null from public.vendas where id = sim.venda(:'c')), '');
update public.vendas set nio_viab_resultado = 'viavel' where id = sim.venda(:'c');
select sim.confere('voltou a viável: volta ao aviso', pg_temp.no_aviso(sim.venda(:'c')), '');

-- 2) crédito negado
update public.vendas set credito_resultado = 'negado' where id = sim.venda(:'c');
select sim.confere('crédito negado: sai do aviso', not pg_temp.no_aviso(sim.venda(:'c')), '');
update public.vendas set credito_resultado = 'so_cartao' where id = sim.venda(:'c');
select sim.confere('aprovado só no cartão: está no aviso', pg_temp.no_aviso(sim.venda(:'c')), '');

-- 3) biometria enviada: espera o cliente; validada: volta com a hora de agora
update public.vendas set pronta_portal_em = now() - interval '3 hours' where id = sim.venda(:'c');
update public.vendas set biometria_status = 'pendente', biometria_link_enviado_em = now() where id = sim.venda(:'c');
select sim.confere('link da biometria enviado: sai do aviso', not pg_temp.no_aviso(sim.venda(:'c')), '');
update public.vendas set biometria_status = 'validada', biometria_validada_em = now() where id = sim.venda(:'c');
select sim.confere('biometria validada: volta ao aviso com a hora de agora (não a de 3 h atrás)',
  pg_temp.no_aviso(sim.venda(:'c'))
  and (select pronta_portal_em > now() - interval '5 minutes' from public.vendas where id = sim.venda(:'c')),
  (select pronta_portal_em::text from public.vendas where id = sim.venda(:'c')));

-- 4) pendência que depende do cliente
insert into public.venda_pendencias (venda_id, parceiro_id, motivo, quem_destrava, revisar_em)
values (sim.venda(:'c'), 'dharma', 'outro', 'cliente', current_date + 1);
select sim.confere('pendência aberta do cliente: sai do aviso', not pg_temp.no_aviso(sim.venda(:'c')), '');
update public.venda_pendencias set encerrada_em = now(), resultado = 'destravou' where venda_id = sim.venda(:'c') and encerrada_em is null;
select sim.confere('pendência encerrada: volta ao aviso', pg_temp.no_aviso(sim.venda(:'c')), '');
