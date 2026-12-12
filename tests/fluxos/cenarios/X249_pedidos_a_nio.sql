-- id: X249
-- titulo: 0527 (Ricardo, 11/12, L-1237: "depois que marco Enviei para a Nio ele se perde"): o pedido à Nio fica registrado mesmo quando o cliente escreve, e só fecha com a resposta, o viável do portal ou a Saída
-- tipo: atual
select sim.lead_pronto('Ana X249') as a \gset
select sim.lead_pronto('Bia X249') as b \gset
select sim.lead_pronto('Davi X249') as e \gset
select sim.lead_com_venda('Caio X249') as c \gset
select sim._servico();
select public.mari_viab_gravar(:'a', '{"resultado":"sem_viabilidade"}'::jsonb, '{"match":"nao_encontrado","total_fachadas_no_cep":3}'::jsonb, null)::text as r \gset
select public.mari_viab_gravar(:'b', '{"resultado":"sem_viabilidade"}'::jsonb, '{"match":"nao_encontrado","total_fachadas_no_cep":3}'::jsonb, null)::text as r \gset
select ((now() at time zone 'America/Sao_Paulo')::date + 2)::text as ate \gset

-- 1) "Enviei à Nio" na conversa abre o pedido
select sim.como('backoffice');
select public.backoffice_conversa_espera(:'a', :'ate'::date, 'Aguardando retorno do form (cadastro da unidade)')::text as r \gset
select public.backoffice_conversa_espera(:'b', :'ate'::date, 'Aguardando retorno do form (CEP e número)')::text as r \gset
select sim.confere('o envio aparece na lista, com tipo, data de conferir e quem enviou',
  exists (select 1 from jsonb_array_elements(public.nio_pedidos_lista()) x where x ->> 'conversa_id' = :'a' and x ->> 'tipo' = 'unidade'
            and x ->> 'conferir_em' = :'ate' and x ->> 'resposta' is null and x ->> 'enviado_por' is not null and x ->> 'lead_numero' is not null),
  (public.nio_pedidos_lista())::text);

-- 2) o caso L-1237: o cliente escreve, a espera termina, o pedido continua
select sim.cliente_escreve(:'a', 'oi, alguma novidade?');
select sim.como('backoffice');
select sim.confere('premissa: a espera da conversa terminou quando o cliente escreveu',
  (select espera_motivo is null from public.mari_conversas where id = :'a'));
select sim.confere('o pedido à Nio continua em aberto na lista',
  exists (select 1 from jsonb_array_elements(public.nio_pedidos_lista()) x where x ->> 'conversa_id' = :'a' and x ->> 'resposta' is null));

-- 3) marcar de novo não duplica; registrar por número recusa quem já tem
select public.backoffice_conversa_espera(:'a', :'ate'::date, 'Aguardando retorno do form (cadastro da unidade)')::text as r \gset
select sim.confere('marcar de novo não cria um segundo pedido', (select count(*) = 1 from public.nio_pedidos where conversa_id = :'a'));
select lead_numero as la from public.mari_conversas where id = :'a' \gset
select lead_numero as le from public.mari_conversas where id = :'e' \gset
select sim.confere('registrar por número recusa o lead que já tem pedido aberto',
  sim.recusa(format('select public.nio_pedido_registrar(%s, %L)', :'la', 'lib200')) is not null);
select public.nio_pedido_registrar(:'le'::int, 'endereco')::text as r \gset
select sim.confere('registrar por número anota o envio sem mexer na espera do lead',
  (select count(*) = 1 from public.nio_pedidos where conversa_id = :'e' and tipo = 'endereco' and resposta is null)
  and (select espera_ate is null from public.mari_conversas where id = :'e'));

-- 4) +2 dias e vencido na conferência
select sim._servico();
update public.nio_pedidos set conferir_em = conferir_em - 5 where conversa_id = :'a';
select sim.confere('vencido vira alerta na conferência',
  exists (select 1 from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'nio_pedido_vencido' and (i ->> 'n')::int >= 1));
