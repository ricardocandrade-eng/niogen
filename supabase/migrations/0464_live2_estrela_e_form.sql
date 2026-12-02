-- NIOGEN | supabase/migrations/0464_live2_estrela_e_form.sql | 01/12/2026 — Claude Code
-- Ricardo, 01/12/2026: "Criar a opção de marcar uma ficha com uma 'Estrela' para leads que eu queira que fiquem na Live 2.0 que
-- ignore os critérios da Live. Está com Estrela, vai pra Live." e "Quando eu envio um formulário para a Nio avaliar a viabilidade,
-- preciso que isso fique gravado na jornada do cliente na ficha 'Aguardando retorno do form (CEP e número)' e que isso entre na
-- Live 2.0 para eu poder consultar a resposta, que hoje é manual." — "não precisa rodar o portão".
--
-- (A) ESTRELA: tabela lead_estrelas (uma linha por lead marcado: conversa e/ou venda, quem marcou e quando) e a função
--     lead_estrela(p_conversa, p_venda, p_ligar) — a tela nunca grava direto. Na Live 2.0 (live2_fila), ramo (8): todo lead com
--     estrela entra na fila com a linha "⭐ Com estrela", e o filtro de baixa (Já cobrei / Adiar / o time falou por último) não a
--     esconde. Se o lead tem outra tarefa mais urgente, a outra é a linha e a estrela vira um motivo (e o selo ⭐ na tela).
--     Sai só tirando a estrela (na ficha ou no botão da linha). A Live antiga (fila.html) não muda.
-- (B) FORMULÁRIO DE VIABILIDADE: o "2 · Enviei o pedido à Nio" da ficha já grava o estado — conversa sem venda = Em espera com
--     o motivo do formulário (backoffice_conversa_espera); venda = pendência viabilidade_confirmar (pendencia_abrir). Até aqui
--     o lead SAÍA da Live até o prazo. Ramo (9): enquanto espera, ele aparece na Live 2.0 como "📝 Aguardando retorno do form
--     (CEP e número)", tipo Pendência Nio, com o botão do link de acompanhamento da Nio (config_links.nio_acompanhar_liberacao)
--     e "Já conferi ✓" (baixa de baixa_horas, padrão 4 h — a mesma live2_baixa).
-- Config: config_regras.live2_form {ligado, baixa_horas}; "ligado": false tira o ramo (9) sem deploy.
-- Regra 20: (1) vez e prazo: nenhuma situação nova — a estrela é marca de acompanhamento, não estado do lead; o form usa a
-- espera/pendência que já existem; (2) ninguém parado: a estrela fica à vista enquanto marcada; o form ganha linha com prazo;
-- (3) a estrela muda só por lead_estrela (autor e hora gravados); (4) fonte única: lead_estrelas, a espera da conversa e a
-- venda_pendencias; (5) conferência: sem item novo — não há número a fechar (estrela é escolha do time; a espera e a pendência
-- já têm prazo e saída automática). Regras de ouro 2 e 10: nenhum evento novo na porta. Regra 15: parceiro_id e config.
-- Regra 19: dois ramos pequenos (lead_estrelas tem poucas linhas; o form filtra espera_ate > now() e pendência aberta).
-- Subiu sem o portão dos fluxos, a pedido do Ricardo.
begin;

-- (A) a tabela e a função da estrela
create table if not exists public.lead_estrelas (
  id          bigint generated always as identity primary key,
  parceiro_id text not null default 'dharma',
  conversa_id uuid references public.mari_conversas(id) on delete cascade,
  venda_id    uuid references public.vendas(id) on delete cascade,
  por         uuid default auth.uid(),
  em          timestamptz not null default now(),
  constraint lead_estrelas_um_lead check (conversa_id is not null or venda_id is not null)
);
create unique index if not exists lead_estrelas_conversa on public.lead_estrelas (conversa_id) where conversa_id is not null;
create unique index if not exists lead_estrelas_venda on public.lead_estrelas (venda_id) where venda_id is not null;
alter table public.lead_estrelas enable row level security;
drop policy if exists lead_estrelas_ler on public.lead_estrelas;
create policy lead_estrelas_ler on public.lead_estrelas for select to authenticated
  using ((select public.meu_perfil()) in ('admin', 'backoffice'));
