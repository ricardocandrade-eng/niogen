-- id: X232
-- titulo: Tela Relatórios (0510): a base copia os leads sem dado pessoal, a consulta só aceita campo do catálogo, valor de filtro nunca vira SQL, só admin e backoffice consultam e só o admin vê lead a lead
-- tipo: atual
-- Ricardo, 08/12: "Precisamos sim de uma tela de relatório, simples, que funciona com todos os filtros possíveis."

select sim.lead_com_venda('Rita Relatorio X232') as c \gset
select sim._servico();
select public.relatorio_refazer();

create or replace function pg_temp.cons(p_perfil text, p jsonb) returns jsonb language plpgsql as $f$
declare r jsonb;
begin
  perform sim.como(p_perfil);
  r := public.relatorio_consultar(p);
  perform sim._servico();
  return r;
exception when others then
  perform sim._servico();
  return jsonb_build_object('erro', sqlerrm);
end $f$;

create or replace function pg_temp.lista(p_perfil text, p jsonb) returns jsonb language plpgsql as $f$
declare r jsonb;
begin
  perform sim.como(p_perfil);
  r := public.relatorio_lista(p);
  perform sim._servico();
  return r;
exception when others then
  perform sim._servico();
  return jsonb_build_object('erro', sqlerrm);
end $f$;

-- 1) a base
select sim.confere('rel_leads tem uma linha por lead da v_leads, sem os testes',
  (select count(*) from public.rel_leads) = (select count(*) from public.v_leads where coalesce(destino, '') <> 'teste_duplicada'),
  (select count(*)::text from public.rel_leads));
select sim.confere('o lead novo do cenário está na base, com venda',
  exists (select 1 from public.rel_leads where venda_id = sim.venda(:'c') and tem_venda), '');
select sim.confere('as bases não têm coluna de dado pessoal',
  not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name in ('rel_leads', 'rel_vendas')
               and column_name ~ '(telefone|whatsapp|cpf|cnpj|email|^cep$|logradouro|endereco|bairro|^numero$|nome_contato|cliente|^nome$)'), '');
select sim.confere('ninguém lê as bases direto: RLS ligado e sem policy',
  (select bool_and(c.relrowsecurity) from pg_class c where c.relnamespace = 'public'::regnamespace
     and c.relname in ('rel_leads', 'rel_vendas', 'rel_estado', 'config_relatorio_campos', 'relatorios_salvos', 'relatorio_uso'))
  and not exists (select 1 from pg_policies where schemaname = 'public'
     and tablename in ('rel_leads', 'rel_vendas', 'rel_estado', 'config_relatorio_campos', 'relatorios_salvos', 'relatorio_uso')), '');
select sim.confere('rel_vendas só tem venda ativada no portal ou instalada',
  not exists (select 1 from public.rel_vendas r join public.vendas v on v.id = r.venda_id where v.vendido_em is null and v.instalado_em is null), '');

-- 2) a consulta
select pg_temp.cons('backoffice', '{"assunto":"leads","linhas":["origem"],"medidas":["leads","instaladas"],"filtros":{}}'::jsonb) as r \gset
select sim.confere('backoffice consulta: o total é o número de leads da base',
  (:'r'::jsonb -> 'total' ->> 'm1')::int = (select count(*) from public.rel_leads), :'r'::jsonb ->> 'erro');
select sim.confere('a soma das linhas fecha com o total',
  (select sum((x ->> 'm1')::int) from jsonb_array_elements(:'r'::jsonb -> 'linhas') x) = (:'r'::jsonb -> 'total' ->> 'm1')::int, '');
select sim.confere('instaladas do relatório = vendas instaladas dos leads da base',
  (:'r'::jsonb -> 'total' ->> 'm2')::int = (select count(*) from public.vendas v where v.instalado_em is not null
     and exists (select 1 from public.rel_leads l where l.venda_id = v.id)), '');

select pg_temp.cons('backoffice', jsonb_build_object('assunto', 'leads', 'linhas', jsonb_build_array('destino'), 'coluna', 'uf', 'medidas', jsonb_build_array('leads'),
  'filtros', jsonb_build_object('origem', jsonb_build_array((select origem from public.rel_leads group by 1 order by count(*) desc limit 1))))) as r \gset
select sim.confere('filtro por origem: conta só os leads daquela origem',
  (:'r'::jsonb -> 'total' ->> 'm1')::int = (select count(*) from public.rel_leads
     where origem = (select origem from public.rel_leads group by 1 order by count(*) desc limit 1)), :'r'::jsonb ->> 'erro');

select pg_temp.cons('backoffice', jsonb_build_object('assunto', 'leads', 'data', 'chegada', 'de', current_date::text, 'ate', current_date::text,
  'linhas', jsonb_build_array('dia'), 'medidas', jsonb_build_array('leads'))) as r \gset
select sim.confere('período pela data da chegada: só os leads de hoje',
  (:'r'::jsonb -> 'total' ->> 'm1')::int = (select count(*) from public.rel_leads where chegou_dia = current_date), :'r'::jsonb ->> 'erro');

