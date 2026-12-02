-- id: X189
-- titulo: Venda manual na fila do robô (0473, caso L-918): venda sem conversa (gaveta Nova venda, tela Leads ou Parceiro PAP) sem viabilidade do portal entra na fila do robô quando não há conversa esperando; "viável" do robô grava na venda (origem niogen) e ela sai da fila; ocupado volta para a fila; a viabilidade registrada pelo time não é sobrescrita; a conversa continua com o gravar de sempre
-- tipo: atual
-- Ricardo, 02/12: "Cadastro de uma venda manual tem que ser o fluxo normal como se fosse a coleta dos dados da Mari" · "Pode seguir com a fila do robô na gaveta".
select sim.lead_com_venda('Juliana X189') as c \gset
select sim.venda(:'c') as v \gset
-- a venda vira "sem conversa" e sem a viabilidade do portal, como a da gaveta
select sim.como('servico');
update public.mari_conversas set venda_id = null where id = :'c';
update public.vendas set nio_viab_resultado = null, nio_viab_origem = null, nio_viab_em = null, criado_em = now() where id = :'v';
select sim.confere('a venda está qualificada, sem conversa e com CEP e número',
  (select status = '0_qualificado' and regexp_replace(coalesce(cep, ''), '\D', '', 'g') ~ '^\d{8}$' and coalesce(numero, '') <> ''
     from public.vendas where id = :'v')
  and not exists (select 1 from public.mari_conversas where venda_id = :'v'), null);

-- a fila: conversas primeiro; sem nenhuma esperando, a venda (até 6 voltas para esvaziar conversas da cópia)
create temp table x189_fila (r jsonb);
do $$ declare i int; r jsonb; begin
  for i in 1..6 loop
    r := public.mari_viab_pendentes(1);
    insert into x189_fila values (r);
    exit when r::text like '%"alvo": "venda"%' or r = '[]'::jsonb;
  end loop;
end $$;
select sim.confere('a venda sem conversa saiu na fila do robô, com o id dela no lugar da conversa e o endereço',
  exists (select 1 from x189_fila f, jsonb_array_elements(f.r) e
           where e ->> 'alvo' = 'venda' and e ->> 'conversa_id' = :'v' and e ->> 'venda_id' = :'v' and e ->> 'cep' ~ '^\d{8}$'),
  (select string_agg(r::text, ' | ') from x189_fila));
select sim.confere('pega pelo robô, não volta na fila antes de 30 min',
  not (public.mari_viab_pendentes(1)::text like '%' || :'v' || '%'), null);

-- operador ocupado: volta para a fila
select coalesce((public.mari_viab_gravar(:'v', '{"retry": true}'::jsonb, null, null)) ->> 'resultado', '') as r1 \gset
select sim.confere('ocupado: a venda volta para a fila', :'r1' = 'de_volta_na_fila'
  and (select nio_viab_em is null and nio_viab_resultado is null from public.vendas where id = :'v'), :'r1');
select sim.confere('e sai de novo na fila', public.mari_viab_pendentes(1)::text like '%' || :'v' || '%', null);

-- o robô responde viável
select (public.mari_viab_gravar(:'v', '{"resultado": "viavel", "velocidade": "500 Mega", "endereco": {"resolvido": "RUA X189, 20"}}'::jsonb, null, null)) as r2 \gset
select sim.confere('viável do robô grava na venda, origem niogen, com o endereço do portal',
  (select nio_viab_resultado = 'viavel' and nio_viab_origem = 'niogen' and nio_viab_velocidade = '500 Mega'
          and nio_viab_endereco_portal = 'RUA X189, 20' from public.vendas where id = :'v'), :'r2');
select sim.confere('a consulta fica no histórico do operador e no log da viabilidade',
  exists (select 1 from public.operador_consultas where venda_id = :'v' and tipo = 'viabilidade' and resultado = 'viavel')
  and exists (select 1 from public.nio_viab_log where venda_id = :'v' and origem = 'niogen' and resultado = 'viavel'), null);
select sim.confere('com a viabilidade, a venda não volta para a fila',
  not (public.mari_viab_pendentes(1)::text like '%' || :'v' || '%'), null);
select sim.como('backoffice');
select sim.confere('a ficha vê a viabilidade do portal ok', (select nio_viab_ok from public.v_vendas where id = :'v'), null);

-- a do time vence: resposta atrasada do robô não sobrescreve
select sim.como('servico');
update public.vendas set nio_viab_resultado = 'viavel', nio_viab_origem = 'manual' where id = :'v';
select public.mari_viab_gravar(:'v', '{"resultado": "sem_viabilidade"}'::jsonb, null, null);
select sim.confere('resposta atrasada do robô não troca a viabilidade registrada',
  (select nio_viab_resultado = 'viavel' and nio_viab_origem = 'manual' from public.vendas where id = :'v'), null);

-- a conversa continua no gravar de sempre (o id de conversa não cai no caminho da venda)
select coalesce((public.mari_viab_gravar(:'c', '{"resultado": "viavel"}'::jsonb, null, null)) ->> 'alvo', '') as r3 \gset
select sim.confere('id de conversa grava na conversa, como antes', coalesce(:'r3', '') = ''
  and (select nio_viab_resultado = 'viavel' from public.mari_conversas where id = :'c'), :'r3');
