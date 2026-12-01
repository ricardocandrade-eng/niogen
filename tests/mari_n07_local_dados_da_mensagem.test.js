// NIOGEN | tests/mari_n07_local_dados_da_mensagem.test.js | 01/12/2026 — Claude Code (caso L-665, Ricardo: "a Mari não gravou
// na ficha o nome e o CPF do cliente, tive que fazer na mão")
// Sem API: node tests/mari_n07_local_dados_da_mensagem.test.js n8n/mari/n07_extrair.js
// 01/12 11h31 (L-665): ao pedido de "nome completo e CPF" o cliente mandou o nome numa linha e o CPF na outra, com ponto no
// lugar do hífen. O modelo respondeu "Perfeito! Agora só um e-mail pra contato?" SEM a marca [DADOS_COLETADOS]: nome e CPF
// ficaram fora da ficha, o crédito não saiu e a conversa foi até a data de instalação sem CPF.
// CPF de teste (dígito verificador certo, de ninguém): 529.982.247-25.
const fs = require('fs');
const assert = require('assert');
const code = fs.readFileSync(process.argv[2] || 'n8n/mari/n07_extrair.js', 'utf8');
function rodar(bruto, msg, historico = [], dadosConv = {}) {
  const nodes = {
    '5b · Motor': { ctx: { conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', dentroHorario: true,
      planos: [{ codigo: 'V-REG-FIBRA', nome: 'Nio Fibra', preco: 110, preco_cartao: 95, velocidade_mb: 600, taxa_habilitacao: 540, isencao_meses: 12, portfolio: 'varejo', variante: 'regular' }],
      conversa: { id: 'c1', etapa: 'coleta', cidade: 'Juiz de Fora', cep: '36035130', numero: '123', complemento: '', elegibilidade: 'ok',
        plano_escolhido: 'V-REG-FIBRA', telefone: '5532999990000', dados: Object.assign({ complemento_ok: true }, dadosConv) } } },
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
const dadosDe = (r) => Object.assign({}, (r.upd || {}).dados || {});
const PEDIU = [{ papel: 'mari', texto: 'Combinado, então: Nio Fibra por R$110 (R$95 no cartão) 😊\n\nAgora me manda seu nome completo e CPF que eu já adianto aqui.\n\nSeus dados são usados só pro seu pedido com a Nio.' }];
const SEM_MARCA = 'Perfeito!\n\nAgora só um e-mail pra contato?';

const r1 = rodar(SEM_MARCA, 'Fulano de Souza Teste \n529.982.247.25', PEDIU);
caso('L-665: CPF com ponto no lugar do hífen é gravado sem a marca do modelo', () => assert.strictEqual(dadosDe(r1).cpf, '52998224725', `dados: ${JSON.stringify(dadosDe(r1))}`));
caso('L-665: o nome da mesma mensagem é gravado', () => {
  assert.strictEqual(dadosDe(r1).nome, 'Fulano de Souza Teste', `dados: ${JSON.stringify(dadosDe(r1))}`);
  assert.strictEqual((r1.upd || {}).nome_confiavel, true, 'nome_confiavel não foi marcado');
});
const r2 = rodar(SEM_MARCA, 'Fulano de Souza Teste, CPF 529 982 247 25', PEDIU);
caso('CPF com espaços, na mesma linha do nome', () => { assert.strictEqual(dadosDe(r2).cpf, '52998224725'); assert.strictEqual(dadosDe(r2).nome, 'Fulano de Souza Teste'); });
const r3 = rodar(SEM_MARCA, 'meu nome é Fulano de Souza Teste\n52998224725', PEDIU);
caso('CPF só com dígitos e "meu nome é"', () => { assert.strictEqual(dadosDe(r3).cpf, '52998224725'); assert.strictEqual(dadosDe(r3).nome, 'Fulano de Souza Teste'); });

// O que NÃO pode mudar.
const r4 = rodar('Anotado, Beltrana!\n\nAgora só um e-mail pra contato?\n\n[DADOS_COLETADOS: nome=Beltrana Teste da Silva; cpf=529.982.247-25]', 'Fulano de Souza Teste \n529.982.247.25', PEDIU);
caso('com a marca do modelo, vale a marca', () => assert.strictEqual(dadosDe(r4).nome, 'Beltrana Teste da Silva'));
const r5 = rodar(SEM_MARCA, 'Fulano de Souza Teste \n529.982.247.26', PEDIU);
caso('CPF com dígito verificador errado não é gravado', () => assert.ok(!dadosDe(r5).cpf, `gravou ${dadosDe(r5).cpf}`));
const r7 = rodar(SEM_MARCA, 'Fulano de Souza Teste \n529.982.247.25', PEDIU, { nome: 'Titular Ja Gravado', cpf: '52998224725' });
caso('ficha que já tem nome e CPF não é sobrescrita', () => assert.ok(!dadosDe(r7).nome || dadosDe(r7).nome === 'Titular Ja Gravado', `trocou o nome: ${dadosDe(r7).nome}`));
console.log(falhas ? `\n${falhas} FALHA(S)` : '\ntudo verde');
process.exit(falhas ? 1 : 0);
