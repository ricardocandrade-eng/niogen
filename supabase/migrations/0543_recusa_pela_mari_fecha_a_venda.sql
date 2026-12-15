-- NIOGEN | supabase/migrations/0543_recusa_pela_mari_fecha_a_venda.sql | 15/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 15/12: "Conserta também" o caso do L-1133. A venda estava em Saída · Sem resposta; a cliente escreveu
-- "Não tenho interesse" → a porta reabriu conversa e venda (0_qualificado) → a Mari passou recusa_compra e _porta_mari_destino
-- levou só a CONVERSA para a Saída. A venda seguiu no funil, aparecendo como venda a fazer.
-- O que muda: quando o handoff da Mari leva a conversa para uma Saída, a venda ligada a ela sai junto, com o mesmo motivo — só se
-- ainda está em 0_qualificado e SEM pedido nem OS na Nio. Com pedido ou OS, a venda fica como está: cancelar na Nio é decisão de
-- pessoa, e o item venda_viva_lead_saida da conferência (0365) cobra. O fim da cadência não fecha venda (0050).
-- Se a cliente voltar, _porta_reabrir traz a venda de volta, como sempre.
-- Regra 20: (1)(2) conversa e venda na mesma situação, ninguém pendurado; (3) dentro da porta, com motivo; (4) sem fonte nova;
-- (5) já tem conferência (venda_viva_lead_saida). Nenhum evento novo (regra de ouro 10). Falha ao fechar a venda vai para
-- mari_erros e não desfaz a Saída da conversa. Função remendada da versão no ar. Cenário X262.
begin;

do $mig$
declare
  f  text := pg_get_functiondef('public._porta_mari_destino(uuid,text)'::regprocedure);
  a  text := $a$perform public._porta_projetar(c.id, 'destino');$a$;
begin
  if position('0543' in f) > 0 then raise notice '0543: já aplicada'; return; end if;
  if (length(f) - length(replace(f, a, ''))) / length(a) <> 1 then
    raise exception '0543: não achei o ponto de encaixe em _porta_mari_destino';
  end if;
  f := replace(f, a, $b$-- 0543 (L-1133): a Mari levou a conversa para a Saída → a venda qualificada, sem pedido nem OS, sai junto
  if d ->> 'hand' is not null and c.venda_id is not null and alvo not in ('em_andamento', 'instalada', 'teste_duplicada') then
    begin
      perform set_config('porta.aplicando', '1', true);
      update public.vendas v
         set status = 'saida', saida_motivo = k.codigo, saida_sub = null, interesse_futuro_em = null,
             motivo_saida = k.nome || ' — pela Mari'
        from public.config_lead k
       where v.id = c.venda_id and v.status = '0_qualificado' and v.instalado_em is null
         and nullif(btrim(v.nio_pedido), '') is null and nullif(btrim(v.nio_os), '') is null
         and k.parceiro_id = 'dharma' and k.tipo = 'saida'
         and k.codigo = case alvo when 'fora_area' then 'cidade_nao_atendida' when 'sem_cobertura' then 'fachada_nao_atendida' else alvo end;
    exception when others then
      insert into public.mari_erros (conversa_id, no_n8n, mensagem) values (p_conversa, '_porta_mari_destino', 'venda não fechada: ' || sqlerrm);
    end;
    perform set_config('porta.aplicando', '', true);
  end if;
  $b$ || a);
  execute f;
end $mig$;

commit;
