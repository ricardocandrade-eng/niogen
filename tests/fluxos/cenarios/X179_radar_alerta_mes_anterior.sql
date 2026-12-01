-- id: X179
-- titulo: 0460 (Ricardo, 01/12: "Faz o alerta do Radar olhar também o mês anterior"): VI, VE ou recompra acima de zero no mês anterior acende a conferência do Radar mesmo com o mês corrente zerado; dois meses atrás não acende
-- tipo: atual
select to_char(now() at time zone 'America/Sao_Paulo', 'YYYYMM') as m0 \gset
select to_char((now() at time zone 'America/Sao_Paulo') - interval '1 month', 'YYYYMM') as m1 \gset
select to_char((now() at time zone 'America/Sao_Paulo') - interval '2 months', 'YYYYMM') as m2 \gset

-- 1) a Nio lança neste mês uma venda indevida do mês passado: mês corrente 0, mês anterior 1 → atenção
select sim._servico();
delete from public.nio_radar_leituras;
select public.radar_importar(jsonb_build_object('radar', jsonb_build_array(
  jsonb_build_object('aba', 'Indicadores Qualidade', 'visuais', jsonb_build_array(
    jsonb_build_object('visual', 'Venda Não Reconhecida Cliente', 'ordem', 8, 'colunas', '["ANOMES", "VI", "% VI"]'::jsonb,
                       'linhas', jsonb_build_array(jsonb_build_array(:'m1', 1.0, 0.142857), jsonb_build_array(:'m0', 0.0, 0.0))))))));
select sim.como('admin');
select sim.confere('VI do mês anterior acende o Radar, mesmo com o mês corrente zerado',
  exists (select 1 from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'radar_rotina' and i ->> 'nivel' = 'atencao'),
  left((select i::text from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'radar_rotina'), 300));
select sim.confere('o texto diz que olha este mês e o anterior',
  (select i ->> 'texto' like '%anterior%' from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'radar_rotina'),
  (select i ->> 'texto' from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'radar_rotina'));

-- 2) só dois meses atrás acima de zero: não acende
select sim._servico();
delete from public.nio_radar_leituras;
select public.radar_importar(jsonb_build_object('radar', jsonb_build_array(
  jsonb_build_object('aba', 'Indicadores Qualidade', 'visuais', jsonb_build_array(
    jsonb_build_object('visual', 'Venda Não Reconhecida Cliente', 'ordem', 8, 'colunas', '["ANOMES", "VI", "% VI"]'::jsonb,
                       'linhas', jsonb_build_array(jsonb_build_array(:'m2', 1.0, 0.1), jsonb_build_array(:'m1', 0.0, 0.0), jsonb_build_array(:'m0', 0.0, 0.0))))))));
select sim.como('admin');
select sim.confere('VI de dois meses atrás não acende',
  exists (select 1 from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'radar_rotina' and i ->> 'nivel' = 'ok'),
  left((select i::text from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'radar_rotina'), 300));

-- 3) o mês corrente continua acendendo, como antes
select sim._servico();
delete from public.nio_radar_leituras;
select public.radar_importar(jsonb_build_object('radar', jsonb_build_array(
  jsonb_build_object('aba', 'Indicadores Qualidade', 'visuais', jsonb_build_array(
    jsonb_build_object('visual', 'Venda Não Reconhecida Cliente', 'ordem', 8, 'colunas', '["ANOMES", "VI", "% VI"]'::jsonb,
                       'linhas', jsonb_build_array(jsonb_build_array(:'m1', 0.0, 0.0), jsonb_build_array(:'m0', 1.0, 0.2))))))));
select sim.como('admin');
select sim.confere('VI do mês corrente continua acendendo',
  exists (select 1 from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'radar_rotina' and i ->> 'nivel' = 'atencao'),
  left((select i::text from jsonb_array_elements(public.conferencia_itens()) i where i ->> 'codigo' = 'radar_rotina'), 300));
select sim.como('servico');
