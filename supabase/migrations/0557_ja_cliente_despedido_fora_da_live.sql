-- NIOGEN | supabase/migrations/0557_ja_cliente_despedido_fora_da_live.sql | 17/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 17/12 (L-1418): "Esse Lead está na Live e não há ação minha e não consigo dar saída" → "Pode consertar".
-- O cliente contou no áudio que já contratou a Nio e está "sem internet"; a Mari indicou os canais oficiais e encerrou (destino
-- "já é cliente Nio"). A fala acendeu o alarme "Reclamação ou já cliente Nio · humano agora" e a linha ficou na Live. A Saída é
-- recusada ali (cliente Nio é de ninguém), e a regra de 17/11 diz que não há o que o time faça: somos revenda.
-- O que muda: em v_jornada_base, fala de reclamação, "já sou cliente" ou desconto feita ATÉ a hora em que o lead foi para
-- "já é cliente Nio" não acende alarme. Seguem acendendo: possível golpe, "não pedi contato / não me chame", fala nova depois da
-- despedida e cliente sem resposta da Mari. (O desconto entra junto para não aparecer no lugar da reclamação escondida.)
-- Regra 20: nenhum estado, evento ou número novo; o lead já está em "cliente_nio", situação de ninguém, resolvida; conferência sem
-- item novo. Regra 19: duas colunas da mesma linha já lida, plano igual. Remendo pela definição no ar, com as opções da view
-- repostas. Cenário X276; o X263 foi ajustado (o exemplo dele era um já cliente despedido).
begin;

do $m$
declare
  v_def  text := replace(pg_get_viewdef('public.v_jornada_base'::regclass, true), E'\r', '');
  v_opt  text := (select array_to_string(reloptions, ', ') from pg_class where oid = 'public.v_jornada_base'::regclass);
  v_alvo text := $a$t.created_at > COALESCE(GREATEST(l.ult_humano, c_1.dispensada_em), '-infinity'::timestamp with time zone) AND (t.texto ~* $a$;
  v_novo text := $a$t.created_at > COALESCE(GREATEST(l.ult_humano, c_1.dispensada_em), '-infinity'::timestamp with time zone) AND (c_1.funil_destino IS DISTINCT FROM 'ja_cliente_nio'::text OR t.created_at > COALESCE(c_1.funil_destino_em, '-infinity'::timestamp with time zone) OR t.texto ~* '(migra[çc][ãa]o|migrar|operadora parceira|outra operadora|desligamento|(pedido|contrato|instala[çc][ãa]o) (foi )?cancelad|\m(tim|claro|vivo)\M ?(ou|,|/) ?\m(tim|claro|vivo)\M|n[aã]o (pedi|solicitei|autorizei)|como (vc|voc[eê]s?) (conseguiu|pegou|achou) meu|n[aã]o me (mande|chame|ligue))'::text) AND (t.texto ~* $a$;
begin
  if position('c_1.funil_destino IS DISTINCT FROM ''ja_cliente_nio''' in v_def) > 0 then return; end if;   -- já aplicada
  if (length(v_def) - length(replace(v_def, v_alvo, ''))) / length(v_alvo) <> 1 then
    raise exception '0557: v_jornada_base não tem exatamente um filtro dos alarmes da fala';
  end if;
  execute 'create or replace view public.v_jornada_base' || coalesce(' with (' || v_opt || ')', '') || ' as ' || replace(v_def, v_alvo, v_novo);
end $m$;

commit;
