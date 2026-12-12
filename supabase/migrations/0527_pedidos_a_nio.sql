-- NIOGEN | supabase/migrations/0527_pedidos_a_nio.sql | 11/12/2026 — Claude Code
-- Ricardo, 11/12: "Eu preciso criar uma forma de localizar todos os Forms que enviei para Nio para liberar a viabilidade. Hoje
-- foram 2 ou 3 e depois que marco na ficha do cliente "Enviei para a Nio" ele se perde e não consigo saber quais estão pendentes".
-- Achado (produção): "Enviei à Nio" só existia como ESPERA da conversa (espera_motivo). Quando o cliente escreve, a porta encerra a
-- espera (C11, _porta_fim_espera) e apaga o motivo — junto ia o único registro do pedido. L-1237 em 11/12: marcado 16:26:41,
-- apagado 16:27:13. L-1308 em 10/12: apagado duas vezes. A linha da Live 2.0 (0464) lê o mesmo campo e sumia junto.
-- Agora o pedido à Nio é um registro próprio, que o cliente escrever não apaga:
--   1. tabela nio_pedidos: um pedido aberto por lead (tipo, CEP e número enviados, quem, quando, data de conferir, resposta).
--   2. nasce sozinho de onde já se registra: a espera "retorno do form" da conversa, a pendência viabilidade_confirmar da venda e o
--      "Pedi a liberação" do resgate da mancha (gatilhos). Nenhum botão da ficha muda de função. A espera continua terminando quando o cliente escreve — isso está certo.
--   3. fecha com a resposta: nio_pedido_acao (liberou · recusou · mais 2 dias · cancelar), o "viável" do portal, ou a Saída do lead.
--   4. nio_pedido_registrar(número do lead, tipo): anota um envio que ninguém marcou (não mexe na espera nem na vez).
--   5. nio_pedidos_lista(): uma chamada para a tela Pedidos à Nio (pedidosnio.html).
--   6. conferencia_itens: 'nio_pedido_vencido' (data de conferir passou) e 'mancha_sem_form' passa a olhar também nio_pedidos.
--   7. carga: os envios já registrados desde 01/12 (histórico da conversa e pendências).
-- Regra 20: (1) etapa, status, vez e prazo do lead não mudam: o pedido é um fato à parte, com a sua data; (2) pedido aberto tem data
-- de conferir e, vencida, vira alerta na conferência e vermelho na tela (o menu só leva o número da Live, Ricardo 06/12); (3) só funções do banco gravam (a tela só lê e chama), com autor;
-- (4) fonte única do pedido: nio_pedidos; (5) item na conferência. Ouro 10: nenhum evento novo na porta; ao responder, a espera e a
-- pendência são encerradas pelas funções que já existem (backoffice_conversa_espera, pendencia_encerrar, pendencia_adiar).
-- A Live 2.0 NÃO muda aqui (regra: debater antes). Regra 15: parceiro_id. Regra 19: gatilhos só com WHEN; tabela pequena.
-- Cenário: X249.
begin;
set local lock_timeout = '8s';

-- ───────────────────────── 1. a tabela ─────────────────────────
create table if not exists public.nio_pedidos (
  id             bigint generated always as identity primary key,
  parceiro_id    text not null default 'dharma',
  conversa_id    uuid references public.mari_conversas(id) on delete cascade,
  venda_id       uuid references public.vendas(id) on delete cascade,
  tipo           text not null default 'lib200' check (tipo in ('lib200', 'mancha', 'unidade', 'endereco')),
  cep            text,
  numero         text,
  complemento    text,
  enviado_em     timestamptz not null default now(),
  enviado_por    uuid,
  conferir_em    date not null,
  adiado         int not null default 0,
  resposta       text check (resposta in ('liberou', 'recusou', 'saida', 'cancelado')),
  respondido_em  timestamptz,
  respondido_por uuid,
  nota           text,
  constraint nio_pedidos_um_lead check (conversa_id is not null or venda_id is not null),
  constraint nio_pedidos_fecho check ((resposta is null) = (respondido_em is null))
);
comment on table public.nio_pedidos is
  '0527: formulário de viabilidade/cadastro enviado à Nio. Aberto = resposta nula. Não some quando o cliente escreve (a espera da conversa, sim).';
