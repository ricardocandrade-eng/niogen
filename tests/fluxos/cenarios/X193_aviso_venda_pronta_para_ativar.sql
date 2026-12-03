-- id: X193
-- titulo: 0477 (Ricardo, 03/12: "preciso que o Niogen notifique que há venda para ativar e que fique sobre todas as telas" · "tem vendas que realmente precisam esperar um pouco (...) uma forma de silenciar ou adiar"): venda com todos os dados para o portal ganha a hora de pronta, aparece na pílula para todo o time, o backoffice adia com motivo (o Adiar da Live), volta se o cliente escrever, vira push no celular e sai do aviso quando ganha o pedido
-- tipo: atual

select sim.lead_com_venda('Rita Souza X193') as c \gset
select sim._servico();
-- 0) com um dado faltando, não está pronta
update public.vendas
   set cep = '36010000', numero = '193', ponto_referencia = 'perto da praça', cliente_cpf_cnpj = coalesce(nullif(btrim(cliente_cpf_cnpj), ''), '52998224725'),
       cliente_whatsapp = coalesce(nullif(btrim(cliente_whatsapp), ''), '5532990001930'), cliente_email = 'rita.x193@exemplo.com',
       plano_id = (select id from public.config_planos order by id limit 1), forma_pagamento = 'boleto', instalacao_preferencia = null,
       nio_pedido = null
 where id = sim.venda(:'c');
select sim.confere('a venda nasce em Qualificado, sem pedido',
  (select status = '0_qualificado' from public.vendas where id = sim.venda(:'c')), (select status from public.vendas where id = sim.venda(:'c')));
select sim.confere('sem o período preferido a venda não está pronta para o portal',
  (select pronta_portal_em is null from public.vendas where id = sim.venda(:'c')),
  (select pronta_portal_em::text from public.vendas where id = sim.venda(:'c')));

-- 1) completou o último dado: ganha a hora de pronta e entra na pílula de todo o time
update public.vendas set instalacao_preferencia = 'manhã' where id = sim.venda(:'c');
select sim.confere('com todos os dados, a venda ganha a hora em que ficou pronta',
  (select pronta_portal_em between now() - interval '1 minute' and now() + interval '1 minute' from public.vendas where id = sim.venda(:'c')),
  (select pronta_portal_em::text from public.vendas where id = sim.venda(:'c')));
select coalesce(pronta_portal_em::text, '') as p1 from public.vendas where id = sim.venda(:'c') \gset
update public.vendas set observacoes = coalesce(observacoes, '') || ' x193' where id = sim.venda(:'c');
select sim.confere('outra gravação na venda não zera o relógio da pronta',
  (select pronta_portal_em::text = :'p1' from public.vendas where id = sim.venda(:'c')),
  (select pronta_portal_em::text from public.vendas where id = sim.venda(:'c')));

select sim.como('backoffice');
select coalesce(public.ativar_aviso()::text, '{}') as a1 \gset
select sim.confere('o backoffice vê a venda na pílula, com nome curto, e pode adiar',
  exists (select 1 from jsonb_array_elements((:'a1')::jsonb -> 'prontas') x where x ->> 'venda_id' = sim.venda(:'c')::text and x ->> 'nome' = 'Rita X.')
    and ((:'a1')::jsonb ->> 'pode_adiar')::boolean and ((:'a1')::jsonb ->> 'amarelo_min')::int = 15 and ((:'a1')::jsonb ->> 'vermelho_min')::int = 30,
  left(:'a1', 400));
