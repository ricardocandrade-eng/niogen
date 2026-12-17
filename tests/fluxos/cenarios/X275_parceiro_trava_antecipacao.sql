-- id: X275
-- titulo: 0556 (16/12): venda de parceiro não liberada pelo extrato só é paga com antecipação confirmada e motivo, que fica na venda; liberada paga sem motivo; o mesmo comprovante não paga duas vezes; ninguém grava direto na tabela
-- tipo: atual
select sim.lead_com_venda('Ana X275') as a \gset
select sim.lead_com_venda('Bia X275') as b \gset
select sim.lead_com_venda('Cau X275') as c \gset
select sim.lead_com_venda('Duda X275') as d \gset
select sim.como('servico');
select sim.venda(:'a') as va \gset
select sim.venda(:'b') as vb \gset
select sim.venda(:'c') as vc \gset
select sim.venda(:'d') as vd \gset
select id as par from public.parceiros where status = 'ativo' and pix_chave is not null and pix_titular_conferido_em is not null order by id limit 1 \gset
select plano_id as plano from public.parceiro_comissao where parceiro_id is null and valor > 0 order by plano_id limit 1 \gset
select instalacoes_de as dia from public.parceiro_calendario where parceiro_id = 'dharma' order by instalacoes_de desc limit 1 \gset

set session_replication_role = replica;
update public.parceiros set largada_valor = 0, largada_paga_em = null where id = :'par';
update public.vendas set origem = 'parceiro_pap', parceiro_id = :'par', conferencia_status = 'aprovada', status = '2_aguardando_instalacao',
       plano_id = :plano, nio_situacao = 'Em Aprovisionamento', nio_venda_valida = null, instalado_em = null, parceiro_indevida = false
 where id in (:'va', :'vb', :'vc', :'vd');
set session_replication_role = origin;
update public.vendas set status = '3_instalado', nio_situacao = 'Concluído', instalado_em = (:'dia'::date + time '12:00') at time zone 'America/Sao_Paulo'
 where id in (:'va', :'vb', :'vc', :'vd');
set session_replication_role = replica;
insert into public.comissao_lancamentos (parceiro_id, venda_id, tipo, valor, ciclo, data_ref, origem, chave_nio)
values ('dharma', :'va', 'extrato_comissao', 350, '2031-01-1Q', '2031-01-05', 'extrato', '{"linha":"1"}'),
       ('dharma', :'vd', 'extrato_comissao', 350, '2031-01-1Q', '2031-01-05', 'extrato', '{"linha":"2"}');
set session_replication_role = origin;
select id as ga from public.parceiro_pagamentos where venda_id = :'va' and tipo = 'comissao' \gset
select id as gb from public.parceiro_pagamentos where venda_id = :'vb' and tipo = 'comissao' \gset
select id as gc from public.parceiro_pagamentos where venda_id = :'vc' and tipo = 'comissao' \gset
select id as gd from public.parceiro_pagamentos where venda_id = :'vd' and tipo = 'comissao' \gset
insert into public.parceiro_pagamentos (parceiro_id, tipo, competencia, valor, vence_em)
values (:'par', 'premio_degrau', '2031-01-01', 100, '2031-01-30') returning id as gp \gset

-- os arquivos: 1 e 2 têm o mesmo conteúdo com nomes diferentes; 3 a 5 são outros
create schema if not exists storage;
create table if not exists storage.objects (bucket_id text, name text, metadata jsonb);
insert into storage.objects (bucket_id, name, metadata)
select 'comprovantes_parceiros', :'par' || '/x275_' || x.n || '.jpg', jsonb_build_object('eTag', x.e, 'size', 10)
  from (values (1, 'e1'), (2, 'e1'), (3, 'e3'), (4, 'e4'), (5, 'e5')) x(n, e);

