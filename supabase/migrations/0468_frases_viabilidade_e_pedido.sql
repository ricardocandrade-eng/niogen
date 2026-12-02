-- NIOGEN | supabase/migrations/0468_frases_viabilidade_e_pedido.sql | 02/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 02/12/2026, caso L-918 (venda por fora, cadastrada pela tela Leads; a biometria validada no portal levou a venda direto
-- para "gravar a OS"): "Nem salvar a viabilidade consigo, porque fala que ela já está salva" → "Sim, pode corrigir os dois textos".
-- A porta recusava a viabilidade depois do crédito com "A viabilidade já foi registrada nesta venda." e mostrava no pedido
-- "Só o admin corrige o pedido depois de feito." — as duas frases afirmam o que pode não ter acontecido (venda feita por fora não
-- tem viabilidade nem pedido gravados no NIOGEN). A regra não muda: só o texto que a ficha, a extensão e a Live mostram.
-- O que muda: a frase das 15 linhas exatas da 0275 (viabilidade × 5 situações × 2 eventos; pedido × 5 situações). Aceito, para
-- onde vai e "exige admin" ficam iguais. A nota continua começando por "0275 mapa" (o X18 confere essas linhas pela nota).
-- Regra 20: (1) nenhuma situação nova; (2) nada muda de saída ou prazo; (3) continua tudo pela porta; (4) fonte única: a tabela;
-- (5) conferência: cenário X184 (a porta devolve a frase nova; nenhuma linha ficou com a antiga) e X18 (a tela mostra a frase da tabela).
-- Desempenho: sem impacto (15 linhas de config). Guia do backoffice: sem impacto (passo igual; só o texto da recusa).

begin;

update public.config_transicao
   set frase = 'Depois do crédito a viabilidade não se registra mais: o portal já aceitou o endereço. Siga para o próximo passo da venda.',
       nota  = nota || ' · 0468 frase'
 where evento in ('momento:viabilidade:*', 'momento:viabilidade:viavel')
   and de in ('qualificado_biometria', 'qualificado_os', 'instalacao_agendar', 'instalacao_aguardando', 'instalacao_pendencia')
   and frase = 'A viabilidade já foi registrada nesta venda.';

update public.config_transicao
   set frase = 'O pedido entra junto com a OS, no passo OS (o número é o mesmo). Gravar ou corrigir o pedido por aqui: só o admin.',
       nota  = nota || ' · 0468 frase'
 where evento = 'momento:pedido'
   and de in ('qualificado_biometria', 'qualificado_os', 'instalacao_agendar', 'instalacao_aguardando', 'instalacao_pendencia')
   and frase = 'Só o admin corrige o pedido depois de feito.';

do $$
declare n int;
begin
  select count(*) into n from public.config_transicao where nota like '%0468 frase';
  if n <> 15 then raise exception '0468: esperava 15 linhas trocadas, achou %', n; end if;
  if exists (select 1 from public.config_transicao
              where frase in ('A viabilidade já foi registrada nesta venda.', 'Só o admin corrige o pedido depois de feito.')) then
    raise exception '0468: ainda há linha com a frase antiga';
  end if;
end $$;

commit;
