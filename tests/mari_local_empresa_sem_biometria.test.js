// NIOGEN | tests/mari_local_empresa_sem_biometria.test.js | 16/12/2026 — Claude Code (casos L-622 e L-1376; Ricardo: "para Empresa, o
// portal não envia link para biometria" → "Pode consertar a Mari para não falar de biometria com empresa").
// Sem API: node tests/mari_local_empresa_sem_biometria.test.js — roda o 5b · Motor e o 7 · Extrair como o n8n roda.
const fs = require('fs');
const assert = require('assert');
const DIR = process.argv[2] || 'n8n/mari';
const MOTOR = fs.readFileSync(`${DIR}/n05b_motor.js`, 'utf8').replace('__MODELO__', "'modelo-teste'").replace('__HIST_MAX__', '0');
const EXTRAIR = fs.readFileSync(`${DIR}/n07_extrair.js`, 'utf8');
const P = (codigo, nome, portfolio, velocidade_mb, preco, preco_cartao) => ({ codigo, nome, portfolio, variante: 'regular', velocidade_mb,
  preco, preco_cartao, wifi: 'Wi-Fi 5', inclusos: [], internet_5g: null, taxa_habilitacao: 540, isencao_meses: portfolio === 'empresas' ? 24 : 12 });
const REG = [P('V-REG-FIBRA', 'Nio Fibra 600 Mega', 'varejo', 600, 110, 95), P('E-REG-FIBRA', 'Nio Empresas Fibra 400 Mega', 'empresas', 400, 70, null)];
const DADOS = { nome: 'Ana Teste', cpf: '52998224725', email: 'ana@teste.com', telefone: '41999990000', complemento_ok: true, referencia: 'praça' };
const EMP = { id: 'c1', status: 'ativo', etapa: 'dados', segmento: 'empresas', mei: true, cluster: 'regular', dentro_area: true, cidade: 'Curitiba', uf: 'PR', cep: '80020000',
  numero: '100', complemento: 'Loja 2', elegibilidade: 'ok', telefone: '5541999990000', nio_viab_resultado: 'viavel', cobertura_decisao: 'viavel',
  plano_escolhido: 'E-REG-FIBRA', forma_pagamento: 'boleto', instalacao_preferencia: 'manhã', credito_resultado: 'aprovado_todas', credito_em: '2026-12-16T12:00:00Z',
  endereco_cep: { logradouro: 'Rua das Flores', bairro: 'Centro', localidade: 'Curitiba', uf: 'PR' }, dados: DADOS };
