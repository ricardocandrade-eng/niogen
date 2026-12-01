// NIOGEN | tests/mari_n07_local_autocorrecao.test.js | 01/12/2026 — Claude Code (caso L-666, Ricardo: "Sim, corrige")
// Sem API: node tests/mari_n07_local_autocorrecao.test.js n8n/mari/n07_extrair.js
// 01/12 11h28 (L-666): a Mari mandou à cliente, num balão só, a pergunta do complemento, o próprio rascunho ("— não, aqui não
// cabe botão sim/não, vou aguardar a resposta em texto" / "Deixa eu reformular:") e a pergunta de novo, com botões Sim/Não.
// O que vale: (1) só a versão final da fala sai; (2) pergunta de complemento nunca leva botão Sim/Não (o prompt só dá
// sim_nao à confirmação do endereço e ao "Nio ativa aí?"); (3) rascunho sem versão final vira pedido de reescrita.
const fs = require('fs');
const assert = require('assert');
const code = fs.readFileSync(process.argv[2] || 'n8n/mari/n07_extrair.js', 'utf8');
function rodar(bruto, msg, historico = [], conversaExtra = {}) {
  const nodes = {
    '5b · Motor': { ctx: { conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', dentroHorario: true,
      planos: [{ codigo: 'V-REG-ESS', nome: 'Nio Essencial', preco: 140, preco_cartao: 125, velocidade_mb: 800, taxa_habilitacao: 540, isencao_meses: 12, portfolio: 'varejo', variante: 'regular' }],
      conversa: Object.assign({ id: 'c1', etapa: 'endereco', cidade: 'Governador Valadares', cep: '35051510', numero: '439', elegibilidade: null, dados: {} }, conversaExtra) } },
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
const RASCUNHO = /reformular|n[aã]o cabe bot|aguardar a resposta em texto/i;
const H = [{ papel: 'mari', texto: 'Beleza, só confirmando: seu endereço é Rua Uruguaiana, Jardim Pérola, nº 439, em Governador Valadares?\n\n[botões: Sim / Não]' }];
const tudo = (r) => [r.texto, ...(r.baloes || []), (r.interativo || {}).corpo].filter(Boolean).join('\n');

// A fala do L-666 como o modelo a escreveu (a marca aparece nas duas versões).
const L666 = 'Tem complemento, tipo casa A ou B, apto, bloco ou loja? Se não tiver, me fala que não tem.\n\n[BOTOES:sim_nao]\n\n'
  + '— não, aqui não cabe botão sim/não, vou aguardar a resposta em texto\n\nDeixa eu reformular:\n\n'
  + 'Tem complemento, tipo casa A ou B, apto, bloco ou loja?\n\n[BOTOES:sim_nao]';
const r1 = rodar(L666, 'Sim', H);
caso('L-666: o rascunho da Mari não chega à cliente', () => {
  assert.ok(!r1.corrigir, 'pediu reescrita: a versão final estava na resposta, bastava ficar com ela');
  assert.ok(!RASCUNHO.test(tudo(r1)), `rascunho na fala: «${tudo(r1)}»`);
});
caso('L-666: a pergunta do complemento sai uma vez só', () => {
  assert.strictEqual((tudo(r1).match(/tem complemento/gi) || []).length >= 1, true, `sem a pergunta: «${tudo(r1)}»`);
  assert.strictEqual((String(r1.texto).match(/tem complemento/gi) || []).length, 1, `pergunta repetida: «${r1.texto}»`);
});
caso('L-666: pergunta de complemento sai sem botão Sim/Não', () => {
  assert.ok(!r1.interativo, `saiu com botões: ${JSON.stringify(r1.interativo)}`);
  assert.ok(!(r1.tags || {}).botoes, `tag de botões ficou: ${(r1.tags || {}).botoes}`);
  assert.ok(!/\[bot[oõ]es/i.test(r1.texto), `resumo de botões no texto: «${r1.texto}»`);
});
caso('L-666: o rastro fica na tag do turno', () => assert.ok((r1.tags || {}).filtro_autocorrecao, 'sem tags.filtro_autocorrecao'));

// Mesmo defeito na mesma linha, sem parágrafo novo.
const r2 = rodar('Tem complemento? [BOTOES:sim_nao]\nDeixa eu reformular: Tem complemento, tipo casa A ou B, apto, bloco ou loja?', 'Sim', H);
caso('rascunho e versão final na mesma linha: fica a versão final', () => {
  assert.ok(!r2.corrigir && !RASCUNHO.test(tudo(r2)), `«${tudo(r2)}» corrigir=${r2.corrigir}`);
  assert.ok(/casa a ou b/i.test(tudo(r2)), `perdeu a versão final: «${tudo(r2)}»`);
});

// Rascunho sem versão final depois: não há o que aproveitar com segurança → reescrita.
const r3 = rodar('Seu endereço é Rua Uruguaiana, nº 439?\n\n— não, aqui não cabe botão sim/não, vou aguardar a resposta em texto', '439', []);
caso('rascunho no fim, sem versão final: fica o que veio antes, sem o rascunho', () => {
  assert.ok(!RASCUNHO.test(tudo(r3)), `rascunho na fala: «${tudo(r3)}»`);
  assert.ok(/uruguaiana/i.test(tudo(r3)), `perdeu a fala: «${tudo(r3)}»`);
});
const r4 = rodar('Deixa eu reformular:', 'Sim', H);
caso('só o rascunho: pede reescrita', () => assert.ok(r4.corrigir && (r4.violacoes || []).some((x) => /rascunho/.test(x)), `corrigir=${r4.corrigir} violações=${(r4.violacoes || []).join(' | ')}`));

// O que NÃO pode mudar.
const r5 = rodar('Beleza, só confirmando: seu endereço é Rua Uruguaiana, Jardim Pérola, nº 439, em Governador Valadares?\n\n[BOTOES:sim_nao]', '439', []);
caso('confirmação do endereço continua com botões Sim/Não', () => {
  assert.ok(r5.interativo && r5.interativo.chave === 'sim_nao', `sem botões: ${JSON.stringify(r5.interativo)}`);
  assert.ok(!(r5.tags || {}).filtro_autocorrecao, 'marcou autocorreção sem ter');
});
const r6 = rodar('Tem complemento, tipo casa A ou B, apto, bloco ou loja?', 'Sim', H);
caso('pergunta de complemento normal passa igual', () => {
  assert.ok(!r6.corrigir && !r6.interativo && /tem complemento/i.test(r6.texto) && !(r6.tags || {}).filtro_autocorrecao, `«${r6.texto}»`);
});
console.log(falhas ? `\n${falhas} FALHA(S)` : '\ntudo verde');
process.exit(falhas ? 1 : 0);