revoke insert, update, delete on public.lead_estrelas from anon, authenticated;
grant select on public.lead_estrelas to authenticated;

create or replace function public.lead_estrela(p_conversa uuid default null, p_venda uuid default null, p_ligar boolean default true)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_conv uuid := p_conversa;
  v_venda uuid := p_venda;
begin
  if coalesce((select public.meu_perfil()), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin e backoffice marcam a estrela.';
  end if;
  if v_conv is null and v_venda is null then
    raise exception 'Informe a conversa ou a venda.';
  end if;
  -- a venda leva a conversa dela, e a conversa que já virou venda leva a venda: a mesma estrela vale nas duas fichas
  if v_conv is null then
    select m.id into v_conv from public.mari_conversas m where m.venda_id = v_venda order by m.updated_at desc limit 1;
  end if;
  if v_venda is null then
    select m.venda_id into v_venda from public.mari_conversas m where m.id = v_conv;
  end if;
  delete from public.lead_estrelas s
   where (v_conv is not null and s.conversa_id = v_conv) or (v_venda is not null and s.venda_id = v_venda);
  if p_ligar then
    insert into public.lead_estrelas (conversa_id, venda_id, por) values (v_conv, v_venda, auth.uid());
    return jsonb_build_object('ok', true, 'estrela', true, 'resumo', '⭐ Estrela marcada: o lead fica na Live 2.0 até você tirar a estrela');
  end if;
  return jsonb_build_object('ok', true, 'estrela', false, 'resumo', 'Estrela tirada: o lead segue as regras normais da Live');
end $function$;
revoke all on function public.lead_estrela(uuid, uuid, boolean) from public, anon;
grant execute on function public.lead_estrela(uuid, uuid, boolean) to authenticated;

insert into public.config_regras (chave, valor, descricao)
select 'live2_form',
       jsonb_build_object('ligado', true, 'baixa_horas', 4),
       'Live 2.0 · formulário de viabilidade enviado à Nio (0464): enquanto espera a resposta, o lead aparece como "Aguardando retorno do form"; "Já conferi" dá baixa de baixa_horas'
 where not exists (select 1 from public.config_regras where chave = 'live2_form');

-- (B) os dois ramos na live2_fila e a estrela passando pelo filtro de baixa
do $mig$
declare
  d  text := pg_get_functiondef('public.live2_fila()'::regprocedure);
  p1 text := E'(\\n\\s*v_res\\s+jsonb;)';
  p2 text := E'(< coalesce\\(\\(v_p ->> ''hora_fim''\\)::int, 21\\)\\r?\\n)(\\s*\\),\\r?\\n\\s*-- o lead de cada chave)';
  p3 text := E'where \\(p\\.risco or not \\(\\(p\\.tipo <> ''responder''';
begin
  if position('0464' in d) > 0 then
    raise notice '0464: live2_fila já tem a estrela e o formulário';
    return;
  end if;
  if regexp_count(d, p1) <> 1 or regexp_count(d, p2) <> 1 or regexp_count(d, p3) <> 1 then
    raise exception '0464: não achei os pontos de encaixe em live2_fila (% % %)', regexp_count(d, p1), regexp_count(d, p2), regexp_count(d, p3);
  end if;
  d := regexp_replace(d, p1, E'\\1\n  v_fm    jsonb := coalesce((select valor from public.config_regras where chave = ''live2_form''), ''{}''::jsonb);   -- 0464'
                          || E'\n  v_lk    text := (select l.url from public.config_links l where l.chave = ''nio_acompanhar_liberacao'');   -- 0464');
  d := regexp_replace(d, p2, E'\\1' ||
$ins$    union all
    -- (8) 0464: estrela — o lead marcado com ⭐ fica na fila, sem critério nenhum (sai só tirando a estrela)
    select coalesce(coalesce(s.venda_id, mc.venda_id)::text, 'c:' || s.conversa_id::text), s.conversa_id, coalesce(s.venda_id, mc.venda_id),
           'estrela', 'estrela', null::text, null::text, null::text,
           format('⭐ Com estrela · acompanhar este lead (marcada em %s)', to_char(s.em at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI')),
           s.em, null::timestamptz, 2, null::jsonb, 9
      from public.lead_estrelas s
      left join public.mari_conversas mc on mc.id = s.conversa_id
    union all
    -- (9) 0464: formulário de viabilidade enviado à Nio (CEP e número) — conferir a resposta enquanto espera
    select 'c:' || c.id::text, c.id, null::uuid, 'nio', 'form', 'conversa', null::text, null::text,
           format('📝 Aguardando retorno do form (CEP e número) · enviado %s · conferir a resposta da Nio',
                  to_char(coalesce(c.espera_em, now()) at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI')),
           c.espera_em, c.espera_ate, 2,
           jsonb_build_object('url', v_lk, 'baixa_h', coalesce((v_fm ->> 'baixa_horas')::int, 4)), 6
      from public.mari_conversas c
     where coalesce((v_fm ->> 'ligado')::boolean, true)
       and c.venda_id is null
       and c.espera_ate > now()
       and c.espera_motivo ~* '(liberação da Nio|retorno do form)'
       and coalesce(c.funil_destino, 'em_andamento') = 'em_andamento'
       and not coalesce(c.nao_contatar, false)
    union all
    select vp.venda_id::text, null::uuid, vp.venda_id, 'nio', 'form', 'venda', vp.id::text, null::text,
           format('📝 Aguardando retorno do form (CEP e número) · enviado %s · conferir a resposta da Nio',
                  to_char(vp.aberta_em at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI')),
           vp.aberta_em, vp.revisar_em::timestamptz, 2,
           jsonb_build_object('url', v_lk, 'baixa_h', coalesce((v_fm ->> 'baixa_horas')::int, 4)), 6
      from public.venda_pendencias vp
      join public.vendas vv0 on vv0.id = vp.venda_id
     where coalesce((v_fm ->> 'ligado')::boolean, true)
       and vp.motivo = 'viabilidade_confirmar' and vp.encerrada_em is null
       and vv0.status <> 'saida'
$ins$ || E'\\2');
  d := regexp_replace(d, p3, E'where (p.fonte = ''estrela'' /* 0464 */ or p.risco or not ((p.tipo <> ''responder''');
  execute d;
end $mig$;

-- os botões das duas linhas novas
do $mig$
declare
  d text := pg_get_functiondef('public._live2_acoes(text,text,text,uuid,uuid,text,text,text,jsonb)'::regprocedure);
  p text := E'(\\n)(\\s*-- 0459: lead quente parado)';
begin
  if position('0464' in d) > 0 then
    raise notice '0464: _live2_acoes já tem os botões da estrela e do formulário';
    return;
  end if;
  if regexp_count(d, p) <> 1 then
    raise exception '0464: não achei o ponto de encaixe em _live2_acoes';
  end if;
  d := regexp_replace(d, p, E'\\1' ||
$ins$  -- 0464: estrela — abrir a ficha ou tirar a estrela
  if p_fonte = 'estrela' then
    a := a || jsonb_build_object('a', 'abrir', 'rotulo', 'Abrir ficha', 'principal', true)
           || jsonb_build_object('a', 'rpc', 'fn', 'lead_estrela', 'rotulo', 'Tirar a estrela', 'leve', true,
                'confirma', 'Tirar a estrela deste lead? Ele volta a seguir as regras normais da Live 2.0.',
                'args', jsonb_build_object('p_conversa', conv, 'p_venda', vend, 'p_ligar', false));
    return a;
  end if;
  -- 0464: formulário de viabilidade — ver a resposta da Nio, abrir a ficha (onde se registra "A Nio liberou") ou dar baixa
  if p_fonte = 'form' then
    if coalesce(p_extra ->> 'url', '') <> '' then
      a := a || jsonb_build_object('a', 'link', 'rotulo', 'Ver a resposta da Nio', 'url', p_extra ->> 'url', 'principal', true);
    end if;
    a := a || jsonb_build_object('a', 'abrir', 'rotulo', 'Abrir ficha', 'principal', coalesce(p_extra ->> 'url', '') = '', 'etapa', 'viab')
           || jsonb_build_object('a', 'rpc', 'fn', 'live2_baixa', 'rotulo', 'Já conferi ✓', 'leve', true,
                'args', jsonb_build_object('p_k', coalesce(p_venda::text, 'c:' || p_conversa::text), 'p_como', 'cobrei',
                                           'p_horas', coalesce((p_extra ->> 'baixa_h')::int, 4)));
    return a;
  end if;
$ins$ || E'\\2');
  execute d;
end $mig$;

commit;
