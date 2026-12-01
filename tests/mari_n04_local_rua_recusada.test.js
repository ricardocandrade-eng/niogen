// NIOGEN | tests/mari_n04_local_rua_recusada.test.js | 01/12/2026 — Claude Code (caso L-665, Ricardo: "Sim, pede o CEP")
// Sem API e sem internet: node tests/mari_n04_local_rua_recusada.test.js n8n/mari/n04_preparar.js
// 01/12 11h23–11h26 (L-665): cliente de Teresina/PI escreveu "Rua gama 364", depois o CEP como "64005.430" (ponto no lugar do
// hífen — não foi lido). A Mari buscou a rua em Juiz de Fora, achou UMA ("Rua Inácio da Gama… CEP 36070-420") e perguntou "É
// essa mesma?". O cliente: "Não" e, em seguida, "CEP e esse" (o dele). O 4 · Preparar releu o CEP da fala antiga da Mari e a
// venda seguiu na rua de Juiz de Fora. O que vale: (1) CEP com ponto é lido; (2) rua recusada nunca volta como endereço.
// O ViaCEP é simulado.
const fs = require('fs');
const assert = require('assert');
const code = fs.readFileSync(process.argv[2] || 'n8n/mari/n04_preparar.js', 'utf8');
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
const CEPS = {
  64005430: { cep: '64005-430', logradouro: 'Rua Gama', complemento: '', bairro: 'São Joaquim', localidade: 'Teresina', uf: 'PI' },
  36070420: { cep: '36070-420', logradouro: 'Rua Inácio da Gama', complemento: '', bairro: 'Nossa Senhora de Lourdes', localidade: 'Juiz de Fora', uf: 'MG' },
};
async function rodar(msg, conv, historico) {
  const ctx = { helpers: { httpRequest: async ({ url }) => {
    const c = (url.match(/\/ws\/(\d{8})\/json/) || [])[1];
    if (c) return CEPS[c] || { erro: true };
    return /gama/i.test(decodeURIComponent(url)) ? [CEPS[36070420]] : [];
  } } };
  const $input = { first: () => ({ json: { mensagem: msg, historico: historico || [],
    conversa: Object.assign({ id: 'c1', etapa: 'endereco', origem: 'meta_ads', dados: {} }, conv) } }) };
  return (await new AsyncFunction('$input', code).call(ctx, $input))[0].json;
}
let falhas = 0;
async function caso(nome, f) {
  try { await f(); console.log(`ok  ${nome}`); } catch (e) { falhas++; console.log(`FALHOU  ${nome}: ${e.message}`); }
}
const ACHEI = 'Achei aqui: Rua Inácio da Gama, Nossa Senhora de Lourdes, CEP 36070-420.\n\nÉ essa mesma, no número 364?';
const PEDE = 'Opa, então me ajuda: qual é o CEP certo da sua rua?';
const H = [
  { papel: 'lead', texto: 'Rua gama 364' }, { papel: 'lead', texto: 'Bairro São Joaquim' },
  { papel: 'mari', texto: 'Deixa eu só confirmar aqui — você consegue me passar o CEP dessa rua?' },
];

(async () => {
  await caso('L-665: "64005.430" (ponto no lugar do hífen) é lido como CEP', async () => {
    const o = await rodar('64005.430', { numero: '364' }, H);
    assert.strictEqual(o.p_cep, '64005430', `p_cep = ${o.p_cep}`);
  });
  await caso('L-665: depois do "Não", "CEP e esse" não devolve a rua recusada', async () => {
    const hist = [...H.slice(0, 2), { papel: 'mari', texto: ACHEI }, { papel: 'lead', texto: 'Não' }, { papel: 'mari', texto: PEDE }];
    const o = await rodar('CEP e esse', { numero: '364', dados: { opcoes_rua_recusadas: 'rua gama' } }, hist);
    assert.notStrictEqual(o.p_cep, '36070420', 'a rua recusada voltou como endereço do cliente');
  });
  await caso('L-665: com o CEP do cliente no histórico, é ele que vale depois da recusa', async () => {
    const hist = [...H, { papel: 'lead', texto: '64005.430' }, { papel: 'mari', texto: ACHEI }, { papel: 'lead', texto: 'Não' }, { papel: 'mari', texto: PEDE }];
    const o = await rodar('CEP e esse', { numero: '364', dados: { opcoes_rua_recusadas: 'rua gama' } }, hist);
    assert.strictEqual(o.p_cep, '64005430', `p_cep = ${o.p_cep}`);
  });
  // O que NÃO pode mudar.
  await caso('sem recusa, o "sim" à rua única continua valendo', async () => {
    const hist = [...H.slice(0, 2), { papel: 'mari', texto: ACHEI }];
    const o = await rodar('Sim', { numero: '364', dados: { opcoes_rua: [{ rua: 'Rua Inácio da Gama', bairro: 'Nossa Senhora de Lourdes', cep: '36070-420' }] } }, hist);
    assert.strictEqual(o.p_cep, '36070420', `p_cep = ${o.p_cep}`);
  });
  await caso('pedaço de CPF não vira CEP', async () => {
    const o = await rodar('meu cpf é 529.982.247.25', {}, []);
    assert.ok(!o.p_cep, `p_cep = ${o.p_cep}`);
  });
  console.log(falhas ? `\n${falhas} FALHA(S)` : '\ntudo verde');
  process.exit(falhas ? 1 : 0);
})();
