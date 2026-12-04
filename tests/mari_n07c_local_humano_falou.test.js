// NIOGEN | tests/mari_n07c_local_humano_falou.test.js | 04/12/2026 — Claude Code / Opus 5.5 (migration 0485, pós-venda 1/4)
// Sem API: node tests/mari_n07c_local_humano_falou.test.js
// Confere o nó "7c · Anti-duplicata" com o que o 7b passa a ler (mari_conferir_envio) e com o formato antigo (mari_turnos):
//   - sem nada → envia; pendente novo do cliente → aborta SEM motivo (as mensagens voltam para a fila, como antes);
//   - 'humano_falou' → aborta COM motivo (a resposta morre e as mensagens não voltam); pendente + humano → vale o pendente;
//   - formato antigo (só {id}) → igual a antes; e a montagem da URL do 7b e do corpo do 7f no deploy_mari.py.
const fs = require('fs');
const assert = require('assert');
const COD = fs.readFileSync('n8n/mari/n07c_duplicata.js', 'utf8');
const EXTRAIR = { conversaId: 'c1', turnoIds: [101, 102], texto: 'resposta' };

function no7c(linhas) {
  const $ = (n) => ({ first: () => ({ json: n === '7 · Extrair' ? EXTRAIR : {} }), isExecuted: n === '7 · Extrair' });
  const $input = { all: () => linhas.map((j) => ({ json: j })) };
  return new Function('$', '$input', COD)($, $input)[0].json;
}

let falhas = 0;
function caso(nome, fn) {
  try { fn(); console.log('ok  ', nome); } catch (e) { falhas++; console.log('FALHA', nome, '\n     ', e.message); }
}

caso('sem nada no meio-tempo: envia', () => {
  const r = no7c([{}]);   // alwaysOutputData: item vazio quando o 7b volta []
  assert.strictEqual(r.abortar, false); assert.strictEqual(r.abortarMotivo, null);
});
caso('mensagem nova do cliente: aborta sem motivo (volta para a fila)', () => {
  const r = no7c([{ id: 103, papel: 'lead' }]);
  assert.strictEqual(r.abortar, true); assert.strictEqual(r.abortarMotivo, null); assert.strictEqual(r.pendentesNovas, 1);
});
caso('pessoa do time falou: aborta com humano_falou', () => {
  const r = no7c([{ id: 0, papel: 'humano_falou' }]);
  assert.strictEqual(r.abortar, true); assert.strictEqual(r.abortarMotivo, 'humano_falou'); assert.strictEqual(r.pendentesNovas, 0);
});
caso('cliente e pessoa no meio-tempo: vale o pendente (a execução mais nova decide)', () => {
  const r = no7c([{ id: 103, papel: 'lead' }, { id: 0, papel: 'humano_falou' }]);
  assert.strictEqual(r.abortar, true); assert.strictEqual(r.abortarMotivo, null);
});
caso('formato antigo do 7b (só id): igual a antes', () => {
  const r = no7c([{ id: 103 }]);
  assert.strictEqual(r.abortar, true); assert.strictEqual(r.abortarMotivo, null);
});
caso('a resposta original segue junto (texto e turnos)', () => {
  const r = no7c([{}]);
  assert.strictEqual(r.texto, 'resposta'); assert.deepStrictEqual(r.turnoIds, [101, 102]);
});
caso('deploy_mari.py: 7b lê mari_conferir_envio com o 1º turno; 7f manda o motivo', () => {
  const py = fs.readFileSync('n8n/deploy_mari.py', 'utf8');
  assert.ok(py.includes('/rest/v1/rpc/mari_conferir_envio?p_conversa='), '7b não lê mari_conferir_envio');
  assert.ok(py.includes("'&p_desde_turno=' + Math.min(...$json.turnoIds)"), '7b sem p_desde_turno');
  assert.ok(py.includes('p_motivo: $json.abortarMotivo || null'), '7f sem p_motivo');
});
caso('11 · Saída explica o descarte por humano_falou', () => {
  const js = fs.readFileSync('n8n/mari/n11_saida.js', 'utf8');
  assert.ok(js.includes("m === 'humano_falou'"));
});

if (falhas) { console.log(`\n${falhas} falha(s)`); process.exit(1); }
console.log('\ntodos verdes');
