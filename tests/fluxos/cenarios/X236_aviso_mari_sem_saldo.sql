-- id: X236
-- titulo: 0514 (Ricardo, 10/12, casos L-1299 e L-1301: "Sim, faz o alarme"): a API do Claude recusa por falta de saldo → push "Mari sem saldo" no celular do admin (não do backoffice), uma vez por hora, com desde quando e quantos clientes foram ao time; a frase de reserva não apaga o alarme; resposta normal do Claude depois, sim
-- tipo: atual
select sim.lead_novo('Bia X236') as c \gset
select sim.cliente_escreve(:'c', 'CEP 26020700');
select sim.fila_rodar();

select sim.como('servico');
delete from public.mari_erros where mensagem ilike '%credit balance%' or mensagem ilike '%billing%';
insert into public.push_subscriptions (perfil, endpoint, keys, ativo)
select id, 'https://push.invalid/X236-' || perfil, '{"p256dh":"x","auth":"y"}'::jsonb, true
  from (select distinct on (perfil) id, perfil from public.usuarios where perfil in ('admin', 'backoffice') and ativo order by perfil, id) u;

-- o n8n grava o erro da API e a frase de reserva (como em 10/12 08h36)
insert into public.mari_erros (conversa_id, no_n8n, mensagem, created_at)
values (:'c', '6 · Claude', 'Claude API: Bad request - please check your parameters — Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits.', now() - interval '2 minutes');
insert into public.mari_turnos (conversa_id, papel, texto, modelo, created_at)
values (:'c', 'mari', '💚 Só um instante, já chamei o nosso time para te responder por aqui 😊', 'claude-sonnet-5', now() - interval '2 minutes' + interval '10 milliseconds');

select sim.confere('a frase de reserva não conta como "o Claude voltou"', public._pulso_mari_sem_credito() is not null, null);

select public.push_pendentes(null)::text as p1 \gset
select sim.confere('push "Mari sem saldo" só no celular do admin, com quantos clientes e onde recarregar',
  (select count(*) from jsonb_array_elements(:'p1'::jsonb) x
    where x -> 'payload' ->> 'gatilho' = 'mari_sem_credito' and x ->> 'endpoint' like 'https://push.invalid/X236-%') = 1
  and exists (select 1 from jsonb_array_elements(:'p1'::jsonb) x
               where x -> 'payload' ->> 'gatilho' = 'mari_sem_credito'
                 and x ->> 'endpoint' = 'https://push.invalid/X236-admin'
                 and x -> 'payload' ->> 'corpo' like 'Desde %1 cliente passado ao time.%console.anthropic.com%'
                 and x -> 'payload' ->> 'url' = 'pulso.html?de=push'),
  :'p1');

select public.push_pendentes(null)::text as p2 \gset
select sim.confere('na mesma hora não repete',
  not exists (select 1 from jsonb_array_elements(:'p2'::jsonb) x where x -> 'payload' ->> 'gatilho' = 'mari_sem_credito'), :'p2');

-- o saldo volta: o Claude responde normal
insert into public.mari_turnos (conversa_id, papel, texto, modelo, created_at)
values (:'c', 'mari', 'Boa notícia: passa fibra na sua rua!', 'claude-sonnet-5', now() - interval '1 minute');
select sim.confere('resposta normal do Claude depois: o alarme some', public._pulso_mari_sem_credito() is null, null);