select sim.como('backoffice');
select id as pa from public.nio_pedidos where conversa_id = :'a' \gset
select id as pb from public.nio_pedidos where conversa_id = :'b' \gset
select public.nio_pedido_acao(:'pa'::bigint, 'mais')::text as r \gset
select sim.confere('+2 dias empurra a data de conferir', (select conferir_em = :'ate'::date and adiado = 1 from public.nio_pedidos where id = :'pa'::bigint));

-- 5) respostas: liberou devolve o lead que ainda esperava; responder duas vezes é recusado
select public.nio_pedido_acao(:'pb'::bigint, 'liberou')::text as r \gset
select sim.confere('liberou fecha o pedido com autor e tira o lead da espera',
  (select resposta = 'liberou' and respondido_por is not null from public.nio_pedidos where id = :'pb'::bigint)
  and (select espera_ate is null from public.mari_conversas where id = :'b'));
select sim.confere('responder de novo é recusado', sim.recusa(format('select public.nio_pedido_acao(%s, %L)', :'pb', 'recusou')) is not null);

-- 6) o viável do portal fecha sozinho
select sim._servico();
select public.mari_viab_gravar(:'a', '{"resultado":"viavel","velocidade":"700"}'::jsonb, '{"match":"exato"}'::jsonb, null)::text as r \gset
select sim.confere('o viável do portal fecha o pedido como liberado', (select resposta = 'liberou' from public.nio_pedidos where id = :'pa'::bigint),
  (select coalesce(resposta, 'aberto') from public.nio_pedidos where id = :'pa'::bigint));

-- 7) na venda: a pendência abre, adiar leva a data, a Saída "Fachada não atendida" fecha como recusado
select sim.como('backoffice');
select sim.venda(:'c')::text as v \gset
select public.pendencia_abrir(:'v', 'viabilidade_confirmar', 'Formulário enviado à Nio: Liberação da fachada (200 m)', :'ate'::date)::text as r \gset
select id as pc from public.nio_pedidos where venda_id = :'v' \gset
select public.nio_pedido_acao(:'pc'::bigint, 'mais')::text as r \gset
select sim.confere('venda: um pedido, e o +2 dias adia a pendência junto',
  (select count(*) = 1 and bool_and(adiado = 1) from public.nio_pedidos where venda_id = :'v')
  and (select revisoes >= 1 from public.venda_pendencias where venda_id = :'v' and encerrada_em is null));
select public.lead_sair(:'c', :'v', 'fachada_nao_atendida', null, null, null, false)::text as r \gset
select sim._servico();
select sim.confere('a Saída por fachada não atendida fecha o pedido como recusado',
  (select resposta = 'recusou' from public.nio_pedidos where id = :'pc'::bigint), (select coalesce(resposta, 'aberto') from public.nio_pedidos where id = :'pc'::bigint));

-- 7b) resgate da mancha: "Pedi a liberação" também entra na lista
insert into public.mancha_resgate (conversa_id, saida_em, celula_nome, situacao) values (:'b', now(), 'CEL X249', 'livre') returning id as mr \gset
select sim.como('backoffice');
select public.mancha_resgate_decidir(:'mr'::bigint, 'reaberto', 'pedi a liberação à Nio')::text as r \gset
select sim.confere('"Pedi a liberação" do resgate abre um pedido',
  (select count(*) = 1 from public.nio_pedidos where conversa_id = :'b' and tipo = 'mancha' and resposta is null));

-- 8) vendedor não vê nem responde
select id as pe from public.nio_pedidos where conversa_id = :'e' \gset
select sim.como('vendedor');
select sim.confere('vendedor não lista nem responde',
  sim.recusa('select public.nio_pedidos_lista()') is not null and sim.recusa(format('select public.nio_pedido_acao(%s, %L)', :'pe', 'liberou')) is not null);
select sim._servico();
