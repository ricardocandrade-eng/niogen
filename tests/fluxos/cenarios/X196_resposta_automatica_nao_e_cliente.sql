-- id: X196
-- titulo: Caso L-186 (03/12, 0481): a resposta automática do WhatsApp Business do cliente (menu "1 – Agendamentos…") chegou logo depois da Retomada e fechou a Retomada como se o cliente tivesse respondido — o lead ficou 15 dias parado. Agora ela vira nota do sistema, a Mari fica calada e a Retomada segue; a fala de verdade do cliente fecha a Retomada como sempre
-- tipo: atual

-- 1) Saída "Sem resposta" → Retomada ligada (como no X13)
select sim.lead_com_venda('Paula X196') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'assumir');
select sim.fila_rodar();
select sim.como('backoffice');
select public.backoffice_responder(:'c', 'Oi! Consegue me mandar a foto do documento?');
select sim.fila_rodar();
select sim.passa(:'c', '2 days');
select sim.como('backoffice');
select public.lead_sair(:'c', sim.venda(:'c'), 'sem_resposta', null, null, null, false);
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('a Retomada começou', (select retomada_desde is not null and retomada_fim_em is null from public.mari_conversas where id = :'c'),
  (select row(retomada_desde, retomada_fim)::text from public.mari_conversas where id = :'c'));

-- 2) a Mari manda a retomada e, 3 min depois, chega o menu automático do salão da cliente
select sim.mari_fala(:'c', 'Oi, tudo bem! Aqui é a Mari, da Nio. Vi que a gente começou a conversar sobre internet fibra e parou no meio. Quer retomar?');
select sim.cliente_escreve(:'c', E'Olá, seja muito bem-vinda! ✨\nO Studio Teste Beauty agradece seu contato. 💖\n\nPara facilitar o seu atendimento, escolha uma das opções abaixo:\n1 – Agendamentos (cílios, sobrancelha…)\n2 – Cursos\n\nCaso ainda não tenha enviado, por favor, informe seu nome completo. 🌸') as r1 \gset
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('resposta automática: a Mari fica calada', :'r1' like 'calada:%', :'r1');
select sim.confere('a Retomada segue aberta', (select retomada_fim_em is null from public.mari_conversas where id = :'c'),
  (select row(retomada_fim_em, retomada_fim)::text from public.mari_conversas where id = :'c'));
select sim.confere('não virou fala do cliente', not exists (select 1 from public.mari_turnos t where t.conversa_id = :'c' and t.papel = 'lead'
  and t.texto like '%Studio Teste Beauty%'), null);
select sim.confere('virou nota do sistema', exists (select 1 from public.mari_turnos t where t.conversa_id = :'c' and t.papel = 'sistema'
  and t.texto like '[resposta automática do WhatsApp do cliente%Studio Teste Beauty%'), null);
-- (o simulador desloca os horários quando o tempo passa: compara com a nota, não com o valor guardado antes)
select sim.confere('a última fala do cliente não mudou (é anterior à nota)', (select m.ultima_msg_lead_at < t.created_at from public.mari_conversas m
  join public.mari_turnos t on t.conversa_id = m.id and t.papel = 'sistema' and t.texto like '[resposta automática do WhatsApp do cliente%'
  where m.id = :'c' order by t.id desc limit 1),
  (select ultima_msg_lead_at::text from public.mari_conversas where id = :'c'));
select sim.confere('o lead continua na Saída "Sem resposta"', (select funil_destino from public.mari_conversas where id = :'c') = 'sem_resposta',
  (select funil_destino from public.mari_conversas where id = :'c'));

-- 3) o mesmo menu 2 horas depois de qualquer mensagem nossa não é resposta automática a nós: conta como fala do cliente
-- (e a fala de verdade fecha a Retomada como sempre)
select sim.cliente_escreve(:'c', 'Oi! Quero sim, me manda as opções de internet aqui pra minha casa, por favor', true, '2 hours') as r2 \gset
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('fala de verdade: a Retomada fecha (respondeu)', (select retomada_fim from public.mari_conversas where id = :'c') = 'respondeu',
  (select row(retomada_fim_em, retomada_fim)::text from public.mari_conversas where id = :'c'));
select sim.confere('fala de verdade fica como fala do cliente', exists (select 1 from public.mari_turnos t where t.conversa_id = :'c' and t.papel = 'lead'
  and t.texto like 'Oi! Quero sim%'), null);

-- 4) "não tenho interesse" logo depois da nossa mensagem nunca é resposta automática
select sim.mari_fala(:'c', 'Perfeito! Me passa o CEP e o número da casa?');
select sim.cliente_escreve(:'c', 'Agradecemos o seu contato, mas não tenho interesse no momento, obrigada mesmo pela atenção', true, '1 minute') as r3 \gset
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('"não tenho interesse" é fala do cliente', exists (select 1 from public.mari_turnos t where t.conversa_id = :'c' and t.papel = 'lead'
  and t.texto like 'Agradecemos o seu contato%'), :'r3');
