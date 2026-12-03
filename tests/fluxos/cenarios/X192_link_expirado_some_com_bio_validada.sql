-- id: X192
-- titulo: Caso L-82 (03/12): a Nio dispensou a biometria (venda validada), mas o link antigo do GED360 expirou e o card Agora seguia com "Link da biometria expirou · pedir novo link à Nio" sem jeito de tirar — agora "LINK EXPIRADO" em venda com biometria validada sai sozinho (antes ou depois da validação); com a biometria pendente, continua alertando
-- tipo: atual
select sim.lead_pronto('Link X192') as a \gset
select sim.time_no_chatwoot(:'a', '{"agente":"Atendente"}');
select sim.time_fala_no_chatwoot(:'a', 'Oi, sou do time. Vou rodar seu crédito.');
select sim.como('backoffice');
select public.lead_registrar_consulta(:'a', 'credito', 'aprovado_todas');
select sim.fila_rodar();
select sim.confere('a venda nasceu (crédito aprovado com o time)', sim.venda(:'a') is not null, null);

-- o link sai e expira com a biometria pendente: o alerta aparece (é real)
select public._so_digitos(cliente_cpf_cnpj) as cpfa from public.vendas where id = sim.venda(:'a') \gset
select to_char(now() at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI') as agora \gset
select sim._servico();
select public.ged360_registrar(jsonb_build_array(jsonb_build_object('protocolo', 'X192A' || sim._conv(:'a'), 'cpf_cnpj', :'cpfa',
  'data_envio', :'agora', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK ENVIADO')));
select public.ged360_registrar(jsonb_build_array(jsonb_build_object('protocolo', 'X192A' || sim._conv(:'a'), 'cpf_cnpj', :'cpfa',
  'data_envio', :'agora', 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK EXPIRADO')));
select sim.fila_rodar();
select sim.confere('biometria pendente e link expirado: o alerta está aberto',
  exists (select 1 from public.v_venda_andamento where venda_id = sim.venda(:'a') and bio_alerta like 'Link da biometria expirou%'),
  (select coalesce(bio_alerta, '—') || ' · ' || coalesce(bio_resultado, '—') from public.v_venda_andamento where venda_id = sim.venda(:'a')));

-- a Nio dispensa a biometria (admin): o alerta do link vencido sai sozinho
select sim.como('admin');
select public.backoffice_momento(sim.venda(:'a'), 'biometria', '{"resultado":"dispensada","motivo":"sistema de biometria da Nio fora do ar"}');
select sim.fila_rodar();
select sim.confere('a biometria ficou validada (dispensada)',
  (select biometria_status from public.vendas where id = sim.venda(:'a')) in ('validada', 'dispensada'),
  (select biometria_status from public.vendas where id = sim.venda(:'a')));
select sim.confere('com a biometria validada o alerta "Link expirado" saiu (visto pelo sistema)',
  not exists (select 1 from public.v_venda_andamento where venda_id = sim.venda(:'a') and bio_alerta is not null),
  (select coalesce(bio_alerta, '—') from public.v_venda_andamento where venda_id = sim.venda(:'a')));

-- outro link velho que expira DEPOIS da validação também nasce visto
select sim._servico();
select public.ged360_registrar(jsonb_build_array(jsonb_build_object('protocolo', 'X192B' || sim._conv(:'a'), 'cpf_cnpj', :'cpfa',
  'data_envio', to_char((now() + interval '1 minute') at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'), 'tipo_servico', 'BIOMETRIA', 'resultado', 'LINK EXPIRADO')));
select sim.fila_rodar();
select sim.confere('link expirado lido depois da validação não abre alerta',
  not exists (select 1 from public.nio_biometria where venda_id = sim.venda(:'a') and alerta is not null and alerta_visto_em is null),
  (select string_agg(protocolo || ':' || coalesce(alerta, '—') || ' visto ' || coalesce(alerta_visto_em::text, 'não'), ' | ') from public.nio_biometria where venda_id = sim.venda(:'a')));
