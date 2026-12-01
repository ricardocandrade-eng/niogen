-- id: X173
-- titulo: 0453 (mapa de cobertura do DFV): classe A/B/C/sem_dado/distrito pela regra da config, lista de prefixos da Meta só com cidades A e B e prefixo dentro da faixa da UF, painel e lista só do admin e da agência (0454), fila marca a tentativa, conferência acusa mapa velho e as 4 duplicatas DF de cidades de GO saíram do config_area
-- tipo: atual

select sim.como('servico');
delete from public.dfv_cobertura_prefixo;
update public.dfv_cobertura_cidade set atualizado_em = now(), tentado_em = now(), erro = null;
-- 01/12: a cópia já traz o mapa real (rodada da madrugada), com os domicílios de Contagem; o cenário parte de Contagem sem eles,
-- senão "portas sem domicílios" acha o número guardado e deixa de ser erro (só passava com a tabela vazia).
update public.dfv_cobertura_cidade k set domicilios_ibge_2022 = null, classe = null, erro = null
 where k.area_id in (select id from public.config_area where uf = 'MG' and area_norm(cidade) = 'CONTAGEM');

-- 1) config_area: as 4 cidades de GO não têm mais linha DF, e a de GO continua
select sim.confere('cidades de GO sem a duplicata DF',
  not exists (select 1 from public.config_area where uf = 'DF'
               and municipio_gdp in ('AGUAS LINDAS DE GOIAS', 'NOVO GAMA', 'CIDADE OCIDENTAL', 'SANTO ANTONIO DO DESCOBERTO'))
  and (select count(*) from public.config_area where uf = 'GO'
        and municipio_gdp in ('AGUAS LINDAS DE GOIAS', 'NOVO GAMA', 'CIDADE OCIDENTAL', 'SANTO ANTONIO DO DESCOBERTO')) = 4,
  (select string_agg(uf || ' ' || cidade, ', ') from public.config_area where area_norm(cidade) = 'NOVO GAMA'));

-- 2) gravação e classe: Betim A (90 %), Salvador B (40 %), Ibirité C (10 %), Taguatinga distrito (DF, polo Brasília, sem dado)
select sim.confere('Betim A, com 1 prefixo (o 00069 fora da faixa entra na tabela mas não na lista)',
  (select r ->> 'classe' = 'A' and (r ->> 'prefixos')::int = 2 from (select public.dfv_cobertura_gravar(jsonb_build_object(
     'area_id', (select id from public.config_area where uf = 'MG' and area_norm(cidade) = 'BETIM'),
     'municipio_dfv', 'BETIM', 'particao', '2026-11-30', 'bairros', 3, 'portas', 900, 'livres', 700, 'ja_nio', 200, 'domicilios', 1000,
     'prefixos', jsonb_build_array(jsonb_build_object('prefixo', '32600', 'livres', 600, 'ceps', 10, 'ocup', 0.2),
                                   jsonb_build_object('prefixo', '00069', 'livres', 3, 'ceps', 1, 'ocup', 0)))) r) x), null);
select sim.confere('Salvador B',
  (select public.dfv_cobertura_gravar(jsonb_build_object(
     'area_id', (select id from public.config_area where uf = 'BA' and area_norm(cidade) = 'SALVADOR'),
     'portas', 400, 'livres', 350, 'ja_nio', 50, 'domicilios', 1000, 'bairros', 2,
     'prefixos', jsonb_build_array(jsonb_build_object('prefixo', '40000', 'livres', 350, 'ceps', 5, 'ocup', 0.1)))) ->> 'classe' = 'B'), null);
select sim.confere('Ibirité C (fica fora da lista)',
  (select public.dfv_cobertura_gravar(jsonb_build_object(
     'area_id', (select id from public.config_area where uf = 'MG' and area_norm(cidade) = 'IBIRITE'),
     'portas', 100, 'livres', 90, 'ja_nio', 10, 'domicilios', 1000, 'bairros', 1,
     'prefixos', jsonb_build_array(jsonb_build_object('prefixo', '32400', 'livres', 90, 'ceps', 3, 'ocup', 0.1)))) ->> 'classe' = 'C'), null);
select sim.confere('Taguatinga distrito (conurbada de Brasília, DFV sem nada)',
  (select public.dfv_cobertura_gravar(jsonb_build_object(
     'area_id', (select id from public.config_area where uf = 'DF' and area_norm(cidade) = 'TAGUATINGA'), 'portas', 0)) ->> 'classe' = 'distrito'), null);
select sim.confere('portas sem domicílios vira erro, não classe',
  (select (r ->> 'ok')::boolean = false from (select public.dfv_cobertura_gravar(jsonb_build_object(
     'area_id', (select id from public.config_area where uf = 'MG' and area_norm(cidade) = 'CONTAGEM'), 'portas', 10)) r) x), null);
select sim.confere('o erro fica gravado na cidade, sem classe',
  (select erro is not null and classe is null from public.dfv_cobertura_cidade k join public.config_area a on a.id = k.area_id
    where a.uf = 'MG' and area_norm(a.cidade) = 'CONTAGEM'), null);