select sim.como('admin');
select public.parceiro_liberar(array[:'va']::uuid[]);
select sim.confere('não veio no extrato: recusa e diz qual venda',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L)', :'gb', :'par' || '/x275_3.jpg')) like '%Não liberada pelo extrato%L-%');
select sim.confere('veio no extrato mas não foi liberada: também recusa',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L)', :'gd', :'par' || '/x275_3.jpg')) like '%Não liberada pelo extrato%');
select sim.confere('liberada junto com uma não liberada: recusa as duas',
  sim.recusa(format('select public.parceiro_pagar(array[%s, %s]::bigint[], %L)', :'ga', :'gb', :'par' || '/x275_3.jpg')) like '%Não liberada pelo extrato%');
select sim.confere('motivo em branco ou de enfeite não vale',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L, %L)', :'gb', :'par' || '/x275_3.jpg', '   ')) is not null
  and sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L, %L)', :'gb', :'par' || '/x275_3.jpg', 'ok')) like '%motivo%');
select sim.confere('nem o admin grava direto na tabela',
  sim.recusa(format('update public.parceiro_pagamentos set status = ''pago'' where id = %s', :'gb')) is not null);
select sim.como('servico');
select sim.confere('nada foi pago nas recusas',
  (select bool_and(status = 'previsto') from public.parceiro_pagamentos where id in (:ga, :gb, :gc, :gd)));
select sim.confere('o gatilho barra mesmo fora da função',
  sim.recusa(format('update public.parceiro_pagamentos set status = ''pago'' where id = %s', :'gb')) like '%não está liberada pelo extrato%');

select sim.como('admin');
select public.parceiro_pagar(array[:ga]::bigint[], :'par' || '/x275_1.jpg', 'motivo que não se aplica')::text as r1 \gset
select sim.como('servico');
select sim.confere('liberada paga sem precisar de motivo e não fica como antecipada',
  (select status = 'pago' and antecipado_motivo is null from public.parceiro_pagamentos where id = :ga)
  and not exists (select 1 from public.eventos_venda where venda_id = :'va' and tipo = 'parceiro_antecipado')
  and (:'r1'::jsonb ->> 'antecipados')::int = 0, :'r1');

select sim.como('admin');
select sim.confere('o mesmo comprovante é recusado: pelo caminho e pelo conteúdo com outro nome',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L, %L)', :'gb', :'par' || '/x275_1.jpg', 'antecipar hoje')) like '%já foi usado%'
  and sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L, %L)', :'gb', :'par' || '/x275_2.jpg', 'antecipar hoje')) like '%já foi usado%');
select public.parceiro_pagar(array[:gb, :gc]::bigint[], :'par' || '/x275_3.jpg', 'antecipar hoje')::text as r2 \gset
select sim.como('servico');
select sim.confere('antecipou duas vendas num Pix só, com o mesmo comprovante, motivo e autor',
  (select count(*) = 2 and bool_and(status = 'pago' and antecipado_motivo = 'antecipar hoje' and pago_por is not null)
     from public.parceiro_pagamentos where id in (:gb, :gc))
  and (:'r2'::jsonb ->> 'antecipados')::int = 2, :'r2');
select sim.confere('o evento da antecipação ficou em cada venda, com autor',
  (select count(*) = 2 and bool_and(criado_por is not null and detalhe ->> 'motivo' = 'antecipar hoje' and detalhe ->> 'situacao' = 'nao_veio')
     from public.eventos_venda where venda_id in (:'vb', :'vc') and tipo = 'parceiro_antecipado'));

select sim.como('admin');
select public.parceiro_pagar(array[:gp]::bigint[], :'par' || '/x275_4.jpg')::text as r3 \gset
select sim.como('servico');
select sim.confere('ajuda de custo não tem venda e paga sem motivo',
  (select status = 'pago' and antecipado_motivo is null from public.parceiro_pagamentos where id = :gp), :'r3');
select sim.como('backoffice');
select sim.confere('backoffice não paga nem com motivo',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L, %L)', :'gd', :'par' || '/x275_5.jpg', 'antecipar hoje')) is not null);
