-- id: X244
-- titulo: Conferir o endereço em paralelo (P198, 10/12): o cliente viu os planos, o portal não deu "viável" e o DFV diz 200 m ou mancha → o time ganha a linha "conferir o endereço" na Live, e a vez continua com a Mari (situação, resposta e lembretes iguais); a linha sai com o viável, o formulário enviado ou a Saída (0522)
-- tipo: atual
select sim.lead_pronto('Eva X244') as c \gset
select sim._servico();
update public.mari_conversas set funil_etapa = 'viu_planos', cobertura_decisao = 'elegivel_200m', nio_viab_resultado = 'sem_viabilidade',
       nio_viab_em = now() - interval '1 hour', cobertura_em = now() - interval '1 hour' where id = :'c';
select coalesce((select situacao from public.v_lead_situacao where conversa_id = :'c'), '') as sit0 \gset
select coalesce(sim.lead_de(:'c') ->> 'status', '') as st0, coalesce(sim.lead_de(:'c') ->> 'vez', '') as vez0 \gset
select sim.confere('partida: viu os planos com o portal em "sem viabilidade" e o DFV a 200 m — a Mari atendendo',
  :'sit0' = 'mari_atendendo' and :'st0' = 'viu_planos', :'sit0' || ' · ' || :'st0' || ' · ' || :'vez0');

-- 1) o time ganha a linha, dentro do prazo
select sim.como('backoffice');
select coalesce((select x::text from jsonb_array_elements(public.live_conferir()) x
                  where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'conferir_endereco'), '{}') as it \gset
select sim.confere('o time ganha a linha "conferir o endereço"', (:'it')::jsonb ->> 'tipo' = 'conferir_endereco', left(:'it', 300));
select sim.confere('…com o endereço, os 200 m e o prazo de 4 h ainda correndo',
  (:'it')::jsonb ->> 'texto' like '%a Mari segue atendendo%' and (:'it')::jsonb ->> 'texto' like '%Rua Simulada%' and (:'it')::jsonb ->> 'texto' like '%200 m%'
  and (:'it')::jsonb ->> 'texto' like '%(prazo: 4 h)%' and (:'it')::jsonb ->> 'texto' not like '%VENCIDO%', (:'it')::jsonb ->> 'texto');
select public.live2_fila()::text as f \gset
select coalesce((select x::text from jsonb_array_elements((:'f')::jsonb -> 'fila') x where x ->> 'conversa_id' = :'c'), '{}') as l \gset
select sim.confere('na Live 2.0: o lead entra na fila pelo aviso novo, que é tarefa do tipo Nio',
  (:'l')::jsonb -> 'fontes' ? 'conferir:conferir_endereco' and public._live2_tipo_conferir('conferir_endereco') = 'nio', left(:'l', 400));
select sim.confere('…com o botão que abre a ficha na Viabilidade',
  exists (select 1 from jsonb_array_elements((:'l')::jsonb -> 'acoes') y where y ->> 'a' = 'abrir' and y ->> 'etapa' = 'viab' and y ->> 'rotulo' = 'Conferir o endereço'),
  (:'l')::jsonb ->> 'acoes');

-- 2) a vez não mudou: a Mari segue respondendo e lembrando
select sim.confere('situação, status e vez são os de antes (a Mari atendendo)',
  coalesce((select situacao from public.v_lead_situacao where conversa_id = :'c'), '') = :'sit0'
  and coalesce(sim.lead_de(:'c') ->> 'status', '') = :'st0' and coalesce(sim.lead_de(:'c') ->> 'vez', '') = :'vez0', sim.lead_de(:'c')::text);
select sim._servico();
select sim.confere('a Mari pode responder o cliente',
  (public.mari_pode_falar(sim._conv(:'c'), 'resposta', null) ->> 'pode')::boolean, public.mari_pode_falar(sim._conv(:'c'), 'resposta', null)::text);
select sim.confere('…e o lembrete da escada continua saindo',
  (public.mari_pode_falar(sim._conv(:'c'), 'lembrete', 'F1') ->> 'pode')::boolean, public.mari_pode_falar(sim._conv(:'c'), 'lembrete', 'F1')::text);

-- 3) passou de 4 h: o texto acende
update public.mari_conversas set nio_viab_em = now() - interval '5 hours', cobertura_em = now() - interval '5 hours' where id = :'c';
select sim.como('backoffice');
select sim.confere('passou de 4 h: PRAZO VENCIDO no texto',
  exists (select 1 from jsonb_array_elements(public.live_conferir()) x
           where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'conferir_endereco' and x ->> 'texto' like '%PRAZO DE 4 h VENCIDO%'), '');