-- na base de hoje nenhum vendedor está ativo: liga um, só nesta cópia
select sim._servico();
update public.usuarios set ativo = true where id = (select id from public.usuarios where perfil = 'vendedor' order by id limit 1);
select coalesce((select id::text from public.usuarios where perfil = 'vendedor' and ativo order by id limit 1), '') as vd \gset
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'vd')::text, false);
select coalesce(public.ativar_aviso()::text, '{}') as a2 \gset
select sim.confere('o vendedor também vê a venda pronta, mas sem o Adiar',
  exists (select 1 from jsonb_array_elements((:'a2')::jsonb -> 'prontas') x where x ->> 'venda_id' = sim.venda(:'c')::text)
    and not ((:'a2')::jsonb ->> 'pode_adiar')::boolean,
  left(:'a2', 300));
select sim.confere('o banco recusa o Adiar do vendedor',
  sim.recusa(format('select public.ativar_adiar(%L, 2, %L)', sim.venda(:'c'), 'teste')) ~* 'backoffice', 'aceitou');

-- 2) Adiar: sem motivo é recusado; com motivo sai das prontas e vai para as adiadas, com a hora de volta
select sim.como('backoffice');
select sim.confere('Adiar sem motivo é recusado',
  sim.recusa(format('select public.ativar_adiar(%L, 2, %L)', sim.venda(:'c'), ' ')) ~* 'motivo', 'aceitou sem motivo');
select (public.ativar_adiar(sim.venda(:'c'), 2, 'cliente vai mandar o comprovante de endereço') ->> 'ok') as ok \gset
select coalesce(public.ativar_aviso()::text, '{}') as a3 \gset
select sim.confere('adiada, sai das prontas e aparece nas adiadas com o motivo e a hora de volta',
  :'ok' = 'true'
    and not exists (select 1 from jsonb_array_elements((:'a3')::jsonb -> 'prontas') x where x ->> 'venda_id' = sim.venda(:'c')::text)
    and exists (select 1 from jsonb_array_elements((:'a3')::jsonb -> 'adiadas') x where x ->> 'venda_id' = sim.venda(:'c')::text
                  and x ->> 'nota' ~ 'comprovante' and (x ->> 'ate')::timestamptz > now() + interval '1 hour'),
  left(:'a3', 400));
select sim.confere('o Adiar é a baixa da Live 2.0, com autor',
  exists (select 1 from public.live2_baixas b where b.k = sim.venda(:'c')::text and b.como = 'agora_nao' and b.por is not null and b.ate > now()),
  'sem baixa');

-- 2b) Adiar com a hora exata ("amanhã 9h"): a volta é a hora pedida, não a hora cheia seguinte
select (public.ativar_adiar(sim.venda(:'c'), 1, 'cliente pediu para ativar amanhã cedo',
        ((now() at time zone 'America/Sao_Paulo')::date + 1 + time '09:00') at time zone 'America/Sao_Paulo') ->> 'ate') as ate9 \gset
select sim.confere('Adiar para amanhã 9h volta exatamente às 9h de Brasília',
  (:'ate9')::timestamptz = ((now() at time zone 'America/Sao_Paulo')::date + 1 + time '09:00') at time zone 'America/Sao_Paulo'
    and exists (select 1 from public.live2_baixas b where b.k = sim.venda(:'c')::text and b.ate = (:'ate9')::timestamptz),
  :'ate9');

-- 3) o cliente escreve: volta para as prontas na hora
select sim.como('servico');
select sim.cliente_escreve(:'c', 'Mandei o comprovante agora', false);
select sim.como('backoffice');
select coalesce(public.ativar_aviso()::text, '{}') as a4 \gset
select sim.confere('o cliente escreveu depois do Adiar: a venda volta para as prontas',
  exists (select 1 from jsonb_array_elements((:'a4')::jsonb -> 'prontas') x where x ->> 'venda_id' = sim.venda(:'c')::text),
  left(:'a4', 400));

-- 4) push no celular do time (das 8h às 21h): pronta → admin e backoffice; parada além de 30 min → só admin; uma vez por dia
select sim._servico();
insert into public.push_subscriptions (perfil, endpoint, keys, ativo)
select id, 'https://push.invalid/X193-' || perfil, '{"p256dh":"x","auth":"y"}'::jsonb, true
  from (select distinct on (perfil) id, perfil from public.usuarios where perfil in ('admin', 'backoffice') and ativo order by perfil, id) u
