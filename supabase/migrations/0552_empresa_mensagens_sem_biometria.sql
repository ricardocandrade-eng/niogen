-- NIOGEN | supabase/migrations/0552_empresa_mensagens_sem_biometria.sql | 16/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 15/12: "para Empresa, o portal não envia link para biometria. Pula essa etapa." · 16/12: "Pode consertar a Mari para não
-- falar de biometria com empresa". Completa a 0548 nas três mensagens automáticas que ainda falavam de biometria com empresa:
--   1. crédito negado: texto próprio, sem CPF de parente e sem biometria (bo_credito_negado_empresa);
--   2. botão "pedido gravado" antes da OS: texto próprio, sem link, e sem a etiqueta biometria-pendente (bo_pedido_empresa);
--   3. aviso do cartão com a janela de 24 h fechada: template próprio (nio_cartao_cadastro_empresa). Enquanto a Meta não aprovar, a
--      cadência segura o envio (trava que já existe) e o time liga, como hoje: nada errado vai ao cliente.
-- A fala da Mari (n8n) é o outro lado do conserto: tests/mari_local_empresa_sem_biometria.test.js.
-- Regra 20: nenhum estado novo; (2) o negado segue passando ao time na próxima fala do cliente; (3) por função do banco; (5) sem item
-- novo na conferência. Regra 19: uma leitura por chave a mais, só no clique ou no aviso. Cenário X271.
begin;

insert into public.config_mari_textos (chave, texto) values
 ('bo_credito_negado_empresa', E'Poxa, a análise de crédito da Nio não aprovou o pedido da sua empresa 😕\n\nPosso pedir pro nosso time ver com você as outras opções?'),
 ('bo_pedido_empresa', E'Pronto, o pedido da sua empresa foi aberto! 😊\n\nAgora o nosso time confirma a data da instalação com você por aqui.')
on conflict (chave) do nothing;

insert into public.config_templates_waba (nome, categoria, idioma, corpo, botoes, rodape, status, uso)
select 'nio_cartao_cadastro_empresa', 'UTILITY', 'pt_BR', replace(t.corpo, 'Sua biometria foi aprovada.', 'O pedido da sua empresa foi aprovado.'),
       t.botoes, t.rodape, 'PENDING', t.uso
  from public.config_templates_waba t where t.nome = 'nio_cartao_cadastro'
on conflict (nome) do nothing;
do $c$ begin
  if exists (select 1 from public.config_templates_waba where nome = 'nio_cartao_cadastro_empresa' and corpo ~* 'biometri') then
    raise exception '0552: o template de empresa ainda fala de biometria';
  end if;
end $c$;

