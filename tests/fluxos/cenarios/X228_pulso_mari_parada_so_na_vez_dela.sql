-- id: X228
-- titulo: 0506 (Ricardo 07/12, "Só pode acusar vermelho/parado se realmente ela estiver parada"): cliente em Saída que ouviu "já chamei o time" (vez do time) não pinta a Mari de parada no pulso — vira texto "esperando o TIME"; cliente na vez da Mari sem resposta continua contando
-- tipo: atual
insert into public.config_regras (chave, valor, descricao) values ('resumo_destino_whatsapp', '"5500000000001"', 'sim X228')
on conflict (chave) do nothing;

-- 1) Saída definitiva; o cliente escreve, ouve "já chamei o time" e espera 30 min — a vez é do TIME
select sim.lead_com_venda('Lindalva X228') as c \gset
select sim.como('backoffice');
select public.lead_sair(:'c', sim.venda(:'c'), 'nio_nao_instalou', 'outro', null, null, false);
select sim.fila_rodar();
select sim.como('servico');
select sim.passa(:'c', '4 days');
select sim.cliente_escreve(:'c', 'Quero que vocês finalizem o meu pedido de internet') as r1 \gset
select sim.fila_rodar();
select sim.como('servico');
select sim.espera(:'c', '30 minutes');
select sim.como('servico');
select sim.confere('o cliente está na visão, marcado como vez do time',
  coalesce((select s.vez_do_time from public.v_mari_sem_resposta s where s.id = :'c'), false),
  (select count(*)::text from public.v_mari_sem_resposta s where s.id = :'c'));

select public.pulso_operacao() -> 'elos' -> 'mari' as m \gset
select sim.confere('"esperando" do elo Mari = só quem está na vez da Mari (o da vez do time não entra)',
  (:'m'::jsonb ->> 'esperando')::int = (select count(*) from public.v_mari_sem_resposta s where not coalesce(s.vez_do_time, false)),
  :'m');
select sim.confere('quem espera o time aparece no detalhe do elo, como texto',
  (:'m'::jsonb -> 'motivos')::text like '%esperando o TIME%', :'m');
select sim.confere('sem ninguém na vez da Mari, o elo não fica "parada" por espera',
  (select count(*) from public.v_mari_sem_resposta s where not coalesce(s.vez_do_time, false)) > 0
  or coalesce(:'m'::jsonb ->> 'rotulo', '') <> 'parada', :'m');
-- o time responde e a Saída segue o seu caminho (a conversa fecha na varredura)
select sim.time_fala_no_chatwoot(:'c', 'Oi! Vou conferir o seu pedido agora mesmo.');
select sim.fila_rodar();
select sim.como('servico');
select sim.confere('o time respondeu: sai da espera', not exists (select 1 from public.v_mari_sem_resposta s where s.id = :'c'), null);
select sim.espera(:'c', '30 minutes');
select sim.como('servico');

-- 2) a parada de verdade continua: lead em andamento, a Mari devia responder e não respondeu
select sim.lead_pronto('Real X228') as e \gset
select sim.cliente_escreve(:'e', 'Quanto fica o plano de 1 giga?', false) as r2 \gset
select sim.como('servico');
select sim.passa(:'e', '6 minutes');
select public.pulso_operacao() -> 'elos' -> 'mari' as m2 \gset
select sim.confere('cliente na vez da Mari há 6 min: conta como esperando e o elo fica vermelho',
  (:'m2'::jsonb ->> 'esperando')::int >= 1 and :'m2'::jsonb ->> 'nivel' = 'parado', :'m2');
select sim.mari_fala(:'e', 'O Super de 1 Giga sai R$ 170 no boleto.');
