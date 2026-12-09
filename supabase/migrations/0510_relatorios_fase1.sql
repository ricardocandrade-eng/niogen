-- 0510 — Tela Relatórios, fase 1 (Ricardo, 01/12/2026: "uma tela única, com diversos tipos de filtros, de forma bem dinâmica, em que eu
-- consiga gerar qualquer tipo de relatório"; 08/12/2026: "Precisamos sim de uma tela de relatório, simples, que funciona com todos os
-- filtros possíveis" · decisões de 08/12: fase 1 inteira do plano · base refeita a cada 15 min · admin e backoffice).
-- Plano: docs/PLANO_tela_relatorios_011226_1013.md (pasta de governança).
--
-- O que entra:
--   A. Bases planas rel_leads (1 linha = 1 lead) e rel_vendas (1 linha = 1 venda ativada no portal), refeitas por relatorio_refazer()
--      a cada 15 min (pg_cron "relatorio_refazer") e pelo botão "Atualizar agora" (relatorio_atualizar, só admin). A tela NUNCA lê view
--      de tela (regra 19): lê só estas duas tabelas, de centenas de linhas. Sem nome, telefone, CPF, e-mail nem endereço — só o código
--      do lead (L-123), cidade e UF.
--   B. Catálogo config_relatorio_campos: a lista branca de datas, dimensões (que também são filtros) e medidas. A tela só oferece e o
--      banco só aceita o que está aqui. Campo novo = 1 linha, sem deploy.
--   C. relatorio_consultar(jsonb): monta a consulta SÓ com expressões do catálogo; os valores dos filtros entram como parâmetro.
--      Até 2 "agrupar por" + 1 "abrir em colunas" + 4 medidas; teto de 2.000 linhas. Cada uso fica em relatorio_uso.
--      relatorio_lista(jsonb): os códigos dos leads por trás de uma célula (só admin, sem dado pessoal).
--   D. relatorios_salvos: nome + montagem + dono + "fixado para todos"; 7 relatórios prontos.
--   E. Conferência diária: "Relatórios: base em dia" e "Relatórios × vendas instaladas".
--
-- Regra 20: (1)(2)(3) não se aplicam — só leitura, não cria situação, evento nem botão que muda lead; (4) nenhuma fonte nova: tudo é
-- cópia do que já está no NIOGEN (v_leads, vendas, conversa, anúncio), com a hora da cópia na tela; (5) dois itens novos na
-- conferencia_itens. Regra 15: parceiro_id em toda tabela nova; campos e relatórios prontos são linhas de tabela.
-- Regra 19: a tela faz 1 chamada para abrir e 1 por consulta, em tabela plana. Live: não é tocada. Cenário X232.
begin;

-- ───────────── A. as bases ─────────────
create table if not exists public.rel_leads (
  parceiro_id       text not null default 'dharma',
  lead_id           text primary key,
  lead_numero       bigint,
  conversa_id       uuid,
  venda_id          uuid,
  tem_venda         boolean not null default false,
  chegou_dia        date,
  chegou_hora       int,
  chegou_dow        int,
  origem            text,
  campanha_id       text,
  campanha          text,
  campanha_dono     text,
  agencia           text,
  conjunto          text,
  anuncio           text,
  uf                text,
  cidade            text,
  cluster           text,
  etapa_ordem       int,
  etapa_nome        text,
  situacao          text,
  destino           text,
  saida_motivo      text,
  saida_nome        text,
  saida_dia         date,
  dono              text,
  plano             text,
  forma_pagamento   text,
  segmento          text,
  viabilidade       text,
  credito           text,
  com_cep           boolean not null default false,
  viavel            boolean not null default false,
  credito_aprovado  boolean not null default false,
  com_pedido        boolean not null default false,
  com_os            boolean not null default false,
  instalada         boolean not null default false,
  vendido_dia       date,
  os_dia            date,
  instalado_dia     date,
  comissao_prevista numeric
);
comment on table public.rel_leads is '0510: base plana da tela Relatórios — 1 linha por lead (testes fora), refeita a cada 15 min por relatorio_refazer(). Sem dado pessoal.';
create index if not exists rel_leads_chegou on public.rel_leads (chegou_dia);

create table if not exists public.rel_vendas (
  parceiro_id       text not null default 'dharma',
  venda_id          uuid primary key,
  lead_numero       bigint,
  origem            text,
  campanha          text,
  campanha_dono     text,
  agencia           text,
  uf                text,
  cidade            text,
  cluster           text,
  plano             text,
  valor_mensal      numeric,
  forma_pagamento   text,
  segmento          text,
  situacao          text,
  destino           text,
  saida_nome        text,
  vendedor          text,
  canal_parceiro    boolean not null default false,
  biometria         text,
  com_os            boolean not null default false,
  instalada         boolean not null default false,
  cancelada         boolean not null default false,
  vendido_dia       date,
  os_dia            date,
  agendada_dia      date,
  instalado_dia     date,
  dias_instalar     int,
  comissao_prevista numeric
);
comment on table public.rel_vendas is '0510: base plana da tela Relatórios — 1 linha por venda ativada no portal da Nio (vendido_em, regra 23), refeita a cada 15 min. Sem dado pessoal.';
create index if not exists rel_vendas_vendido on public.rel_vendas (vendido_dia);

create table if not exists public.rel_estado (
  parceiro_id   text primary key default 'dharma',
  atualizado_em timestamptz,
  ms            int,
  leads         int,
  vendas        int
);
comment on table public.rel_estado is '0510: quando as bases da tela Relatórios foram refeitas pela última vez.';

create table if not exists public.config_relatorio_campos (
  assunto    text not null check (assunto in ('leads', 'vendas')),
  codigo     text not null check (codigo ~ '^[a-z0-9_]+$'),
  rotulo     text not null,
  papel      text not null check (papel in ('data', 'dimensao', 'medida')),
  expressao  text not null,
  condicao   text,
  formato    text not null default 'n' check (formato in ('n', 'pct', 'brl', 'dias', 'txt')),
  ordem      int not null default 100,
  ativo      boolean not null default true,
  ajuda      text,
  primary key (assunto, codigo)
);
comment on table public.config_relatorio_campos is '0510: catálogo da tela Relatórios — a lista branca de datas, dimensões (que também são filtros) e medidas. expressao usa o apelido t da base; {data} = a data escolhida na tela. condicao (medidas de contagem) = o filtro da linha, usado no "quem são".';

create table if not exists public.relatorios_salvos (
  id          bigserial primary key,
  parceiro_id text not null default 'dharma',
  nome        text not null check (btrim(nome) <> ''),
  montagem    jsonb not null,
  dono        uuid,
  fixado      boolean not null default false,
  pronto      boolean not null default false,
  ordem       int not null default 100,
  criado_em   timestamptz not null default now(),
  alterado_em timestamptz
);
comment on table public.relatorios_salvos is '0510: relatórios guardados da tela Relatórios. pronto = veio com o sistema; fixado = aparece para todos; os demais só para o dono.';
create unique index if not exists relatorios_salvos_pronto_uq on public.relatorios_salvos (parceiro_id, nome) where pronto;

create table if not exists public.relatorio_uso (
  id          bigserial primary key,
  parceiro_id text not null default 'dharma',
  usuario_id  uuid,
  quando      timestamptz not null default now(),
  tipo        text not null,
  montagem    jsonb,
  linhas      int,
  ms          int
);
comment on table public.relatorio_uso is '0510: cada consulta e cada "quem são" da tela Relatórios (quem, o quê, quanto demorou).';
create index if not exists relatorio_uso_quando on public.relatorio_uso (quando);

-- Ninguém lê estas tabelas direto: só as funções abaixo (com porta de perfil). RLS ligado e sem policy.
do $$
declare t text;
begin
  foreach t in array array['rel_leads', 'rel_vendas', 'rel_estado', 'config_relatorio_campos', 'relatorios_salvos', 'relatorio_uso'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;
revoke all on sequence public.relatorios_salvos_id_seq, public.relatorio_uso_id_seq from public, anon, authenticated;

-- ───────────── a rotina que refaz as bases ─────────────
create or replace function public.relatorio_refazer()
returns jsonb language plpgsql security definer set search_path = public as $$
declare t0 timestamptz := clock_timestamp(); nl int; nv int; v_ms int;
begin
  perform pg_advisory_xact_lock(hashtext('relatorio_refazer'));
  delete from public.rel_leads;
  insert into public.rel_leads (lead_id, lead_numero, conversa_id, venda_id, tem_venda, chegou_dia, chegou_hora, chegou_dow, origem,
      campanha_id, campanha, campanha_dono, agencia, conjunto, anuncio, uf, cidade, cluster, etapa_ordem, etapa_nome, situacao, destino,
      saida_motivo, saida_nome, saida_dia, dono, plano, forma_pagamento, segmento, viabilidade, credito, com_cep, viavel,
      credito_aprovado, com_pedido, com_os, instalada, vendido_dia, os_dia, instalado_dia, comissao_prevista)
  select x.lead_id, coalesce(c.lead_numero, v.lead_numero), x.conversa_id, x.venda_id, x.venda_id is not null,
         (x.criado_em at time zone 'America/Sao_Paulo')::date,
         extract(hour from x.criado_em at time zone 'America/Sao_Paulo')::int,
         extract(isodow from x.criado_em at time zone 'America/Sao_Paulo')::int,
         coalesce(nullif(btrim(x.origem), ''), 'desconhecida'),
         a.campanha_id, a.campanha_nome, d.dono, ag.nome, a.adset_nome, a.ad_nome,
         upper(nullif(btrim(coalesce(v.uf, c.uf)), '')), nullif(btrim(x.cidade), ''), c.cluster,
         x.etapa_ordem, x.etapa_nome, x.status_nome, x.destino,
         case when x.destino = 'saida' then x.saida_motivo end, case when x.destino = 'saida' then x.saida_nome end,
         case when x.destino = 'saida' then (c.saida_em at time zone 'America/Sao_Paulo')::date end,
         x.dono, x.plano, coalesce(v.forma_pagamento, c.forma_pagamento), coalesce(v.segmento, c.segmento),
         coalesce(v.nio_viab_resultado, c.nio_viab_resultado), coalesce(v.credito_resultado, c.credito_resultado),
         nullif(btrim(coalesce(v.cep, c.cep)), '') is not null,
         coalesce(v.nio_viab_resultado, c.nio_viab_resultado) = 'viavel' is true,
         coalesce(v.credito_resultado, c.credito_resultado) in ('aprovado', 'so_cartao', 'aprovado_todas', 'aprovado_cartao', 'aprovado_parcial') is true,
         v.vendido_em is not null, coalesce(v.nio_os, '') <> '', v.instalado_em is not null,
         (v.vendido_em at time zone 'America/Sao_Paulo')::date, (v.nio_os_em at time zone 'America/Sao_Paulo')::date,
         (v.instalado_em at time zone 'America/Sao_Paulo')::date, v.comissao_prevista
    from (select * from public.v_leads offset 0) x
    left join public.mari_conversas c on c.id = x.conversa_id
    left join public.vendas v on v.id = x.venda_id
    left join lateral (
      select ca.campanha_id, ca.campanha_nome, ca.adset_nome, ca.ad_nome from public.v_mari_conversa_anuncio ca
       where ca.conversa_id = x.conversa_id and ca.ad_id is not null
       order by ca.referral_em desc nulls last limit 1
    ) a on true
    left join public.meta_ads_campanhas_dono d on d.campanha_id = a.campanha_id
    left join public.agencias ag on ag.id = d.agencia_id
   where coalesce(x.destino, '') <> 'teste_duplicada';
  get diagnostics nl = row_count;

  delete from public.rel_vendas;
  insert into public.rel_vendas (venda_id, lead_numero, origem, campanha, campanha_dono, agencia, uf, cidade, cluster, plano, valor_mensal,
      forma_pagamento, segmento, situacao, destino, saida_nome, vendedor, canal_parceiro, biometria, com_os, instalada, cancelada,
      vendido_dia, os_dia, agendada_dia, instalado_dia, dias_instalar, comissao_prevista)
  select v.id, l.lead_numero, l.origem, l.campanha, l.campanha_dono, l.agencia, l.uf, l.cidade, l.cluster, l.plano, v.valor_mensal,
         l.forma_pagamento, l.segmento, l.situacao, l.destino, l.saida_nome, u.nome, v.parceiro_id is not null, v.biometria_status,
         l.com_os, l.instalada, (v.cancelada_apos_instalar_em is not null or l.destino = 'saida'),
         l.vendido_dia, l.os_dia, (v.instalacao_agendada_para at time zone 'America/Sao_Paulo')::date, l.instalado_dia,
         l.instalado_dia - l.vendido_dia, v.comissao_prevista
    from public.rel_leads l
    join public.vendas v on v.id = l.venda_id
    left join public.usuarios u on u.id = v.vendedor_id
   where v.vendido_em is not null or v.instalado_em is not null;
  get diagnostics nv = row_count;

  v_ms := (extract(epoch from clock_timestamp() - t0) * 1000)::int;
  insert into public.rel_estado (parceiro_id, atualizado_em, ms, leads, vendas) values ('dharma', now(), v_ms, nl, nv)
  on conflict (parceiro_id) do update set atualizado_em = excluded.atualizado_em, ms = excluded.ms, leads = excluded.leads, vendas = excluded.vendas;
  delete from public.relatorio_uso where quando < now() - interval '180 days';
  return jsonb_build_object('leads', nl, 'vendas', nv, 'ms', v_ms);
end $$;
revoke all on function public.relatorio_refazer() from public, anon, authenticated;
grant execute on function public.relatorio_refazer() to service_role;
comment on function public.relatorio_refazer() is '0510: refaz rel_leads e rel_vendas (tela Relatórios). pg_cron "relatorio_refazer", 15 min. Só o banco e o admin (relatorio_atualizar) chamam.';

create or replace function public.relatorio_atualizar()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'Só o admin atualiza a base dos relatórios.' using errcode = '42501';
  end if;
  return public.relatorio_refazer();
end $$;
revoke all on function public.relatorio_atualizar() from public, anon;
grant execute on function public.relatorio_atualizar() to authenticated;

-- ───────────── B. o catálogo ─────────────
insert into public.config_relatorio_campos (assunto, codigo, rotulo, papel, expressao, condicao, formato, ordem, ajuda) values
  -- LEADS · datas
  ('leads', 'chegada',    'Chegada do lead',          'data', 't.chegou_dia',    null, 'txt', 10, 'O dia em que o lead chegou'),
  ('leads', 'venda',      'Venda (ativada no portal)', 'data', 't.vendido_dia',   null, 'txt', 20, 'O dia em que a venda foi ativada no portal da Nio'),
  ('leads', 'os',         'OS gravada',               'data', 't.os_dia',        null, 'txt', 30, null),
  ('leads', 'instalacao', 'Instalação',               'data', 't.instalado_dia', null, 'txt', 40, null),
  ('leads', 'saida',      'Saída',                    'data', 't.saida_dia',     null, 'txt', 50, 'O dia em que o lead saiu'),
  -- LEADS · dimensões (e filtros)
  ('leads', 'mes',            'Mês',                   'dimensao', 'to_char({data}, ''YYYY-MM'')', null, 'txt', 10, 'Pela data escolhida'),
  ('leads', 'semana',         'Semana (segunda)',      'dimensao', 'to_char(date_trunc(''week'', {data}), ''YYYY-MM-DD'')', null, 'txt', 11, 'Pela data escolhida'),
  ('leads', 'dia',            'Dia',                   'dimensao', 'to_char({data}, ''YYYY-MM-DD'')', null, 'txt', 12, 'Pela data escolhida'),
  ('leads', 'origem',         'Origem',                'dimensao', 't.origem', null, 'txt', 20, null),
  ('leads', 'campanha_dono',  'Campanha de quem',      'dimensao', 'case t.campanha_dono when ''dharma'' then ''Dharma'' when ''agencia'' then ''Agência'' end', null, 'txt', 21, 'Só leads de anúncio da Meta com campanha identificada'),
  ('leads', 'agencia',        'Agência',               'dimensao', 't.agencia', null, 'txt', 22, null),
  ('leads', 'campanha',       'Campanha',              'dimensao', 't.campanha', null, 'txt', 23, null),
  ('leads', 'conjunto',       'Conjunto de anúncios',  'dimensao', 't.conjunto', null, 'txt', 24, null),
  ('leads', 'anuncio',        'Anúncio',               'dimensao', 't.anuncio', null, 'txt', 25, null),
  ('leads', 'uf',             'UF',                    'dimensao', 't.uf', null, 'txt', 30, null),
  ('leads', 'cidade',         'Cidade',                'dimensao', 't.cidade', null, 'txt', 31, null),
  ('leads', 'cluster',        'Cluster (Regular/BTU)', 'dimensao', 't.cluster', null, 'txt', 32, null),
  ('leads', 'destino',        'Destino',               'dimensao', 'case t.destino when ''saida'' then ''Saída'' when ''instalada'' then ''Instalada'' when ''em_andamento'' then ''Em andamento'' else t.destino end', null, 'txt', 40, null),
  ('leads', 'etapa',          'Etapa',                 'dimensao', 'lpad(t.etapa_ordem::text, 2, ''0'') || '' · '' || t.etapa_nome', null, 'txt', 41, 'A etapa em que o lead está ou parou'),
  ('leads', 'situacao',       'Situação',              'dimensao', 't.situacao', null, 'txt', 42, null),
  ('leads', 'saida_motivo',   'Motivo de saída',       'dimensao', 't.saida_nome', null, 'txt', 43, null),
  ('leads', 'dono',           'Dono do lead',          'dimensao', 't.dono', null, 'txt', 50, null),
  ('leads', 'plano',          'Plano',                 'dimensao', 't.plano', null, 'txt', 60, null),
  ('leads', 'forma_pagamento','Forma de pagamento',    'dimensao', 't.forma_pagamento', null, 'txt', 61, null),
  ('leads', 'segmento',       'Segmento',              'dimensao', 't.segmento', null, 'txt', 62, null),
  ('leads', 'viabilidade',    'Viabilidade (portal)',  'dimensao', 't.viabilidade', null, 'txt', 70, null),
  ('leads', 'credito',        'Crédito (resultado)',   'dimensao', 't.credito', null, 'txt', 71, null),
  ('leads', 'tem_venda',      'Tem venda aberta',      'dimensao', 'case when t.tem_venda then ''Sim'' else ''Não'' end', null, 'txt', 72, null),
  ('leads', 'hora',           'Hora da chegada',       'dimensao', 'lpad(t.chegou_hora::text, 2, ''0'') || ''h''', null, 'txt', 80, null),
  ('leads', 'dia_semana',     'Dia da semana da chegada', 'dimensao', 't.chegou_dow::text || '' · '' || (array[''segunda'',''terça'',''quarta'',''quinta'',''sexta'',''sábado'',''domingo''])[t.chegou_dow]', null, 'txt', 81, null),
  -- LEADS · medidas
  ('leads', 'leads',           'Leads',                    'medida', 'count(*)', 'true', 'n', 10, null),
  ('leads', 'com_cep',         'Com CEP',                  'medida', 'count(*) filter (where t.com_cep)', 't.com_cep', 'n', 20, null),
  ('leads', 'viaveis',         'Viáveis',                  'medida', 'count(*) filter (where t.viavel)', 't.viavel', 'n', 21, null),
  ('leads', 'credito_ok',      'Crédito aprovado',         'medida', 'count(*) filter (where t.credito_aprovado)', 't.credito_aprovado', 'n', 22, 'Aprovado em qualquer forma, inclusive só cartão'),
  ('leads', 'pedidos',         'Vendas (ativadas)',        'medida', 'count(*) filter (where t.com_pedido)', 't.com_pedido', 'n', 23, 'Ativadas no portal da Nio'),
  ('leads', 'com_os',          'Com OS',                   'medida', 'count(*) filter (where t.com_os)', 't.com_os', 'n', 24, null),
  ('leads', 'instaladas',      'Instaladas',               'medida', 'count(*) filter (where t.instalada)', 't.instalada', 'n', 25, null),
  ('leads', 'em_andamento',    'Em andamento',             'medida', 'count(*) filter (where t.destino = ''em_andamento'')', 't.destino = ''em_andamento''', 'n', 30, null),
  ('leads', 'saidas',          'Saídas',                   'medida', 'count(*) filter (where t.destino = ''saida'')', 't.destino = ''saida''', 'n', 31, null),
  ('leads', 'sem_viabilidade', 'Sem viabilidade',          'medida', 'count(*) filter (where t.saida_motivo = ''fachada_nao_atendida'')', 't.saida_motivo = ''fachada_nao_atendida''', 'n', 40, 'Saída: endereço sem cobertura'),
  ('leads', 'fora_area',       'Cidade fora da área',      'medida', 'count(*) filter (where t.saida_motivo = ''cidade_nao_atendida'')', 't.saida_motivo = ''cidade_nao_atendida''', 'n', 41, null),
  ('leads', 'ja_cliente',      'Já é cliente Nio',         'medida', 'count(*) filter (where t.saida_motivo = ''ja_cliente_nio'')', 't.saida_motivo = ''ja_cliente_nio''', 'n', 42, null),
  ('leads', 'pedido_cpf',      'Pedido em aberto no CPF',  'medida', 'count(*) filter (where t.saida_motivo = ''pedido_nio_cpf'')', 't.saida_motivo = ''pedido_nio_cpf''', 'n', 43, null),
  ('leads', 'pedido_endereco', 'Pedido em aberto no endereço', 'medida', 'count(*) filter (where t.saida_motivo = ''pedido_nio_endereco'')', 't.saida_motivo = ''pedido_nio_endereco''', 'n', 44, null),
  ('leads', 'credito_negado',  'Crédito negado',           'medida', 'count(*) filter (where t.saida_motivo = ''credito_negado'')', 't.saida_motivo = ''credito_negado''', 'n', 45, 'Saída por crédito, qualquer motivo'),
  ('leads', 'sem_resposta',    'Parou de responder',       'medida', 'count(*) filter (where t.saida_motivo = ''sem_resposta'')', 't.saida_motivo = ''sem_resposta''', 'n', 46, null),
  ('leads', 'recusou',         'Recusou',                  'medida', 'count(*) filter (where t.saida_motivo = ''recusou'')', 't.saida_motivo = ''recusou''', 'n', 47, null),
  ('leads', 'pct_os',          '% com OS',                 'medida', 'round(100.0 * count(*) filter (where t.com_os) / nullif(count(*), 0), 1)', 't.com_os', 'pct', 60, 'Leads com OS ÷ leads'),
  ('leads', 'pct_instaladas',  '% instaladas',             'medida', 'round(100.0 * count(*) filter (where t.instalada) / nullif(count(*), 0), 1)', 't.instalada', 'pct', 61, 'Instaladas ÷ leads'),
  ('leads', 'comissao',        'Comissão prevista das instaladas', 'medida', 'coalesce(sum(t.comissao_prevista) filter (where t.instalada), 0)', 't.instalada', 'brl', 70, 'Dinheiro no bolso: só venda instalada'),
  -- VENDAS · datas
  ('vendas', 'venda',      'Venda (ativada no portal)', 'data', 't.vendido_dia',   null, 'txt', 10, null),
  ('vendas', 'os',         'OS gravada',                'data', 't.os_dia',        null, 'txt', 20, null),
  ('vendas', 'agendada',   'Instalação agendada',       'data', 't.agendada_dia',  null, 'txt', 30, null),
  ('vendas', 'instalacao', 'Instalação',                'data', 't.instalado_dia', null, 'txt', 40, null),
  -- VENDAS · dimensões
  ('vendas', 'mes',            'Mês',                  'dimensao', 'to_char({data}, ''YYYY-MM'')', null, 'txt', 10, 'Pela data escolhida'),
  ('vendas', 'semana',         'Semana (segunda)',     'dimensao', 'to_char(date_trunc(''week'', {data}), ''YYYY-MM-DD'')', null, 'txt', 11, 'Pela data escolhida'),
  ('vendas', 'dia',            'Dia',                  'dimensao', 'to_char({data}, ''YYYY-MM-DD'')', null, 'txt', 12, 'Pela data escolhida'),
  ('vendas', 'origem',         'Origem',               'dimensao', 't.origem', null, 'txt', 20, null),
  ('vendas', 'campanha_dono',  'Campanha de quem',     'dimensao', 'case t.campanha_dono when ''dharma'' then ''Dharma'' when ''agencia'' then ''Agência'' end', null, 'txt', 21, null),
  ('vendas', 'agencia',        'Agência',              'dimensao', 't.agencia', null, 'txt', 22, null),
  ('vendas', 'campanha',       'Campanha',             'dimensao', 't.campanha', null, 'txt', 23, null),
  ('vendas', 'uf',             'UF',                   'dimensao', 't.uf', null, 'txt', 30, null),
  ('vendas', 'cidade',         'Cidade',               'dimensao', 't.cidade', null, 'txt', 31, null),
  ('vendas', 'cluster',        'Cluster (Regular/BTU)', 'dimensao', 't.cluster', null, 'txt', 32, null),
  ('vendas', 'situacao',       'Situação',             'dimensao', 't.situacao', null, 'txt', 40, null),
  ('vendas', 'destino',        'Destino',              'dimensao', 'case t.destino when ''saida'' then ''Saída'' when ''instalada'' then ''Instalada'' when ''em_andamento'' then ''Em andamento'' else t.destino end', null, 'txt', 41, null),
  ('vendas', 'saida_motivo',   'Motivo de saída',      'dimensao', 't.saida_nome', null, 'txt', 42, null),
  ('vendas', 'vendedor',       'Vendedor',             'dimensao', 't.vendedor', null, 'txt', 50, null),
  ('vendas', 'canal_parceiro', 'Veio de parceiro',     'dimensao', 'case when t.canal_parceiro then ''Sim'' else ''Não'' end', null, 'txt', 51, null),
  ('vendas', 'plano',          'Plano',                'dimensao', 't.plano', null, 'txt', 60, null),
  ('vendas', 'forma_pagamento','Forma de pagamento',   'dimensao', 't.forma_pagamento', null, 'txt', 61, null),
  ('vendas', 'segmento',       'Segmento',             'dimensao', 't.segmento', null, 'txt', 62, null),
  ('vendas', 'biometria',      'Biometria',            'dimensao', 't.biometria', null, 'txt', 63, null),
  -- VENDAS · medidas
  ('vendas', 'vendas',         'Vendas',                    'medida', 'count(*)', 'true', 'n', 10, 'Ativadas no portal da Nio'),
  ('vendas', 'com_os',         'Com OS',                    'medida', 'count(*) filter (where t.com_os)', 't.com_os', 'n', 20, null),
  ('vendas', 'instaladas',     'Instaladas',                'medida', 'count(*) filter (where t.instalada)', 't.instalada', 'n', 21, null),
  ('vendas', 'aguardando',     'Aguardando instalação',     'medida', 'count(*) filter (where not t.instalada and not t.cancelada)', 'not t.instalada and not t.cancelada', 'n', 22, null),
  ('vendas', 'canceladas',     'Canceladas ou em Saída',    'medida', 'count(*) filter (where t.cancelada)', 't.cancelada', 'n', 23, null),
  ('vendas', 'pct_instaladas', '% instaladas',              'medida', 'round(100.0 * count(*) filter (where t.instalada) / nullif(count(*), 0), 1)', 't.instalada', 'pct', 30, 'Instaladas ÷ vendas'),
  ('vendas', 'dias_instalar',  'Dias da venda à instalação (média)', 'medida', 'round(avg(t.dias_instalar) filter (where t.instalada), 1)', 't.instalada', 'dias', 31, null),
  ('vendas', 'mensalidade',    'Mensalidade média',         'medida', 'round(avg(t.valor_mensal), 2)', 'true', 'brl', 40, null),
  ('vendas', 'comissao',       'Comissão prevista das instaladas', 'medida', 'coalesce(sum(t.comissao_prevista) filter (where t.instalada), 0)', 't.instalada', 'brl', 50, 'Dinheiro no bolso: só venda instalada'),
  ('vendas', 'comissao_todas', 'Comissão prevista de todas','medida', 'coalesce(sum(t.comissao_prevista) filter (where not t.cancelada), 0)', 'not t.cancelada', 'brl', 51, 'Inclui as que ainda não instalaram; não é receita')
on conflict (assunto, codigo) do nothing;

-- ───────────── C. a consulta ─────────────
-- Monta, só com expressões do catálogo, as partes da consulta. Código fora do catálogo é recusado; valor de filtro nunca vira SQL
-- (entra por $1). Devolve: tab · dims[] · meds[] · conds[] · filtro (o WHERE, que usa $1 = a montagem, $2 = de, $3 = até).
create or replace function public._relatorio_montar(p jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_ass text := coalesce(nullif(p ->> 'assunto', ''), 'leads');
  v_tab text; v_data text; v_expr text; v_cond text; v_cod text; k text;
  dims text[] := '{}'; meds text[] := '{}'; conds text[] := '{}'; filtro text := '';
  cods text[];
begin
  v_tab := case v_ass when 'leads' then 'rel_leads' when 'vendas' then 'rel_vendas' end;
  if v_tab is null then raise exception 'Assunto desconhecido: %', v_ass using errcode = '22023'; end if;

  select c.expressao into v_data from public.config_relatorio_campos c
   where c.assunto = v_ass and c.papel = 'data' and c.ativo and c.codigo = p ->> 'data';
  if v_data is null then
    select c.expressao into v_data from public.config_relatorio_campos c
     where c.assunto = v_ass and c.papel = 'data' and c.ativo order by c.ordem limit 1;
  end if;

  select coalesce(array_agg(x), '{}') into cods from (
    select x from jsonb_array_elements_text(case when jsonb_typeof(p -> 'linhas') = 'array' then p -> 'linhas' else '[]'::jsonb end) with ordinality a(x, o)
     where nullif(x, '') is not null order by o limit 2) z;
  if nullif(p ->> 'coluna', '') is not null then cods := cods || (p ->> 'coluna'); end if;
  foreach v_cod in array cods loop
    select c.expressao into v_expr from public.config_relatorio_campos c
     where c.assunto = v_ass and c.papel = 'dimensao' and c.ativo and c.codigo = v_cod;
    if not found then raise exception 'Campo desconhecido: %', v_cod using errcode = '22023'; end if;
    dims := dims || format('coalesce((%s)::text, '''')', replace(v_expr, '{data}', v_data));
  end loop;

  select coalesce(array_agg(x), '{}') into cods from (
    select x from jsonb_array_elements_text(case when jsonb_typeof(p -> 'medidas') = 'array' then p -> 'medidas' else '[]'::jsonb end) with ordinality a(x, o)
     where nullif(x, '') is not null order by o limit 4) z;
  foreach v_cod in array cods loop
    select c.expressao, c.condicao into v_expr, v_cond from public.config_relatorio_campos c
     where c.assunto = v_ass and c.papel = 'medida' and c.ativo and c.codigo = v_cod;
    if not found then raise exception 'Medida desconhecida: %', v_cod using errcode = '22023'; end if;
    meds := meds || v_expr;
    conds := conds || coalesce(v_cond, 'true');
  end loop;
  if cardinality(meds) = 0 then raise exception 'Escolha ao menos uma medida.' using errcode = '22023'; end if;

  if nullif(p ->> 'de', '') is not null then filtro := filtro || format(' and (%s) >= $2', v_data); end if;
  if nullif(p ->> 'ate', '') is not null then filtro := filtro || format(' and (%s) <= $3', v_data); end if;
  if jsonb_typeof(p -> 'filtros') = 'object' then
    for k in select jsonb_object_keys(p -> 'filtros') loop
      if jsonb_typeof(p -> 'filtros' -> k) <> 'array' or jsonb_array_length(p -> 'filtros' -> k) = 0 then continue; end if;
      select c.expressao into v_expr from public.config_relatorio_campos c
       where c.assunto = v_ass and c.papel = 'dimensao' and c.ativo and c.codigo = k;
      if not found then raise exception 'Filtro desconhecido: %', k using errcode = '22023'; end if;
      filtro := filtro || format(' and coalesce((%s)::text, '''') = any (array(select jsonb_array_elements_text($1 -> ''filtros'' -> %L)))',
                                 replace(v_expr, '{data}', v_data), k);
    end loop;
  end if;
  return jsonb_build_object('tab', v_tab, 'dims', to_jsonb(dims), 'meds', to_jsonb(meds), 'conds', to_jsonb(conds), 'filtro', filtro);
end $$;
revoke all on function public._relatorio_montar(jsonb) from public, anon, authenticated;

create or replace function public.relatorio_consultar(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  t0 timestamptz := clock_timestamp();
  m jsonb; q text; sel text := ''; grp text := ''; ms_ text := '';
  i int; nd int; nm int; v_de date; v_ate date; linhas jsonb; total jsonb; n int; v_ms int;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then return null; end if;
  m := public._relatorio_montar(p);
  nd := jsonb_array_length(m -> 'dims'); nm := jsonb_array_length(m -> 'meds');
  v_de := nullif(p ->> 'de', '')::date; v_ate := nullif(p ->> 'ate', '')::date;
  for i in 1..nd loop
    sel := sel || format('%s as d%s, ', m -> 'dims' ->> (i - 1), i);
    grp := grp || case when i > 1 then ', ' else '' end || i::text;
  end loop;
  for i in 1..nm loop
    ms_ := ms_ || case when i > 1 then ', ' else '' end || format('(%s) as m%s', m -> 'meds' ->> (i - 1), i);
  end loop;
  q := format('select coalesce(jsonb_agg(to_jsonb(y)), ''[]''::jsonb) from (select %s%s from public.%I t where t.parceiro_id = ''dharma''%s%s%s limit 2001) y',
              sel, ms_, m ->> 'tab', m ->> 'filtro',
              case when nd > 0 then ' group by ' || grp else '' end,
              case when nd > 0 then ' order by ' || grp else '' end);
  execute q into linhas using p, v_de, v_ate;
  q := format('select to_jsonb(y) from (select %s from public.%I t where t.parceiro_id = ''dharma''%s) y', ms_, m ->> 'tab', m ->> 'filtro');
  execute q into total using p, v_de, v_ate;
  n := jsonb_array_length(linhas);
  if n > 2000 then linhas := linhas - 2000; end if;
  v_ms := (extract(epoch from clock_timestamp() - t0) * 1000)::int;
  insert into public.relatorio_uso (usuario_id, tipo, montagem, linhas, ms) values (auth.uid(), 'consulta', p, least(n, 2000), v_ms);
  return jsonb_build_object('linhas', linhas, 'total', total, 'cortado', n > 2000, 'ms', v_ms,
                            'atualizado_em', (select e.atualizado_em from public.rel_estado e where e.parceiro_id = 'dharma'));
end $$;
revoke all on function public.relatorio_consultar(jsonb) from public, anon;
grant execute on function public.relatorio_consultar(jsonb) to authenticated;
comment on function public.relatorio_consultar(jsonb) is '0510: a consulta da tela Relatórios. p = {assunto, data, de, ate, linhas[≤2], coluna, medidas[≤4], filtros{codigo:[valores]}} — só campos do catálogo. Admin e backoffice.';

-- "Quem são": os leads por trás de uma célula. p = a montagem + celula {d1, d2, d3} (os valores da linha/coluna clicada) + medida (o código).
create or replace function public.relatorio_lista(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  t0 timestamptz := clock_timestamp();
  m jsonb; q text; f text; i int; nd int; v_de date; v_ate date; r jsonb; v_cond text := 'true'; pm jsonb;
begin
  if coalesce(public.meu_perfil(), '') <> 'admin' then
    raise exception 'A lista lead a lead é só do admin.' using errcode = '42501';
  end if;
  pm := p || jsonb_build_object('medidas', jsonb_build_array(coalesce(nullif(p ->> 'medida', ''), p -> 'medidas' ->> 0)));
  m := public._relatorio_montar(pm);
  nd := jsonb_array_length(m -> 'dims');
  v_de := nullif(p ->> 'de', '')::date; v_ate := nullif(p ->> 'ate', '')::date;
  f := m ->> 'filtro';
  for i in 1..nd loop
    if p -> 'celula' ? ('d' || i) then
      f := f || format(' and %s = ($1 -> ''celula'' ->> %L)', m -> 'dims' ->> (i - 1), 'd' || i);
    end if;
  end loop;
  v_cond := m -> 'conds' ->> 0;
  q := format('select coalesce(jsonb_agg(to_jsonb(y)), ''[]''::jsonb) from (select t.lead_numero, t.venda_id, t.cidade, t.uf from public.%I t where t.parceiro_id = ''dharma''%s and (%s) order by t.lead_numero nulls last limit 500) y',
              m ->> 'tab', f, v_cond);
  execute q into r using p, v_de, v_ate;
  insert into public.relatorio_uso (usuario_id, tipo, montagem, linhas, ms)
  values (auth.uid(), 'lista', p, jsonb_array_length(r), (extract(epoch from clock_timestamp() - t0) * 1000)::int);
  return r;
end $$;
revoke all on function public.relatorio_lista(jsonb) from public, anon;
grant execute on function public.relatorio_lista(jsonb) to authenticated;
comment on function public.relatorio_lista(jsonb) is '0510: os leads (código, venda, cidade e UF — sem dado pessoal) por trás de uma célula do relatório. Só admin; até 500.';

-- Tudo o que a tela precisa para abrir, numa chamada: campos, valores dos filtros, relatórios guardados e a hora da base.
create or replace function public.relatorio_catalogo()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r record; vals jsonb := '{}'::jsonb; v jsonb; v_perfil text := coalesce(public.meu_perfil(), '');
begin
  if v_perfil not in ('admin', 'backoffice') then return null; end if;
  for r in select c.assunto, c.codigo, c.expressao from public.config_relatorio_campos c
            where c.papel = 'dimensao' and c.ativo and position('{data}' in c.expressao) = 0 loop
    execute format('select coalesce(jsonb_agg(z.v order by z.v), ''[]''::jsonb) from (select distinct coalesce((%s)::text, '''') as v from public.%I t limit 1000) z',
                   r.expressao, case r.assunto when 'leads' then 'rel_leads' else 'rel_vendas' end) into v;
    vals := jsonb_set(vals, array[r.assunto], coalesce(vals -> r.assunto, '{}'::jsonb) || jsonb_build_object(r.codigo, v));
  end loop;
  return jsonb_build_object(
    'perfil', v_perfil,
    'campos', (select coalesce(jsonb_agg(jsonb_build_object('assunto', c.assunto, 'codigo', c.codigo, 'rotulo', c.rotulo, 'papel', c.papel,
                        'formato', c.formato, 'ajuda', c.ajuda, 'tempo', position('{data}' in c.expressao) > 0) order by c.assunto, c.papel, c.ordem, c.rotulo), '[]'::jsonb)
                 from public.config_relatorio_campos c where c.ativo),
    'valores', vals,
    'salvos', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.nome, 'montagem', s.montagem, 'pronto', s.pronto, 'fixado', s.fixado,
                        'meu', s.dono = auth.uid()) order by s.pronto desc, s.ordem, s.nome), '[]'::jsonb)
                 from public.relatorios_salvos s where s.pronto or s.fixado or s.dono = auth.uid()),
    'estado', (select to_jsonb(e) from public.rel_estado e where e.parceiro_id = 'dharma'));
end $$;
revoke all on function public.relatorio_catalogo() from public, anon;
grant execute on function public.relatorio_catalogo() to authenticated;

-- ───────────── D. guardar e apagar ─────────────
create or replace function public.relatorio_salvar(p_nome text, p_montagem jsonb, p_fixado boolean default false, p_id bigint default null)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_perfil text := coalesce(public.meu_perfil(), ''); v_id bigint;
begin
  if v_perfil not in ('admin', 'backoffice') then raise exception 'Só admin ou backoffice.' using errcode = '42501'; end if;
  if nullif(btrim(p_nome), '') is null then raise exception 'Dê um nome ao relatório.' using errcode = '22023'; end if;
  perform public._relatorio_montar(p_montagem);   -- recusa montagem com campo fora do catálogo
  if p_id is not null then
    update public.relatorios_salvos s
       set nome = btrim(p_nome), montagem = p_montagem, fixado = (coalesce(p_fixado, false) and v_perfil = 'admin'), alterado_em = now()
     where s.id = p_id and not s.pronto and (s.dono = auth.uid() or v_perfil = 'admin')
    returning s.id into v_id;
    if v_id is null then raise exception 'Este relatório não é seu (ou é um dos prontos): salve com outro nome.' using errcode = '42501'; end if;
    return v_id;
  end if;
  insert into public.relatorios_salvos (nome, montagem, dono, fixado)
  values (btrim(p_nome), p_montagem, auth.uid(), coalesce(p_fixado, false) and v_perfil = 'admin')
  returning id into v_id;
  return v_id;
end $$;
revoke all on function public.relatorio_salvar(text, jsonb, boolean, bigint) from public, anon;
grant execute on function public.relatorio_salvar(text, jsonb, boolean, bigint) to authenticated;

create or replace function public.relatorio_apagar(p_id bigint)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_perfil text := coalesce(public.meu_perfil(), ''); n int;
begin
  if v_perfil not in ('admin', 'backoffice') then raise exception 'Só admin ou backoffice.' using errcode = '42501'; end if;
  delete from public.relatorios_salvos s where s.id = p_id and not s.pronto and (s.dono = auth.uid() or v_perfil = 'admin');
  get diagnostics n = row_count;
  if n = 0 then raise exception 'Este relatório não é seu (ou é um dos prontos).' using errcode = '42501'; end if;
  return true;
end $$;
revoke all on function public.relatorio_apagar(bigint) from public, anon;
grant execute on function public.relatorio_apagar(bigint) to authenticated;

-- os prontos
insert into public.relatorios_salvos (nome, montagem, pronto, ordem)
select x.nome, x.montagem::jsonb, true, x.ordem from (values
  (10, 'Funil por origem',
       '{"assunto":"leads","data":"chegada","periodo":"mes","linhas":["origem"],"medidas":["leads","com_cep","viaveis","com_os"],"filtros":{}}'),
  (20, 'Perdas por motivo e etapa',
       '{"assunto":"leads","data":"chegada","periodo":"mes","linhas":["saida_motivo"],"coluna":"etapa","medidas":["leads"],"filtros":{"destino":["Saída"]}}'),
  (30, 'Pedido em aberto, crédito e viabilidade por origem',
       '{"assunto":"leads","data":"chegada","periodo":"tudo","linhas":["origem","campanha_dono"],"medidas":["pedido_cpf","pedido_endereco","credito_negado","sem_viabilidade"],"filtros":{}}'),
  (40, 'Leads e instaladas por campanha',
       '{"assunto":"leads","data":"chegada","periodo":"tudo","linhas":["campanha_dono","campanha"],"medidas":["leads","com_os","instaladas","comissao"],"filtros":{"origem":["meta_ads"]}}'),
  (50, 'Chegada por dia da semana e hora',
       '{"assunto":"leads","data":"chegada","periodo":"30","linhas":["hora"],"coluna":"dia_semana","medidas":["leads"],"filtros":{}}'),
  (60, 'Vendas por UF e cidade',
       '{"assunto":"vendas","data":"venda","periodo":"tudo","linhas":["uf","cidade"],"medidas":["vendas","instaladas","pct_instaladas","comissao"],"filtros":{}}'),
  (70, 'Vendas por mês: prazo e comissão',
       '{"assunto":"vendas","data":"venda","periodo":"tudo","linhas":["mes"],"medidas":["vendas","instaladas","dias_instalar","comissao"],"filtros":{}}')
) as x(ordem, nome, montagem)
where not exists (select 1 from public.relatorios_salvos s where s.pronto and s.nome = x.nome);

-- ───────────── E. conferência diária ─────────────
do $$
declare d text := pg_get_functiondef('public.conferencia_itens(text)'::regprocedure);
  marca text := $m$'codigo', 'relatorio_base'$m$;
  bloco text := $b$
  -- 0510 — tela Relatórios: a base é refeita a cada 15 min; parada há mais de 30 min, os números da tela estão velhos
  select coalesce((extract(epoch from now() - (select e.atualizado_em from public.rel_estado e where e.parceiro_id = 'dharma')) / 60)::int, 99999) into n;
  it := it || jsonb_build_object('codigo', 'relatorio_base', 'nome', 'Relatórios: base em dia',
    'nivel', case when n > 30 then 'atencao' else 'ok' end, 'n', case when n > 30 then 1 else 0 end,
    'texto', case when n >= 99999 then 'a base dos relatórios nunca foi feita'
                  when n > 30 then format('a base dos relatórios está parada há %s min (deveria ser refeita a cada 15)', n)
                  else format('refeita há %s min', n) end,
    'fazer', case when n > 30 then 'Relatórios › Atualizar agora (admin). Se voltar a parar, ver o pg_cron "relatorio_refazer".' end);
  -- 0510 — o relatório e as vendas contam as mesmas instaladas
  select (select count(*) from public.rel_leads l where l.instalada)::int
       - (select count(*) from public.vendas v where v.instalado_em is not null
            and exists (select 1 from public.rel_leads l where l.venda_id = v.id))::int into n;
  it := it || jsonb_build_object('codigo', 'relatorio_instaladas', 'nome', 'Relatórios × vendas instaladas',
    'nivel', case when n <> 0 then 'atencao' else 'ok' end, 'n', abs(n),
    'texto', case when n = 0 then 'as instaladas do relatório batem com as vendas'
                  else format('o relatório tem %s instalada(s) de diferença para as vendas', abs(n)) end,
    'fazer', case when n <> 0 then 'Relatórios › Atualizar agora; se a diferença ficar, avisar o Code (a base copiou errado).' end);

  return it;
end$b$;
begin
  if position(marca in d) > 0 then return; end if;   -- já aplicada
  if regexp_count(d, E'\\r?\\n  return it;\\r?\\nend') <> 1 then
    raise exception '0510: conferencia_itens mudou — o "return it;" final não foi achado uma vez só';
  end if;
  d := regexp_replace(d, E'\\r?\\n  return it;\\r?\\nend', bloco);
  execute d;
  if position(marca in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) = 0 then
    raise exception '0510: os itens dos Relatórios não entraram na conferencia_itens';
  end if;
end $$;

-- ───────────── primeira carga e agenda ─────────────
select public.relatorio_refazer();

do $agenda$
begin
  if not exists (select 1 from pg_namespace where nspname = 'cron') then
    raise notice '0510: sem pg_cron (cópia local) — agendamento pulado';
    return;
  end if;
  execute $x$select cron.unschedule('relatorio_refazer') where exists (select 1 from cron.job where jobname = 'relatorio_refazer')$x$;
  execute $x$select cron.schedule('relatorio_refazer', '*/15 * * * *', $cron$select public.relatorio_refazer();$cron$)$x$;
end $agenda$;

-- conferência da própria migration
do $$
begin
  if (select count(*) from public.rel_leads) = 0 then raise exception '0510: rel_leads ficou vazia'; end if;
  if (select count(*) from public.config_relatorio_campos where papel = 'medida') < 20 then raise exception '0510: catálogo incompleto'; end if;
  if (select count(*) from public.relatorios_salvos where pronto) < 7 then raise exception '0510: faltam relatórios prontos'; end if;
end $$;

notify pgrst, 'reload schema';

commit;