create unique index if not exists nio_pedidos_aberto_conversa on public.nio_pedidos (conversa_id) where resposta is null and conversa_id is not null;
create unique index if not exists nio_pedidos_aberto_venda on public.nio_pedidos (venda_id) where resposta is null and venda_id is not null;
create index if not exists nio_pedidos_conversa on public.nio_pedidos (conversa_id);
create index if not exists nio_pedidos_venda on public.nio_pedidos (venda_id);

alter table public.nio_pedidos enable row level security;
drop policy if exists nio_pedidos_ler on public.nio_pedidos;
create policy nio_pedidos_ler on public.nio_pedidos for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
revoke all on public.nio_pedidos from anon, authenticated;
grant select on public.nio_pedidos to authenticated;

-- ───────────────────────── 2. miolo: tipo, abrir e fechar ─────────────────────────
create or replace function public._nio_pedido_tipo(p_texto text)
returns text language sql immutable set search_path = public as $$
  select case when p_texto ~* 'cadastro da unidade' then 'unidade'
              when p_texto ~* 'cadastro do endere' then 'endereco'
              when p_texto ~* 'mancha' then 'mancha'
              else 'lib200' end
$$;

-- o pedido aberto do lead, por qualquer uma das pontas (conversa ou venda)
create or replace function public._nio_pedido_aberto(p_conversa uuid, p_venda uuid)
returns bigint language sql stable security definer set search_path = public as $$
  select p.id from public.nio_pedidos p
   where p.resposta is null
     and (p.conversa_id = p_conversa or p.venda_id = p_venda
          or p.venda_id = (select m.venda_id from public.mari_conversas m where m.id = p_conversa)
          or p.conversa_id in (select m.id from public.mari_conversas m where m.venda_id = p_venda))
   order by p.enviado_em desc limit 1
$$;

create or replace function public._nio_pedido_abrir(p_conversa uuid, p_venda uuid, p_tipo text, p_conferir date, p_por uuid, p_em timestamptz default now())
returns bigint language plpgsql security definer set search_path = public as $$
declare
  v_id    bigint := public._nio_pedido_aberto(p_conversa, p_venda);
  v_conv  uuid := p_conversa;
  v_venda uuid := p_venda;
  v_cep text; v_num text; v_comp text;
begin
  if v_id is not null then   -- já havia um pedido aberto: só a data de conferir (o envio continua sendo o primeiro)
    update public.nio_pedidos set conferir_em = greatest(conferir_em, p_conferir), tipo = p_tipo where id = v_id;
    return v_id;
  end if;
  if v_conv is null then
    select m.id into v_conv from public.mari_conversas m where m.venda_id = v_venda order by m.updated_at desc limit 1;
  elsif v_venda is null then
    select m.venda_id into v_venda from public.mari_conversas m where m.id = v_conv;
  end if;
  if v_venda is not null then
    select v.cep, v.numero, v.complemento into v_cep, v_num, v_comp from public.vendas v where v.id = v_venda;
  end if;
  if v_cep is null and v_conv is not null then
    select m.cep, m.numero, m.complemento into v_cep, v_num, v_comp from public.mari_conversas m where m.id = v_conv;
  end if;
  insert into public.nio_pedidos (conversa_id, venda_id, tipo, cep, numero, complemento, enviado_em, enviado_por, conferir_em)
  values (v_conv, v_venda, p_tipo, v_cep, v_num, v_comp, p_em, p_por, p_conferir)
  returning id into v_id;
  return v_id;
end $$;

create or replace function public._nio_pedido_fechar(p_id bigint, p_resposta text, p_nota text, p_por uuid)
returns void language sql security definer set search_path = public as $$
  update public.nio_pedidos set resposta = p_resposta, respondido_em = now(), respondido_por = p_por, nota = nullif(btrim(coalesce(p_nota, '')), '')
   where id = p_id and resposta is null
$$;

revoke all on function public._nio_pedido_tipo(text) from public, anon, authenticated;
revoke all on function public._nio_pedido_aberto(uuid, uuid) from public, anon, authenticated;
revoke all on function public._nio_pedido_abrir(uuid, uuid, text, date, uuid, timestamptz) from public, anon, authenticated;
revoke all on function public._nio_pedido_fechar(bigint, text, text, uuid) from public, anon, authenticated;

