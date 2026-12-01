-- NIOGEN | supabase/migrations/0456_retomada_nao_roda_com_pedido_nio.sql | 01/12/2026 — Claude Code (Fable 5.2)
-- Achado ao corrigir os fechamentos da 0455: os motivos de Saída "Já tem pedido Nio no CPF / no endereço" (0383) não tinham linha em
-- config_retomada, então a Retomada da Mari (D3 → Ligar → D7 → D15) não era barrada para eles. Caso concreto: L-135, Retomada aberta
-- desde 20/11, parada no D7 — o D15 sairia por volta de 05/12 para um cliente que tem pedido Nio em andamento por outro canal.
-- Ricardo, 01/12: "Pode barrar a Retomada para quem tem pedido Nio".
-- O que muda: duas linhas em config_retomada com liga = false. A Retomada não começa nesses motivos, e a que já está aberta termina na
-- próxima rodada da rotina ("não liga: …"), só com o turno de sistema — nenhuma mensagem ao cliente, nenhuma mudança de situação.
-- Quem sai por "Já tem pedido Nio" volta quando o pedido de lá cair (Reabrir), ou escrevendo: aí fala o time (0383).
-- Regra 20: (1) nenhuma situação nova; (2) o lead segue em "Saída — pode voltar", com a volta de sempre; (3) nenhum estado muda aqui —
-- a rotina fecha a Retomada pela função dela; (4) fonte: o portal para o pedido de lá; (5) sem número novo. Cenário X175.
-- Desempenho: sem impacto (2 linhas de config). Guia do backoffice: atualizado (a Retomada não roda nesses dois motivos).
-- Medir em 7 dias: Retomadas terminadas com "não liga: Já tem pedido Nio" e nenhuma mensagem de Retomada a lead com esse motivo.
begin;

insert into public.config_retomada (chave, liga, nome, nota, ordem) values
  ('pedido_nio_cpf', false, 'Já tem pedido Nio no CPF', '0456: o cliente tem pedido Nio em andamento por outro canal — volta quando o pedido de lá cair', 53),
  ('pedido_nio_endereco', false, 'Já tem pedido Nio no endereço', '0456: o endereço tem pedido Nio em andamento por outro canal — volta quando o pedido de lá cair', 54)
on conflict (chave) do update set liga = excluded.liga, nome = excluded.nome, nota = excluded.nota, ordem = excluded.ordem;

do $$
begin
  if (select count(*) from public.config_retomada where chave in ('pedido_nio_cpf', 'pedido_nio_endereco') and not liga) <> 2 then
    raise exception '0456: as duas linhas não ficaram gravadas.';
  end if;
end $$;

commit;
