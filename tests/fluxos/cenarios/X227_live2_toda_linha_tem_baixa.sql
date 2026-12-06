-- id: X227
-- titulo: 0505 (Ricardo, 06/12: "Não consigo dar saída/baixa nos 32 atendimentos da Live" → "Foi parar na Live? Alguma ação tem que fazer. Fez? Ela sai da Live!"): o resgate da mancha (lead já em Saída) tem Já chamei ✓, Pedi a liberação ✓ e Encerrar o resgate, e cada um tira a linha da Live 2.0; e nenhuma linha da fila fica só com Abrir/Ligar
-- tipo: atual
-- mancha de teste (MG): uma célula livre (lon -43.355..-43.345)
select gen_random_uuid() as carga \gset
select public.mancha_lote(:'carga', 'MG', '[
 {"uf":"MG","city":"TESTE","name":"T-LIVRE","cell":"L1","cell_status_sales":"Sem Restrição","ocup":"5,0E-1","hp":"300","coordinates":"-43.355,-21.765,0 -43.345,-21.765,0 -43.345,-21.755,0 -43.355,-21.755,0 -43.355,-21.765,0"}
]'::jsonb, 'teste') as lote \gset
select sim.confere('a carga de teste entrou', (public.mancha_fechar(:'carga', 'MG', 'teste', 1) ->> 'celulas')::int = 1, :'lote');

-- três leads saem como sem cobertura; o resgate põe os três na célula livre
select sim.lead_pronto('Ana X227') as a \gset
select sim.lead_pronto('Bia X227') as b \gset
select sim.lead_pronto('Cid X227') as c \gset
select sim._servico();
select public.mari_viab_gravar(:'a', '{"resultado":"sem_viabilidade","geo":{"lat":-21.760,"lon":-43.250,"origem":"cep"}}'::jsonb, '{"match":"nenhum","total_fachadas_no_cep":0}'::jsonb, null);
select public.mari_viab_gravar(:'b', '{"resultado":"sem_viabilidade","geo":{"lat":-21.760,"lon":-43.250,"origem":"cep"}}'::jsonb, '{"match":"nenhum","total_fachadas_no_cep":0}'::jsonb, null);
select public.mari_viab_gravar(:'c', '{"resultado":"sem_viabilidade","geo":{"lat":-21.760,"lon":-43.250,"origem":"cep"}}'::jsonb, '{"match":"nenhum","total_fachadas_no_cep":0}'::jsonb, null);
select public.mancha_resgate_gravar(jsonb_build_array(
  jsonb_build_object('conversa_id', :'a', 'lat', -21.760, 'lon', -43.350, 'saida_em', now()),
  jsonb_build_object('conversa_id', :'b', 'lat', -21.760, 'lon', -43.350, 'saida_em', now()),
  jsonb_build_object('conversa_id', :'c', 'lat', -21.760, 'lon', -43.350, 'saida_em', now()))) as g \gset
select sim.confere('resgate: 3 tarefas abertas', (:'g'::jsonb ->> 'resgatados')::int = 3, :'g');
select sim.fila_rodar();

