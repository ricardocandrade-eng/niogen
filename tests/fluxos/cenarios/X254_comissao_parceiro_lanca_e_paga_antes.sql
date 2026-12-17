-- id: X254
-- titulo: 0533 (13/12): instalada de parceiro lida pelo OSAB do painel (sem "venda válida") lança a comissão com a data limite do ciclo; inválida e marcação manual não lançam; o admin paga antes da data limite, com comprovante, e as datas previstas não mudam
-- tipo: atual
-- Ricardo, 13/12: "já tem pagamentos para realizar e não está aparecendo" · "Devo ter a opção de pagar antes [...] mas as previsões
-- seguem as que estão definidas, como data limite".
select sim.lead_com_venda('Ana X254') as a \gset
select sim.lead_com_venda('Bia X254') as b \gset
select sim.lead_com_venda('Cau X254') as c \gset
select sim.lead_com_venda('Duda X254') as d \gset
select sim.como('servico');
select sim.venda(:'a') as va \gset
select sim.venda(:'b') as vb \gset
select sim.venda(:'c') as vc \gset
select sim.venda(:'d') as vd \gset
select id as par from public.parceiros where status = 'ativo' and pix_chave is not null and pix_titular_conferido_em is not null order by id limit 1 \gset
select plano_id as plano from public.parceiro_comissao where parceiro_id is null and valor > 0 order by plano_id limit 1 \gset
select instalacoes_de as dia, parceiro_recebe_em as limite from public.parceiro_calendario where parceiro_id = 'dharma' order by instalacoes_de desc limit 1 \gset

set session_replication_role = replica;
update public.parceiros set largada_valor = 0, largada_paga_em = null where id = :'par';
update public.vendas set origem = 'parceiro_pap', parceiro_id = :'par', conferencia_status = 'aprovada', status = '2_aguardando_instalacao',
       plano_id = :plano, nio_situacao = 'Em Aprovisionamento', nio_venda_valida = null, instalado_em = null, parceiro_indevida = false
 where id in (:'va', :'vb', :'vc', :'vd');
set session_replication_role = origin;

-- a: o painel leu Concluído, sem o campo "venda válida"
update public.vendas set status = '3_instalado', nio_situacao = 'Concluído', instalado_em = (:'dia'::date + time '12:00') at time zone 'America/Sao_Paulo' where id = :'va';
select sim.confere('Concluído no painel, sem "venda válida": a comissão nasce com a data limite do ciclo',
  (select count(*) = 1 and bool_and(status = 'previsto' and vence_em = :'limite'::date and valor = public.parceiro_comissao_valor(:'par', :plano))
     from public.parceiro_pagamentos where venda_id = :'va' and tipo = 'comissao'),
  (select string_agg(tipo || ' ' || valor || ' ' || coalesce(vence_em::text, '∅'), ' | ') from public.parceiro_pagamentos where venda_id = :'va'));
update public.vendas set nio_situacao = 'Concluído' where id = :'va';
select sim.confere('a leitura do dia seguinte não duplica',
  (select count(*) = 1 from public.parceiro_pagamentos where venda_id = :'va' and tipo = 'comissao'));

-- b: a Nio marcou inválida · c: marcada à mão como instalada, sem o Concluído da Nio
update public.vendas set nio_venda_valida = false, status = '3_instalado', nio_situacao = 'Concluído', instalado_em = now() where id = :'vb';
update public.vendas set status = '3_instalado', instalado_em = now() where id = :'vc';
select sim.confere('inválida pela Nio e instalada só à mão não lançam comissão',
  not exists (select 1 from public.parceiro_pagamentos where venda_id in (:'vb', :'vc')));

-- d: instalada fora de qualquer ciclo do calendário → sem data limite
update public.vendas set status = '3_instalado', nio_situacao = 'Concluído', instalado_em = timestamptz '2025-01-10 12:00-03' where id = :'vd';
select sim.confere('instalada fora do calendário: lança sem data limite',
  (select count(*) = 1 and bool_and(vence_em is null) from public.parceiro_pagamentos where venda_id = :'vd' and tipo = 'comissao'));
select sim.confere('conferência: o pagamento sem data limite aparece e a instalada com comissão não',
  (select (i ->> 'n')::int >= 1 and i ->> 'texto' like '%sem data limite%' from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'parceiro_pagamento')
  and exists (select 1 from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'parceiro_sem_comissao'));
set session_replication_role = replica;
update public.vendas set nio_situacao = 'Concluído' where id = :'vc';
set session_replication_role = origin;
select sim.confere('conferência: instalada pela Nio sem comissão lançada vira alerta',
  (select i ->> 'nivel' = 'atencao' from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'parceiro_sem_comissao'));

select id as ga from public.parceiro_pagamentos where venda_id = :'va' and tipo = 'comissao' \gset
select id as gd from public.parceiro_pagamentos where venda_id = :'vd' and tipo = 'comissao' \gset

select sim.como('backoffice');
select sim.confere('backoffice não marca pago',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L)', :'ga', :'par' || '/x.pdf')) is not null);
select sim.como('admin');
select sim.confere('sem comprovante não paga',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[])', :'ga')) like '%comprovante%');
select sim.confere('comprovante de outro parceiro é recusado',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L)', :'ga', 'outro/x.pdf')) is not null);

select public.parceiro_pagar(array[:ga]::bigint[], :'par' || '/antes.pdf', 'antecipado no teste')::text as r \gset
select sim.como('servico');
select sim.confere('pago antes: fica pago, com autor e comprovante, e a data limite prevista não muda',
  (select status = 'pago' and pago_por is not null and pago_em is not null and comprovante_path = :'par' || '/antes.pdf' and vence_em = :'limite'::date
     from public.parceiro_pagamentos where id = :ga), :'r');
select sim.confere('o outro lançamento do parceiro continua previsto',
  (select status = 'previsto' from public.parceiro_pagamentos where id = :gd));
select sim.como('admin');
select sim.confere('pagar de novo é recusado',
  sim.recusa(format('select public.parceiro_pagar(array[%s]::bigint[], %L)', :'ga', :'par' || '/y.pdf')) is not null);
select public.parceiro_pagar(array[:gd]::bigint[], :'par' || '/semdata.pdf', 'antecipado no teste')::text as r \gset
select sim.como('servico');
select sim.confere('sem data limite também dá para pagar',
  (select status = 'pago' and vence_em is not null from public.parceiro_pagamentos where id = :gd), :'r');
