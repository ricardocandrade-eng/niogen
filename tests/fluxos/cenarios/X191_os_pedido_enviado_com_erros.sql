-- id: X191
-- titulo: 0475 (03/12): OS em "Pedido Enviado com Erros" espera a Nio 2 h sem alarme; passou de 2 h vira exceção do time (chamado no TI da Nio); outro status desfaz
-- tipo: atual
select sim.venda_pronta('Erro X191') as c \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'c'), 'os_agendar', jsonb_build_object('os', '91' || sim._conv(:'c'), 'dia', (current_date + 2)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select public.os_registrar_leitura('91' || sim._conv(:'c'), 'operador',
  jsonb_build_object('status_ordem', 'Pedido Enviado com Erros', 'status_agendamento', 'Agendamento Realizado',
                     'agendamento_data', (current_date + 2)::text, 'janela', '08:00 - 12:00'));
select estado, excecao, vez, coalesce(acao, '') as acao from public.os_andamento where pedido = '91' || sim._conv(:'c') \gset
select sim.confere('"Pedido Enviado com Erros" tem tradução, não é "texto novo"', :'acao' not like '%traduzir%' and :'estado' in ('aberta', 'agendada'), :'estado' || ' · ' || :'acao');
select sim.confere('nas primeiras 2 h: sem exceção, vez da Nio', not :'excecao'::boolean and :'vez' = 'nio', :'vez');
select sim.confere('o texto não fica na lista do que falta traduzir',
  not exists (select 1 from public.config_os_estados where campo = 'status_ordem' and texto_norm = 'pedido enviado com erros' and estado is null), '');

-- 1 h depois: ainda dentro do prazo
select public.os_prazo_vencer(now() + interval '1 hour');
select sim.confere('1 h depois: ainda espera a Nio',
  (select not excecao from public.os_andamento where pedido = '91' || sim._conv(:'c')), '');

-- 3 h depois: venceu
select public.os_prazo_vencer(now() + interval '3 hours');
select excecao, vez, coalesce(acao, '') as acao from public.os_andamento where pedido = '91' || sim._conv(:'c') \gset
select sim.confere('3 h depois: exceção do time com o chamado no TI da Nio', :'excecao'::boolean and :'vez' = 'time' and :'acao' like '%TI da Nio%', :'acao');

-- a mesma leitura de novo não apaga o aviso
select public.os_registrar_leitura('91' || sim._conv(:'c'), 'operador',
  jsonb_build_object('status_ordem', 'Pedido Enviado com Erros', 'status_agendamento', 'Agendamento Realizado',
                     'agendamento_data', (current_date + 2)::text, 'janela', '08:00 - 12:00'));
select sim.confere('leitura igual mantém a exceção',
  (select excecao and acao like '%TI da Nio%' from public.os_andamento where pedido = '91' || sim._conv(:'c')), '');

-- a Nio corrigiu: outro status desfaz sozinho
select public.os_registrar_leitura('91' || sim._conv(:'c'), 'operador',
  jsonb_build_object('status_ordem', 'Em Aprovisionamento', 'status_agendamento', 'Agendamento Realizado',
                     'agendamento_data', (current_date + 2)::text, 'janela', '08:00 - 12:00'));
select sim.confere('Nio corrigiu (Em Aprovisionamento): a exceção sai',
  (select not excecao and estado = 'agendada' from public.os_andamento where pedido = '91' || sim._conv(:'c')), '');
select public.os_prazo_vencer(now() + interval '5 hours');
select sim.confere('o prazo não volta a acender com outro status',
  (select not excecao from public.os_andamento where pedido = '91' || sim._conv(:'c')), '');

-- venda em Saída: o prazo não acende
select sim.venda_pronta('Saida X191') as s \gset
select sim.como('backoffice');
select public.backoffice_momento(sim.venda(:'s'), 'os_agendar', jsonb_build_object('os', '92' || sim._conv(:'s'), 'dia', (current_date + 2)::text, 'periodo', '08:00', 'forma', 'boleto'));
select sim.fila_rodar();
select sim.como('servico');
select public.os_registrar_leitura('92' || sim._conv(:'s'), 'operador', '{"status_ordem": "Pedido Enviado com Erros"}'::jsonb);
select sim.como('backoffice');
select public.lead_sair(:'s', null, 'teste_duplicada', null, null, null, true);
select sim.fila_rodar();
select sim.como('servico');
select public.os_prazo_vencer(now() + interval '3 hours');
select sim.confere('venda fora do andamento: o prazo não acende',
  (select not excecao from public.os_andamento where pedido = '92' || sim._conv(:'s')), '');
