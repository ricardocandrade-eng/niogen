// NIOGEN | tests/mari_n07_local_sem_credito.test.js | 07/12/2026 — Claude Code (varredura de 07/12, lote C).
// Sem API: node tests/mari_n07_local_sem_credito.test.js n8n/mari/n07_extrair.js
// Caso real: 06/12 13h28–14h52 a API ficou sem crédito e a Mari mandou "Tive uma instabilidade aqui" 11 vezes a 3 leads, sem
// chamar ninguém. Agora: erro que não passa com o reenvio (crédito, cobrança, chave) ou a 2ª falha seguida → uma frase e o time.
const fs = require('fs');
const code = fs.readFileSync(process.argv[2] || 'n8n/mari/n07_extrair.js', 'utf8');
let falhas = 0;
const ok = (cond, nome, extra) => { console.log(`${cond ? 'ok  ' : 'FALHOU'} ${nome}${extra ? ' — ' + extra : ''}`); if (!cond) falhas++; };

function rodar(respApi, historico, conversaExtra) {
  const nodes = {
    '5b · Motor': { ctx: { conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', planos: [], dentroHorario: true,
      conversa: Object.assign({ id: 'c1', etapa: 'planos', cidade: 'Cabo Frio', cep: '28900000', numero: '12', complemento: 'nenhum',
        elegibilidade: 'ok', dados: {} }, conversaExtra || {}), historico: [] } },
    '4 · Preparar': { consolidado: { mensagem: 'E como funciona no cartão', historico: historico || [] } },
    '6 · Claude': { usage: {} },
    '2 · Entrada': { modo: 'chatwoot' },
  };
  const $ = (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: n === '6r · Claude (correção)' ? false : !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
  const $input = { first: () => ({ json: respApi }) };
  const f = new Function('$', '$input', '$json', '$runIndex', 'Date', code);
  return f($, $input, {}, 0, Date)[0].json;
}

const SEM_CREDITO = { error: { message: 'Bad request', description: 'Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits.' } };
const SOBRECARGA = { error: { message: 'Overloaded', description: 'overloaded_error' } };
const FRASE_INST = 'Tive uma instabilidade aqui 😕 Pode me mandar sua última mensagem de novo?';

// 1. sem crédito, 1ª vez → já chama o time, não pede para reenviar
const a = rodar(SEM_CREDITO, [{ papel: 'lead', texto: 'oi' }, { papel: 'mari', texto: 'Oi! Me passa o CEP?' }]);
ok(!/instabilidade/i.test(a.texto), 'sem crédito: não pede para reenviar', a.texto);
ok(/nosso time/i.test(a.texto), 'sem crédito: diz que o time responde');
ok(a.handoff && a.handoff.motivo === 'pedido_humano', 'sem crédito: handoff pedido_humano', a.handoff && a.handoff.motivo);
ok(a.erro && /credit balance/.test(a.erro.mensagem), 'sem crédito: erro continua registrado');

// 2. sobrecarga, 1ª vez → mantém o pedido de reenvio, sem handoff
const b = rodar(SOBRECARGA, [{ papel: 'mari', texto: 'Oi! Me passa o CEP?' }]);
ok(/instabilidade/i.test(b.texto), 'sobrecarga 1ª: pede para reenviar', b.texto);
ok(!b.handoff, 'sobrecarga 1ª: sem handoff');

// 3. sobrecarga, 2ª seguida (última fala da Mari foi a frase) → não repete, chama o time
const c = rodar(SOBRECARGA, [{ papel: 'mari', texto: FRASE_INST }, { papel: 'lead', texto: 'E como funciona no cartão' }]);
ok(!/instabilidade/i.test(c.texto), 'sobrecarga 2ª: não repete a frase', c.texto);
ok(c.handoff && c.handoff.motivo === 'pedido_humano', 'sobrecarga 2ª: handoff');

// 4. cliente instalado (pós-venda) sem crédito → o time é chamado pelo bloco do pós-venda
const d = rodar(SEM_CREDITO, [], { status: 'handoff_realizado', pos_venda: true, venda_id: 'v1' });
ok(!/instabilidade/i.test(d.texto), 'pós-venda sem crédito: sem pedido de reenvio', d.texto);

// 5. resposta normal → nada muda
const e = rodar({ content: [{ type: 'text', text: 'Pode ser no cartão de crédito, sim 😊 Quer que eu te explique como funciona?' }], usage: { input_tokens: 10, output_tokens: 5 }, stop_reason: 'end_turn' }, []);
ok(!e.erro && !e.handoff && /cart/i.test(e.texto), 'resposta normal: sem erro e sem handoff', e.texto);

console.log(falhas ? `\n${falhas} FALHA(S)` : '\ntodos ok');
process.exit(falhas ? 1 : 0);
