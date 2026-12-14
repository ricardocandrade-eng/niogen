-- id: X253
-- titulo: 0531 (P205, caso L-1237): a linha "Aguardando retorno do form" da Live 2.0 segue a lista Pedidos à Nio — fica quando o cliente escreve e quando a data vence, e sai com a resposta, o viável ou a Saída
-- tipo: atual
select sim.lead_pronto('Ana X253') as a \gset
select sim.lead_pronto('Bia X253') as b \gset
select sim.lead_com_venda('Caio X253') as c \gset
select sim.lead_com_venda('Davi X253') as e \gset
select sim._servico();
select public.mari_viab_gravar(:'a', '{"resultado":"sem_viabilidade"}'::jsonb, '{"match":"nao_encontrado","total_fachadas_no_cep":3}'::jsonb, null)::text as r \gset
select public.mari_viab_gravar(:'b', '{"resultado":"sem_viabilidade"}'::jsonb, '{"match":"nao_encontrado","total_fachadas_no_cep":3}'::jsonb, null)::text as r \gset
select sim.venda(:'c')::text as vc \gset
select sim.venda(:'e')::text as ve \gset
select ((now() at time zone 'America/Sao_Paulo')::date + 2)::text as ate \gset

-- 1) enviou: a linha aparece com o tipo e os botões de sempre
select sim.como('backoffice');
select public.backoffice_conversa_espera(:'a', :'ate'::date, 'Aguardando retorno do form (cadastro da unidade)')::text as r \gset
select public.backoffice_conversa_espera(:'b', :'ate'::date, 'Aguardando retorno do form (CEP e número)')::text as r \gset
select public.live2_fila()::text as f \gset
select coalesce((select x::text from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'), '{}') as l \gset
select sim.confere('enviou o formulário: a linha está na Live, com o tipo do pedido',
  (:'l')::jsonb ->> 'fonte' = 'form' and (:'l')::jsonb ->> 'oque' like '%Aguardando retorno do form (cadastro da unidade)%', left(:'l', 500));
select sim.confere('com Ver a resposta da Nio e Já conferi ✓',
  exists (select 1 from jsonb_array_elements((:'l')::jsonb -> 'acoes') y where y ->> 'a' = 'link' and coalesce(y ->> 'url', '') <> '')
  and exists (select 1 from jsonb_array_elements((:'l')::jsonb -> 'acoes') y where y ->> 'fn' = 'live2_baixa'), (:'l')::jsonb ->> 'acoes');

-- 2) o cliente escreve: a espera termina, o lembrete continua (antes sumia)
select sim.cliente_escreve(:'a', 'oi, alguma novidade?');
select sim.como('backoffice');
select sim.confere('premissa: a espera terminou', (select espera_motivo is null from public.mari_conversas where id = :'a'));
select public.live2_fila()::text as f \gset
select coalesce((select x::text from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a'), '{}') as l \gset
select sim.confere('o cliente escreveu: o lembrete do formulário continua na Live', (:'l')::jsonb -> 'fontes' @> '["form:conversa"]'::jsonb, left(:'l', 500));

select sim._servico();
update public.mari_conversas set funil_etapa = 'viu_planos', cobertura_decisao = 'elegivel_200m' where id = :'a';
select sim.como('backoffice');
select sim.confere('e a Live não manda pedir de novo a liberação que já foi pedida (X244)',
  not exists (select 1 from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'a' and x ->> 'tipo' = 'conferir_endereco'));

-- 3) a data venceu: continua, com o prazo vencido (antes sumia)
select sim._servico();
update public.nio_pedidos set conferir_em = conferir_em - 5 where conversa_id = :'b';
update public.mari_conversas set espera_ate = now() - interval '1 hour' where id = :'b';
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select coalesce((select x::text from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'b'), '{}') as l \gset
select sim.confere('a data de conferir venceu: a linha continua, vencida',
  (:'l')::jsonb -> 'fontes' @> '["form:conversa"]'::jsonb and ((:'l')::jsonb ->> 'prazo_em')::timestamptz < now(), left(:'l', 500));

-- 4) respondeu: a linha sai
select public.nio_pedido_acao((select id from public.nio_pedidos where conversa_id = :'b' and resposta is null), 'recusou')::text as r \gset
select sim._servico();
select public.mari_viab_gravar(:'a', '{"resultado":"viavel","velocidade":"700"}'::jsonb, '{"match":"exato"}'::jsonb, null)::text as r \gset
select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select sim.confere('a Nio respondeu (recusou) ou o portal deu viável: o lembrete sai',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' in (:'a', :'b') and x -> 'fontes' @> '["form:conversa"]'::jsonb));

-- 5) venda: um lembrete só; a pendência que não é formulário segue como antes
select public.pendencia_abrir(:'vc', 'viabilidade_confirmar', 'Formulário enviado à Nio: Liberação da fachada (200 m)', :'ate'::date)::text as r \gset
select public.pendencia_abrir(:'ve', 'viabilidade_confirmar', 'Célula semi bloqueada da mancha: confirmar com a Nio', :'ate'::date)::text as r \gset
select sim.confere('premissa: só o formulário virou pedido',
  (select count(*) = 1 from public.nio_pedidos where venda_id = :'vc' and resposta is null) and not exists (select 1 from public.nio_pedidos where venda_id = :'ve'));
select public.live2_fila()::text as f \gset
select coalesce((select x::text from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'venda_id' = :'vc'), '{}') as l \gset
select sim.confere('venda com formulário: uma linha, um lembrete',
  (select count(*) = 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'venda_id' = :'vc')
  and (length((:'l')::text) - length(replace((:'l')::text, '📝', ''))) = 1, left(:'l', 600));
select sim.confere('venda com célula semi bloqueada: a linha de hoje continua',
  exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'venda_id' = :'ve' and x -> 'fontes' @> '["form:venda"]'::jsonb));
select public.lead_sair(:'c', :'vc', 'fachada_nao_atendida', null, null, null, false)::text as r \gset
select public.live2_fila()::text as f \gset
select sim.confere('o lead foi para a Saída: o lembrete sai',
  not exists (select 1 from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'venda_id' = :'vc' and x -> 'fontes' @> '["form:venda"]'::jsonb));
select sim._servico();
