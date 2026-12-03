-- NIOGEN | supabase/migrations/0478_pendencia_cliente_orienta_e_acompanha.sql | 03/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 03/12/2026, dois casos do dia na Consulta OS:
--   L-946 · OS 12436072 · cartão: o cliente cadastrou o cartão e a OS foi para "Pendência Cliente · 7029 – AGENDAMENTO DO PEDIDO"
--     (visita 08/12, "Agendamento Realizado"). Rogério/Nio: o cliente precisa remarcar pelo WhatsApp da Nio (21) 3605-1000.
--   L-644 · OS 12415506 · boleto: "Pendência Cliente · 7065 – LOCAL FECHADO", "Agendamento Cancelado" (técnico não achou ninguém).
-- Decisões dele: "Cliente, pelo Whatsapp da Nio, mas precisamos monitorar de perto para não perder a venda. Sinalizar isso na
-- tela Instalações" · "Até a Nio liberar para nós mesmos reagendarmos, todo e qualquer agendamento ou cancelamento de OS é feito
-- apenas pelo cliente" · orientação ao cliente: "Mari avisa na hora".
--
-- O que estava errado: a Consulta OS lia a pendência (os_andamento.pendencia) mas ela não chegava à venda — o campo
-- vendas.nio_pendencia_cod só vinha do OSAB do e-mail, que não usamos mais (decisão de 03/12). O L-946 ficou "aguardando
-- instalação", em silêncio, até a visita; ninguém orientou nenhum dos dois clientes.
--
-- O que muda:
--   1. config_os_pendencias (por parceiro): código da pendência da Nio → quem resolve, o que dizer ao cliente (motivo) e o que
--      o time faz. Sementes: 7065 e 7029. Código fora da lista = só o time (sem mensagem automática).
--   2. Gatilho os_andamento_pendencia_cliente: OS em "pendencia_cliente" com pendência → a venda ganha nio_pendencia_cod/desc
--      (o lead vai para a situação que já existe, "Pendência da Nio", vez do time, prazo hoje) e evento os_pendencia_cliente.
--      Código conhecido → nota ao time na conversa + mensagem da Mari ao cliente (uma vez por OS e código), nunca fora das
--      9h–21h (a fila espera o próximo horário: o _bo_mensagem de produção manda na hora). Fora da janela de 24 h vai pelo
--      template nio_pendencia_cliente (PENDING até a Meta aprovar; antes disso a mensagem fica "bloqueada", visível em
--      Live › Conferir, e o time segue com a nota).
--      OS saiu de "pendencia_cliente" (a Nio reagendou) → a marca que a Consulta OS pôs sai da venda (evento os_pendencia_saiu).
--   3. O texto de ajuda da situação "Pendência da Nio" diz o que o time faz: quem remarca é o cliente, pela Nio.
-- O OSAB do painel não apaga a marca: pendência vazia no OSAB = "mantém" (aplicar_osab, 0168).
--
-- Sistema fechado (regra 20): (1) o lead tem situação (Pendência da Nio), vez (time) e prazo (hoje) — nenhuma situação nova;
-- (2) ninguém parado: a pendência vira situação com dono na hora, e sai sozinha quando a Nio reagenda; (3) quem grava é a função
-- do banco (gatilho), com evento na venda; (4) fonte única: a OS da Nio (Consulta OS/operador); (5) conferência: sem item novo —
-- a situação "Pendência da Nio" já entra na jornada/Live como "hoje", e a mensagem bloqueada cai no item de ação falhou/bloqueada.
-- Regras de ouro 2/10: nenhum evento de porta novo; os_pendencia_cliente/os_pendencia_saiu são registros na venda.
-- Regra 15: códigos, textos e template em config. Mari (regras de conteúdo): não promete data; quem remarca é a Nio.
-- Desempenho (regra 19): sem view nova; o gatilho só age quando estado/pendência da OS mudam. Tela Instalações: +1 leitura (config).
-- Cenário X194.

begin;

-- 1. Os códigos de pendência ------------------------------------------------------------------------------------------------------
create table if not exists public.config_os_pendencias (
  parceiro_id      text not null default 'dharma',
  codigo           text not null,
  descricao        text not null,
  quem_resolve     text not null default 'cliente' check (quem_resolve in ('cliente', 'nio', 'time')),
  motivo_cliente   text,            -- o que a Mari diz ao cliente (entra no {motivo}); nulo = sem mensagem automática
  orientacao_time  text not null,   -- o que o time faz (nota na conversa e dica na tela Instalações)
  ligado           boolean not null default true,
  observacao       text,
  atualizado_em    timestamptz not null default now(),
  primary key (parceiro_id, codigo)
);
comment on table public.config_os_pendencias is
  '0478: pendência da Nio na OS (código da Consulta OS) → o que a Mari diz ao cliente e o que o time faz. Fora da lista = só o time.';

alter table public.config_os_pendencias enable row level security;
drop policy if exists config_os_pendencias_ler on public.config_os_pendencias;
create policy config_os_pendencias_ler on public.config_os_pendencias for select to authenticated
  using ((select public.meu_perfil()) is not null);
drop policy if exists config_os_pendencias_admin on public.config_os_pendencias;
create policy config_os_pendencias_admin on public.config_os_pendencias for all to authenticated
  using ((select public.meu_perfil()) = 'admin') with check ((select public.meu_perfil()) = 'admin');
grant select, insert, update, delete on public.config_os_pendencias to authenticated;   -- o RLS restringe a escrita a admin

