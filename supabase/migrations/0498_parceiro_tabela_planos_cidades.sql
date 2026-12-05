-- 0498 — Pocket: portfólio de planos da Nio e cidades atendidas (Ricardo, 05/12/2026: "Eu preciso incluir no Pocket o portifólio de
-- planos da Nio e as cidades cobertas, lembrando que deve ser voltado para uso do celular")
-- Até aqui o parceiro só via os planos dentro do "Enviar venda", depois de digitar o endereço do cliente, e não tinha onde ver em
-- que cidades a Nio vende. Agora a aba Planos do Pocket mostra, para qualquer cidade da área, a tabela vigente (casa e empresa),
-- com preço, cartão, Wi-Fi, chip, inclusos, habilitação e quanto ELE ganha em cada plano; e a lista das cidades atendidas.
--
-- Fonte única (regra 20.4): cidades = config_area (ativa) e planos = config_planos (vigentes) — as mesmas que parceiro_planos e a Mari
-- usam. Nada escrito no código. Uma chamada só (≈ 341 cidades + 15 planos, ~25 KB), lida uma vez por abertura do Pocket.
-- Contrato: só a tabela vigente (variantes regular/oferta50, como parceiro_planos), sem a observação interna dos planos; a tela diz
-- que a cidade na lista não garante cobertura no endereço — quem confirma é o CEP no Enviar venda.
--
-- Cinco regras (regra 20): 1–3 não se aplicam (só leitura; nenhum estado, nenhuma gravação). 4: fontes de sempre (config_area,
-- config_planos, parceiro_comissao_valor). 5: sem item na conferência — não cria estado nem número.
-- Desempenho: uma leitura de ~350 linhas por abertura da aba; sem view nova.
-- Cenário: X220.

begin;

create or replace function public.parceiro_tabela()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  p public.parceiros%rowtype := public.parceiro_ativo_ou_erro();
begin
  return jsonb_build_object(
    'cidades', coalesce((
      select jsonb_agg(jsonb_build_array(c.uf, c.cidade, c.cluster) order by c.uf, c.cidade)
        from (select distinct on (upper(a.uf), public.area_norm(a.cidade)) upper(a.uf) as uf, a.cidade, a.cluster
                from public.config_area a
               where a.ativo and a.bairro is null and a.cluster is not null
               order by upper(a.uf), public.area_norm(a.cidade), a.id) c), '[]'::jsonb),
    'planos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', pl.id, 'cluster', pl.cluster, 'portfolio', pl.portfolio, 'nome', coalesce(pl.nome_curto, pl.nome),
               'velocidade', pl.velocidade, 'preco', pl.preco, 'preco_cartao', pl.preco_cartao, 'wifi', pl.wifi,
               'chip', pl.internet_5g, 'inclusos', coalesce(to_jsonb(pl.inclusos), '[]'::jsonb), 'segmentos', to_jsonb(pl.segmentos),
               'habilitacao', pl.taxa_habilitacao, 'isencao_meses', pl.isencao_meses, 'taxa_a_vista', pl.taxa_a_vista,
               'comissao', public.parceiro_comissao_valor(p.id, pl.id))
             order by pl.portfolio desc, pl.cluster, pl.preco)
        from public.config_planos pl
       where pl.ativo and pl.variante in ('regular', 'oferta50')
         and pl.vigencia_inicio <= current_date and (pl.vigencia_fim is null or pl.vigencia_fim >= current_date)), '[]'::jsonb),
    'cidade_parceiro', p.cidade
  );
end;
$$;
comment on function public.parceiro_tabela() is
  '0498 — Pocket › Planos: cidades da área (config_area ativa: [uf, cidade, cluster]) e planos vigentes com a comissão do parceiro logado. Só parceiro ativo.';
revoke execute on function public.parceiro_tabela() from public, anon;
grant execute on function public.parceiro_tabela() to authenticated;

commit;
