// NIOGEN | tests/mari_local_comeca_pela_mari.test.js | 03/12/2026 — Claude Code / Opus 5.5 (caso L-185, Fila Vero)
// Sem API: node tests/mari_local_comeca_pela_mari.test.js
// Ricardo, 03/12: "Falha gravíssima da Mari no lead: L-185". A conversa começou com mensagens NOSSAS (template da Fila Vero e
// três retomadas); o cliente só escreveu depois: "Essa i.a ficou bonita em rs". O 5b · Motor tirava do começo tudo o que não era
// do cliente (a API exige começar pelo cliente) — o Claude recebeu SÓ essa frase, sem saber que tinha escrito ao cliente, leu o elogio
// como dito por quem escreveu o prompt e respondeu como o Claude: "É um prompt bem maduro… guard-rails… Bloco 4b… eu não sou a Mari".
// Confere, rodando o código dos nós como o n8n roda:
//  - "5b · Motor": conversa que começa pela Mari mantém as mensagens dela (e a nota da Fila Vero), abrindo com uma linha do sistema;
//  - "7 · Extrair": fala que sai do papel (prompt, guard-rail, Anthropic, "sou o Claude", "não sou a Mari") é violação — vai para a
//    correção e, se repetir, para o texto neutro. "Bloco 4, apto 12" (endereço) não é violação.
const fs = require('fs');
const assert = require('assert');
const MOTOR = fs.readFileSync('n8n/mari/n05b_motor.js', 'utf8').replace('__MODELO__', "'modelo-teste'").replace('__HIST_MAX__', '30');
const EXTRAIR = fs.readFileSync('n8n/mari/n07_extrair.js', 'utf8');
const BASE = { id: 'c1', status: 'ativo', etapa: 'abertura', origem: 'fila_vero', dados: { telefone: '11999990000', telefone_confirmado: true } };
const NOTA_FV = '[Fila Vero: cliente antigo da equipe tocou em "Quero ver a oferta" e não escreveu — a Mari mandou o template nio_fv_clique.]';
const TEMPLATE = 'Oi, Ana! Aqui é a Mari, da Nio 👋 Vi que você abriu a oferta da internet fibra com preço congelado até 2030. Quer que eu veja agora se ela chega no seu endereço?';
const HIST = [
  { papel: 'sistema', texto: NOTA_FV },
  { papel: 'mari', texto: TEMPLATE },
  { papel: 'sistema', texto: '[Saída "Sem resposta" registrada no NIOGEN]' },
  { papel: 'mari', texto: 'Oi, tudo bem! Aqui é a Mari, da Nio 👋\n\nVi que a gente começou a conversar sobre internet fibra e parou no meio. Quer retomar?' },
  { papel: 'mari', texto: 'Oi, tudo bem! É a Mari, da Nio.\n\nComo não conseguimos conversar, vou encerrar seu atendimento por aqui pra não te incomodar.' },
];
const MSG = 'Essa i.a ficou bonita em rs';

function motor(msg, hist) {
  const nodes = {
    '4b · Supabase contexto': { conversa: Object.assign({}, BASE), planos: [] },
    '4 · Preparar': { consolidado: { mensagem: msg, historico: hist, n_mensagens: 1 } },
    '5a · Conteúdo Mari': { promptVersao: 'mari_v7', promptBase: 'base' },
    '4c · Supabase interativo': { cartoes: [], textos: {}, cidades: [{ cidade: 'Juiz de Fora', cluster: 'regular' }], planos_cidade: {} },
  };
  const $ = (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
  return new Function('$', '$input', '$json', '$runIndex', '$getWorkflowStaticData', MOTOR)($, { first: () => ({ json: {} }) }, {}, 0, () => ({}))[0].json;
}
function extrair(bruto, msg) {
  const nodes = {
    '5b · Motor': { ctx: { conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', dentroHorario: true, planos: [],
      conversa: Object.assign({}, BASE) } },
    '4 · Preparar': { consolidado: { mensagem: msg || MSG, historico: HIST } },
    '2 · Entrada': { modo: 'chatwoot' },
  };
  const $ = (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
  const $input = { first: () => ({ json: { content: [{ type: 'text', text: bruto }], usage: {}, stop_reason: 'end_turn' } }) };
  return new Function('$', '$input', '$json', '$runIndex', EXTRAIR)($, $input, {}, 0)[0].json;
}
let falhas = 0;
function caso(nome, f) { try { f(); console.log(`ok  ${nome}`); } catch (e) { falhas++; console.log(`FALHOU  ${nome}: ${e.message}`); } }
const papel = (r) => (r.violacoes || []).filter((x) => /fora do papel/.test(x));

caso('motor: conversa que começa pela Mari mantém as mensagens dela', () => {
  const msgs = motor(MSG, HIST).messages || [];
  assert.ok(msgs.length, 'sem mensagens');
  assert.strictEqual(msgs[0].role, 'user', 'a 1ª mensagem precisa ser do lado do cliente (regra da API)');
  const tudo = msgs.map((m) => (typeof m.content === 'string' ? m.content : JSON.stringify(m.content))).join('\n');
  assert.ok(tudo.includes('Vi que você abriu a oferta da internet fibra'), `o template da Fila Vero sumiu: ${tudo.slice(0, 300)}`);
  assert.ok(tudo.includes('Fila Vero'), 'a nota da Fila Vero (feita para o modelo) sumiu');
  assert.strictEqual(msgs[msgs.length - 1].role, 'user');
  assert.ok(msgs[msgs.length - 1].content.includes(MSG), 'a mensagem nova é a última');
  for (let i = 1; i < msgs.length; i++) assert.notStrictEqual(msgs[i].role, msgs[i - 1].role, 'papéis precisam alternar');
});
caso('motor: conversa que começa pelo cliente não muda', () => {
  const msgs = motor('quero ver os planos', [{ papel: 'lead', texto: 'Oi' }, { papel: 'mari', texto: 'Oi! Me passa o CEP?' }]).messages || [];
  assert.strictEqual(msgs[0].role, 'user');
  assert.strictEqual(msgs[0].content, 'Oi');
  assert.strictEqual(msgs.length, 3);
});
caso('extrair: a resposta do L-185 (fora do papel) é violação', () => {
  const r = extrair('Obrigado!\n\nDá pra ver que foi muito trabalho de refinamento — guard-rails pensados pra casos específicos. '
    + 'É um prompt bem maduro.\n\nPercebi uma sobreposição entre o Bloco 4b (objeções) e o guard-rail 6.\n\n'
    + 'Devo esclarecer: eu não sou a Mari — sou o Claude, assistente da Anthropic.');
  assert.ok(papel(r).length, `não barrou: ${JSON.stringify(r.violacoes)}`);
});
caso('extrair: só "sou o Claude, da Anthropic" também é violação', () => {
  assert.ok(papel(extrair('Na verdade eu sou o Claude, um assistente de IA da Anthropic.')).length);
});
caso('extrair: agradecer o elogio como a Mari não é violação', () => {
  const r = extrair('Haha, obrigada, Ana! 😊 Quer que eu veja agora se a fibra da Nio chega no seu endereço? Me passa o CEP.');
  assert.ok(!papel(r).length, JSON.stringify(r.violacoes));
});
caso('extrair: "Bloco 4, apto 12" (endereço) não é violação', () => {
  const r = extrair('Anotei: Bloco 4, apto 12. Está certo?', 'bloco 4 apto 12');
  assert.ok(!papel(r).length, JSON.stringify(r.violacoes));
});
console.log(falhas ? `\n${falhas} caso(s) com falha` : '\ntudo verde');
process.exit(falhas ? 1 : 0);
