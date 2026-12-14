-- id: X259
-- titulo: 0539/0540 (Ricardo, 14/12): Pedidos à Nio › Biometrias pendentes traz toda venda que espera o cliente fazer a biometria (ou com crédito aprovado e link não enviado), com a leitura do GED360; "Ativar sem biometria" é só do admin, tira da lista e devolve a venda às prontas para o portal
-- tipo: atual
create or replace function pg_temp.na_lista(p_venda uuid) returns jsonb language sql as $f$
  select x from jsonb_array_elements(public.nio_biometrias_pendentes() -> 'itens') x where x ->> 'venda_id' = p_venda::text $f$;

select sim.lead_com_venda('Rui X259') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'credito', '{"resultado":"aprovado"}')::text as r \gset
select sim.confere('0540: crédito aprovado e link não enviado: aparece, marcado como sem link',
  (pg_temp.na_lista(sim.venda(:'c')) ->> 'sem_link')::boolean and pg_temp.na_lista(sim.venda(:'c')) ->> 'credito_em' is not null,
  coalesce(pg_temp.na_lista(sim.venda(:'c'))::text, 'fora da lista'));
select sim.lead_com_venda('Eva X259') as s \gset
select sim.como('backoffice');
select sim.confere('sem crédito gravado: fica fora', pg_temp.na_lista(sim.venda(:'s')) is null);

-- 1) a Nio mandou dois links; vale a leitura do mais novo
select sim._servico();
insert into public.nio_biometria (protocolo, cpf_cnpj, resultado, venda_id, data_envio, ultima_leitura)
values ('X259-1-' || sim._conv(:'c'), '00000000000', 'LINK EXPIRADO', sim.venda(:'c'), now() - interval '2 days', now()),
       ('X259-2-' || sim._conv(:'c'), '00000000000', 'LINK ENVIADO', sim.venda(:'c'), now() - interval '1 hour', now());
update public.vendas set biometria_status = 'pendente', biometria_link_enviado_em = now() - interval '2 days' where id = sim.venda(:'c');
select sim.como('backoffice');
select coalesce(pg_temp.na_lista(sim.venda(:'c')), '{}')::text as i \gset
select sim.confere('link enviado: aparece uma vez, com o lead e a leitura mais nova do GED360',
  (select count(*) = 1 from jsonb_array_elements(public.nio_biometrias_pendentes() -> 'itens') x where x ->> 'venda_id' = sim.venda(:'c')::text)
  and not (:'i'::jsonb ->> 'sem_link')::boolean and :'i'::jsonb ->> 'ged_resultado' = 'LINK ENVIADO' and :'i'::jsonb ->> 'lead_numero' is not null
  and (:'i'::jsonb ->> 'enviado_em')::timestamptz > now() - interval '2 hours', :'i');

-- 2) quem não espera o cliente fica fora
select sim._servico();
update public.vendas set biometria_status = 'com_risco' where id = sim.venda(:'c');
select sim.como('backoffice');
select sim.confere('com risco: o cliente já fez, fica fora', pg_temp.na_lista(sim.venda(:'c')) is null);
select sim._servico();
update public.vendas set biometria_status = 'pendente' where id = sim.venda(:'c');

-- 3) a queda do sistema da Nio vem junto (o radar está desligado desde 18/11: a queda entra direto na tabela)
select sim.como('backoffice');
select sim.confere('sem queda aberta: nulo', (public.nio_biometrias_pendentes() -> 'queda') = 'null'::jsonb
  or exists (select 1 from public.biometria_quedas where fim is null));
select sim._servico();
insert into public.biometria_quedas (inicio, origem, confirmada_em) values (now() - interval '1 hour', 'manual', now());
select sim.como('backoffice');
select sim.confere('queda marcada: vem com o início', public.nio_biometrias_pendentes() #>> '{queda,inicio}' is not null,
  (public.nio_biometrias_pendentes() -> 'queda')::text);

-- 4) ativar sem biometria: backoffice não, admin sim
select sim.confere('backoffice não ativa sem biometria',
  coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'biometria', '{"resultado":"dispensada"}')$q$, sim.venda(:'c'))), '') like '%admin%');
select sim.como('admin');
select sim.confere('admin sem motivo: a porta pede o motivo',
  coalesce(sim.recusa(format($q$select public.backoffice_momento(%L, 'biometria', '{"resultado":"dispensada"}')$q$, sim.venda(:'c'))), '') like 'MOTIVO_ADMIN%');
select public.backoffice_momento(sim.venda(:'c'), 'biometria', '{"resultado":"dispensada","motivo":"Sistema de biometria da Nio fora do ar"}')::text as r \gset
select sim.confere('admin ativa: sai da lista e fica o registro com autor e queda',
  pg_temp.na_lista(sim.venda(:'c')) is null
  and (select biometria_status = 'validada' and biometria_dispensada_por is not null from public.vendas where id = sim.venda(:'c'))
  and exists (select 1 from public.eventos_venda where venda_id = sim.venda(:'c') and tipo = 'biometria_dispensada' and detalhe ->> 'queda_id' is not null));
select sim.confere('a venda volta para "Prontas para o portal" da extensão',
  exists (select 1 from public.portal_prontas() where venda_id = sim.venda(:'c') and grupo = 'ativar'));

-- 5) vendedor não vê
select sim.como('vendedor');
select sim.confere('vendedor não lê a lista', sim.recusa('select public.nio_biometrias_pendentes()') is not null);
select sim._servico();
