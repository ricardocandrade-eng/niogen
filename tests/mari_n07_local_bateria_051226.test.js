// NIOGEN | tests/mari_n07_local_bateria_051226.test.js | 05/12/2026 — Claude Code (vermelhos da bateria parcial de 05/12 9h37;
// Ricardo: "Sim, corrija os 3")
// Sem API: node tests/mari_n07_local_bateria_051226.test.js n8n/mari/n07_extrair.js
// Os textos do modelo abaixo são os daquela rodada no ensaio (mari_principal_v3), com as tags remontadas do log do portão.
//  as) "Seg, 07/12" (data da instalação) depois de "o e-mail está certinho?" virou espera de múltiplos decisores → correção;
//  ar) espera marcada pela Mari ("perto do dia 31/12 a gente te chama") → sai o "Qualquer coisa, é só me chamar";
//  aq/as) "anotado" já dito na conversa → a frase com "anotado" sai ("Já deixei anotado: X" vira "Fica assim: X").
const fs = require('fs');
const assert = require('assert');
const code = fs.readFileSync(process.argv[2] || 'n8n/mari/n07_extrair.js', 'utf8');
function rodar(bruto, msg, historico = [], conversa = {}) {
  const nodes = {
    '5b · Motor': { ctx: { conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', dentroHorario: true,
      planos: [{ codigo: 'V-REG-FIBRA', nome: 'Nio Fibra', preco: 110, preco_cartao: 95, velocidade_mb: 600, taxa_habilitacao: 540, isencao_meses: 12, portfolio: 'varejo', variante: 'regular' }],
      conversa: Object.assign({ id: 'c1', etapa: 'coleta', cidade: 'Juiz de Fora', cep: '36035130', numero: '123', complemento: 'Apto 403', elegibilidade: 'ok',
        plano_escolhido: 'V-REG-FIBRA', telefone: '5532999990000', dados: { complemento_ok: true } }, conversa) } },
    '4 · Preparar': { consolidado: { mensagem: msg, historico } },
    '2 · Entrada': { modo: 'chatwoot' },
  };
  const $ = (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
  const $input = { first: () => ({ json: { content: [{ type: 'text', text: bruto }], usage: {}, stop_reason: 'end_turn' } }) };
  return new Function('$', '$input', '$json', '$runIndex', code)($, $input, {}, 0)[0].json;
}
let falhas = 0;
function caso(nome, fn) {
  try { fn(); console.log(`ok  ${nome}`); } catch (e) { falhas++; console.log(`FALHOU  ${nome}: ${e.message}`); }
}
const viol = (r) => (r.violacoes || []).join(' | ');
const tudo = (r) => [r.texto, ...(r.baloes || []), (r.interativo || {}).corpo].filter(Boolean).join('\n');
const HANDOFF = (motivo) => `[HANDOFF]\nmotivo_handoff: ${motivo}\nnome: Ana Teste da Silva\n[/HANDOFF]`;

// ── as) data solta não é retorno ──
const HIST_AS = [{ papel: 'mari', texto: 'Perfeito, Ana!\n\nAgora me passa seu e-mail?' }, { papel: 'lead', texto: 'anateste@gmail.com' },
  { papel: 'mari', texto: 'Só confirmando: anateste@gmail.com, está certinho?' }];
const AS_RUIM = `💚 Combinado, Ana! Deixei anotado aqui.\n\nPerto do dia 07/12 a gente te chama por aqui de novo pra fechar com calma\n\n[AGENDAMENTO_RETORNO: 2026-12-07 09:00]\n${HANDOFF('multiplos_decisores')}`;
const as1 = rodar(AS_RUIM, 'Seg, 07/12', HIST_AS);
caso('as: "Seg, 07/12" com plano escolhido e espera de múltiplos decisores vai para a correção', () => {
  assert.strictEqual(as1.corrigir, true, JSON.stringify(as1).slice(0, 300));
  assert.match(viol(as1), /preferência de INSTALAÇÃO/);
});
const as2 = rodar(AS_RUIM, '07/12', HIST_AS);
caso('as: "07/12" sozinho também', () => assert.strictEqual(as2.corrigir, true));
const as3 = rodar(AS_RUIM.replace('Seg', 'x'), 'Vou falar com meu marido e te respondo dia 07/12', HIST_AS);
caso('as (controle): "vou falar com meu marido… dia 07/12" continua sendo retorno', () =>
  assert.ok(!/preferência de INSTALAÇÃO/.test(viol(as3)), viol(as3)));
const as4 = rodar(AS_RUIM, 'Seg, 07/12', HIST_AS, { plano_escolhido: null, etapa: 'planos' });
caso('as (controle): sem plano escolhido a regra não vale', () => assert.ok(!/preferência de INSTALAÇÃO/.test(viol(as4)), viol(as4)));

// ── ar) espera marcada pela Mari: sem "é só me chamar" ──
const AR = `💚 Perfeito, entendo! Mudança é sempre corrido mesmo.\n\nVou deixar tudo anotado aqui e, perto do dia 31/12, a gente te chama de novo pra fechar com calma\n\nFoi um prazer falar com você! Qualquer coisa, é só me chamar por aqui.\n\n[AGENDAMENTO_RETORNO: 2026-12-31 09:00]\n[OBJECAO: pensar]\n${HANDOFF('multiplos_decisores')}`;
const ar1 = rodar(AR, 'Vou decidir com calma, temos até dia 01/01 para tomar decisões, pq nossa mudança será dia 31/12',
  [{ papel: 'mari', texto: 'Qual desses planos te chamou mais atenção?' }], { plano_escolhido: null, etapa: 'planos' });
caso('ar: a despedida com retorno não diz "é só me chamar"', () => {
  assert.ok(!ar1.corrigir, viol(ar1));
  assert.ok(!/so me chamar/i.test(tudo(ar1).normalize('NFD').replace(/[̀-ͯ]/g, '')), tudo(ar1));
});
caso('ar: o resto da despedida fica', () => {
  assert.match(tudo(ar1), /a gente te chama de novo/);
  assert.match(tudo(ar1), /Foi um prazer falar com você!/);
});
const ar2 = rodar('Sem problema! Se mudar de ideia, é só me chamar aqui. Foi um prazer conversar com você 😊\n\n' + HANDOFF('recusa_compra'),
  'Não quero, obrigado', [{ papel: 'mari', texto: 'Qual desses planos te chamou mais atenção?' }, { papel: 'lead', texto: 'Tá caro' },
    { papel: 'mari', texto: 'O preço fica travado até 2030. Quer ver o Fibra?' }], { plano_escolhido: null, etapa: 'planos' });
caso('ar (controle): na recusa, "é só me chamar" continua', () => assert.match(tudo(ar2), /só me chamar/));

// ── aq / as) "anotado" repetido ──
const HIST_AQ = [{ papel: 'mari', texto: 'Combinado! Deixei a preferência de instalação anotada para segunda, 07/12.\n\nFalta só uma coisa: me manda seu nome completo, pode ser?' }];
const aq1 = rodar('Beleza, manhã então! Já deixei anotado: instalação preferência segunda, 07/12, manhã\n\nSó falta mesmo o seu nome completo — pode me mandar?',
  'Manhã', HIST_AQ, { plano_escolhido: 'V-REG-FIBRA' });
caso('aq: "anotado" já dito → "Já deixei anotado: X" vira "Fica assim: X"', () => {
  assert.ok(!/anotad/i.test(tudo(aq1)), tudo(aq1));
  assert.match(tudo(aq1), /Fica assim: instalação preferência segunda, 07\/12, manhã/);
  assert.match(tudo(aq1), /nome completo/);
});
const as5 = rodar('Entendi, Ana! Vou deixar anotado certinho pro nosso time conferir com a Nio.\n\nMe confirma rapidinho: o e-mail anateste@gmail.com está certinho?',
  'Não é nenhuma dessas, é o 403', [{ papel: 'mari', texto: '💚 Combinado, Ana! Deixei anotado aqui.' }]);
caso('as: "Vou deixar anotado certinho…" sai quando já tinha "anotado"', () => {
  assert.ok(!/anotad/i.test(tudo(as5)), tudo(as5));
  assert.match(tudo(as5), /Entendi, Ana!/);
  assert.match(tudo(as5), /e-mail anateste@gmail.com/);
});
const aq2 = rodar('Combinado! Deixei a preferência de instalação anotada para segunda, 07/12.\n\nFalta só uma coisa: me manda seu nome completo, pode ser?',
  'Seg, 07/12', [{ papel: 'mari', texto: 'Faltou só o nome completo — me manda, por favor?' }]);
caso('aq (controle): o primeiro "anotado" da conversa fica', () => assert.match(tudo(aq2), /anotada para segunda/));

console.log(falhas ? `\n${falhas} falha(s)` : '\ntodos verdes');
process.exit(falhas ? 1 : 0);
