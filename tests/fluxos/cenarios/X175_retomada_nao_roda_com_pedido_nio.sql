-- id: X175
-- titulo: 0456 (Ricardo, 01/12: "Pode barrar a Retomada para quem tem pedido Nio"): Saída "Já tem pedido Nio" (CPF ou endereço) não liga a Retomada, e a Retomada que já estava aberta termina sem mandar mais nada
-- tipo: atual
update public.config_templates_waba set status = 'PENDING' where nome like 'nio_retomada_d3_%';
-- 1) caso L-135: saiu como "Sem resposta" (a Retomada começou) e depois o motivo foi corrigido para "pedido Nio no CPF"
select sim.lead_com_venda('Aberta X175') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'assumir');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_responder(:'c', 'Oi! Consegue me mandar a foto do documento?');
select sim.fila_rodar();
select sim.passa(:'c', '2 days');
select sim.como('backoffice');
select public.lead_sair(:'c', sim.venda(:'c'), 'sem_resposta', null, null, null, false);
select sim.confere('a Retomada começou com o "Sem resposta"', (select retomada_desde is not null and retomada_fim_em is null from public.mari_conversas where id = :'c'),
  (select row(retomada_desde, retomada_fim)::text from public.mari_conversas where id = :'c'));
select public.lead_sair(:'c', sim.venda(:'c'), 'pedido_nio_cpf', null, null, null, false);
select sim.fila_rodar();
select sim.como('servico');
select sim.passa(:'c', '2 days');
select sim.fila_rodar();
select public._retomada_tick(sim.meio_dia());
select sim.fila_rodar();
select sim.confere('com pedido Nio a Retomada termina', (select retomada_fim like 'não liga:%' from public.mari_conversas where id = :'c'),
  (select row(retomada_passo, retomada_fim_em, retomada_fim)::text from public.mari_conversas where id = :'c'));
select sim.confere('e nenhuma mensagem da Retomada sai', not exists (select 1 from public.chatwoot_acoes a where a.conversa_id = :'c'
  and a.momento = 'retomada' and a.tipo = 'mensagem'), 'saiu mensagem');
select sim.confere('o lead continua na Saída por pedido Nio', sim.lead_de(:'c') ->> 'saida' = 'pedido_nio_cpf', sim.lead_de(:'c')::text);
select sim.passa(:'c', '6 days');
select sim.fila_rodar();
select public._retomada_tick(sim.meio_dia());
select sim.fila_rodar();
select sim.confere('dias depois, continua sem mensagem', not exists (select 1 from public.chatwoot_acoes a where a.conversa_id = :'c'
  and a.momento = 'retomada' and a.tipo = 'mensagem'), 'saiu mensagem');

-- 2) a função que decide: os dois motivos não ligam a Retomada; "Sem resposta" continua ligando
select sim.lead_pronto('Endereco X175') as c2 \gset
select sim.como('backoffice');
select public.lead_sair(:'c2', null, 'pedido_nio_endereco');
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('pedido Nio no endereço: a Retomada não liga', (select public._retomada_nao_liga(m) is not null from public.mari_conversas m where m.id = :'c2'),
  (select coalesce(public._retomada_nao_liga(m), 'liga') from public.mari_conversas m where m.id = :'c2'));
select sim.confere('e não começou', (select retomada_desde is null from public.mari_conversas where id = :'c2'), 'começou');
select sim.confere('"Sem resposta" continua ligando', (select liga from public.config_retomada where chave = 'sem_resposta'), 'desligou');
