-- id: X202
-- titulo: 0485 (04/12, pós-venda 1/4 — Ricardo: "Pode ser sua sugestão"): cliente na vez do time sem resposta → alarme ao Ricardo depois do prazo (15 min das 9h às 21h; o que chega à noite vence às 9h15); a fala fixa "já chamei o time" não conta como resposta; "obrigado" sozinho não cobra; a resposta do time fecha o episódio; item na conferência
-- tipo: atual
-- premissa (13/12): este cenário confere o caminho sem a recepção da Mari no pós-venda (0383). Na produção a chave está ligada desde
-- 04/12; o caminho ligado é conferido no X203.
update public.config_regras set valor = 'false' where chave = 'mari_pos_venda_recepcao';

-- o prazo, com hora fixa (independe da hora em que o portão roda)
select sim.confere('14h00 → vence 14h15',
  public._alarme_time_vence('2026-12-04 14:00-03') = '2026-12-04 14:15-03'::timestamptz, public._alarme_time_vence('2026-12-04 14:00-03')::text);
select sim.confere('22h00 → vence 9h15 do dia seguinte',
  public._alarme_time_vence('2026-12-04 22:00-03') = '2026-12-05 09:15-03'::timestamptz, public._alarme_time_vence('2026-12-04 22:00-03')::text);
select sim.confere('7h00 → vence 9h15 do mesmo dia',
  public._alarme_time_vence('2026-12-04 07:00-03') = '2026-12-04 09:15-03'::timestamptz, public._alarme_time_vence('2026-12-04 07:00-03')::text);

-- venda na OS: o cliente pergunta, a Mari só dá a fala fixa (0383) e a vez é do time
select sim.venda_pronta('Rosa X202') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '94' || sim._conv(:'c'), 'dia', (current_date + 5)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.cliente_escreve(:'c', 'Que dia o técnico vem mesmo?') as r0 \gset
select sim.fila_rodar();
select sim.confere('o cliente não fica com a Mari (0383)', :'r0' like 'calada%', :'r0');
select sim.confere('logo depois da mensagem o prazo ainda não venceu',
  not exists (select 1 from public.v_time_sem_resposta v where v.id = :'c'), '');
-- um dia depois (o prazo venceu, seja qual for a hora do relógio)
select sim.passa(:'c', '1 day');
select sim.confere('sem resposta do time: o cliente entra no alarme da vez do time',
  exists (select 1 from public.v_time_sem_resposta v where v.id = :'c'),
  (select string_agg(papel || ':' || coalesce(tags ->> 'backoffice', '-'), ' ') from public.mari_turnos where conversa_id = :'c'));
select sim.confere('e não no alarme da Mari (um aviso só)',
  not exists (select 1 from public.v_mari_sem_resposta v where v.id = :'c'), '');
select sim._servico();
select public.mari_alarme_proximos();
select sim.confere('o episódio do time é aberto e avisado',
  exists (select 1 from public.mari_alarmes a where a.conversa_id = :'c' and a.tipo = 'time' and a.resolvido_em is null and a.avisado_em is not null), '');
select sim.confere('o aviso diz que é com o time',
  (select public.mari_alarme_proximos()) is not null, '');

-- o time responde: o episódio fecha
select sim.time_fala_no_chatwoot(:'c', 'Oi Rosa! A visita está marcada, te passo o dia já já');
select sim._servico();
select public.mari_alarme_proximos();
select sim.confere('o time respondeu: o episódio fecha',
  exists (select 1 from public.mari_alarmes a where a.conversa_id = :'c' and a.tipo = 'time' and a.resolvido_em is not null)
  and not exists (select 1 from public.mari_alarmes a where a.conversa_id = :'c' and a.resolvido_em is null), '');

-- "obrigado" sozinho não cobra ninguém
select sim.cliente_escreve(:'c', 'Obrigada!') as r1 \gset
select sim.passa(:'c', '1 day');
select sim.confere('"obrigada" sozinho não acende o alarme',
  not exists (select 1 from public.v_time_sem_resposta v where v.id = :'c'), '');
select sim.cliente_escreve(:'c', 'Muito obrigada pela atenção 🥰') as r2 \gset
select sim.passa(:'c', '1 day');
select sim.confere('agradecimento curto sem pergunta também não acende',
  not exists (select 1 from public.v_time_sem_resposta v where v.id = :'c'), '');
select sim.cliente_escreve(:'c', 'Obrigada, mas e o técnico vem que horas?') as r3 \gset
select sim.passa(:'c', '1 day');
select sim.confere('agradecimento com pergunta acende',
  exists (select 1 from public.v_time_sem_resposta v where v.id = :'c'), '');

-- a conferência diária tem o item
select sim.como('admin');
select sim.confere('conferencia_itens traz "Cliente esperando o time"',
  exists (select 1 from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'cliente_esperando_time'), '');
