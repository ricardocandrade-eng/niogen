-- id: X252
-- titulo: 0530 (P022, Ricardo, 11/12): a cadência não procura horário para hora vazia nem calcula feriado à toa — e a janela dos toques e o "ao vivo" da Mari dão o mesmo resultado
-- tipo: atual
select sim.como('servico');
update public.config_regras set valor = '{"abre": "09:00", "fecha": "21:00", "todos_os_dias": true}'::jsonb where chave = 'mari_horario_toques';

-- hora vazia: vazio, sem abrir nenhum dia · "todos os dias": sem olhar feriado nem dia da semana
set track_functions = 'all';
begin;
select (public.mari_proximo_horario(null, 'Belo Horizonte') is null) as vazio \gset
select coalesce(sum(calls), 0) as dias_vazio from pg_stat_xact_user_functions where funcname = 'mari_janela_toque' \gset
select public.mari_proximo_horario('2026-12-13 03:10-03', 'Belo Horizonte') as dom_cedo, public.mari_proximo_horario('2026-12-25 22:15-03', 'Belo Horizonte') as natal_noite,
       public.mari_proximo_horario('2026-12-14 10:07-03', 'Belo Horizonte') as dentro \gset
select coalesce(sum(calls), 0) as feriados from pg_stat_xact_user_functions where funcname = 'mari_janela_dia' \gset
commit;
select sim.confere('hora vazia devolve vazio', :'vazio'::boolean);
select sim.confere('hora vazia não percorre os dias', :dias_vazio = 0, :'dias_vazio' || ' dia(s) lido(s)');
select sim.confere('com "todos os dias", feriado e dia da semana não são calculados', :feriados = 0, :'feriados' || ' leitura(s)');
select sim.confere('domingo de madrugada vai para as 9h do mesmo dia', :'dom_cedo'::timestamptz = '2026-12-13 09:00-03'::timestamptz, :'dom_cedo');
select sim.confere('Natal à noite vai para as 9h do dia seguinte', :'natal_noite'::timestamptz = '2026-12-26 09:00-03'::timestamptz, :'natal_noite');
select sim.confere('dentro do horário não muda', :'dentro'::timestamptz = '2026-12-14 10:07-03'::timestamptz, :'dentro');

-- chave desligada: volta a valer a janela por dia da semana e feriado
insert into public.config_feriados (data, nome, escopo) select '2026-12-25', 'Natal', 'nacional'
 where not exists (select 1 from public.config_feriados where data = '2026-12-25' and escopo = 'nacional');
update public.config_regras set valor = jsonb_set(valor, '{todos_os_dias}', 'false') where chave = 'mari_horario_toques';
select sim.confere('chave desligada: a janela é a do dia da semana',
  (select bool_and((j.abre, j.fecha) is not distinct from (d.abre, d.fecha)) and count(j.abre) > 0
     from generate_series('2026-12-13'::date, '2026-12-26', '1 day') x, lateral public.mari_janela_toque(x::date, 'Belo Horizonte') j,
          lateral public.mari_janela_dia(x::date, 'Belo Horizonte') d));
select sim.confere('chave desligada: feriado sem janela',
  (select j.abre is null and j.fecha is null from public.mari_janela_toque('2026-12-25', 'Belo Horizonte') j));
update public.config_regras set valor = jsonb_set(valor, '{todos_os_dias}', 'true') where chave = 'mari_horario_toques';

-- "em negociação" do ao vivo = a conta pela v_mari_quadro
select sim.lead_novo('Nina X252', 'Oi', '5531990002521') as n \gset
update public.mari_conversas set plano_escolhido = (select codigo from public.config_planos order by codigo limit 1) where id = :'n';
select sim.como('admin');
select (public.mari_ao_vivo() -> 'em_negociacao' ->> 'conversas')::int as neg \gset
select count(*) as neg_quadro from public.v_mari_quadro q join public.mari_conversas c on c.id = q.id
 where not q.teste and q.venda_id is null and q.coluna not in ('encerrada') and (q.plano_escolhido is not null or q.coluna in ('planos', 'dados', 'completo')) \gset
select sim.confere('"em negociação" do ao vivo bate com o quadro', :neg = :neg_quadro and :neg > 0, :'neg' || ' × ' || :'neg_quadro');
select sim.como('servico');
