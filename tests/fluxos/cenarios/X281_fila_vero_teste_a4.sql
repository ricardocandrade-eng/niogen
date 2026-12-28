-- id: X281
-- titulo: Fila Vero (0562): teste A2 x A4 — meio a meio no 1º toque, na frente do 2º toque; desligado nada muda; fecha sozinho; 2º toque do A4 vai no A1; A4 rebaixado cai no A2
-- tipo: atual
-- Ricardo, 28/12: "Pode enviar o A4 e colocar o teste na frente".
select sim.como('servico');
update public.fila_vero set reservado_em = now();   -- só as linhas deste cenário concorrem
update public.config_regras set valor = 'true'::jsonb where chave = 'fila_vero_ativo';
update public.config_regras set valor = '5000'::jsonb where chave = 'fila_vero_ritmo_dia';
update public.config_regras set valor = '{"semana": ["00:00", "23:59"], "sabado": ["00:00", "23:59"], "domingo": ["00:00", "23:59"]}'::jsonb where chave = 'fila_vero_horario';
update public.config_regras set valor = valor || '{"vencedor": "nio_fv_a2"}'::jsonb where chave = 'fila_vero_ab';
update public.config_regras set valor = '{}'::jsonb where chave = 'fila_vero_templates_nota';
delete from public.config_feriados where data = (now() at time zone 'America/Sao_Paulo')::date;
insert into public.fila_vero (nome, telefone, segmento, status, faixa, codigo, lugar, toques)
select 'Novo X281', '55329998210' || lpad(i::text, 2, '0'), 'instalado', 'apto', 'bairro', 'x281n' || lpad(i::text, 3, '0'), 'no Centro', 0 from generate_series(1, 6) i;
insert into public.fila_vero (nome, telefone, segmento, status, faixa, codigo, lugar, toques, template, template1, wamid, ultimo_toque_em, primeiro_toque_em)
select 'Velho X281', '55329998220' || lpad(i::text, 2, '0'), 'instalado', 'enviado', 'endereco', 'x281v' || lpad(i::text, 3, '0'), 'no Centro', 1, 'nio_fv_a2', 'nio_fv_a2',
       'wamid.X281' || i, now() - interval '10 days', now() - interval '10 days' from generate_series(1, 6) i;

select sim.confere('o teste nasce desligado', not public._fv_ab_a4_aberto(), 'aberto');
select public.fila_vero_rodada(4) as x281_r0 \gset
select sim.confere('desligado: o 2º toque continua na frente',
  (select count(*) = 4 and bool_and((x ->> 'toque')::int = 2) from jsonb_array_elements(:'x281_r0'::jsonb -> 'itens') x), :'x281_r0');
select sim.confere('desligado: ninguém recebe o A4', :'x281_r0' not like '%nio_fv_a4%' and public._fv_template('instalado', 1, null) <> 'nio_fv_a4', :'x281_r0');
update public.fila_vero set reservado_em = null where codigo like 'x281%';

update public.config_regras set valor = jsonb_build_object('ligado', true, 'desde', now(), 'min_envios', 3, 'vencedor', null) where chave = 'fila_vero_ab_a4';
select public.fila_vero_rodada(4) as x281_r1 \gset
select sim.confere('ligado: o 1º toque sai na frente do 2º',
  (select count(*) = 4 and bool_and((x ->> 'toque')::int = 1) from jsonb_array_elements(:'x281_r1'::jsonb -> 'itens') x), :'x281_r1');
select sim.confere('ligado: metade A2, metade A4',
  (select count(*) filter (where x ->> 'template' = 'nio_fv_a2') = 2 and count(*) filter (where x ->> 'template' = 'nio_fv_a4') = 2
     from jsonb_array_elements(:'x281_r1'::jsonb -> 'itens') x), :'x281_r1');
select sim.confere('o A4 leva nome, lugar e o código do botão',
  (select bool_and(jsonb_array_length(x -> 'params') = 2 and x ->> 'codigo' like 'x281n%') from jsonb_array_elements(:'x281_r1'::jsonb -> 'itens') x), :'x281_r1');
select sim.confere('2º toque de quem recebeu o A4 vai no A1', public._fv_template('instalado', 2, 'nio_fv_a4') = 'nio_fv_a1', public._fv_template('instalado', 2, 'nio_fv_a4'));
select sim.confere('quem não instalou continua no B1', public._fv_template('nao_instalou', 1, null) = 'nio_fv_b1', public._fv_template('nao_instalou', 1, null));
update public.config_regras set valor = '{"nio_fv_a4": {"score": "RED", "status": "APPROVED"}}'::jsonb where chave = 'fila_vero_templates_nota';
select sim.confere('A4 rebaixado pela Meta cai no A2', public._fv_template_ok('nio_fv_a4') = 'nio_fv_a2', public._fv_template_ok('nio_fv_a4'));
update public.config_regras set valor = '{}'::jsonb where chave = 'fila_vero_templates_nota';

update public.fila_vero set template1 = 'nio_fv_a4', primeiro_toque_em = now() where codigo in ('x281n001', 'x281n002', 'x281n003');
select sim.confere('o teste fecha sozinho quando o A4 chega ao total de envios, e volta o A2',
  not public._fv_ab_a4_aberto() and public._fv_template('instalado', 1, null) = 'nio_fv_a2', public._fv_template('instalado', 1, null));
update public.config_regras set valor = valor || '{"vencedor": "nio_fv_a4"}'::jsonb where chave = 'fila_vero_ab_a4';
select sim.confere('com vencedor gravado, o 1º toque fica nele', public._fv_template('instalado', 1, null) = 'nio_fv_a4', public._fv_template('instalado', 1, null));