const CASA = { segmento: 'varejo', mei: null, plano_escolhido: 'V-REG-FIBRA' };
const HIST = [{ papel: 'mari', texto: 'A Nio atende o seu endereço ✅' }, { papel: 'lead', texto: 'ok' }, { papel: 'mari', texto: 'Ficou assim o resumo. Confirma?' }];
const $de = (nodes) => (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
function roda(fala, msg, conversa, tentativa2) {
  const nodes = { '4b · Supabase contexto': { conversa: { ...EMP, ...conversa, dados: { ...DADOS, ...((conversa || {}).dados || {}) } }, planos: REG },
    '4 · Preparar': { consolidado: { mensagem: msg, historico: HIST, n_mensagens: 1, midia: [] } },
    '5a · Conteúdo Mari': { promptVersao: 'mari_v7', promptBase: 'fixo\n## AGORA E HORARIO_COMERCIAL\n{{ESTADO_ATUAL}}\n{{INTERNAL_DATA}}' },
    '4c · Supabase interativo': { cartoes: [], textos: {}, cidades: [], planos_cidade: {} }, '2 · Entrada': { modo: 'chatwoot' } };
  const mot = new Function('$', '$input', '$json', '$runIndex', '$getWorkflowStaticData', MOTOR)($de(nodes), { first: () => ({ json: {} }) }, {}, 0, () => ({}))[0].json;
  nodes['5b · Motor'] = mot;
  const $input = { first: () => ({ json: { content: [{ type: 'text', text: fala }], usage: {}, stop_reason: 'end_turn' } }) };
  const ex = () => new Function('$', '$input', '$json', '$runIndex', EXTRAIR)($de(nodes), $input, {}, 0)[0].json;
  let r = ex();
  if (tentativa2 && r.corrigir) { nodes['7 · Extrair'] = r; nodes['6r · Claude (correção)'] = $input.first().json; r = ex(); }
  return { r, estado: JSON.stringify(mot.system) + JSON.stringify(mot.messages) };
}
const BIO = /biometri|selfie|\blink\b/i;
const dito = (r) => JSON.stringify([r.texto, r.baloes, r.interativo]);
const nota = (r) => JSON.stringify((r.handoff || {}).lead || {});
let falhas = 0;
function caso(nome, fn) { try { fn(); console.log(`ok  ${nome}`); } catch (e) { falhas++; console.log(`FALHOU  ${nome}: ${String(e.message).slice(0, 420)}`); } }

const HO = '\n[HANDOFF]\nmotivo_handoff: dados_completos\nbriefing_humano: Cliente confirmou.\n[/HANDOFF]';
const DESPEDIDA = 'Pronto, Ana, tudo certo por aqui!\n\nAgora o nosso time confere tudo no sistema da Nio e abre o seu pedido. Assim que ele for aberto, a própria Nio te manda o link da biometria por WhatsApp e por e-mail — é rapidinho, você faz pelo celular.\n\nDepois a gente confirma a data da instalação por aqui.';

caso('estado: empresa → avisa que não tem biometria; pessoa física → não', () => {
  assert.match(roda('ok', 'sim', {}).estado, /biometria_empresa: NÃO TEM/);
  assert.doesNotMatch(roda('ok', 'sim', CASA).estado, /biometria_empresa/);
});
caso('despedida de dados completos em empresa sai sem biometria e com o resto', () => {
  const { r } = roda(DESPEDIDA + HO, 'Confirmo', {});
  assert.ok(!r.corrigir, JSON.stringify(r.violacoes)); assert.doesNotMatch(dito(r), BIO);
  assert.match(r.texto, /abre o seu pedido/); assert.match(r.texto, /data da instalação/); assert.strictEqual((r.handoff || {}).motivo, 'dados_completos');
});
caso('despedida de reserva (o modelo mandou só o handoff) em empresa', () => {
  const { r } = roda(HO, 'Confirmo', {}); assert.doesNotMatch(dito(r), BIO); assert.match(r.texto, /data da instalação/);
});
caso('nota ao time em empresa não manda avisar do link da biometria', () => {
  const n = nota(roda(DESPEDIDA + HO, 'Confirmo', {}).r); assert.match(n, /Fazer agora/); assert.doesNotMatch(n, /avisar o cliente do link/);
});
caso('segmento ainda varejo, mas com CNPJ nos dados ou plano E- → vale como empresa', () => {
  assert.doesNotMatch(dito(roda(DESPEDIDA + HO, 'Confirmo', { segmento: 'varejo', dados: { cnpj: '11222333000181' } }).r), BIO);
  assert.doesNotMatch(dito(roda(DESPEDIDA + HO, 'Confirmo', { segmento: 'varejo' }).r), BIO);
});
for (const f of ['O link chega pela própria Nio, por WhatsApp e e-mail, assim que o pedido é aberto 😊',
  'É pelo celular, rapidinho: ele chega pela própria Nio, por WhatsApp e e-mail, assim que o pedido é aberto 😊',
  'Com a biometria ok, o nosso time agenda a instalação e confirma o dia por aqui.',
  'Não precisa sair de casa, é só fazer a biometria pelo celular.']) {
  caso(`dúvida em empresa: "${f.slice(0, 48)}…" vai para a correção; em pessoa física passa`, () => {
    const a = roda(f, 'E depois, como funciona?', {}).r; assert.ok(a.corrigir, a.texto); assert.match(a.violacoes.join(' '), /empresa/);
    const b = roda(f, 'E depois, como funciona?', CASA).r; assert.doesNotMatch((b.violacoes || []).join(' '), /empresa não/);
  });
}
for (const f of ['Pra empresa não precisa de biometria 😊 Com o pedido aberto, o nosso time confirma a data por aqui.', 'Pra empresa a Nio não pede biometria, viu?']) {
  caso(`(controle) empresa: "${f.slice(0, 45)}…" passa`, () => { const { r } = roda(f, 'Precisa de biometria?', {}); assert.ok(!r.corrigir, JSON.stringify(r.violacoes)); });
}
caso('2ª tentativa ainda com biometria: a frase sai, o resto fica, sem texto de emergência', () => {
  const { r } = roda('A data da instalação o nosso time confirma por aqui. Antes, a Nio te manda o link da biometria. É rapidinho, uns 2 minutos.', 'Quando instala?', {}, true);
  assert.ok(!r.corrigir); assert.doesNotMatch(dito(r), BIO); assert.doesNotMatch(r.texto, /rapidinho|Só um instante/); assert.match(r.texto, /confirma por aqui/);
});
caso('2ª tentativa em que só sobrou biometria: diz que empresa não precisa', () => {
  const { r } = roda('O link da biometria chega pela própria Nio.', 'E a biometria?', {}, true); assert.match(r.texto, /não pede biometria/); assert.ok(!r.handoff);
});
const NEG = { credito_resultado: 'negado', credito_consultas: 1 };
caso('crédito negado em empresa: sem CPF de parente e sem biometria, e passa ao time', () => {
  const { r } = roda('ok', 'E aí?', NEG); assert.doesNotMatch(dito(r), /parente|familiar|biometri/i); assert.match(r.texto, /não aprovou/);
  assert.strictEqual((r.handoff || {}).motivo, 'pedido_humano'); assert.doesNotMatch(nota(r), /parente|biometri/i);
});
caso('crédito negado já avisado pelo sistema em empresa: não fala em novo titular', () => {
  const { r } = roda('ok', 'Pode sim', { ...NEG, dados: { credito_negado_avisado: true, credito_negado_sistema: true } });
  assert.doesNotMatch(dito(r), /titular|parente/i); assert.strictEqual((r.handoff || {}).motivo, 'pedido_humano'); assert.doesNotMatch(nota(r), /parente|biometri/i);
});
caso('(controle) pessoa física: despedida com a biometria e negado com o parente, como hoje', () => {
  const a = roda(DESPEDIDA + HO, 'Confirmo', CASA).r; assert.ok(!a.corrigir, JSON.stringify(a.violacoes)); assert.match(a.texto, /link da biometria/); assert.match(nota(a), /link da biometria/);
  assert.match(roda(HO, 'Confirmo', CASA).r.texto, /link da biometria/);
  const n = roda('ok', 'E aí?', { ...CASA, ...NEG }).r; assert.match(n.texto, /CPF de um parente/); assert.match(n.texto, /biometria/);
});
// nota do Chatwoot
caso('9d: nota de empresa não ganha "link da biometria" no lugar do link de pagamento', () => {
  const src = fs.readFileSync(`${DIR}/n09d_handoff_chatwoot.js`, 'utf8'); assert.match(src, /semBio/);
});
console.log(falhas ? `\n${falhas} FALHA(S)` : '\nTUDO OK'); process.exit(falhas ? 1 : 0);
