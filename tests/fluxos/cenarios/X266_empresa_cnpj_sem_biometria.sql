-- id: X266
-- titulo: 0548 (Ricardo 15/12, L-1376: "não consegui gravar o CNPJ na ficha" · "para Empresa, o portal não envia link para biometria. Pula essa etapa"): venda com plano de empresas fecha a OS sem biometria; o CNPJ, o CPF do sócio e MEI/Empresa gravam antes e depois da OS; pessoa segue com a biometria obrigatória
-- tipo: atual
select sim.lead_pronto('Empresa X266') as a \gset
select sim._servico();
-- como o L-1376: a conversa ficou "varejo", com o CPF de quem falou e plano da linha Empresas
update public.mari_conversas set plano_escolhido = 'E-REG-FIBRA' where id = :'a';
select sim.mari_handoff(:'a', 'dados_completos', '{}'::jsonb);
select sim.fila_rodar();
select sim.confere('a venda nasce de empresa pelo plano', (select segmento = 'NMEI' from public.vendas where id = sim.venda(:'a')),
  (select segmento from public.vendas where id = sim.venda(:'a')));
select public._so_digitos(cliente_cpf_cnpj) as cpfa from public.vendas where id = sim.venda(:'a') \gset

select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'a'), 'credito', '{"resultado":"aprovado"}')::text as r1 \gset
select sim.confere('crédito aprovado: biometria dispensada sozinha, com motivo e evento',
  (select biometria_status = 'validada' and biometria_dispensa_motivo like 'empresa%' and biometria_validada_em is not null from public.vendas where id = sim.venda(:'a'))
  and (select count(*) from public.eventos_venda where venda_id = sim.venda(:'a') and tipo = 'biometria_dispensada') = 1,
  (select biometria_status || coalesce(biometria_dispensa_motivo, '—') from public.vendas where id = sim.venda(:'a')));
select sim.confere('a resposta do crédito não manda esperar biometria', :'r1' !~ 'link da Nio', :'r1');
select sim.confere('o aviso ao cliente e a nota não falam de link de biometria',
  not exists (select 1 from public.chatwoot_acoes where conversa_id = :'a' and momento = 'credito' and payload::text ~* 'link da (biometria|Nio)'),
  (select string_agg(payload::text, ' | ') from public.chatwoot_acoes where conversa_id = :'a' and momento = 'credito'));
select sim.confere('a situação é abrir a OS, não a biometria', (select situacao from public.lead_estado where conversa_id = :'a') !~ 'biometria',
  (select situacao from public.lead_estado where conversa_id = :'a'));
select sim.confere('a porta libera "Gravar OS e agenda"',
  coalesce((public.porta_botoes(:'a', sim.venda(:'a')) -> 'eventos' -> 'momento:os_agendar' ->> 'ok')::boolean, false),
  left(public.porta_botoes(:'a', sim.venda(:'a'))::text, 600));

-- a OS grava direto, sem passar pela biometria
select public.backoffice_momento(sim.venda(:'a'), 'os_agendar', jsonb_build_object('os', '8' || lpad(sim._conv(:'a'), 7, '0'),
  'dia', to_char(now() + interval '2 days', 'YYYY-MM-DD'), 'periodo', '08:00', 'forma', 'boleto', 'origem', 'extensao', 'sem_aviso', true))::text as r2 \gset
select sim.confere('OS gravada', (select status = '2_aguardando_instalacao' and nio_os is not null from public.vendas where id = sim.venda(:'a')), :'r2');
select sim.confere('e a resposta não fala de link de biometria', :'r2' !~ 'link da biometria', :'r2');

-- CNPJ depois da OS: completa o documento
select sim.confere('CNPJ com dígito errado é recusado',
  coalesce(sim.recusa(format('select public.venda_empresa_gravar(%L, %L)', sim.venda(:'a'), '11222333000180')), '') ~ 'CNPJ inválido', '');