-- remendos: cada trecho tem de aparecer exatamente o número de vezes esperado
do $m$
declare p record; f record; d text; n int;
begin
  for f in select fn from (values ('public._porta_momento(uuid,text,jsonb)'), ('public._credito_avisar(uuid,uuid,text,jsonb,text)'),
      ('public.mari_cadencia_avaliar(timestamptz,uuid)')) t(fn) loop
    d := replace(pg_get_functiondef(f.fn::regprocedure), E'\r', '');
    if position('0552' in d) > 0 then continue; end if;
    for p in select * from (values
      ('public._credito_avisar(uuid,uuid,text,jsonb,text)', 1,
       $a$    v_chave := 'bo_credito_negado'; v_flag := 'credito_negado_avisado';$a$,
       $b$    -- 0552: empresa não tem "CPF de um parente" nem biometria
    v_chave := case when public._e_empresa(c.segmento, coalesce(v.cliente_cpf_cnpj, nullif(c.dados ->> 'cnpj', ''), c.dados ->> 'cpf'),
                           coalesce(v.plano_id, (select p.id from public.config_planos p where p.codigo = c.plano_escolhido)))
                      or coalesce(v.segmento, 'PF') <> 'PF'
                    then 'bo_credito_negado_empresa' else 'bo_credito_negado' end;
    v_flag := 'credito_negado_avisado';$b$),
      ('public._credito_avisar(uuid,uuid,text,jsonb,text)', 2,
       $a$case when v_chave = 'bo_credito_negado' then$a$, $b$case when v_chave in ('bo_credito_negado', 'bo_credito_negado_empresa') then$b$),
      ('public._credito_avisar(uuid,uuid,text,jsonb,text)', 1,
       $a$when 'bo_credito_negado' then 'negado — ofereceu um parente ou familiar como titular'$a$,
       $b$when 'bo_credito_negado' then 'negado — ofereceu um parente ou familiar como titular'
        when 'bo_credito_negado_empresa' then 'negado — empresa: não ofereceu outro titular; ver as outras opções com o cliente'$b$),
      ('public._porta_momento(uuid,text,jsonb)', 1,
       $a$    feito := feito || 'pedido gravado · etapa Pedido · biometria'::text;$a$,
       $b$    feito := feito || case when public._venda_e_empresa(v.id) /* 0552 */ then 'pedido gravado · etapa Pedido (empresa não tem biometria)'
                              else 'pedido gravado · etapa Pedido · biometria' end::text;$b$),
      ('public._porta_momento(uuid,text,jsonb)', 1,
       $a$      o := o + 1;
      perform public._bo_enfileirar(g, o, p_momento, v.id, c, 'etiquetas', jsonb_build_object('add', jsonb_build_array('biometria-pendente')));
      o := o + 1;
      perform public._bo_enfileirar(g, o, p_momento, v.id, c, 'nota',
        jsonb_build_object('content', '🧾 Pedido nº ' || v_ped || ' aberto às ' || agora_t || ' — ' || quem || '. A Nio manda o link da biometria ao cliente.'));$a$,
       $b$      if not public._venda_e_empresa(v.id) then
        o := o + 1;
        perform public._bo_enfileirar(g, o, p_momento, v.id, c, 'etiquetas', jsonb_build_object('add', jsonb_build_array('biometria-pendente')));
      end if;
      o := o + 1;
      perform public._bo_enfileirar(g, o, p_momento, v.id, c, 'nota',
        jsonb_build_object('content', '🧾 Pedido nº ' || v_ped || ' aberto às ' || agora_t || ' — ' || quem
          || case when public._venda_e_empresa(v.id) then '. Empresa não tem biometria. Próximo: agenda e OS.' else '. A Nio manda o link da biometria ao cliente.' end));$b$),
      ('public._porta_momento(uuid,text,jsonb)', 1,
       $a$        msg := public._bo_mensagem(g, o, p_momento, v.id, c, 'bo_pedido_biometria', '{}'::jsonb,
                                   'nio_lembrete_biometria_v2', jsonb_build_array(public.mari_cadencia_nome(c)), 'aviso do pedido (biometria)');$a$,
       $b$        if public._venda_e_empresa(v.id) then
          msg := public._bo_mensagem(g, o, p_momento, v.id, c, 'bo_pedido_empresa', '{}'::jsonb, null, null, 'aviso do pedido (empresa)');
        else
          msg := public._bo_mensagem(g, o, p_momento, v.id, c, 'bo_pedido_biometria', '{}'::jsonb,
                                   'nio_lembrete_biometria_v2', jsonb_build_array(public.mari_cadencia_nome(c)), 'aviso do pedido (biometria)');
        end if;$b$),
      ('public.mari_cadencia_avaliar(timestamptz,uuid)', 3,
       $a$v_tpl := 'nio_cartao_cadastro';$a$,
       $b$v_tpl := case when public._venda_e_empresa(v_venda.id) /* 0552 */ then 'nio_cartao_cadastro_empresa' else 'nio_cartao_cadastro' end;$b$)
    ) v(fn, vezes, alvo, novo) where v.fn = f.fn loop
      n := (length(d) - length(replace(d, p.alvo, ''))) / length(p.alvo);
      if n <> p.vezes then raise exception '0552: % mudou (% vezes, esperado %): %', f.fn, n, p.vezes, left(p.alvo, 90); end if;
      d := replace(d, p.alvo, p.novo);
    end loop;
    execute d;
  end loop;
end $m$;

commit;
