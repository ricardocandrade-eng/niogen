-- NIOGEN | supabase/migrations/0562_fila_vero_teste_a4.sql | 28/12/2026 — Claude Code
-- Ricardo, 28/12/2026: "Pode enviar o A4 e colocar o teste na frente". Template novo nio_fv_a4 (dor: preço que sobe todo ano),
-- mesmos botões do A2: só o texto muda no teste.
-- 1. config fila_vero_ab_a4 {ligado, desde, min_envios, vencedor}: A2 x A4, 50/50 no 1º toque dos "instalado". Nasce DESLIGADO:
--    liga depois da aprovação da Meta e do envio de teste. Fecha sozinho com min_envios do A4 (volta ao A2) até alguém gravar o vencedor.
-- 2. fila_vero_rodada: com o teste aberto, o 1º toque dos "instalado" sai antes do 2º toque.
-- 3. 2º toque de quem recebeu o A4 vai no A1; A4 rebaixado pela Meta cai no A2.
-- Regra 20: (1)(2) as linhas da fila mantêm status, prazo e saídas de antes; (3) status só por fila_vero_mudar (sem mudança);
-- (4) sem fonte nova; (5) sem conferência nova: nenhum estado criado. Regra 15: liga/desliga em config_regras.
-- Resultado (regra 18): em 7 dias, por 100 entregues: quem escreveu, pedidos e "Não tenho interesse", A4 contra A2 desde o início do teste.
-- Definições tiradas da produção (pg_get_functiondef em 28/12).
begin;

insert into public.config_regras (chave, valor, descricao) values
  ('fila_vero_ab_a4', '{"ligado": false, "desde": null, "min_envios": 240, "vencedor": null}'::jsonb,
   '0562: teste A2 x A4 (texto do preço que sobe) — 50/50 no 1º toque dos "instalado", na frente do 2º toque; fecha com min_envios do A4')
on conflict (chave) do nothing;

create or replace function public._fv_ab_a4_aberto()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((c ->> 'ligado')::boolean, false) and (c ->> 'vencedor') is null and (c ->> 'desde') is not null
     and (select count(*) from public.fila_vero where template1 = 'nio_fv_a4') < coalesce((c ->> 'min_envios')::int, 240)
    from (select public._fv_cfg('fila_vero_ab_a4') c) x
$$;
revoke all on function public._fv_ab_a4_aberto() from public, anon;

