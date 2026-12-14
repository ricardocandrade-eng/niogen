-- 0532 | v_jornada_base: plano menor, sem carregar coluna que ninguém usa | 13/12/2026 — Claude Code
-- Ricardo, 13/12: "Resolve os 11 cenários antigos vermelhos". X154: o plano da v_jornada_base passou de 11.000 kB (11.023 kB),
-- limite posto em 27/11 para o Postgres não voltar a ficar sem memória. Por dentro, a view levava de um passo ao outro a venda
-- inteira e o sinal inteiro da conversa; a maior parte dessas colunas não é lida depois. Aqui saem só as sem uso:
--   vend (v.*): 62 colunas · vr (vd.*): 97 · sinal dentro da venda (x_1.*): 28
-- As colunas que a view DEVOLVE, as regras e os textos ficam iguais. Não cria situação, evento nem estado.
-- Volta: recriar com a definição anterior (pg_get_viewdef antes desta; md5 b552d905db58fc2be3477fc486083335).
begin;
set local lock_timeout = '8s';
do $m$
declare
  v_def text := replace(pg_get_viewdef('public.v_jornada_base'::regclass, true), E'\r', '');
  v_opt text := (select array_to_string(reloptions, ', ') from pg_class where oid = 'public.v_jornada_base'::regclass);
  r record; n int;
begin
  for r in select * from (values
   ('v', 62,
    'criado_por|origem_ref|cliente_cpf_cnpj|cliente_whatsapp|cliente_email|segmento|cep|logradouro|numero|'
    || 'complemento|bairro|uf|plano_id|vencimento_dia|comissao_prevista|comissao_paga|ciclo_pago|estorno_previsto|'
    || 'nio_pedido|nio_contrato|nio_situacao|trava_cobertura|trava_area|trava_sem_produto_ativo|'
    || 'trava_sem_cancelamento_30d|trava_cpf_valido|trava_contato_confirmado|valor_mensal|comissao_nominal|'
    || 'comissao_adicionais|bonus_transicao_previsto|bonus_nmei_previsto|bonus_m10_potencial|primeiro_vencimento|'
    || 'dfv_viabilidade|dfv_consultado_em|dfv_consultado_por|dfv_faixa_credito|dfv_classificacao|dfv_hp_livre|'
    || 'dfv_hcs|dfv_dispensado|dfv_dispensa_motivo|dfv_origem|dfv_resultado|dfv_particao|observacoes|'
    || 'nio_viab_velocidade|nio_viab_interesse_id|nio_viab_endereco_id|nio_viab_origem|biometria_link|'
    || 'instalacao_preferencia|nio_viab_endereco_portal|parceiro_id|conferencia_motivo|conferencia_obs|'
    || 'conferencia_em|conferencia_por|nio_viab_por|ponto_referencia|nio_os'),
   ('vd', 97,
    'criado_em|criado_por|motivo_saida|interesse_futuro_em|origem_ref|cliente_cpf_cnpj|cliente_whatsapp|'
    || 'cliente_email|segmento|cep|logradouro|numero|complemento|bairro|uf|plano_id|forma_pagamento|'
    || 'vencimento_dia|comissao_prevista|comissao_paga|ciclo_pago|estorno_previsto|nio_pedido|nio_contrato|'
    || 'nio_situacao|nio_pendencia_cod|nio_pendencia_desc|biometria_status|biometria_em|vendido_em|'
    || 'agendamento_registrado_em|instalacao_agendada_para|instalado_em|ativado_em|docs_entregues_em|'
    || 'trava_cobertura|trava_area|trava_sem_produto_ativo|trava_sem_cancelamento_30d|trava_cpf_valido|'
    || 'trava_contato_confirmado|nio_osab_em|nio_venda_valida|valor_mensal|comissao_nominal|comissao_adicionais|'
    || 'bonus_transicao_previsto|bonus_nmei_previsto|bonus_m10_potencial|primeiro_vencimento|dfv_viabilidade|'
    || 'dfv_consultado_em|dfv_consultado_por|dfv_faixa_credito|dfv_classificacao|dfv_hp_livre|dfv_hcs|'
    || 'dfv_dispensado|dfv_dispensa_motivo|dfv_origem|dfv_resultado|dfv_particao|observacoes|nio_viab_resultado|'
    || 'nio_viab_velocidade|nio_viab_interesse_id|nio_viab_endereco_id|nio_viab_em|nio_viab_origem|'
    || 'credito_resultado|credito_em|biometria_link|biometria_link_enviado_em|biometria_validada_em|'
    || 'instalacao_preferencia|instalacao_turno|nio_viab_endereco_portal|nio_pedido_em|parceiro_id|'
    || 'conferencia_status|conferencia_motivo|conferencia_obs|conferencia_em|conferencia_por|'
    || 'conferencia_prazo_ate|nio_viab_por|ponto_referencia|nio_os|nio_os_em|pend_revisar|pend_desde|pend_nome|'
    || 'pend_quem|alerta_txt|alerta_desde|sem_dono|viab_ok'),
   ('x_1', 28,
    'venda_id|nome|cidade|origem|plano_nome|coluna|itens_total|itens_validados|ultima_em|janela_24h_fecha_em|'
    || 'contatos_hoje|contatos_mes|chatwoot_agente|chatwoot_time|chatwoot_status|humano_atribuido|conv_status|'
    || 'handoff_motivo|handoff_em|ult_lead|ult_resp|ult_humano|sem_resp_min|sem_resp_desde|alerta|alerta_em|'
    || 'bloq_motivo|bloq_em')
  ) t(apelido, qtd, colunas) loop
    select count(*) into n from regexp_matches(v_def, '\n +' || r.apelido || '\.(' || r.colunas || '),(?=\n)', 'g');
    if n <> r.qtd then
      raise exception '0532: corpo inesperado da v_jornada_base — % colunas % achadas, esperava %', n, r.apelido, r.qtd;
    end if;
    v_def := regexp_replace(v_def, '\n +' || r.apelido || '\.(' || r.colunas || '),(?=\n)', '', 'g');
  end loop;
  execute 'create or replace view public.v_jornada_base' || coalesce(' with (' || v_opt || ')', '') || ' as ' || v_def;
end $m$;
commit;
