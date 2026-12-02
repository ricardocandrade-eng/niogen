-- NIOGEN | supabase/migrations/0470_venda_por_fora_registra_viabilidade.sql | 02/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 02/12/2026, caso L-918 (venda por fora, cadastrada pela gaveta "Nova venda de rua"; a biometria validada no portal levou a
-- venda direto para "gravar a OS"): "Não consigo gravar a OS" · "Cadastro de uma venda manual tem que ser o fluxo normal como se fosse
-- a coleta dos dados da Mari" · "E quando for venda de Parceiros PAP?".
-- O que havia: a trava de virar venda (vendas_antes_status, 0393) exige a viabilidade do portal "Viável" gravada; a porta (0275) recusa
-- registrar a viabilidade depois do crédito, supondo que ela sempre vem antes (no fluxo da Mari vem: o robô do portal grava). A gaveta
-- Nova venda (tela Leads, Vendas, Cobertura — e a venda de Parceiro PAP, que é a mesma gaveta) grava só o DFV, que é pista: a venda nasce
-- sem viabilidade do portal e, quando a biometria anda, não tem mais como registrá-la. A OS ficava recusada para sempre.
-- O que muda (só config_transicao; a trava de virar venda continua exigindo "Viável"):
--   1. momento:viabilidade:viavel passa a valer em "biometria pendente" e "gravar a OS" (fica na mesma situação): é o passo que faltou
--      e a ficha já mostra ("Etapa 2 · Viabilidade · 1 falta"). Registrar Viável por cima de Viável não muda nada (só a hora).
--   2. As frases da 0468 nessas linhas e nas de depois da OS diziam o contrário ("depois do crédito não se registra mais"): corrigidas.
--      "Sem viabilidade" depois do crédito continua recusado (o portal já aceitou o pedido); depois da OS nada de viabilidade.
-- O que NÃO muda: a gaveta, a trava, o robô. Fazer a gaveta pedir a viabilidade do portal no cadastro (como a coleta da Mari) é o passo
-- seguinte, a decidir com o Ricardo.
-- Regra 20: (1) nenhuma situação nova; (2) a venda que estava sem saída ganha a saída; (3) continua pela porta (backoffice_momento);
-- (4) fonte: o portal, registrado à mão pelo time; (5) conferência: cenário X186 (venda por fora: OS recusada sem viabilidade, a
-- viabilidade é aceita em "gravar a OS" e a OS passa) e X184 (frases). Desempenho: sem impacto (config). Guia: sem impacto (o passo
-- Viabilidade já está no guia; só deixa de ser recusado).

begin;

update public.config_transicao
   set aceito = true, para = array['=']::text[], frase = null, exige = null, nota = nota || ' · 0470 aceita'
 where evento = 'momento:viabilidade:viavel'
   and de in ('qualificado_biometria', 'qualificado_os');

update public.config_transicao
   set frase = 'Depois do crédito só se registra a viabilidade Viável (o portal já aceitou o endereço).',
       nota  = nota || ' · 0470 frase'
 where evento = 'momento:viabilidade:*'
   and de in ('qualificado_biometria', 'qualificado_os');

update public.config_transicao
   set frase = 'Com a OS gravada a viabilidade não se registra mais: o portal já aceitou o endereço.',
       nota  = nota || ' · 0470 frase'
 where evento in ('momento:viabilidade:*', 'momento:viabilidade:viavel')
   and de in ('instalacao_agendar', 'instalacao_aguardando', 'instalacao_pendencia');

do $$
declare n_aceita int; n_frase int;
begin
  select count(*) into n_aceita from public.config_transicao where nota like '%0470 aceita';
  select count(*) into n_frase  from public.config_transicao where nota like '%0470 frase';
  if n_aceita <> 2 or n_frase <> 8 then
    raise exception '0470: esperava 2 linhas aceitas e 8 frases, achou % e %', n_aceita, n_frase;
  end if;
  if exists (select 1 from public.config_transicao where frase like 'Depois do crédito a viabilidade não se registra mais%') then
    raise exception '0470: sobrou a frase da 0468';
  end if;
end $$;

commit;
