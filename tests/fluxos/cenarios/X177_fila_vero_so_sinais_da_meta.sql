-- id: X177
-- titulo: Fila Vero (0458): "Não tenho interesse" não pausa nem segura a rampa — só os sinais da Meta (YELLOW/RED, 131050, template); quem toca o botão vira "Cliente pediu para parar" e não recebe mais
-- tipo: atual
-- premissa (13/12): a lista do que pausa é configuração (fila_vero_pausa_qualidade); na produção, desde 04/12, só RED. Aqui entra YELLOW
-- para conferir o mecanismo; no fim, a lista só com RED: YELLOW não pausa e RED pausa.
update public.config_regras set valor = '["YELLOW", "RED"]' where chave = 'fila_vero_pausa_qualidade';
-- Ricardo, 01/12: "O que precisamos administrar é a qualidade Green de acordo com as regras da Meta. Ajuste as nossas regras pra isso."
select sim.como('servico');
insert into public.fila_vero (nome, telefone, segmento, status, template, wamid, codigo, lugar, entregue_em, ultimo_toque_em, toques)
select 'Cliente X177', '55319997700' || lpad(g::text, 2, '0'), 'instalado', 'enviado', 'nio_fv_a1', 'wamid.X177' || g, 'x177' || lpad(g::text, 4, '0'),
       'na Rua X177', now() - interval '1 hour', now() - interval '1 hour', 1
  from generate_series(1, 40) g;
-- 12 dos 40 entregues de hoje tocam "Não tenho interesse" (30 %, acima dos 15 % que pausavam)
select public.fila_vero_webhook(jsonb_build_object('metadata', jsonb_build_object('phone_number_id', '1124589070738034'),
  'messages', (select jsonb_agg(jsonb_build_object('from', '55319997700' || lpad(g::text, 2, '0'), 'type', 'button',
                                                   'context', jsonb_build_object('id', 'wamid.X177' || g),
                                                   'button', jsonb_build_object('text', 'Não tenho interesse')))
                 from generate_series(1, 12) g)));
select sim.confere('o botão "Não tenho interesse" marca "Cliente pediu para parar" (opt_out)',
  (select count(*) from public.fila_vero where telefone like '55319997700%' and status = 'opt_out'
      and motivo = 'Cliente pediu para parar: Não tenho interesse') = 12,
  (select string_agg(distinct status || ' / ' || coalesce(motivo, '-'), ' | ') from public.fila_vero where telefone like '55319997700%'));
select public._fv_cfg_set('fila_vero_ativo', 'true'::jsonb);
select public.fila_vero_guarda(jsonb_build_object('quality_rating', 'GREEN', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K'));
select sim.confere('com o número GREEN, 30 % de "Não tenho interesse" no dia não pausa o disparo',
  (public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, public._fv_cfg('fila_vero_ativo')::text);
select sim.confere('a rampa não segura mais por "Não tenho interesse"',
  coalesce(public.fila_vero_rampa() ->> 'motivo', '') not like '%"Não tenho interesse"%máximo%',
  public.fila_vero_rampa() ->> 'motivo');
select sim.confere('quem pediu para parar não entra na rodada',
  not exists (select 1 from jsonb_array_elements(public.fila_vero_rodada(500) -> 'itens') x
               join public.fila_vero fv on fv.id::text = x ->> 'id'
              where fv.telefone like '55319997700%' and fv.status = 'opt_out'),
  'entrou');
create function pg_temp.tenta(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql; return 'ok';
exception when others then return sqlstate || ' ' || sqlerrm;
end $$;
select sim.confere('opt_out continua final: não volta a apto',
  pg_temp.tenta($$select public.fila_vero_mudar((select id from public.fila_vero where telefone = '5531999770001'), 'apto', 'teste', 'X177')$$) <> 'ok'
  and (select status from public.fila_vero where telefone = '5531999770001') = 'opt_out',
  (select status from public.fila_vero where telefone = '5531999770001'));
select public.fila_vero_guarda(jsonb_build_object('quality_rating', 'YELLOW', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K'));
select sim.confere('YELLOW na lista de pausa: o disparo para na hora',
  not (public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, public._fv_cfg('fila_vero_ativo')::text);

-- a configuração da produção: só RED na lista
update public.config_regras set valor = '["RED"]' where chave = 'fila_vero_pausa_qualidade';
select public._fv_cfg_set('fila_vero_ativo', 'true'::jsonb);
select public.fila_vero_guarda(jsonb_build_object('quality_rating', 'YELLOW', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K'));
select sim.confere('só RED na lista: YELLOW não pausa',
  (public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, public._fv_cfg('fila_vero_ativo')::text);
select public.fila_vero_guarda(jsonb_build_object('quality_rating', 'RED', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K'));
select sim.confere('só RED na lista: RED pausa na hora',
  not (public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, public._fv_cfg('fila_vero_ativo')::text);