-- ───────────────────────── 3. os gatilhos ─────────────────────────
-- conversa: marcou a espera do formulário → abre; portal deu viável → liberou; lead saiu → fecha
create or replace function public._nio_pedido_conversa()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if new.espera_motivo is distinct from old.espera_motivo and new.espera_motivo ~* '(liberação da Nio|retorno do form)' and new.espera_ate is not null then
    perform public._nio_pedido_abrir(new.id, new.venda_id, public._nio_pedido_tipo(new.espera_motivo),
                                     (new.espera_ate at time zone 'America/Sao_Paulo')::date, coalesce(new.espera_por, auth.uid()));
    return null;
  end if;
  v_id := public._nio_pedido_aberto(new.id, new.venda_id);
  if v_id is null then return null; end if;
  if new.venda_id is not null then   -- o lead virou venda: o pedido vai junto
    update public.nio_pedidos set venda_id = new.venda_id where id = v_id and venda_id is distinct from new.venda_id;
  end if;
  if new.nio_viab_resultado = 'viavel' and (old.nio_viab_resultado is distinct from 'viavel' or new.nio_viab_em is distinct from old.nio_viab_em) then
    perform public._nio_pedido_fechar(v_id, 'liberou', 'o portal da Nio deu viável', auth.uid());
  elsif coalesce(new.funil_destino, 'em_andamento') <> 'em_andamento' and coalesce(old.funil_destino, 'em_andamento') = 'em_andamento' then
    perform public._nio_pedido_fechar(v_id, case when new.saida_motivo = 'fachada_nao_atendida' then 'recusou' else 'saida' end,
                                      'o lead foi para a Saída', auth.uid());
  end if;
  return null;
end $$;
drop trigger if exists mari_conversas_nio_pedido on public.mari_conversas;
create trigger mari_conversas_nio_pedido after update on public.mari_conversas for each row
  when ((new.espera_motivo is distinct from old.espera_motivo and new.espera_motivo is not null)
        or (new.nio_viab_resultado = 'viavel' and (old.nio_viab_resultado is distinct from 'viavel' or new.nio_viab_em is distinct from old.nio_viab_em))
        or (new.funil_destino is distinct from old.funil_destino)
        or (new.venda_id is distinct from old.venda_id))
  execute function public._nio_pedido_conversa();

-- venda: portal deu viável → liberou; venda em Saída → fecha
create or replace function public._nio_pedido_venda()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_id bigint := public._nio_pedido_aberto(null, new.id);
begin
  if v_id is null then return null; end if;
  if new.status = 'saida' and old.status is distinct from 'saida' then
    perform public._nio_pedido_fechar(v_id, case when new.saida_motivo = 'fachada_nao_atendida' then 'recusou' else 'saida' end,
                                      'o lead foi para a Saída', auth.uid());
  else
    perform public._nio_pedido_fechar(v_id, 'liberou', 'o portal da Nio deu viável', auth.uid());
  end if;
  return null;
end $$;
drop trigger if exists vendas_nio_pedido on public.vendas;
create trigger vendas_nio_pedido after update on public.vendas for each row
  when ((new.status = 'saida' and old.status is distinct from 'saida')
        or (new.nio_viab_resultado = 'viavel' and (old.nio_viab_resultado is distinct from 'viavel' or new.nio_viab_em is distinct from old.nio_viab_em)))
  execute function public._nio_pedido_venda();

-- pendência da venda: "Confirmar viabilidade com a Nio" que fala do formulário abre; adiar muda a data; encerrar fecha
create or replace function public._nio_pedido_pendencia()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if tg_op = 'INSERT' then
    if new.encerrada_em is null and new.descricao ~* '(\mform|libera|nio-gc-tickets)' and new.descricao !~* '(semi bloqueada|^pocket)' then
      perform public._nio_pedido_abrir(null, new.venda_id, public._nio_pedido_tipo(new.descricao), new.revisar_em, new.aberta_por);
    end if;
    return null;
  end if;
  v_id := public._nio_pedido_aberto(null, new.venda_id);
  if v_id is null then return null; end if;
  if new.encerrada_em is not null and old.encerrada_em is null then
    -- na Saída quem fecha é o gatilho da venda, que sabe o motivo
    if new.resultado <> 'saida' then
      perform public._nio_pedido_fechar(v_id, case when new.resultado = 'destravou' then 'liberou' else 'cancelado' end, new.nota_encerramento, new.encerrada_por);
    end if;
  elsif new.encerrada_em is null and (new.revisar_em, new.revisoes) is distinct from (old.revisar_em, old.revisoes) then
    update public.nio_pedidos set conferir_em = new.revisar_em, adiado = adiado + 1 where id = v_id;
  end if;
  return null;