-- 3) lista da Meta e painel: admin e agência (0454); backoffice não
select sim.como('admin');
select sim.confere('lista da Meta: Betim e Salvador, sem o prefixo fora da faixa e sem a cidade C',
  (select m ->> 'texto' = E'BR:32600\nBR:40000' and (m ->> 'n')::int = 2 and (m ->> 'fora_da_uf')::int = 1
     from (select public.dfv_prefixos_meta() m) x),
  (select public.dfv_prefixos_meta()::text));
select sim.confere('painel do admin traz as classes',
  (select (p -> 'classes' ->> 'A')::int >= 1 and (p -> 'classes' ->> 'C')::int >= 1 and jsonb_array_length(p -> 'cidades') > 100
     from (select public.dfv_cobertura_painel() p) x), null);

-- 0454 (Ricardo 30/11: "Pode liberar para agência"): a agência lê o painel e a lista, sem o erro interno da cidade
select sim.como('agencia');
select sim.confere('agência baixa a mesma lista da Meta',
  (select public.dfv_prefixos_meta() ->> 'texto' = E'BR:32600\nBR:40000'), null);
select sim.confere('agência vê o painel, sem o erro da última tentativa',
  (select (p -> 'classes' ->> 'A')::int >= 1 and (p ->> 'com_erro')::int = 0
          and not exists (select 1 from jsonb_array_elements(p -> 'cidades') c where c ->> 'erro' is not null)
     from (select public.dfv_cobertura_painel() p) x), null);
select sim.como('backoffice');
select sim.confere('a porta da agência segue sem leitura indevida', public.agencia_leituras_indevidas() = '[]'::jsonb,
  public.agencia_leituras_indevidas()::text);

select sim.como('backoffice');
do $$
begin
  begin
    perform public.dfv_cobertura_painel();
    perform sim.confere('backoffice NÃO vê o painel', false, 'passou');
  exception when insufficient_privilege then
    perform sim.confere('backoffice NÃO vê o painel', true);
  end;
  begin
    perform public.dfv_prefixos_meta();
    perform sim.confere('backoffice NÃO baixa a lista', false, 'passou');
  exception when insufficient_privilege then
    perform sim.confere('backoffice NÃO baixa a lista', true);
  end;
  begin
    perform public.dfv_cobertura_gravar('{"area_id": 1}'::jsonb);
    perform sim.confere('backoffice NÃO grava', false, 'passou');
  exception when insufficient_privilege then
    perform sim.confere('backoffice NÃO grava', true);
  end;
end $$;

-- 4) fila: marca a tentativa e não devolve a mesma cidade duas vezes na mesma noite
select sim.como('servico');
update public.dfv_cobertura_cidade set atualizado_em = now() - interval '40 days', tentado_em = null
 where area_id in (select id from public.config_area where uf = 'MG' and area_norm(cidade) in ('BETIM', 'IBIRITE'));
create temp table x173_ids as
  select array_agg(id) as ids from public.config_area
   where (uf = 'MG' and area_norm(cidade) in ('BETIM', 'IBIRITE')) or (uf = 'BA' and area_norm(cidade) = 'SALVADOR');
select sim.confere('fila: das 3 pedidas, só Betim e Ibirité (vencidas); Salvador está em dia',
  (select jsonb_array_length(f -> 'cidades') = 2
          and (select count(*) from jsonb_array_elements(f -> 'cidades') c where c ->> 'municipio' in ('BETIM', 'IBIRITE')) = 2
     from (select public.dfv_cobertura_fila(60, (select ids from x173_ids)) f) x), null);
select sim.confere('fila: tentada agora não volta na mesma noite',
  (select jsonb_array_length(public.dfv_cobertura_fila(60, (select ids from x173_ids)) -> 'cidades') = 0), null);
select sim.confere('fila: forçada pelo admin/robô volta',
  (select jsonb_array_length(public.dfv_cobertura_fila(60, (select ids from x173_ids), true) -> 'cidades') = 3), null);

-- 5) conferência: cidades velhas = atenção; mapa inteiro velho = falha
select sim.como('backoffice');
select sim.confere('conferência: cidade com mapa velho ou erro = atenção',
  (select i ->> 'nivel' = 'atencao' and (i ->> 'n')::int >= 3 from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'dfv_cobertura'),
  (select i::text from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'dfv_cobertura'));
select sim.como('servico');
update public.dfv_cobertura_cidade set atualizado_em = now() - interval '40 days';
select sim.como('backoffice');
select sim.confere('conferência: nenhuma cidade medida em 35 dias = falha, com o que fazer',
  (select i ->> 'nivel' = 'falha' and i ->> 'fazer' like '%dfv_cobertura%' from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'dfv_cobertura'),
  (select i::text from jsonb_array_elements(public.conferencia_itens('dharma')) i where i ->> 'codigo' = 'dfv_cobertura'));