-- 4) mancha da Nio: o texto fala da mancha e do formulário
select sim._servico();
update public.mari_conversas set cobertura_decisao = 'elegivel_mancha' where id = :'c';
select sim.como('backoffice');
select sim.confere('dentro da mancha: o texto manda conferir o ponto e pedir a liberação',
  exists (select 1 from jsonb_array_elements(public.live_conferir()) x
           where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'conferir_endereco' and x ->> 'texto' ilike '%mancha%' and x ->> 'texto' ilike '%formulário%'), '');

-- 5) saídas: formulário enviado (o lead fica em espera), o viável e a Saída
select sim._servico();
update public.mari_conversas set cobertura_decisao = 'elegivel_200m', espera_ate = now() + interval '2 days', espera_em = now(),
       espera_motivo = 'Aguardando retorno do form (CEP e número)' where id = :'c';
select sim.como('backoffice');
select sim.confere('formulário enviado à Nio: a linha sai (fica a do retorno do form)',
  not exists (select 1 from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'conferir_endereco'), '');
select sim._servico();
update public.mari_conversas set espera_ate = null, espera_em = null, espera_motivo = null where id = :'c';
select sim.como('backoffice');
-- o formulário também abre um pedido à Nio (0527): sem encerrá-lo, a linha não volta (0531, X253)
select public.nio_pedido_acao((select id from public.nio_pedidos where conversa_id = :'c' and resposta is null), 'cancelar')::text as r \gset
select sim.confere('a espera e o pedido acabaram sem o viável: a linha volta',
  exists (select 1 from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'conferir_endereco'), '');
select sim._servico();
update public.mari_conversas set nio_viab_resultado = 'viavel', nio_viab_em = now() where id = :'c';
select sim.como('backoffice');
select sim.confere('o portal deu viável: a linha sai',
  not exists (select 1 from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'conferir_endereco'), '');
select sim._servico();
update public.mari_conversas set nio_viab_resultado = 'sem_viabilidade' where id = :'c';
select sim.como('backoffice');
select public.lead_sair(:'c', null, 'fachada_nao_atendida');
select sim.fila_rodar();
select sim.como('backoffice');
select sim.confere('Saída · fachada não atendida: a linha sai',
  not exists (select 1 from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'c' and x ->> 'tipo' = 'conferir_endereco'), '');

-- 6) quem ainda não viu os planos não entra (a Mari mostra os planos logo depois do CEP)
select sim.lead_novo('Ivo X244') as c2 \gset
select sim._servico();
update public.mari_conversas set cep = '36010000', numero = '10', cidade = 'Juiz de Fora', uf = 'MG', dentro_area = true, funil_etapa = 'viavel',
       cobertura_decisao = 'elegivel_200m', nio_viab_resultado = 'sem_viabilidade', nio_viab_em = now() - interval '5 hours' where id = :'c2';
select sim.como('backoffice');
select sim.confere('ainda não viu os planos: sem linha',
  (select funil_etapa from public.mari_conversas where id = :'c2') = 'viavel'
  and not exists (select 1 from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'c2' and x ->> 'tipo' = 'conferir_endereco'),
  (select funil_etapa from public.mari_conversas where id = :'c2'));

-- 7) Qualificado só pelos 200 m continua como era: a vez é do time (status conferir 200 m) e não ganha uma segunda linha
select sim.lead_com_venda('Tom X244') as c4 \gset
select sim._servico();
update public.mari_conversas set cobertura_decisao = 'elegivel_200m', nio_viab_resultado = 'sem_viabilidade' where id = :'c4';
update public.vendas set nio_viab_resultado = 'sem_viabilidade' where id = sim.venda(:'c4');
select sim.confere('qualificado só pelos 200 m: conferir 200 m, vez do time',
  sim.lead_de(:'c4') ->> 'status' = 'conferir_200m' and sim.lead_de(:'c4') ->> 'vez' = 'time', sim.lead_de(:'c4')::text);
select sim.como('backoffice');
select sim.confere('…sem a linha nova (não duplica)',
  not exists (select 1 from jsonb_array_elements(public.live_conferir()) x where x ->> 'conversa_id' = :'c4' and x ->> 'tipo' = 'conferir_endereco'), '');
