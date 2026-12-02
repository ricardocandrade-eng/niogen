-- id: X184
-- titulo: Frases da porta (0468, caso L-918): depois do crédito a viabilidade recusa dizendo para seguir (não "já foi registrada"); o pedido depois da biometria diz que entra com a OS e que por aqui é só o admin; regra igual (aceito e exige não mudam)
-- tipo: atual
-- Ricardo, 02/12: "Nem salvar a viabilidade consigo, porque fala que ela já está salva" → "Sim, pode corrigir os dois textos".

select sim.confere('nenhuma linha da porta ficou com a frase antiga',
  not exists (select 1 from public.config_transicao
               where frase in ('A viabilidade já foi registrada nesta venda.', 'Só o admin corrige o pedido depois de feito.')), null);

select sim.confere('viabilidade em "gravar a OS": recusa com a frase nova',
  (select not p.aceito and p.frase like 'Depois do crédito a viabilidade não se registra mais%'
     from public.porta_prever('qualificado_os', 'momento:viabilidade:viavel') p),
  (select p.frase from public.porta_prever('qualificado_os', 'momento:viabilidade:viavel') p));

select sim.confere('viabilidade em "rodar crédito" continua aceita',
  (select p.aceito from public.porta_prever('qualificado_credito', 'momento:viabilidade:viavel') p), null);

select sim.confere('pedido em "gravar a OS": continua só admin, com a frase nova',
  (select p.aceito and p.exige = 'admin' and p.frase like 'O pedido entra junto com a OS%'
     from public.porta_prever('qualificado_os', 'momento:pedido') p),
  (select p.frase from public.porta_prever('qualificado_os', 'momento:pedido') p));

select sim.confere('OS em "gravar a OS" continua aceita',
  (select p.aceito from public.porta_prever('qualificado_os', 'momento:os') p), null);
