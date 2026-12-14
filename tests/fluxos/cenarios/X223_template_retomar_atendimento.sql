-- id: X223
-- titulo: 0502 (Ricardo, 05/12: "Coloque os templates na lista do Niogen de respostas rápidas" / "Esse nio_oportunidade_retomada não está no niogen. Confere"): template com var2_atendente sai pela conversa com {{1}} = cliente e {{2}} = 1º nome de quem envia; template de 1 variável segue igual; template de 2 variáveis sem a marcação segue recusado
-- tipo: atual
select sim.lead_com_venda('Gil X223') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'assumir');
select sim.fila_rodar();

-- a Meta aprovou (na cópia, à mão)
select sim.como('servico');
update public.config_templates_waba set status = 'APPROVED' where nome in ('nio_retomar_atendimento', 'nio_tecnico_a_caminho', 'nio_retomada_lead_d7');
select sim.confere('o novo e o da oportunidade estão marcados com var2_atendente',
  (select count(*) from public.config_templates_waba where var2_atendente and nome in ('nio_retomar_atendimento', 'nio_oportunidade_retomada')) = 2, null);
-- 13/12: a categoria não é conferida — quem decide é a Meta (a 0502 mandou UTILITY; no ar está MARKETING)
select sim.confere('o novo tem os dois botões',
  (select botoes = '["Pode falar", "Me chama depois"]'::jsonb from public.config_templates_waba where nome = 'nio_retomar_atendimento'), null);

-- 1) o template novo sai, com {{2}} = quem envia
select sim.como('backoffice');
select public.backoffice_responder(:'c', '', false, 'nio_retomar_atendimento') ->> 'ok' as r1 \gset
select sim.como('servico');
select a.payload as p1 from public.chatwoot_acoes a where a.conversa_id = :'c' and a.payload ->> 'template' = 'nio_retomar_atendimento' order by a.id desc limit 1 \gset
select sim.confere('o template foi para a fila do Chatwoot', :'r1' = 'true' and :'p1' is not null, :'r1');
select sim.confere('{{1}} é o cliente e {{2}} é o 1º nome de quem enviou',
  (:'p1'::jsonb #>> '{template_params,processed_params,body,1}') <> ''
  and (:'p1'::jsonb #>> '{template_params,processed_params,body,2}') <> ''
  and position(' ' in (:'p1'::jsonb #>> '{template_params,processed_params,body,2}')) = 0, :'p1');
select sim.confere('o texto que fica na conversa não tem variável sobrando e traz o número de apoio',
  (:'p1'::jsonb ->> 'content') not like '%{{%' and (:'p1'::jsonb ->> 'content') like '%(32) 92003-5815%', :'p1'::jsonb ->> 'content');

-- 2) o da oportunidade, que estava fora do menu, agora sai pela conversa também
select sim.como('backoffice');
select public.backoffice_responder(:'c', '', false, 'nio_oportunidade_retomada') ->> 'ok' as r2 \gset
select sim.confere('nio_oportunidade_retomada sai pela conversa', :'r2' = 'true', :'r2');

-- 3) template de 1 variável: igual a antes (só o {{1}})
select public.backoffice_responder(:'c', '', false, 'nio_retomada_lead_d7') ->> 'ok' as r3 \gset
select sim.como('servico');
select sim.confere('template de 1 variável manda só o {{1}}',
  :'r3' = 'true' and (select (a.payload #> '{template_params,processed_params,body}') ? '2' = false from public.chatwoot_acoes a
     where a.conversa_id = :'c' and a.payload ->> 'template' = 'nio_retomada_lead_d7' order by a.id desc limit 1), :'r3');

-- 4) 2 variáveis sem a marcação: a mesma recusa de antes
select sim.como('backoffice');
select sim.confere('2 variáveis sem var2_atendente continua recusado',
  sim.recusa(format('select public.backoffice_responder(%L, %L, false, %L)', :'c', '', 'nio_tecnico_a_caminho')) like '%precisa de mais dados%',
  sim.recusa(format('select public.backoffice_responder(%L, %L, false, %L)', :'c', '', 'nio_tecnico_a_caminho')));