select pg_temp.cons('backoffice', '{"assunto":"vendas","linhas":["mes"],"medidas":["vendas","comissao"],"filtros":{}}'::jsonb) as r \gset
select sim.confere('assunto Vendas: o total é o número de vendas da base',
  (:'r'::jsonb -> 'total' ->> 'm1')::int = (select count(*) from public.rel_vendas), :'r'::jsonb ->> 'erro');

-- 3) a lista branca
select sim.confere('campo fora do catálogo é recusado',
  pg_temp.cons('backoffice', '{"assunto":"leads","linhas":["lead_id"],"medidas":["leads"]}'::jsonb) ->> 'erro' like 'Campo desconhecido%', '');
select sim.confere('medida fora do catálogo é recusada',
  pg_temp.cons('backoffice', '{"assunto":"leads","medidas":["count(*) from vendas"]}'::jsonb) ->> 'erro' like 'Medida desconhecida%', '');
select sim.confere('filtro fora do catálogo é recusado',
  pg_temp.cons('backoffice', '{"assunto":"leads","medidas":["leads"],"filtros":{"1=1) or (1":["x"]}}'::jsonb) ->> 'erro' like 'Filtro desconhecido%', '');
select pg_temp.cons('backoffice', $j${"assunto":"leads","medidas":["leads"],"filtros":{"origem":["x'); delete from public.rel_leads; --"]}}$j$::jsonb) as r \gset
select sim.confere('valor de filtro com SQL dentro é só um valor: 0 leads e a base intacta',
  (:'r'::jsonb -> 'total' ->> 'm1')::int = 0 and (select count(*) from public.rel_leads) > 0, :'r'::jsonb ->> 'erro');

-- 4) quem vê
select sim.confere('sem login de admin ou backoffice a consulta não devolve nada',
  (select bool_and(pg_temp.cons(u.perfil, '{"assunto":"leads","medidas":["leads"]}'::jsonb) is null)
     from (select distinct perfil from public.usuarios where perfil not in ('admin', 'backoffice')) u) is not false, '');
select sim.confere('lead a lead: backoffice é recusado',
  pg_temp.lista('backoffice', '{"assunto":"leads","medidas":["leads"],"medida":"leads"}'::jsonb) ->> 'erro' like '%só do admin%', '');
select pg_temp.lista('admin', jsonb_build_object('assunto', 'leads', 'linhas', jsonb_build_array('destino'), 'medidas', jsonb_build_array('leads'),
  'medida', 'instaladas', 'celula', jsonb_build_object('d1', 'Instalada'))) as r \gset
select sim.confere('lead a lead: o admin recebe os leads da célula, só com código, venda, cidade e UF',
  jsonb_typeof(:'r'::jsonb) = 'array'
  and jsonb_array_length(:'r'::jsonb) = least(500, (select count(*) from public.rel_leads where destino = 'instalada' and instalada))
  and not exists (select 1 from jsonb_array_elements(:'r'::jsonb) x, jsonb_object_keys(x) k where k not in ('lead_numero', 'venda_id', 'cidade', 'uf')),
  left(:'r', 200));

-- 5) guardar
select sim.como('backoffice');
select public.relatorio_salvar('X232 meu', '{"assunto":"leads","linhas":["cidade"],"medidas":["leads"]}'::jsonb, true) as sid \gset
select sim._servico();
select sim.confere('backoffice guarda o relatório dele, mas não fixa para todos',
  (select not fixado and not pronto and dono is not null from public.relatorios_salvos where id = :sid), '');
select sim.confere('o catálogo abre com campos, valores, os 7 prontos e a hora da base',
  (select (r -> 'estado' ->> 'atualizado_em') is not null and jsonb_array_length(r -> 'campos') > 40
          and (select count(*) from jsonb_array_elements(r -> 'salvos') s where (s ->> 'pronto')::boolean) >= 7
          and jsonb_array_length(r -> 'valores' -> 'leads' -> 'origem') > 0
     from (select sim.como('backoffice'), public.relatorio_catalogo() as r) z), '');
select sim._servico();
create or replace function pg_temp.apaga_pronto() returns text language plpgsql as $f$
begin
  perform sim.como('admin');
  perform public.relatorio_apagar((select id from public.relatorios_salvos where pronto order by id limit 1));
  perform sim._servico();
  return 'apagou';
exception when others then
  perform sim._servico();
  return sqlerrm;
end $f$;
select sim.confere('relatório pronto não se apaga', pg_temp.apaga_pronto() like '%prontos%', pg_temp.apaga_pronto());

-- 6) conferência diária
select sim.confere('a conferência diária ganhou os dois itens dos Relatórios',
  position($m$'codigo', 'relatorio_base'$m$ in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) > 0
  and position($m$'codigo', 'relatorio_instaladas'$m$ in pg_get_functiondef('public.conferencia_itens(text)'::regprocedure)) > 0, '');
select sim.confere('a vigia da agência não acusa nada novo com as funções dos Relatórios',
  (select not exists (select 1 from jsonb_array_elements_text(r) x where x ~ 'relatorio|rel_')
     from (select sim.como('admin'), public.agencia_leituras_indevidas() as r) z), '');
select sim._servico();
