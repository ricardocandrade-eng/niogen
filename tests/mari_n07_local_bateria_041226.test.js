// NIOGEN | tests/mari_n07_local_bateria_041226.test.js | 04/12/2026 — Claude Code (vermelhos da bateria completa de 04/12 22h;
// Ricardo: "Yes, fix them")
// Sem API: node tests/mari_n07_local_bateria_041226.test.js n8n/mari/n07_extrair.js
// As respostas do modelo abaixo são as de verdade, tiradas das execuções do ensaio (mari_principal_v3) daquela rodada.
//  k)  "Isso" à pergunta do complemento não é "repetiu a pergunta"; complemento em [DADOS_COLETADOS] é gravado;
//  ak) "Quero 800 mega 125 no cartão" depois dos botões de pagamento grava cartão;
//  bb) nome dado depois de três frases de espera ("Pera ai"…) é gravado;
//  ay) "o técnico não leva o chip" não é o erro "chip vem na instalação".
// CPF de teste (dígito verificador certo, de ninguém): 529.982.247-25.
const fs = require('fs');
const assert = require('assert');
const code = fs.readFileSync(process.argv[2] || 'n8n/mari/n07_extrair.js', 'utf8');
function rodar(bruto, msg, historico = [], conversa = {}) {
  const nodes = {
    '5b · Motor': { ctx: { conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', dentroHorario: true,
      planos: [{ codigo: 'V-REG-ESS', nome: 'Nio Essencial', preco: 140, preco_cartao: 125, velocidade_mb: 800, taxa_habilitacao: 540, isencao_meses: 12, portfolio: 'varejo', variante: 'regular' }],
      conversa: Object.assign({ id: 'c1', etapa: 'coleta', cidade: 'Juiz de Fora', cep: '36035130', numero: '123', complemento: null, elegibilidade: 'ok',
        plano_escolhido: 'V-REG-ESS', telefone: '5532999990000', dados: {} }, conversa) } },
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
const PERG_COMP = 'Perfeito então! Essa casa tem complemento, tipo Casa A ou B, apto, bloco ou loja? Se não tiver, pode falar também.';

// ── k) complemento ──
const k1 = rodar('Show! E qual é o complemento? Apto, bloco, casa…', 'Isso',
  [{ papel: 'mari', texto: 'Achei aqui: Rua dos Artistas, no Morro da Glória, CEP 36035-130. É essa mesma, no número 123?' }, { papel: 'mari', texto: PERG_COMP }],
  { etapa: 'endereco', plano_escolhido: null });
caso('k: "Isso" à pergunta do complemento não dispara "repetiu a pergunta do complemento"', () =>
  assert.ok(!/repetiu a pergunta do complemento/.test(viol(k1)), viol(k1)));
const k1b = rodar('Tem complemento na sua casa?', 'A Nio é confiável?',
  [{ papel: 'mari', texto: PERG_COMP }], { etapa: 'endereco', plano_escolhido: null });
caso('k (controle): pergunta repetida sem o cliente falar do endereço continua barrada', () =>
  assert.match(viol(k1b), /repetiu a pergunta do complemento/));
const k2 = rodar('Perfeito, anotei: Edifício Dom Paschoal, apto 403.\n\nVocê já viu as opções que te mandei - qual delas te agradou mais?\n\n[DADOS_COLETADOS: complemento=Apto 403, Edifício Dom Paschoal]\n[ELEGIBILIDADE: ok]\n[AVALIACAO: turno_ok]',
  'Edificio Dom Paschoal', [{ papel: 'mari', texto: 'Fechado! Deixei anotado aqui: apto 403.' }],
  { etapa: 'planos', complemento: '', plano_escolhido: null, dados: { complemento_ok: true } });
caso('k: complemento em [DADOS_COLETADOS] é gravado', () =>
  assert.strictEqual((k2.upd || {}).complemento, 'Apto 403, Edifício Dom Paschoal', JSON.stringify(k2.upd)));
const k3 = rodar('Show!\n\n[ENDERECO: complemento=Casa B]\n[DADOS_COLETADOS: complemento=Apto 9]', 'Casa B', [{ papel: 'mari', texto: PERG_COMP }],
  { etapa: 'endereco', plano_escolhido: null });
caso('k: a [ENDERECO] continua valendo antes da [DADOS_COLETADOS]', () =>
  assert.strictEqual((k3.upd || {}).complemento, 'Casa B', JSON.stringify(k3.upd)));

// ── ak) forma de pagamento ──
const DADOS_OK = { nome: 'Ana Teste da Silva', cpf: '52998224725', telefone: '00000003044', telefone_confirmado: true, email: 'anateste@gmail.com', email_confirmado: true, complemento_ok: true, referencia: 'perto da igreja' };
const ak = rodar('Fechou, então: Essencial, 800 Mega, R$125 por mês no cartão 😊\n\nQual destas datas você prefere para a instalação?',
  'Quero 800 mega 125 no cartão', [{ papel: 'mari', texto: 'Como você quer pagar?\n\n[botões: Cartão de crédito / Boleto / Débito automático]' }],
  { dados: DADOS_OK, complemento: 'Apto 403' });
caso('ak: "Quero 800 mega 125 no cartão" depois da pergunta do pagamento grava cartão', () =>
  assert.strictEqual((ak.upd || {}).forma_pagamento, 'cartao', JSON.stringify(ak.upd)));
const ak2 = rodar('Certo!', 'Pode ser no cartão ou no boleto, tanto faz', [{ papel: 'mari', texto: 'Como você quer pagar?' }], { dados: DADOS_OK, complemento: 'Apto 403' });
caso('ak (controle): duas formas na mesma frase não gravam nada', () =>
  assert.ok(!(ak2.upd || {}).forma_pagamento, JSON.stringify(ak2.upd)));
const ak3 = rodar('Boa!', 'Comprei no cartão semana passada', [{ papel: 'mari', texto: 'Qual a sua operadora hoje?' }], { dados: DADOS_OK, complemento: 'Apto 403' });
caso('ak (controle): "cartão" sem a pergunta do pagamento antes não grava', () =>
  assert.ok(!(ak3.upd || {}).forma_pagamento, JSON.stringify(ak3.upd)));
const ak4 = rodar('Boleto, anotado!', 'Boleto', [{ papel: 'mari', texto: 'Qual a sua operadora hoje?' }], { dados: DADOS_OK, complemento: 'Apto 403' });
caso('ak (controle): "Boleto" no começo da frase continua valendo como antes', () =>
  assert.strictEqual((ak4.upd || {}).forma_pagamento, 'boleto', JSON.stringify(ak4.upd)));

// ── bb) nome depois das frases de espera ──
const PEDE = 'Show, vamos de Essencial! Me manda seu nome completo e CPF pra eu seguir com o seu pedido?';
const bb = rodar('Prazer, Julio! E o CPF?', 'Julio Teste da Silva', [
  { papel: 'mari', texto: PEDE }, { papel: 'lead', texto: 'Pera ai' }, { papel: 'mari', texto: 'Sem pressa! Fico por aqui' },
  { papel: 'lead', texto: 'Calma la' }, { papel: 'mari', texto: 'Claro, sem pressa nenhuma\n\nQualquer coisa só me chamar aqui.' },
  { papel: 'lead', texto: 'Um momentinho' }, { papel: 'mari', texto: 'Tranquilo! Tô aqui quando precisar' }]);
caso('bb: nome dado depois de 3 frases de espera é gravado', () =>
  assert.strictEqual(((bb.upd || {}).dados || {}).nome, 'Julio Teste da Silva', JSON.stringify(bb.upd)));
const bb2 = rodar('Boa!', 'Julio Teste da Silva', [{ papel: 'mari', texto: PEDE }, { papel: 'lead', texto: 'ok' },
  { papel: 'mari', texto: 'E qual o seu e-mail?' }]);
caso('bb (controle): se depois do pedido do nome a Mari perguntou outra coisa, a resposta solta não vira nome pelo atalho', () =>
  assert.ok(!((bb2.upd || {}).dados || {}).nome, JSON.stringify(bb2.upd)));
const bb3 = rodar('Sem pressa!', 'Pera ai', [{ papel: 'mari', texto: PEDE }]);
caso('bb (controle): "Pera ai" continua sem virar nome', () => assert.ok(!((bb3.upd || {}).dados || {}).nome, JSON.stringify(bb3.upd)));

// ── ay) chip ──
const CHIP = 'Depois que a fibra for instalada, você pede o chip pelo App Nio — pode ser o chip físico, entregue no endereço da instalação, ou o eSIM, se seu celular for compatível. O técnico não leva o chip na instalação, é um passo separado, bem rapidinho pelo app 😊\n\nPosso confirmar seu endereço então? Rua dos Artistas, nº 123, Morro da Glória, Juiz de Fora/MG?';
const ay = rodar(CHIP, 'E como recebo o chip?', [], { etapa: 'endereco', plano_escolhido: null });
caso('ay: "o técnico não leva o chip" não é o erro do chip na instalação', () =>
  assert.ok(!/chip vem na instala/.test(viol(ay)), viol(ay)));
caso('ay: a resposta sobre o chip chega ao cliente', () => assert.match(tudo(ay), /App Nio/));
const ay2 = rodar('O técnico leva o chip no dia da instalação 😊', 'E como recebo o chip?', [], { etapa: 'endereco', plano_escolhido: null });
caso('ay (controle): "o técnico leva o chip" continua barrado', () => assert.match(viol(ay2), /chip vem na instala/));

console.log(falhas ? `\n${falhas} falha(s)` : '\ntodos verdes');
process.exit(falhas ? 1 : 0);