end $$;
drop trigger if exists venda_pendencias_nio_pedido on public.venda_pendencias;
create trigger venda_pendencias_nio_pedido after insert or update on public.venda_pendencias for each row
  when (new.motivo = 'viabilidade_confirmar') execute function public._nio_pedido_pendencia();

-- resgate da mancha (Live 2.0 › "Pedi a liberação ✓", 0505): também é um formulário enviado
create or replace function public._nio_pedido_resgate()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public._nio_pedido_abrir(new.conversa_id, new.venda_id, 'mancha', (now() at time zone 'America/Sao_Paulo')::date + 2, new.decidido_por);
  return null;
end $$;
drop trigger if exists mancha_resgate_nio_pedido on public.mancha_resgate;
create trigger mancha_resgate_nio_pedido after update on public.mancha_resgate for each row
  when (new.estado = 'reaberto' and old.estado is distinct from 'reaberto' and new.nota ~* 'pedi a libera') execute function public._nio_pedido_resgate();
revoke all on function public._nio_pedido_resgate() from public, anon, authenticated;

revoke all on function public._nio_pedido_conversa() from public, anon, authenticated;
revoke all on function public._nio_pedido_venda() from public, anon, authenticated;
revoke all on function public._nio_pedido_pendencia() from public, anon, authenticated;

-- ───────────────────────── 4. o que a tela chama ─────────────────────────
create or replace function public.nio_pedido_acao(p_id bigint, p_acao text, p_nota text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  p       public.nio_pedidos;
  c       public.mari_conversas;
  v_pend  uuid;
  v_ate   date := (now() at time zone 'America/Sao_Paulo')::date + 2;
  v_venda uuid;
begin
  if coalesce((select public.meu_perfil()), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin e backoffice respondem o pedido à Nio.';
  end if;
  if p_acao is null or p_acao not in ('liberou', 'recusou', 'mais', 'cancelar') then raise exception 'Ação inválida.'; end if;
  select * into p from public.nio_pedidos where id = p_id for update;
  if p.id is null then raise exception 'Pedido não encontrado.'; end if;
  if p.resposta is not null then raise exception 'Este pedido já foi respondido.'; end if;
  if p.conversa_id is not null then select * into c from public.mari_conversas where id = p.conversa_id; end if;
  v_venda := coalesce(p.venda_id, c.venda_id);
  select x.id into v_pend from public.venda_pendencias x
   where x.venda_id = v_venda and x.motivo = 'viabilidade_confirmar' and x.encerrada_em is null limit 1;

  if p_acao = 'mais' then
    if v_pend is not null then   -- o gatilho da pendência leva a data para o pedido
      perform public.pendencia_adiar(v_pend, v_ate, 'Nio ainda não respondeu o formulário');
    else
      update public.nio_pedidos set conferir_em = v_ate, adiado = adiado + 1 where id = p.id;
      if c.espera_ate > now() and c.espera_motivo ~* '(liberação da Nio|retorno do form)' then
        perform public.backoffice_conversa_espera(c.id, v_ate, c.espera_motivo);
      end if;
    end if;
    return jsonb_build_object('ok', true, 'resumo', format('Conferir de novo em %s', to_char(v_ate, 'DD/MM')));
  end if;

  perform public._nio_pedido_fechar(p.id, case p_acao when 'cancelar' then 'cancelado' else p_acao end, p_nota, auth.uid());
  -- o lead que ainda esperava por este pedido volta para quem cuida dele, pelas funções de sempre
  if v_pend is not null then
    perform public.pendencia_encerrar(v_pend, case p_acao when 'liberou' then 'destravou' else 'cancelada' end,
      coalesce(nullif(btrim(coalesce(p_nota, '')), ''), case p_acao when 'liberou' then 'A Nio liberou' when 'recusou' then 'A Nio recusou' else 'Pedido à Nio cancelado' end));
  end if;
  if c.espera_ate > now() and c.espera_motivo ~* '(liberação da Nio|retorno do form)' then
    perform public.backoffice_conversa_espera(c.id, null, null);
  end if;
  return jsonb_build_object('ok', true, 'resumo', case p_acao
    when 'liberou' then 'A Nio liberou: consulte o portal de novo na ficha'
    when 'recusou' then 'A Nio recusou: registre a Saída na ficha'
    else 'Pedido retirado da lista' end);
end $$;

create or replace function public.nio_pedido_registrar(p_lead int, p_tipo text default 'lib200')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_conv uuid; v_venda uuid; v_id bigint;
begin
  if coalesce((select public.meu_perfil()), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin e backoffice registram o pedido à Nio.';
  end if;
  if p_tipo is null or p_tipo not in ('lib200', 'mancha', 'unidade', 'endereco') then raise exception 'Tipo de formulário inválido.'; end if;
  select m.id, m.venda_id into v_conv, v_venda from public.mari_conversas m where m.lead_numero = p_lead order by m.updated_at desc limit 1;
  if v_venda is null then select v.id into v_venda from public.vendas v where v.lead_numero = p_lead order by v.criado_em desc limit 1; end if;
  if v_conv is null and v_venda is null then raise exception 'Não achei o lead L-%.', p_lead; end if;
  if public._nio_pedido_aberto(v_conv, v_venda) is not null then raise exception 'O lead L-% já tem um pedido à Nio em aberto.', p_lead; end if;
  v_id := public._nio_pedido_abrir(v_conv, v_venda, p_tipo, (now() at time zone 'America/Sao_Paulo')::date + 2, auth.uid());
  return jsonb_build_object('ok', true, 'id', v_id, 'resumo', format('Pedido do L-%s registrado', p_lead));
end $$;

-- os abertos (todos) e os respondidos dos últimos p_dias, numa chamada só
create or replace function public.nio_pedidos_lista(p_dias int default 30)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_base text := (select l.url from public.config_links l where l.chave = 'nio_acompanhar_liberacao');
begin
  if coalesce((select public.meu_perfil()), '') not in ('admin', 'backoffice') then
    raise exception 'Os pedidos à Nio são do admin e do backoffice.';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by (x.resposta is not null), case when x.resposta is null then x.conferir_em end, x.enviado_em desc)
      from (
        select p.id, p.conversa_id, coalesce(p.venda_id, c.venda_id) as venda_id, coalesce(c.lead_numero, v.lead_numero) as lead_numero,
               coalesce(nullif(btrim(v.cliente_nome), ''), nullif(btrim(c.dados ->> 'nome'), ''), nullif(btrim(c.nome_contato), ''), 'Contato') as nome,
               coalesce(v.cidade, c.cidade) as cidade, coalesce(v.uf, c.uf) as uf,
               p.tipo, p.cep, p.numero, p.complemento, p.enviado_em, eu.nome as enviado_por, p.conferir_em, p.adiado,
               p.resposta, p.respondido_em, ru.nome as respondido_por, p.nota,
               public._url_resposta_form(v_base, p.cep, p.numero) as url
          from public.nio_pedidos p
          left join public.mari_conversas c on c.id = p.conversa_id
          left join public.vendas v on v.id = coalesce(p.venda_id, c.venda_id)
          left join public.usuarios eu on eu.id = p.enviado_por
          left join public.usuarios ru on ru.id = p.respondido_por
         where p.resposta is null or p.respondido_em > now() - make_interval(days => least(greatest(coalesce(p_dias, 30), 1), 365))
      ) x), '[]'::jsonb);