insert into public.config_os_pendencias (codigo, descricao, quem_resolve, motivo_cliente, orientacao_time, observacao) values
  ('7065', 'LOCAL FECHADO', 'cliente',
   'o técnico foi até o endereço e não encontrou ninguém (local fechado), então a visita foi cancelada.',
   'Técnico não achou ninguém e a visita caiu. Quem remarca é o cliente, pelo WhatsApp da Nio (21) 3605-1000 — a Mari já orientou. Ligue hoje e confirme que ele remarcou: sem isso a venda se perde.',
   '0478: caso L-644, OS 12415506 (03/12/2026)'),
  ('7029', 'AGENDAMENTO DO PEDIDO', 'cliente',
   'a Nio precisa confirmar de novo o agendamento da sua instalação.',
   'A Nio pede novo agendamento (comum quando o cartão é cadastrado tarde). Quem remarca é o cliente, pelo WhatsApp da Nio (21) 3605-1000 — a Mari já orientou. Ligue hoje e confirme que ele remarcou.',
   '0478: caso L-946, OS 12436072 (03/12/2026) — Rogério: pedir o cadastro do cartão no mesmo dia da compra')
on conflict (parceiro_id, codigo) do nothing;

-- 2. O que a Mari diz --------------------------------------------------------------------------------------------------------------
insert into public.config_mari_textos (chave, texto) values
  ('bo_os_pendencia_cliente', E'Oi! Tenho um aviso da Nio sobre a instalação da sua internet: {motivo}\n\nQuem remarca é a própria Nio: é só chamar no WhatsApp oficial da Nio, (21) 3605-1000, e escolher o melhor dia. Se tiver qualquer dificuldade, me conta aqui que eu te ajudo 😊')
on conflict (chave) do update set texto = excluded.texto;

insert into public.config_templates_waba (nome, categoria, corpo, botoes, rodape, meta_id, status, uso) values
  ('nio_pendencia_cliente', 'UTILITY',
   E'Oi, {{1}}! É a Mari, da Nio 👋 Tenho um aviso sobre a instalação da sua internet: {{2}}\n\nQuem remarca é a própria Nio: é só chamar no WhatsApp oficial da Nio, (21) 3605-1000, e escolher o melhor dia. Qualquer dificuldade, me chama por aqui 😊',
   '[]', null, null, 'PENDING', 'OS_PENDENCIA_CLIENTE (0478)')
on conflict (nome) do nothing;

-- 3. O gatilho ---------------------------------------------------------------------------------------------------------------------
create or replace function public._os_pendencia_cliente()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v     public.vendas;
  c     public.mari_conversas;
  cfg   public.config_os_pendencias;
  g     uuid := gen_random_uuid();
  txt   text := nullif(btrim(coalesce(new.pendencia, '')), '');
  cod   text;
  dsc   text;
begin
  if new.venda_id is null then return new; end if;
  select * into v from public.vendas where id = new.venda_id;
  if not found or v.status not in ('1_vendido', '2_aguardando_instalacao') then return new; end if;

  -- A Nio reagendou (a OS saiu da pendência do cliente): tira a marca que a própria Consulta OS pôs.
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

  -- "7065 - LOCAL FECHADO" → 7065 · LOCAL FECHADO. Sem código no texto: a marca é "OS" com o texto inteiro.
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
  if exists (select 1 from public.chatwoot_acoes a
              where a.venda_id = v.id and a.tipo = 'mensagem' and a.payload ->> 'texto_chave' = 'bo_os_pendencia_cliente'
                and a.payload ->> 'pedido' = new.pedido and a.payload ->> 'codigo' = cod) then return new; end if;
  select * into c from public.mari_conversas
   where venda_id = v.id and canal = 'whatsapp' and coalesce(chatwoot_conversation_id, '') <> ''
   order by created_at desc limit 1;
  if c.id is null then return new; end if;

  perform public._bo_enfileirar(g, 1, 'instalacao', v.id, c, 'nota', jsonb_build_object('content',
    '📞 Consulta OS: OS ' || new.pedido || ' com pendência do cliente — ' || cod || ' · ' || cfg.descricao || '. '
    || cfg.orientacao_time));
  perform public._bo_mensagem(g, 2, 'instalacao', v.id, c, 'bo_os_pendencia_cliente',
                              jsonb_build_object('motivo', cfg.motivo_cliente),
                              'nio_pendencia_cliente', jsonb_build_array(public.mari_cadencia_nome(c), cfg.motivo_cliente),
                              'pendência do cliente (Consulta OS)');
  -- Nunca fora das 9h–21h: a leitura da OS começa às 7h, e o _bo_mensagem de produção manda na hora.
  update public.chatwoot_acoes
     set payload = payload || jsonb_build_object('pedido', new.pedido, 'codigo', cod),
         executar_apos = greatest(executar_apos, coalesce(public.mari_proximo_horario(now(), c.cidade), executar_apos))
   where grupo = g and tipo = 'mensagem';
  return new;
end $$;
revoke all on function public._os_pendencia_cliente() from public, anon, authenticated;

drop trigger if exists os_andamento_pendencia_cliente on public.os_andamento;
create trigger os_andamento_pendencia_cliente after insert or update of estado, pendencia on public.os_andamento
  for each row execute function public._os_pendencia_cliente();

-- 4. A ajuda da situação -----------------------------------------------------------------------------------------------------------
update public.config_lead
   set ajuda = 'A Nio apontou uma pendência na OS (ex.: 7065 local fechado, 7029 agendamento do pedido). Até a Nio liberar para nós, '
            || 'quem remarca ou cancela é o CLIENTE, pelo WhatsApp da Nio (21) 3605-1000 — a Mari já orienta nos códigos conhecidos. '
            || 'Ligue hoje e confirme que ele remarcou: a situação sai sozinha quando a Nio reagenda. Motivo na ficha e na tela Instalações.'
 where parceiro_id = 'dharma' and tipo = 'status' and codigo = 'pendencia_nio';

commit;
