-- id: X187
-- titulo: Fila Vero (0471): a guarda avisa quando a qualidade do número volta a GREEN depois de YELLOW/RED — uma vez só, sem religar o disparo
-- tipo: atual
-- premissa (13/12): a lista do que pausa é configuração (fila_vero_pausa_qualidade); na produção, desde 04/12, só RED. Aqui entra YELLOW
-- para conferir o mecanismo.
update public.config_regras set valor = '["YELLOW", "RED"]' where chave = 'fila_vero_pausa_qualidade';
-- Ricardo, 02/12: "Sim, mantém pausado e me avisa quando voltar a verde".
select sim.como('servico');
select public._fv_cfg_set('fila_vero_ativo', 'true'::jsonb);
-- ponto de partida GREEN: a cópia traz a última leitura real do número (em 03/12 era YELLOW, e o 1º GREEN virava "voltou a GREEN")
select public.fila_vero_guarda(jsonb_build_object('quality_rating', 'GREEN', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K'));
select public._fv_cfg_set('fila_vero_ativo', 'true'::jsonb);
select coalesce(public.fila_vero_guarda(jsonb_build_object('quality_rating', 'GREEN', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K')) ->> 'alerta', '') as x187_g0 \gset
select sim.confere('GREEN seguido de GREEN não avisa nada', nullif(:'x187_g0', '') is null, :'x187_g0');

select coalesce(public.fila_vero_guarda(jsonb_build_object('quality_rating', 'YELLOW', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K')) ->> 'alerta', '') as x187_y \gset
select sim.confere('YELLOW pausa e avisa a pausa', :'x187_y' like '%disparo pausado%YELLOW%'
  and not (public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, :'x187_y');

select coalesce(public.fila_vero_guarda(jsonb_build_object('quality_rating', 'YELLOW', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K')) ->> 'alerta', '') as x187_y2 \gset
select sim.confere('YELLOW de novo (já pausado) não repete aviso', nullif(:'x187_y2', '') is null, :'x187_y2');

select coalesce(public.fila_vero_guarda(jsonb_build_object('quality_rating', 'GREEN', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K')) ->> 'alerta', '') as x187_g1 \gset
select sim.confere('a volta a GREEN avisa e diz que o disparo continua pausado',
  :'x187_g1' like '%voltou a GREEN (estava YELLOW)%continua pausado%', :'x187_g1');
select sim.confere('a volta a GREEN não religa o disparo',
  not (public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, public._fv_cfg('fila_vero_ativo')::text);

select coalesce(public.fila_vero_guarda(jsonb_build_object('quality_rating', 'GREEN', 'status', 'CONNECTED', 'messaging_limit_tier', 'TIER_2K')) ->> 'alerta', '') as x187_g2 \gset
select sim.confere('a leitura seguinte, ainda GREEN, não repete o aviso', nullif(:'x187_g2', '') is null, :'x187_g2');
