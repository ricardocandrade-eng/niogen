// NIOGEN | tests/mari_n02_local_caixa_disparo.test.js | 02/12/2026 — Claude Code (0466: a Mari atende no número do disparo)
// Sem API: node tests/mari_n02_local_caixa_disparo.test.js
// Ricardo, 02/12: "Vamos fazer as fases 2 e 4 de uma vez". A caixa 162399 do Chatwoot é o número do disparo da Fila Vero
// (+55 32 2888-0150, phone_number_id 1124589070738034). O 2 · Entrada passa a aceitar essa caixa e manda adiante o número da
// caixa (config.PNID), que os nós da Graph API (digitando, botões, #zerar) usam. Outra caixa continua descartada em silêncio.
// Telefones e nomes inventados.
const fs = require('fs');
const assert = require('assert');
const n02 = fs.readFileSync('n8n/mari/n02_entrada.js', 'utf8');

function entrada(caixa, extra = {}) {
  const body = {
    event: 'message_created', account: { id: 195428 }, inbox: { id: caixa },
    id: 501, content: 'Quero ver a oferta', message_type: 'incoming', source_id: 'wamid.TESTE1',
    sender: { id: 9, name: 'Ana Teste', phone_number: '+5532999820001', type: 'contact' },
    conversation: { id: 7001, inbox_id: caixa, status: 'open', meta: { sender: { id: 9, name: 'Ana Teste', phone_number: '+5532999820001' } } },
    ...extra,
  };
  const nodes = { '1c · Webhook Chatwoot': { headers: { 'x-chatwoot-signature': 'sha256=' + 'a'.repeat(64) }, body } };
  const $ = (n) => {
    if (!(n in nodes)) throw new Error(`nó ${n} não executou`);
    return { first: () => ({ json: nodes[n] }), isExecuted: true, all: () => [{ json: nodes[n] }] };
  };
  const sd = { _modoMari: 'chatwoot' };
  const r = new Function('$', '$getWorkflowStaticData', '$input', '$json', n02)($, () => sd, { first: () => ({ json: {} }) }, {});
  return r;
}

let falhas = 0;
function caso(nome, f) { try { f(); console.log(`ok  ${nome}`); } catch (e) { falhas++; console.log(`FALHOU  ${nome}: ${e.message}`); } }

caso('caixa 162399 (número do disparo) entra e leva o número dela', () => {
  const r = entrada(162399);
  assert.strictEqual(r.length, 1);
  const j = r[0].json;
  assert.strictEqual(j.encerrar, false);
  assert.strictEqual(j.telefone, '5532999820001');
  assert.strictEqual(j.texto, 'Quero ver a oferta');
  assert.strictEqual(j.chatwootConversationId, '7001');
  assert.strictEqual(j.config.CAIXA, '162399');
  assert.strictEqual(j.config.PNID, '1124589070738034');
  assert.strictEqual(j.wamid, 'wamid.TESTE1');
});
caso('caixa 153431 (número da Mari) segue como antes, com o número da Mari', () => {
  const j = entrada(153431)[0].json;
  assert.strictEqual(j.config.CAIXA, '153431');
  assert.strictEqual(j.config.PNID, '1342993658907403');
  assert.strictEqual(j.config.CHATWOOT_NIO_INBOX, '153431');
});
// 0467 (Ricardo, 02/12: "coloca o número na conversa e nas listas"): a caixa vai no p_msg do espelho → conversa_caixa.
caso('a caixa segue no p_msg do espelho (mensagem criada), 0150 e 1265', () => {
  assert.strictEqual(entrada(162399)[0].json.cwStatus.p_msg.caixa, '162399');
  assert.strictEqual(entrada(153431)[0].json.cwStatus.p_msg.caixa, '153431');
});
caso('a caixa segue no p_msg do espelho (mensagem atualizada: entregue/lida)', () => {
  const r = entrada(162399, { event: 'message_updated', status: 'delivered' });
  assert.strictEqual(r[0].json.soStatus, true);
  assert.strictEqual(r[0].json.cwStatus.p_msg.caixa, '162399');
});
caso('outra caixa da conta continua descartada em silêncio', () => {
  assert.deepStrictEqual(entrada(99999), []);
});
caso('outra conta continua descartada, mesmo com a caixa do disparo', () => {
  assert.deepStrictEqual(entrada(162399, { account: { id: 1 } }), []);
});

console.log(falhas ? `\n${falhas} falha(s)` : '\ntodos ok');
process.exit(falhas ? 1 : 0);