CREATE OR REPLACE FUNCTION public._fv_template(p_segmento text, p_toque integer, p_template1 text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case
    when p_segmento <> 'instalado' then 'nio_fv_b1'
    when p_toque = 2 then case p_template1 when 'nio_fv_a1' then 'nio_fv_a2' when 'nio_fv_a2' then 'nio_fv_a1'
                                           when 'nio_fv_a3' then 'nio_fv_a1' when 'nio_fv_a4' then 'nio_fv_a1' else 'nio_fv_b1' end   -- 0466: 2º toque do A3 vai no A1
    -- 0562: teste A2 x A4 (só o texto muda) — 50/50 pela contagem do 1º toque desde o início do teste
    when public._fv_ab_a4_aberto() then case
      when (select count(*) filter (where template1 = 'nio_fv_a2' and primeiro_toque_em >= (public._fv_cfg('fila_vero_ab_a4') ->> 'desde')::timestamptz) from public.fila_vero)
        <= (select count(*) filter (where template1 = 'nio_fv_a4') from public.fila_vero) then 'nio_fv_a2'
      else 'nio_fv_a4' end
    when (public._fv_cfg('fila_vero_ab_a4') ->> 'vencedor') is not null then public._fv_cfg('fila_vero_ab_a4') ->> 'vencedor'
    -- 0466: teste A2 x A3 (conversa no número do disparo) — vencedor dele, senão 50/50 pela contagem do 1º toque
    when public._fv_ab_a3_aberto() then case
      when (select count(*) filter (where template1 = 'nio_fv_a2' and primeiro_toque_em >= public._fv_ab_a3_desde()) from public.fila_vero)
        <= (select count(*) filter (where template1 = 'nio_fv_a3') from public.fila_vero) then 'nio_fv_a2'
      else 'nio_fv_a3' end
    when (public._fv_cfg('fila_vero_ab_a3') ->> 'vencedor') is not null then public._fv_cfg('fila_vero_ab_a3') ->> 'vencedor'
    when (public._fv_cfg('fila_vero_ab') ->> 'vencedor') is not null then public._fv_cfg('fila_vero_ab') ->> 'vencedor'
    when (select count(*) filter (where template1 = 'nio_fv_a1') from public.fila_vero)
       <= (select count(*) filter (where template1 = 'nio_fv_a2') from public.fila_vero) then 'nio_fv_a1'
    else 'nio_fv_a2' end;
$function$;

CREATE OR REPLACE FUNCTION public._fv_template_ok(p_tpl text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with n as (select coalesce(public._fv_cfg('fila_vero_templates_nota'), '{}'::jsonb) j),
  par as (select case p_tpl when 'nio_fv_a1' then 'nio_fv_a2' when 'nio_fv_a2' then 'nio_fv_a1'
                              when 'nio_fv_a4' then 'nio_fv_a2' end p),
  ruim as (
    select t from n, par, unnest(array[p_tpl, par.p]) t
     where t is not null
       and (coalesce(n.j -> t ->> 'score', '') in ('YELLOW', 'RED')
            or coalesce(n.j -> t ->> 'status', 'APPROVED') <> 'APPROVED'))
  select case
    when not exists (select 1 from ruim where t = p_tpl) then p_tpl
    when (select p from par) is not null and not exists (select 1 from ruim, par where ruim.t = par.p) then (select p from par)
  end;
$function$;

CREATE OR REPLACE FUNCTION public.fila_vero_rodada(p_max integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ritmo int; v_hoje int; v_resto int; v_rodadas int; v_quota int; v_fim time; v_l timestamp;
        itens jsonb := '[]'::jsonb; r record; n_enc int := 0; v_tpl text; v_prox_a text := public._fv_template('instalado', 1, null);
        v_a4 boolean := public._fv_ab_a4_aberto();   -- 0562
begin
  if not public._os_pode_gravar() then raise exception 'Só serviço.' using errcode = '42501'; end if;
  -- saídas automáticas (regra 20.2): 2º toque sem clique/resposta há 7 dias → encerrado
  for r in select id from public.fila_vero
            where status = 'enviado' and toques >= 2 and ultimo_toque_em < now() - interval '7 days'
              and clicou_em is null and respondeu_em is null
  loop
    perform public.fila_vero_mudar(r.id, 'encerrado', '2 toques sem resposta (D+7)', 'rodada'); n_enc := n_enc + 1;
  end loop;
  -- respostas em texto no número do disparo → link da Mari (fora da cota)
  for r in select * from public.fila_vero_auto_respostas() where not public._fv_mari_no_disparo() loop   -- 0466
    itens := itens || jsonb_build_object('id', r.id, 'tipo', 'texto', 'telefone', r.telefone,
      'texto', 'Oi! Quem te atende é a Mari, da nossa equipe, pelo WhatsApp da Nio. Toque no link para falar com ela agora: '
               || 'https://niogen.dharmatelecom.com.br/fv.html?t=' || coalesce(upper(substr(r.template, 8)), 'A1') || '&c=' || r.codigo
               || E'\nSe não quiser mais receber, responda SAIR.');
  end loop;
  -- 0300: qualquer outra mensagem no número do disparo → texto curto com o WhatsApp da Mari (1 vez a cada 24 h por telefone)
  for r in select * from public.fila_vero_avulsos_pendentes() where not public._fv_mari_no_disparo() loop   -- 0466
    itens := itens || jsonb_build_object('id', 'a:' || r.telefone, 'tipo', 'texto', 'telefone', r.telefone, 'texto', r.texto);
  end loop;
  if coalesce((public._fv_cfg('fila_vero_ativo') #>> '{}')::boolean, false) is not true or not public.fila_vero_dentro_horario() then
    return jsonb_build_object('itens', itens, 'enviar', 0, 'encerrados', n_enc, 'motivo', 'desligado ou fora do horário');
  end if;
  v_ritmo := coalesce((public._fv_cfg('fila_vero_ritmo_dia') #>> '{}')::int, 100);
  v_hoje := public._fv_enviados_hoje();
  v_resto := greatest(0, v_ritmo - v_hoje);
  v_l := now() at time zone 'America/Sao_Paulo';
  v_fim := case when extract(isodow from v_l) = 6 then coalesce((public._fv_cfg('fila_vero_horario') #>> '{sabado,1}')::time, '16:00')
                else coalesce((public._fv_cfg('fila_vero_horario') #>> '{semana,1}')::time, '21:00') end;
  v_rodadas := greatest(1, ceil(extract(epoch from (v_fim - v_l::time)) / 300.0)::int);
  v_quota := least(p_max, ceil(v_resto::numeric / v_rodadas)::int);
  for r in
    with cand as (
      select fv.*, case when fv.status = 'enviado' then 2 else 1 end as toque
        from public.fila_vero fv
       where (fv.reservado_em is null or fv.reservado_em < now() - interval '15 minutes')
         and fv.telefone ~ '^55\d{2}9\d{8}$' and fv.lugar is not null
         and length(split_part(btrim(coalesce(fv.nome, '')), ' ', 1)) >= 2
         and ((fv.status = 'apto' and fv.toques = 0
               and (fv.faixa = 'endereco' or coalesce((public._fv_cfg('fila_vero_prioridade_b') #>> '{}')::boolean, true)))
           or (fv.status = 'enviado' and fv.toques = 1 and fv.ultimo_toque_em < now() - interval '3 days'
               and fv.clicou_em is null and fv.respondeu_em is null and fv.resposta_disparo_em is null
               and coalesce(fv.meta_status, '') <> 'failed'))
         and not exists (select 1 from public.mari_conversas c
                          where c.telefone in (fv.telefone, substr(fv.telefone, 1, 4) || substr(fv.telefone, 6))))
    select * from cand
     order by (v_a4 and toque = 1 and segmento = 'instalado') desc,   -- 0562: com o teste aberto, o 1º toque vai na frente
              toque desc, (faixa = 'endereco') desc, md5(codigo)
     limit v_quota
  loop
    update public.fila_vero set reservado_em = now() where id = r.id;
    v_tpl := public._fv_template(r.segmento, r.toque, r.template1);
    if r.segmento = 'instalado' and r.toque = 1 and (public._fv_cfg('fila_vero_ab') ->> 'vencedor') is null then
      v_tpl := v_prox_a;                                   -- A/B: alterna a1/a2 também dentro da rodada
      v_prox_a := case v_prox_a when 'nio_fv_a1' then 'nio_fv_a2' else 'nio_fv_a1' end;
    elsif r.segmento = 'instalado' and r.toque = 1 and v_a4 then
      v_tpl := v_prox_a;                                   -- 0562: teste A2 x A4, alterna dentro da rodada
      v_prox_a := case v_prox_a when 'nio_fv_a2' then 'nio_fv_a4' else 'nio_fv_a2' end;
    elsif r.segmento = 'instalado' and r.toque = 1 and public._fv_ab_a3_aberto() then
      v_tpl := v_prox_a;                                   -- 0466: teste A2 x A3, alterna dentro da rodada
      v_prox_a := case v_prox_a when 'nio_fv_a2' then 'nio_fv_a3' else 'nio_fv_a2' end;
    end if;
    v_tpl := public._fv_template_ok(v_tpl);              -- 0267: template com nota baixa/pausado sai do disparo
    if v_tpl is null then
      update public.fila_vero set reservado_em = null where id = r.id;
      continue;
    end if;
    itens := itens || jsonb_build_object('id', r.id, 'tipo', 'template', 'telefone', r.telefone, 'toque', r.toque,
      'template', v_tpl, 'codigo', r.codigo,
      'params', jsonb_build_array(initcap(lower(split_part(btrim(r.nome), ' ', 1))), r.lugar));
  end loop;
  return jsonb_build_object('itens', itens, 'enviar', v_quota, 'ritmo', v_ritmo, 'hoje', v_hoje, 'encerrados', n_enc);
end $function$;

commit;