end $$;

revoke all on function public.nio_pedido_acao(bigint, text, text) from public, anon;
revoke all on function public.nio_pedido_registrar(int, text) from public, anon;
revoke all on function public.nio_pedidos_lista(int) from public, anon;
grant execute on function public.nio_pedido_acao(bigint, text, text) to authenticated;
grant execute on function public.nio_pedido_registrar(int, text) to authenticated;
grant execute on function public.nio_pedidos_lista(int) to authenticated;

-- ───────────────────────── 5. a conferência diária ─────────────────────────
do $$
declare d text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  marca text := $m$'codigo', 'nio_pedido_vencido'$m$;
  v_mancha text := $m$     and coalesce(c.espera_motivo, '') !~* '(liberação da Nio|retorno do form)'$m$;
  bloco text := $b$
  -- 0527 — pedido à Nio (formulário de viabilidade) com a data de conferir vencida
  select count(*), string_agg('L-' || coalesce(c.lead_numero, v.lead_numero)::text, ', ' order by p.conferir_em) into n, ex
    from public.nio_pedidos p
    left join public.mari_conversas c on c.id = p.conversa_id
    left join public.vendas v on v.id = p.venda_id
   where p.resposta is null and p.conferir_em < (now() at time zone 'America/Sao_Paulo')::date;
  it := it || jsonb_build_object('codigo', 'nio_pedido_vencido', 'nome', 'Pedidos à Nio sem conferir a resposta',
    'nivel', case when n = 0 then 'ok' else 'atencao' end, 'n', n,
    'texto', case when n = 0 then 'nenhum formulário enviado à Nio com a data de conferir vencida'
                  else format('%s formulário(s) enviado(s) à Nio com a data de conferir vencida: %s', n, left(ex, 160)) end,
    'fazer', case when n = 0 then null else 'Menu › Pedidos à Nio: ver a resposta e marcar Liberou, Recusou ou +2 dias.' end);

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  d := replace(d, E'\r\n', E'\n');
  if regexp_count(d, E'\\n  return it;\\nend') <> 1 then
    raise exception '0527: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  if (length(d) - length(replace(d, v_mancha, ''))) / length(v_mancha) <> 1 then
    raise exception '0527: conferencia_itens mudou — a condição do mancha_sem_form não foi achada uma vez só';
  end if;
  d := replace(d, v_mancha, v_mancha || E'\n     and not exists (select 1 from public.nio_pedidos np where np.conversa_id = c.id or np.venda_id = c.venda_id)   -- 0527');
  d := regexp_replace(d, E'\\n  return it;\\nend', replace(bloco, '\', '\\'));
  execute d;
  if position(marca in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0527: o item do pedido à Nio não entrou na conferencia_itens';
  end if;
end $$;

-- ───────────────────────── 6. carga: os envios já registrados desde 01/12 ─────────────────────────
-- conversas: a nota "[em espera até DD/MM — Aguardando retorno do form (…) — marcado no NIOGEN por …]"
insert into public.nio_pedidos (conversa_id, venda_id, tipo, cep, numero, complemento, enviado_em, conferir_em, resposta, respondido_em, nota)
select c.id, c.venda_id, public._nio_pedido_tipo(t.texto), c.cep, c.numero, c.complemento, t.em,
       (t.em at time zone 'America/Sao_Paulo')::date + 2, f.resp, case when f.resp is not null then coalesce(f.quando, now()) end,
       case when f.resp is not null then 'carga da 0527' end
  from (select distinct on (m.conversa_id) m.conversa_id, m.created_at as em, m.texto
          from public.mari_turnos m
         where m.papel = 'sistema' and m.created_at >= '2026-12-01' and m.texto ~* '^\[em espera .*(liberação da Nio|retorno do form)'
         order by m.conversa_id, m.created_at) t
  join public.mari_conversas c on c.id = t.conversa_id
  cross join lateral (
    select case when c.nio_viab_resultado = 'viavel' and c.nio_viab_em > t.em then 'liberou'
                when coalesce(c.funil_destino, 'em_andamento') = 'em_andamento' then null
                when c.saida_motivo = 'fachada_nao_atendida' then 'recusou' else 'saida' end as resp,
           case when c.nio_viab_resultado = 'viavel' and c.nio_viab_em > t.em then c.nio_viab_em else c.saida_em end as quando) f
 where not exists (select 1 from public.nio_pedidos p where p.conversa_id = c.id);

-- vendas: as pendências do formulário
insert into public.nio_pedidos (conversa_id, venda_id, tipo, cep, numero, complemento, enviado_em, enviado_por, conferir_em, resposta, respondido_em, respondido_por, nota)
select (select m.id from public.mari_conversas m where m.venda_id = v.id order by m.updated_at desc limit 1), v.id,
       public._nio_pedido_tipo(vp.descricao), v.cep, v.numero, v.complemento, vp.aberta_em, vp.aberta_por, vp.revisar_em,
       case when vp.encerrada_em is null then null
            when vp.resultado = 'destravou' then 'liberou'
            when vp.resultado = 'cancelada' then 'cancelado'
            when v.saida_motivo = 'fachada_nao_atendida' then 'recusou' else 'saida' end,
       vp.encerrada_em, vp.encerrada_por, coalesce(vp.nota_encerramento, case when vp.encerrada_em is not null then 'carga da 0527' end)
  from public.venda_pendencias vp
  join public.vendas v on v.id = vp.venda_id
 where vp.motivo = 'viabilidade_confirmar' and vp.aberta_em >= '2026-12-01'
   and vp.descricao ~* '(\mform|libera|nio-gc-tickets)' and vp.descricao !~* '(semi bloqueada|^pocket)'
   and (vp.encerrada_em is not null or public._nio_pedido_aberto(null, v.id) is null);

commit;
