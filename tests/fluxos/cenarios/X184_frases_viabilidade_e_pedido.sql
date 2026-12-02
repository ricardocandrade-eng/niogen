-- id: X184
-- titulo: Frases da porta (0468, 0470; caso L-918): o pedido depois da biometria diz que entra com a OS e que por aqui é só o admin; viabilidade Viável vale até a OS, "sem viabilidade" depois do crédito e qualquer viabilidade depois da OS recusam com frase que não afirma o que não houve
-- tipo: atual
-- Ricardo, 02/12: "Nem salvar a viabilidade consigo, porque fala que ela já está salva" → "Sim, pode corrigir os dois textos".

select sim.confere('nenhuma linha da porta ficou com as frases antigas',
  not exists (select 1 from public.config_transicao
               where frase in ('A viabilidade já foi registrada nesta venda.', 'Só o admin corrige o pedido depois de feito.')
                  or frase like 'Depois do crédito a viabilidade não se registra mais%'), null);

select sim.confere('viabilidade Viável em "gravar a OS": aceita, fica na mesma situação',
  (select p.aceito and p.exige is null from public.porta_prever('qualificado_os', 'momento:viabilidade:viavel') p),
  (select p::text from public.porta_prever('qualificado_os', 'momento:viabilidade:viavel') p));

select sim.confere('"sem viabilidade" em "gravar a OS": recusa dizendo que só o Viável vale',
  (select not p.aceito and p.frase like 'Depois do crédito só se registra a viabilidade Viável%'
     from public.porta_prever('qualificado_os', 'momento:viabilidade:*') p),
  (select p.frase from public.porta_prever('qualificado_os', 'momento:viabilidade:*') p));

select sim.confere('viabilidade depois da OS: recusa com a frase da OS',
  (select not p.aceito and p.frase like 'Com a OS gravada a viabilidade não se registra mais%'
     from public.porta_prever('instalacao_agendar', 'momento:viabilidade:viavel') p),
  (select p.frase from public.porta_prever('instalacao_agendar', 'momento:viabilidade:viavel') p));

select sim.confere('viabilidade em "rodar crédito" continua aceita',
  (select p.aceito from public.porta_prever('qualificado_credito', 'momento:viabilidade:viavel') p), null);

select sim.confere('pedido em "gravar a OS": continua só admin, com a frase nova',
  (select p.aceito and p.exige = 'admin' and p.frase like 'O pedido entra junto com a OS%'
     from public.porta_prever('qualificado_os', 'momento:pedido') p),
  (select p.frase from public.porta_prever('qualificado_os', 'momento:pedido') p));

select sim.confere('OS em "gravar a OS" continua aceita',
  (select p.aceito from public.porta_prever('qualificado_os', 'momento:os') p), null);
