// NIOGEN | tests/ficha_gravar_venda_aviso.test.js — 15/12/2026 (Ricardo, L-1364: "a mensagem deveria sair imediatamente"):
// "Gravar venda" com o dia preenchido à mão mandava sem_aviso fixo, e a confirmação da instalação (0463) caía na cadência.
// Boleto/débito com a biometria validada → o banco avisa no clique. Cartão ou biometria não validada → sem aviso, como antes.
// O lado do banco está no cenário X181. Uso: node tests/ficha_gravar_venda_aviso.test.js
const fs = require('fs');
const src = fs.readFileSync(require('path').join(__dirname, '..', 'docs/assets/ficha.js'), 'utf8');
const ini = src.indexOf('    async os(fd) {');
const fim = src.indexOf('    async os_agendar(fd) {');
if (ini < 0 || fim < ini) { console.log('FALHOU: não achei o "Gravar venda" na ficha.js'); process.exit(1); }

async function grava(venda, campos) {
  let chamada = null;
  const acoes = new Function('d', 'NG', 'rodarMomento', 'return ({' + src.slice(ini, fim) + '});')(
    { v: venda }, { toast() {} }, async (qual, dados) => { chamada = { qual, dados }; return { ok: true }; });
  await acoes.os({ get: (k) => campos[k] || null });
  return chamada;
}
const dia = { os: '12639410', dia: '2026-12-15', periodo: '13:00' };
const casos = [
  ['L-1364: boleto + biometria validada → avisa na hora', { biometria_status: 'validada', forma_pagamento: 'boleto' }, { ...dia, forma: 'boleto' }, 'os_agendar', false],
  ['débito em conta + biometria validada → avisa na hora', { biometria_status: 'validada', forma_pagamento: 'boleto' }, { ...dia, forma: 'dacc' }, 'os_agendar', false],
  ['cartão escolhido agora → sem aviso (espera o cadastro do cartão)', { biometria_status: 'validada', forma_pagamento: 'boleto' }, { ...dia, forma: 'cartao' }, 'os_agendar', true],
  ['cartão já gravado na venda, forma vazia → sem aviso', { biometria_status: 'validada', forma_pagamento: 'cartao' }, dia, 'os_agendar', true],
  ['biometria pendente → sem aviso', { biometria_status: 'pendente', forma_pagamento: 'boleto' }, { ...dia, forma: 'boleto' }, 'os_agendar', true],
  ['sem o dia → só a OS', { biometria_status: 'validada', forma_pagamento: 'boleto' }, { os: '12639410', forma: 'boleto' }, 'os', undefined],
];
(async () => {
  let ruins = 0;
  for (const [nome, v, campos, qual, sem] of casos) {
    const c = await grava(v, campos);
    const ok = c && c.qual === qual && c.dados.sem_aviso === sem;
    if (!ok) ruins++;
    console.log((ok ? 'ok      ' : 'FALHOU  ') + nome + (ok ? '' : ' → ' + JSON.stringify(c)));
  }
  console.log(ruins ? `${ruins} de ${casos.length} falharam` : `${casos.length}/${casos.length} verdes`);
  process.exit(ruins ? 1 : 0);
})();
