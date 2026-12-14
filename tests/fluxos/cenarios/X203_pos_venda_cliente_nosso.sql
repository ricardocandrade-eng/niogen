-- id: X203
-- titulo: 0486 (04/12, pós-venda 2/4 — matriz aprovada pelo Ricardo): cliente nosso (venda na OS ou instalada) escreve na vez do time → com a chave mari_pos_venda_recepcao ligada a Mari atende (sem a fala fixa da 0383), a conversa ganha a janela pos_venda_ate, o time recebe a etiqueta e uma nota a cada resposta dela; textos da matriz em config_mari_textos; item na conferência sem sobreposição; "obrigada" sozinho, fala humana no episódio e agente atribuído seguem como hoje; chave desligada = como hoje; o handoff da Mari no pós-venda abre a conversa para o time (nota, sem fala fixa) e conta como espera no alarme da vez do time
-- tipo: atual
-- premissa (13/12): começa com a chave desligada (na produção está ligada desde 04/12) e liga no meio, para conferir os dois lados
update public.config_regras set valor = 'false' where chave = 'mari_pos_venda_recepcao';

-- venda na OS (igual ao X202)
select sim.venda_pronta('Lara X203') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '95' || sim._conv(:'c'), 'dia', (current_date + 5)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim._servico();

-- quem é cliente nosso
select sim.confere('_cliente_nosso acha a venda na OS pela conversa',
  (select public._cliente_nosso(c) ->> 'venda_id' from public.mari_conversas c where c.id = :'c') = sim.venda(:'c')::text,
  (select public._cliente_nosso(c)::text from public.mari_conversas c where c.id = :'c'));
select sim.lead_pronto('Bento X203 lead') as l \gset
select sim._servico();
select sim.confere('lead sem venda não é cliente nosso',
  (select public._cliente_nosso(c) from public.mari_conversas c where c.id = :'l') is null, '');

-- chave desligada: igual a antes da 0486 — fala fixa e o time (0383)
select sim.cliente_escreve(:'c', 'Oi, como faço pra tirar a segunda via?', true, '1 hour') as r0 \gset
select sim.confere('chave desligada: a Mari não atende (0383, como hoje)', :'r0' like 'calada%', :'r0');
select sim.confere('chave desligada: sem janela de pós-venda',
  (select pos_venda_ate from public.mari_conversas where id = :'c') is null, '');

-- liga a chave
update public.config_regras set valor = 'true' where chave = 'mari_pos_venda_recepcao';
select sim.confere('a chave existe em config_regras', exists (select 1 from public.config_regras where chave = 'mari_pos_venda_recepcao' and valor = 'true'), '');

-- o time responde a 1ª (fecha o episódio da r0); depois um episódio novo começa com o "desde" da troca de destino? não: a
-- fala humana fica no episódio da OS → a Mari NÃO entra (o time já está conversando)
select sim.time_fala_no_chatwoot(:'c', 'Oi Lara! Te mando já');
select sim.cliente_escreve(:'c', 'E o boleto vence quando?', true, '10 minutes') as r1 \gset
select sim.confere('fala humana no episódio: a Mari não entra (como hoje)', :'r1' like 'calada%', :'r1');

