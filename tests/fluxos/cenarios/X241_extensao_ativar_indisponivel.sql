-- id: X241
-- titulo: Extensão e aviso "para ativar" (0519): a venda com viabilidade "indisponível" (o portal não decidiu, ex.: unidade a confirmar) fica na lista da extensão e no aviso; só a sem viabilidade sai
-- tipo: atual
-- Ricardo, 10/12: "Corrige também a lista da extensão e o aviso para ativar" (L-1305).

select sim.lead_com_venda('Rui Lemos X241') as c \gset
select sim._servico();
update public.vendas
   set cep = '36010000', numero = '241', ponto_referencia = 'perto da praça', cliente_cpf_cnpj = coalesce(nullif(btrim(cliente_cpf_cnpj), ''), '52998224725'),
       cliente_whatsapp = coalesce(nullif(btrim(cliente_whatsapp), ''), '5532990002410'), cliente_email = 'rui.x241@exemplo.com',
       plano_id = (select id from public.config_planos order by id limit 1), forma_pagamento = 'boleto', instalacao_preferencia = 'manhã',
       nio_pedido = null, nio_viab_resultado = 'indisponivel', credito_resultado = null, biometria_status = 'nao_enviada',
       biometria_link_enviado_em = null, biometria_dispensada_em = null
 where id = sim.venda(:'c');

create or replace function pg_temp.no_aviso(p_venda uuid) returns boolean language plpgsql as $f$
declare a jsonb; r boolean;
begin
  perform sim.como('backoffice');
  perform set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
  a := public.ativar_aviso();
  r := exists (select 1 from jsonb_array_elements(a -> 'prontas') x where x ->> 'venda_id' = p_venda::text);
  perform sim._servico();
  perform set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
  return r;
end $f$;
create or replace function pg_temp.pronta(p_venda uuid) returns text language plpgsql as $f$
declare g text;
begin
  perform sim.como('backoffice');
  perform set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
  select x.grupo into g from public.portal_prontas() x where x.venda_id = p_venda;
  perform sim._servico();
  perform set_config('request.jwt.claim.sub', coalesce(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''), false);
  return coalesce(g, 'fora');
end $f$;

-- 1) indisponível: na lista e no aviso
select sim.confere('indisponível: na lista da extensão, para ativar', pg_temp.pronta(sim.venda(:'c')) = 'ativar', pg_temp.pronta(sim.venda(:'c')));
select sim.confere('indisponível: no aviso "para ativar", com a hora de pronta',
  pg_temp.no_aviso(sim.venda(:'c')) and (select pronta_portal_em is not null from public.vendas where id = sim.venda(:'c')), '');

-- 2) sem viabilidade: continua fora
update public.vendas set nio_viab_resultado = 'sem_viabilidade' where id = sim.venda(:'c');
select sim.confere('sem viabilidade: fora da lista da extensão', pg_temp.pronta(sim.venda(:'c')) = 'fora', pg_temp.pronta(sim.venda(:'c')));
select sim.confere('sem viabilidade: fora do aviso', not pg_temp.no_aviso(sim.venda(:'c')), '');