select sim.como('backoffice');
select public.live2_fila()::text as f \gset
select coalesce((select x::text from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'a' and x ->> 'sub' = 'mancha_resgate'), '{}') as la \gset
select sim.confere('o resgate está na Live 2.0 (Ligar · Dentro da mancha)', (:'la')::jsonb ->> 'k' is not null, left(:'f', 600));
select sim.confere('e tem as três saídas: Já chamei ✓, Pedi a liberação ✓, Encerrar o resgate (com motivo)',
  exists (select 1 from jsonb_array_elements((:'la')::jsonb -> 'acoes') y where y ->> 'fn' = 'live2_baixa' and y ->> 'rotulo' = 'Já chamei ✓')
  and exists (select 1 from jsonb_array_elements((:'la')::jsonb -> 'acoes') y where y ->> 'fn' = 'mancha_resgate_decidir' and y -> 'args' ->> 'p_estado' = 'reaberto')
  and exists (select 1 from jsonb_array_elements((:'la')::jsonb -> 'acoes') y where y ->> 'fn' = 'mancha_resgate_decidir'
                and y -> 'args' ->> 'p_estado' = 'descartado' and jsonb_array_length(y #> '{pede,opcoes}') >= 4),
  (:'la')::jsonb ->> 'acoes');
select (select (y -> 'args' ->> 'p_id')::bigint from jsonb_array_elements((:'la')::jsonb -> 'acoes') y where y ->> 'fn' = 'mancha_resgate_decidir' limit 1) as ida \gset
select (select id from public.mancha_resgate where conversa_id = :'b') as idb \gset
select (select id from public.mancha_resgate where conversa_id = :'c') as idc \gset
select sim.confere('o botão aponta o resgate do próprio lead', :ida = (select id from public.mancha_resgate where conversa_id = :'a'), :'ida');

-- (1) Já chamei ✓ → some da fila (volta em 24 h se o cliente não escrever)
select public.live2_baixa('c:' || :'a', 'cobrei') as r1 \gset
-- (2) Encerrar o resgate · Não quis → fecha de vez
select public.mancha_resgate_decidir(:idb, 'descartado', 'Não quis') as r2 \gset
-- (3) Pedi a liberação ✓ → o resgate fica 'reaberto', com a nota; o lead não muda (a liberação da Nio entra pela ficha)
select public.mancha_resgate_decidir(:idc, 'reaberto', 'pedi a liberação à Nio') as r3 \gset
select sim.confere('encerrar grava descartado com o motivo e o autor',
  (select estado = 'descartado' and nota = 'Não quis' and decidido_em is not null from public.mancha_resgate where id = :idb), :'r2');
select sim.confere('pedi a liberação grava reaberto, com a nota',
  (select estado = 'reaberto' and nota = 'pedi a liberação à Nio' from public.mancha_resgate where id = :idc), :'r3');
select sim.confere('decidir de novo é recusado (não decide duas vezes)',
  sim.recusa('select public.mancha_resgate_decidir(' || :idc || ', ''descartado'', null)') is not null, '');

select sim.como('backoffice');
select public.live2_fila()::text as f2 \gset
select sim.confere('as três linhas do resgate saíram da Live 2.0',
  not exists (select 1 from jsonb_array_elements((:'f2')::jsonb -> 'fila') x
               where x ->> 'sub' = 'mancha_resgate' and x ->> 'conversa_id' in (:'a', :'b', :'c')),
  (select string_agg(x ->> 'nome' || ' · ' || (x ->> 'sub'), ' | ') from jsonb_array_elements((:'f2')::jsonb -> 'fila') x
    where x ->> 'conversa_id' in (:'a', :'b', :'c')));

-- (4) a regra geral: nenhuma linha da fila fica só com Abrir / Assumir / Ligar / WhatsApp / link
select sim.confere('toda linha da Live 2.0 tem um botão que a fecha (ou é Responder, risco ou estrela)',
  not exists (select 1 from jsonb_array_elements(((:'f')::jsonb -> 'fila') || ((:'f2')::jsonb -> 'fila')) x
               where x ->> 'tipo' <> 'responder' and not coalesce((x ->> 'risco')::boolean, false)
                 and not exists (select 1 from jsonb_array_elements_text(x -> 'fontes') ft where ft like 'estrela%')
                 and not exists (select 1 from jsonb_array_elements(x -> 'acoes') y
                                  where coalesce(y ->> 'a', '') not in ('abrir', 'assumir', 'tel', 'wa', 'link'))),
  '');
select sim.confere('a regra geral: linha só com "abrir" ganha "Feito ✓"',
  public._live2_com_baixa('[{"a":"abrir"}]'::jsonb, 'c:x', 'decidir', false, '[]'::jsonb) @> '[{"fn":"live2_baixa","rotulo":"Feito ✓"}]'
  and jsonb_array_length(public._live2_com_baixa('[{"a":"abrir"}]'::jsonb, 'c:x', 'responder', false, '[]'::jsonb)) = 1
  and jsonb_array_length(public._live2_com_baixa('[{"a":"abrir"},{"a":"rpc","fn":"x"}]'::jsonb, 'c:x', 'ligar', false, '[]'::jsonb)) = 2, '');
select sim._servico();
