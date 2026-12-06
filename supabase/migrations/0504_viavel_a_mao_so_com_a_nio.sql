-- NIOGEN | 0504_viavel_a_mao_so_com_a_nio.sql | 06/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 05/12: "4 vale para todas" (a trava da OS no "Pedir à Nio" vale para toda venda, da Mari ou do time) · "Sim, faça a trava".
-- Caso L-957 (961A, Montes Claros): a Mari passou o lead com "Viabilidade: só pelos 200 m (portal sem viabilidade, DFV com fachada
-- viável)"; às 13:09 de 03/12 o "Viável" foi registrado À MÃO na venda e, um minuto depois, ela virou venda com OS. O técnico foi e
-- não instalou pela distância. A trava de virar venda (0048/0393) exige "Viável" — e aceitava o "Viável" à mão sem prova nenhuma.
-- O que muda: depois que o portal disse NÃO para o endereço (decisão da conversa elegível 200 m / mancha / semi / sem cobertura /
-- unidade fora da lista, o último resultado do robô na venda "sem viabilidade"/"não encontrado", ou a pendência "Aguardando a Nio"
-- aberta), o "Viável" registrado à mão só grava com a RESPOSTA DA NIO registrada: a pendência "confirmar viabilidade" encerrada como
-- "destravou" (Ficha › "A Nio respondeu"). O caminho normal continua livre: a Nio liberou → "Consultar agora" (o robô lê o portal e
-- grava com origem niogen, sem trava). Admin passa (o Ricardo decide caso a caso). A recusa diz o que fazer.
-- Regra 20: (1) nenhum estado novo — é uma recusa a mais no registro à mão; (2) ninguém parado: a ficha mostra "Enviei à Nio" /
-- "A Nio respondeu" (bloco Pedido à Nio, 1baca6e) e o robô; (3) a viabilidade segue dado da venda; (4) fonte: portal (robô) e a
-- resposta da Nio registrada; (5) conferência: cenário X226.

begin;

create or replace function public.vendas_viab_manual_trava()
returns trigger language plpgsql set search_path = public as $$
declare
  v_dec  text;
  v_neg  text;
begin
  if new.nio_viab_resultado is distinct from 'viavel' or coalesce(new.nio_viab_origem, '') <> 'manual' then return new; end if;
  if tg_op = 'UPDATE' and old.nio_viab_resultado = 'viavel' and coalesce(old.nio_viab_origem, '') = 'manual' then return new; end if;
  if coalesce(public.meu_perfil(), '') = 'admin' then return new; end if;
  -- o que disse NÃO para este endereço
  select c.cobertura_decisao into v_dec from public.mari_conversas c where c.venda_id = new.id order by c.updated_at desc nulls last limit 1;
  if v_dec in ('elegivel_200m', 'elegivel_mancha', 'mancha_semi', 'sem_cobertura', 'unidade_fora_lista') then
    v_neg := case v_dec when 'elegivel_200m' then 'o portal disse sem viabilidade e o endereço só é elegível pelos 200 m'
                        when 'elegivel_mancha' then 'o portal disse sem viabilidade e o endereço só está dentro da mancha da Nio'
                        when 'mancha_semi' then 'o portal disse sem viabilidade e a célula da Nio é semi bloqueada'
                        when 'unidade_fora_lista' then 'a unidade do cliente não está na lista do portal'
                        else 'o portal e o DFV disseram que não há cobertura' end;
  elsif tg_op = 'UPDATE' and old.nio_viab_resultado in ('sem_viabilidade', 'nao_encontrado') then
    v_neg := 'o portal leu ' || case old.nio_viab_resultado when 'sem_viabilidade' then 'sem viabilidade' else 'a unidade fora da lista' end || ' para este endereço';
  elsif exists (select 1 from public.venda_pendencias p where p.venda_id = new.id and p.motivo = 'viabilidade_confirmar' and p.encerrada_em is null) then
    v_neg := 'o pedido à Nio (formulário) ainda está aguardando a resposta';
  end if;
  if v_neg is null then return new; end if;
  -- a resposta da Nio registrada libera
  if exists (select 1 from public.venda_pendencias p where p.venda_id = new.id and p.motivo = 'viabilidade_confirmar'
               and p.resultado = 'destravou') then
    return new;
  end if;
  raise exception 'Não dá para registrar "Viável" à mão: %. Peça à Nio pelo formulário e registre "Enviei à Nio"; quando ela liberar, toque "A Nio respondeu" (o robô consulta o portal de novo). Dúvida: fale com o Ricardo.', v_neg
    using errcode = 'P0001';
end $$;

drop trigger if exists vendas_b_viab_manual_trava on public.vendas;
create trigger vendas_b_viab_manual_trava before insert or update of nio_viab_resultado, nio_viab_origem on public.vendas
  for each row execute function public.vendas_viab_manual_trava();

commit;