-- venda nova na OS, sem fala humana: a Mari atende
select sim.venda_pronta('Nina X203') as v \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'v'), 'os_agendar', jsonb_build_object('os', '96' || sim._conv(:'v'), 'dia', (current_date + 5)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim._servico();
select sim.confere('mari_pode_falar deixa passar o cliente nosso (o guard do n8n)',
  (public.mari_pode_falar(sim._conv(:'v')) ->> 'pode')::boolean,
  public.mari_pode_falar(sim._conv(:'v'))::text);
select sim.cliente_escreve(:'v', 'Oi! Como faço pra pegar a segunda via da fatura?', false, '1 hour') as r2 \gset
select sim.confere('chave ligada: a vez é da Mari', :'r2' = 'vez da Mari', :'r2');
select sim.confere('janela de pós-venda aberta (~15 min)',
  (select pos_venda_ate between now() + interval '10 minutes' and now() + interval '20 minutes' from public.mari_conversas where id = :'v'),
  (select pos_venda_ate::text from public.mari_conversas where id = :'v'));
select sim.confere('sem a fala fixa da 0383 (nenhum turno do backoffice)',
  not exists (select 1 from public.mari_turnos t where t.conversa_id = :'v' and t.papel = 'mari' and coalesce(t.tags ->> 'backoffice', '') <> ''), '');
select sim.confere('a conversa ganha a etiqueta pos-venda',
  exists (select 1 from public.chatwoot_acoes a where a.conversa_id = :'v' and a.momento = 'pos_venda_mari' and a.tipo = 'etiquetas'), '');
select sim.confere('mari_contexto traz a venda (pos_venda)',
  (public.mari_contexto(:'v') -> 'pos_venda' ->> 'venda_id') = sim.venda(:'v')::text,
  left((public.mari_contexto(:'v') -> 'pos_venda')::text, 200));
-- o 3c consolida (a conversa não está "ativa para venda", mas está na janela)
select sim.confere('consolidar aceita a janela de pós-venda',
  (public.mari_consolidar(:'v', (select ultima_entrada_ts from public.mari_conversas where id = :'v')) ->> 'resultado') = 'ok', '');
-- a Mari responde e chama o time (travou): o turno leva tags.pos_venda_time
select public.mari_salvar_turno(:'v', 'Pelo App Nio você baixa a 2ª via. Vou chamar o time para te ajudar 😊', '{"pos_venda":{"assunto":"fatura","travou":true},"pos_venda_time":"sim"}'::jsonb, 'simulador');
select sim.confere('cada resposta da Mari no pós-venda vira nota ao time (assunto e o que ela disse)',
  exists (select 1 from public.chatwoot_acoes a where a.conversa_id = :'v' and a.momento = 'pos_venda_mari' and a.tipo = 'nota'
           and a.payload ->> 'content' like '%a Mari respondeu (2ª via / fatura · o cliente travou)%Pelo App Nio%'), '');
select public.mari_handoff(:'v', 'pedido_humano', '{"briefing":"Pós-venda: 2ª via — o cliente travou no app"}'::jsonb) as h \gset
select sim.confere('o handoff do pós-venda abre para o time (não é "repetido")',
  (:'h'::jsonb ->> 'pos_venda')::boolean, :'h');
select sim.confere('nota do assunto para o time e conversa aberta',
  exists (select 1 from public.chatwoot_acoes a where a.conversa_id = :'v' and a.tipo = 'nota' and a.payload ->> 'content' like '%2ª via%'), '');
select sim.confere('janela fechada e chamada registrada',
  (select pos_venda_ate is null and pos_venda_time_em is not null from public.mari_conversas where id = :'v'), '');
select sim.cliente_escreve(:'v', 'E aí, alguém vai me ajudar?', false, '2 minutes') as r5 \gset
select sim.confere('depois que a Mari chamou o time, a vez é do time (ela não recepciona de novo)', :'r5' like 'calada%', :'r5');
select sim.passa(:'v', '1 day');
select sim.confere('a chamada da Mari ao time conta como espera (alarme da vez do time)',
  exists (select 1 from public.v_time_sem_resposta x where x.id = :'v'), '');

-- "obrigada" sozinho: não abre a janela (como hoje)
select sim.venda_pronta('Olga X203') as o \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'o'), 'os_agendar', jsonb_build_object('os', '97' || sim._conv(:'o'), 'dia', (current_date + 5)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.cliente_escreve(:'o', 'Obrigada!', false, '1 hour') as r3 \gset
select sim.confere('"obrigada" sozinho: a Mari não entra', :'r3' like 'calada%', :'r3');

-- agente atribuído no Chatwoot: como hoje
select sim.time_no_chatwoot(:'o', '{"agente":"Atendente"}');
select sim.cliente_escreve(:'o', 'Como pego a segunda via?', false, '10 minutes') as r4 \gset
select sim.confere('agente atribuído: a Mari não entra', :'r4' like 'calada%', :'r4');
select sim._servico();
select sim.confere('agente atribuído: mari_pode_falar segura',
  not (public.mari_pode_falar(sim._conv(:'o')) ->> 'pode')::boolean, '');

-- conferência diária
update public.config_regras set valor = 'false' where chave = 'mari_pos_venda_recepcao';
select sim.como('admin');
select sim.confere('conferencia_itens traz "Pós-venda com a Mari", sem sobreposição com o time',
  exists (select 1 from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'pos_venda_mari' and i ->> 'nivel' <> 'erro'),
  (select i::text from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'pos_venda_mari'));
select sim.confere('textos da matriz em config_mari_textos (link do site e downgrade firme)',
  (select texto from public.config_mari_textos where chave = 'pos_venda_fatura') like '%negociacao.niointernet.com.br/negociar%'
  and (select texto from public.config_mari_textos where chave = 'pos_venda_downgrade') like 'Não é possível mudar para um plano menor%', '');
-- portão da Mari (canal teste): a venda simulada vem de dados.pos_venda_teste, só no canal teste e só na janela
select sim.lead_pronto('Teo X203 teste') as t \gset
select sim._servico();
update public.mari_conversas set dados = coalesce(dados, '{}'::jsonb) || '{"pos_venda_teste":{"venda_id":"teste","situacao":"instalada"}}', pos_venda_ate = now() + interval '10 minutes' where id = :'t';
select sim.confere('canal whatsapp: dados.pos_venda_teste é ignorado',
  public.mari_contexto(:'t') -> 'pos_venda' is null or jsonb_typeof(public.mari_contexto(:'t') -> 'pos_venda') = 'null', '');
