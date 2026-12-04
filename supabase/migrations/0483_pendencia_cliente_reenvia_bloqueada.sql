-- NIOGEN | supabase/migrations/0483_pendencia_cliente_reenvia_bloqueada.sql | 03/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 03/12/2026: "O lead L-644 como fica nesse caso? A janela está fechada".
-- Na 0479 a orientação ao L-644 (OS 12415506 · 7065 local fechado) ficou "bloqueada": janela de 24 h fechada e o template
-- nio_pendencia_cliente ainda em análise. A Meta aprovou (03/12, id 1139369219088884), mas a trava de repetição da 0478 contava
-- a mensagem bloqueada como "já mandada" — a orientação nunca sairia sozinha.
-- O que muda:
--   1. _os_pendencia_cliente: a trava de repetição ignora a mensagem bloqueada por janela fechada sem template (as outras —
--      não contatar etc. — seguem contando, para não repetir bloqueio a cada leitura).
--   2. Uma vez agora: as OS em Pendência Cliente com orientação bloqueada por janela passam de novo pelo gatilho (como a 0479);
--      com o template aprovado, sai por template, respeitando as 9h–21h. A bloqueada antiga vira "cancelada" (substituída), para
--      não ficar em Live › Conferir pedindo envio à mão.
-- Regra 20: nada novo de situação/vez/prazo. Regra de ouro 6: aviso automático da venda, uma vez. Cenário X198.
begin;

create or replace function public._os_pendencia_cliente()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v   public.vendas;
  c   public.mari_conversas;
  cfg public.config_os_pendencias;
  g   uuid := gen_random_uuid();
  txt text := nullif(btrim(coalesce(new.pendencia, '')), '');
  cod text;
  dsc text;
begin
  if new.venda_id is null then return new; end if;
  select * into v from public.vendas where id = new.venda_id;
  if not found or v.status not in ('1_vendido', '2_aguardando_instalacao') then return new; end if;

  if new.estado is distinct from 'pendencia_cliente' then
    if tg_op = 'UPDATE' and old.estado = 'pendencia_cliente' and v.nio_pendencia_cod is not null
       and exists (select 1 from public.eventos_venda e
                    where e.venda_id = v.id and e.tipo = 'os_pendencia_cliente'
                      and e.detalhe ->> 'codigo' = v.nio_pendencia_cod and e.detalhe ->> 'pedido' = new.pedido) then
      update public.vendas set nio_pendencia_cod = null, nio_pendencia_desc = null where id = v.id;
      insert into public.eventos_venda (venda_id, tipo, detalhe)
      values (v.id, 'os_pendencia_saiu', jsonb_build_object('pedido', new.pedido, 'codigo', v.nio_pendencia_cod,
                                                            'estado', new.estado, 'origem', 'consulta_os'));
    end if;
    return new;
  end if;
  if txt is null then return new; end if;

  cod := substring(txt from '^\s*([0-9]+)');
  dsc := coalesce(nullif(btrim(regexp_replace(txt, '^\s*[0-9]+\s*-?\s*', '')), ''), txt);
  if v.nio_pendencia_cod is distinct from coalesce(cod, 'OS') or v.nio_pendencia_desc is distinct from dsc then
    update public.vendas set nio_pendencia_cod = coalesce(cod, 'OS'), nio_pendencia_desc = dsc where id = v.id;
    insert into public.eventos_venda (venda_id, tipo, detalhe)
    values (v.id, 'os_pendencia_cliente', jsonb_build_object('pedido', new.pedido, 'codigo', coalesce(cod, 'OS'),
                                                             'pendencia', txt, 'origem', 'consulta_os'));
  end if;

  select * into cfg from public.config_os_pendencias
   where parceiro_id = coalesce(new.parceiro_id, 'dharma') and codigo = cod and ligado;
  if cfg.codigo is null or cfg.motivo_cliente is null then return new; end if;
  -- 0483: a bloqueada por janela fechada sem template não conta (o template pode ter sido aprovado depois).
  if exists (select 1 from public.chatwoot_acoes a
              where a.venda_id = v.id and a.tipo = 'mensagem' and a.payload ->> 'texto_chave' = 'bo_os_pendencia_cliente'
                and a.payload ->> 'pedido' = new.pedido and a.payload ->> 'codigo' = cod
                and not (a.status = 'bloqueada' and coalesce(a.erro, '') like 'janela de 24 h fechada%')) then return new; end if;
  select * into c from public.mari_conversas
   where venda_id = v.id and canal = 'whatsapp' and coalesce(chatwoot_conversation_id, '') <> ''
   order by created_at desc limit 1;
  if c.id is null then return new; end if;
  -- 0483: sem template aprovado e janela fechada, não grava outra bloqueada igual a cada leitura.
  if exists (select 1 from public.chatwoot_acoes a
              where a.venda_id = v.id and a.tipo = 'mensagem' and a.payload ->> 'texto_chave' = 'bo_os_pendencia_cliente'
                and a.payload ->> 'pedido' = new.pedido and a.payload ->> 'codigo' = cod and a.status = 'bloqueada')
     and not exists (select 1 from public.config_templates_waba where nome = 'nio_pendencia_cliente' and status = 'APPROVED') then
    return new;
  end if;

  perform public._bo_enfileirar(g, 1, 'instalacao', v.id, c, 'nota', jsonb_build_object('content',
    '📞 Consulta OS: OS ' || new.pedido || ' com pendência do cliente — ' || cod || ' · ' || cfg.descricao || '. '
    || cfg.orientacao_time));
  perform public._bo_mensagem(g, 2, 'instalacao', v.id, c, 'bo_os_pendencia_cliente',
                              jsonb_build_object('motivo', cfg.motivo_cliente),
                              'nio_pendencia_cliente', jsonb_build_array(public.mari_cadencia_nome(c), cfg.motivo_cliente),
                              'pendência do cliente (Consulta OS)');
  update public.chatwoot_acoes
     set payload = payload || jsonb_build_object('pedido', new.pedido, 'codigo', cod),
         executar_apos = greatest(executar_apos, coalesce(public.mari_proximo_horario(now(), c.cidade), executar_apos))
   where grupo = g and tipo = 'mensagem';
  -- a nova saiu para a fila (pendente): a bloqueada antiga sai de Live › Conferir.
  if exists (select 1 from public.chatwoot_acoes where grupo = g and tipo = 'mensagem' and status = 'pendente') then
    update public.chatwoot_acoes a
       set status = 'cancelada', erro = coalesce(a.erro, '') || ' · substituída (template aprovado, 0483)'
     where a.venda_id = v.id and a.tipo = 'mensagem' and a.status = 'bloqueada' and a.grupo <> g
       and a.payload ->> 'texto_chave' = 'bo_os_pendencia_cliente'
       and a.payload ->> 'pedido' = new.pedido and a.payload ->> 'codigo' = cod;
  end if;
  return new;
end $$;
revoke all on function public._os_pendencia_cliente() from public, anon, authenticated;

-- 2. Uma vez agora: as bloqueadas por janela passam de novo pelo gatilho.
update public.os_andamento o
   set pendencia = pendencia
 where o.estado = 'pendencia_cliente' and o.venda_id is not null
   and exists (select 1 from public.chatwoot_acoes a
                where a.venda_id = o.venda_id and a.tipo = 'mensagem' and a.status = 'bloqueada'
                  and a.payload ->> 'texto_chave' = 'bo_os_pendencia_cliente' and a.payload ->> 'pedido' = o.pedido
                  and coalesce(a.erro, '') like 'janela de 24 h fechada%');

commit;