on conflict do nothing;
update public.vendas set pronta_portal_em = now() - interval '45 minutes' where id = sim.venda(:'c');
select sim.confere('a hora de pronta não se troca por fora: o gatilho guarda a primeira',
  (select pronta_portal_em > now() - interval '5 minutes' from public.vendas where id = sim.venda(:'c')), 'trocou');
-- o relógio anda 45 min (só nesta cópia, com os gatilhos desligados)
set session_replication_role = replica;
update public.vendas set pronta_portal_em = now() - interval '45 minutes' where id = sim.venda(:'c');
set session_replication_role = origin;
select extract(hour from now() at time zone 'America/Sao_Paulo')::int between 8 and 20 as no_horario \gset
select sim.como('servico');
select public.push_pendentes()::text as p1 \gset
select public.push_pendentes()::text as p2 \gset
select (select count(*) from jsonb_array_elements((:'p1')::jsonb) x where x -> 'payload' ->> 'tag' = 'venda_ativar:' || sim.venda(:'c')) as n_pronta,
       (select count(*) from jsonb_array_elements((:'p1')::jsonb) x where x -> 'payload' ->> 'tag' = 'venda_ativar_parada:' || sim.venda(:'c')) as n_parada,
       (select count(*) from jsonb_array_elements((:'p2')::jsonb) x where x -> 'payload' ->> 'tag' like 'venda_ativar%:' || sim.venda(:'c')) as n_de_novo \gset
select sim.confere('push: pronta avisa admin e backoffice, parada avisa só o admin, e não repete (das 8h às 21h; fora disso nada)',
  case when :'no_horario'::boolean
       then :n_pronta = (select count(*) from public.push_subscriptions s join public.usuarios u on u.id = s.perfil where s.ativo and u.ativo and u.perfil in ('admin', 'backoffice'))
            and :n_parada = (select count(*) from public.push_subscriptions s join public.usuarios u on u.id = s.perfil where s.ativo and u.ativo and u.perfil = 'admin')
            and :n_pronta >= 2 and :n_parada >= 1 and :n_de_novo = 0
       else :n_pronta = 0 and :n_parada = 0 end,
  :'n_pronta' || ' / ' || :'n_parada' || ' / ' || :'n_de_novo' || ' · no horário: ' || :'no_horario');
select sim.confere('o push abre a venda',
  not :'no_horario'::boolean or exists (select 1 from jsonb_array_elements((:'p1')::jsonb) x
                                          where x -> 'payload' ->> 'tag' = 'venda_ativar:' || sim.venda(:'c') and x -> 'payload' ->> 'url' like 'venda.html?de=push&id=%'),
  left(:'p1', 300));

-- 5) ganhou o nº do pedido: sai do aviso e perde a hora de pronta
select sim._servico();
update public.vendas set nio_pedido = '193193' where id = sim.venda(:'c');
select sim.como('backoffice');
select coalesce(public.ativar_aviso()::text, '{}') as a5 \gset
select sim.confere('com o pedido feito, a venda sai da pílula e perde a hora de pronta',
  not exists (select 1 from jsonb_array_elements((:'a5')::jsonb -> 'prontas') x where x ->> 'venda_id' = sim.venda(:'c')::text)
    and (select pronta_portal_em is null from public.vendas where id = sim.venda(:'c')),
  left(:'a5', 300));

-- 6) agência não vê o aviso
select coalesce((select id::text from public.usuarios where perfil = 'agencia' order by id limit 1), '') as ag \gset
select case when :'ag' <> '' then set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', :'ag')::text, false) end;
select sim.confere('a agência não recebe o aviso',
  :'ag' = '' or public.ativar_aviso() is null, 'recebeu');
select sim.como('servico');
