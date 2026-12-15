-- NIOGEN | supabase/migrations/0545_mensagem_bloqueada_tem_baixa_na_live.sql | 15/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 15/12 (L-1249): "esse lead também não sai da Live" → "Sim, consertar". A linha "Mensagem não saiu (…) · mandar à mão" ficava
-- até 7 dias: o mesmo texto saiu no dia seguinte, o time respondeu e marcou "Nada a responder", e nada apagava o aviso. A baixa
-- ("Já mandei") só existia dentro da ficha; na Live a linha só tinha "Responder".
-- O que muda:
--   1. gatilho em chatwoot_acoes: mensagem que SAIU cancela a bloqueada anterior da mesma conversa com o mesmo texto (mesma chave
--      de texto, ou conteúdo igual — vale para o time que copiou e colou). A bloqueada vira 'cancelada', com o porquê no erro
--      (mesmo padrão da 0483). Outra mensagem qualquer do time NÃO apaga: o aviso ao cliente ainda pode estar faltando.
--   2. _live2_acoes / live2_fila: a linha ganha "Já mandei" e "Descartar", pela backoffice_acao_manual que a ficha já usa.
-- Regra 20: nenhum estado novo (status e função já existem); a linha passa a ter saída sozinha e botão que a fecha; conferência sem
-- item novo. Regra 19: gatilho só quando uma mensagem passa a 'feita', busca por conversa; a fila só passa a levar o id que a
-- v_jornada já devolve. Nada na tela (live2.html desenha os botões que o banco manda). Cenário X264.
begin;

create or replace function public._chatwoot_acoes_substitui_bloqueada()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.chatwoot_acoes a
     set status = 'cancelada', erro = coalesce(a.erro, '') || ' · substituída: o mesmo texto saiu depois (0545)'
   where a.conversa_id = new.conversa_id and a.tipo = 'mensagem' and a.status = 'bloqueada' and a.id < new.id
     and (a.payload ->> 'texto_chave' = new.payload ->> 'texto_chave'
          or btrim(a.payload ->> 'content') = btrim(new.payload ->> 'content'));
  return null;
end $$;
revoke execute on function public._chatwoot_acoes_substitui_bloqueada() from public, anon, authenticated;

drop trigger if exists chatwoot_acoes_substitui_bloqueada on public.chatwoot_acoes;
create trigger chatwoot_acoes_substitui_bloqueada after update of status on public.chatwoot_acoes
  for each row when (new.tipo = 'mensagem' and new.status = 'feita' and old.status is distinct from 'feita' and new.conversa_id is not null)
  execute function public._chatwoot_acoes_substitui_bloqueada();

-- as que já estavam assim
update public.chatwoot_acoes a
   set status = 'cancelada', erro = coalesce(a.erro, '') || ' · substituída: o mesmo texto saiu depois (0545)'
 where a.tipo = 'mensagem' and a.status = 'bloqueada'
   and exists (select 1 from public.chatwoot_acoes n
                where n.conversa_id = a.conversa_id and n.id > a.id and n.tipo = 'mensagem' and n.status = 'feita'
                  and (n.payload ->> 'texto_chave' = a.payload ->> 'texto_chave' or btrim(n.payload ->> 'content') = btrim(a.payload ->> 'content')));

do $m$
declare d text; alvo text; novo text;
begin
  d := replace(pg_get_functiondef('public.live2_fila()'::regprocedure), E'\r', '');
  alvo := $a$'jornada'::text as fonte, j.botao as sub, null::text as chave,$a$;
  novo := $a$'jornada'::text as fonte, j.botao as sub, case when j.botao = 'manual' then j.acao_id::text end /* 0545 */ as chave,$a$;
  if position(novo in d) = 0 then
    if (length(d) - length(replace(d, alvo, ''))) / length(alvo) <> 1 then raise exception '0545: live2_fila mudou (chave da jornada)'; end if;
    d := replace(d, alvo, novo);
    -- a fila junta botões iguais pelo nome da função e alguns argumentos: p_enviei entra na chave, senão "Descartar" some
    alvo := $a$coalesce(b0 -> 'args' ->> 'p_estado', '')$a$;
    novo := alvo || $a$ || coalesce(b0 -> 'args' ->> 'p_enviei', '')$a$;
    if (length(d) - length(replace(d, alvo, ''))) / length(alvo) <> 2 then raise exception '0545: live2_fila mudou (chave dos botões)'; end if;
    execute replace(d, alvo, novo);
  end if;

  d := replace(pg_get_functiondef('public._live2_acoes(text,text,text,uuid,uuid,text,text,text,jsonb)'::regprocedure), E'\r', '');
  alvo := $a$    -- 0444 (caso Vivian): na cutucada,$a$;
  novo := $a$    -- 0545: mensagem que não saiu — dizer que mandou à mão ou descartar, sem abrir a ficha
    if p_fonte = 'jornada' and p_sub = 'manual' and p_chave ~ '^[0-9]+$' then
      a := a || jsonb_build_object('a', 'rpc', 'fn', 'backoffice_acao_manual', 'rotulo', 'Já mandei',
                 'confirma', 'Confirma que você já mandou esta mensagem ao cliente? Fica registrado como contato e o aviso sai da Live.',
                 'args', jsonb_build_object('p_id', p_chave::bigint, 'p_enviei', true))
             || jsonb_build_object('a', 'rpc', 'fn', 'backoffice_acao_manual', 'rotulo', 'Descartar', 'leve', true,
                 'confirma', 'Descartar esta mensagem? Ela não será enviada e o aviso sai da Live.',
                 'args', jsonb_build_object('p_id', p_chave::bigint, 'p_enviei', false));
    end if;
$a$ || alvo;
  if position('-- 0545' in d) = 0 then
    if (length(d) - length(replace(d, alvo, ''))) / length(alvo) <> 1 then raise exception '0545: _live2_acoes mudou (trecho da 0444)'; end if;
    execute replace(d, alvo, novo);
  end if;
end $m$;

commit;