select public.venda_empresa_gravar(sim.venda(:'a'), '11.222.333/0001-81', null, true)::text as r3 \gset
select sim.confere('CNPJ gravado com a OS aberta; o CPF que era o titular vira o do sócio; MEI',
  (select cliente_cpf_cnpj = '11222333000181' and cliente_cpf_socio = :'cpfa' and segmento = 'MEI' and nio_os is not null from public.vendas where id = sim.venda(:'a')), :'r3');
select sim.confere('a conversa acompanha', (select segmento = 'empresas' and mei from public.mari_conversas where id = :'a'), '');
select sim.confere('a extensão recebe tipo, empresa e sócio',
  (select d -> 'cliente' ->> 'tipo' = 'CNPJ' and (d -> 'cliente' ->> 'empresa')::boolean and d -> 'cliente' ->> 'cpf_socio' = :'cpfa' from (select public.dados_portal(sim.venda(:'a')) d) x),
  public.dados_portal(sim.venda(:'a'))::text);
select sim.confere('outro CNPJ depois da OS é recusado',
  coalesce(sim.recusa(format('select public.venda_empresa_gravar(%L, %L)', sim.venda(:'a'), '11444777000161')), '') ~ 'outro CNPJ', '');
select sim.confere('corrigir MEI → Empresa com o mesmo CNPJ passa', (public.venda_empresa_gravar(sim.venda(:'a'), '11222333000181', null, false) ->> 'segmento') = 'NMEI', '');

-- pessoa: nada muda
select sim.lead_com_venda('Pessoa X266') as p \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'p'), 'credito', '{"resultado":"aprovado"}');
select sim.confere('pessoa: a biometria continua em aberto', (select coalesce(biometria_status, 'nao_enviada') <> 'validada' and segmento = 'PF' from public.vendas where id = sim.venda(:'p')), '');
select sim.confere('pessoa: OS sem biometria é recusada', sim.recusa(format('select public.backoffice_momento(%L, %L, %L)', sim.venda(:'p'), 'os_agendar',
  jsonb_build_object('os', '89999999', 'dia', to_char(now() + interval '2 days', 'YYYY-MM-DD'), 'periodo', '08:00', 'forma', 'boleto')::text)) is not null, '');
-- virou empresa antes da OS → dispensada; voltou a ser pessoa → biometria exigida de novo
select public.venda_empresa_gravar(sim.venda(:'p'), '11444777000161');
select sim.confere('CNPJ antes da OS: dispensa a biometria', (select biometria_status = 'validada' from public.vendas where id = sim.venda(:'p')), '');
select sim._servico();
update public.vendas set segmento = 'PF', cliente_cpf_cnpj = :'cpfa' where id = sim.venda(:'p');
select sim.confere('voltou a pessoa antes da OS: a dispensa cai', (select biometria_status = 'nao_enviada' and biometria_dispensada_em is null from public.vendas where id = sim.venda(:'p')), '');
-- só admin/backoffice
select sim.como('servico');
select sim.confere('sem perfil não grava', sim.recusa(format('select public.venda_empresa_gravar(%L, %L)', sim.venda(:'p'), '11444777000161')) is not null, '');
-- OS de pessoa não vira CNPJ depois
select sim.venda_pronta('Pessoa OS X266') as q \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'q'), 'os_agendar', jsonb_build_object('os', '8' || lpad(sim._conv(:'q'), 7, '0'),
  'dia', to_char(now() + interval '2 days', 'YYYY-MM-DD'), 'periodo', '08:00', 'forma', 'boleto', 'sem_aviso', true));
select sim.confere('OS com plano de pessoa: o CNPJ não entra por aqui',
  coalesce(sim.recusa(format('select public.venda_empresa_gravar(%L, %L)', sim.venda(:'q'), '11444777000161')), '') ~ 'plano de pessoa', '');
select sim.como('servico');
select sim.fila_rodar();
