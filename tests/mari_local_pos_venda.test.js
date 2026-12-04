// NIOGEN | tests/mari_local_pos_venda.test.js | 04/12/2026 — Claude Code / Opus 5.5 (migration 0486, pós-venda 2/4)
// Sem API: node tests/mari_local_pos_venda.test.js
// Matriz do pós-venda (Ricardo, 04/12): cliente nosso na janela do pós-venda (mari_contexto.pos_venda). Roda o código dos nós:
//  - "5b · Motor": modo_pos_venda no estado, venda e vencimento calculado, textos da matriz; sem abertura de venda nem pós-handoff;
//  - "7 · Extrair": o código decide o handoff (pedido/OS, outro, travou, downgrade insistido, cancelar); downgrade possível,
//    "vou ver", adicional depois da compra e valor de fatura viram correção; nada de botão, carrossel ou mudança na conversa.
const fs = require('fs');
const assert = require('assert');
const MOTOR = fs.readFileSync('n8n/mari/n05b_motor.js', 'utf8').replace('__MODELO__', "'modelo-teste'").replace('__HIST_MAX__', '30');
const EXTRAIR = fs.readFileSync('n8n/mari/n07_extrair.js', 'utf8');
const BASE = { id: 'c1', status: 'handoff_realizado', etapa: 'handoff', cidade: 'Juiz de Fora', uf: 'MG', cep: '36051400', numero: '811',
  cluster: 'regular', dentro_area: true, elegibilidade: 'ok', plano_escolhido: 'V-800', forma_pagamento: 'boleto', venda_id: 'v1',
  dados: { nome: 'Lara Teste', cpf: '52998224725', email: 'a@b.com' } };
const PV = { venda_id: 'v1', situacao: 'instalada', instalado_em: '2026-11-20', forma_pagamento: 'boleto', plano: 'Nio Fibra 800 Mega', pela: 'conversa' };
const TEXTOS = { pos_venda_fatura: 'A 2ª via sai de 3 jeitos: App Nio, WhatsApp (21) 3605-1000 ou https://negociacao.niointernet.com.br/negociar/',
  pos_venda_downgrade: 'Não é possível mudar para um plano menor. O seu plano tem preço fixo até janeiro de 2030, sem reajuste' };

function motor(msg, pv, hist) {
  const nodes = {
    '4b · Supabase contexto': { conversa: BASE, planos: [], pos_venda: pv },
    '4 · Preparar': { consolidado: { mensagem: msg, historico: hist || [], n_mensagens: 1 } },
    '5a · Conteúdo Mari': { promptVersao: 'mari_v7', promptBase: 'base' },
    '4c · Supabase interativo': { cartoes: [], textos: Object.assign({ abertura_versao: 'b4' }, TEXTOS), cidades: [{ cidade: 'Juiz de Fora', cluster: 'regular' }], planos_cidade: {} },
  };
  const $ = (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
  return new Function('$', '$input', '$json', '$runIndex', '$getWorkflowStaticData', MOTOR)($, { first: () => ({ json: {} }) }, {}, 0, () => ({}))[0].json;
}
function extrair(bruto, msg, opt) {
  const o = opt || {};
  const nodes = {
    '5b · Motor': { ctx: { conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', dentroHorario: true, planos: [],
      conversa: Object.assign({}, BASE, o.conv || {}), posVenda: o.semPv ? null : PV } },
    '4 · Preparar': { consolidado: { mensagem: msg, historico: o.hist || [{ papel: 'mari', texto: 'Instalação feita!' }] } },
    '2 · Entrada': { modo: 'chatwoot' },
  };
  const $ = (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
  const $input = { first: () => ({ json: { content: [{ type: 'text', text: bruto }], usage: {}, stop_reason: 'end_turn' } }) };
  return new Function('$', '$input', '$json', '$runIndex', EXTRAIR)($, $input, {}, 0)[0].json;
}
let falhas = 0;
function caso(nome, f) { try { f(); console.log(`ok  ${nome}`); } catch (e) { falhas++; console.log(`FALHOU  ${nome}: ${e.message}`); } }
const pvV = (r) => (r.violacoes || []).filter((x) => /pós-venda/.test(x));

caso('motor: modo_pos_venda com a venda, o vencimento e os textos da matriz', () => {
  const e = String(motor('Como tiro a 2ª via?', PV).ctx.estado || '');
  assert.match(e, /^modo_pos_venda: sim/m);
  assert.match(e, /instalada em 20\/11\/2026/); assert.match(e, /Nio Fibra 800 Mega/); assert.match(e, /pagamento: boleto/);
  assert.match(e, /1ª fatura vence em 15\/12\/2026; depois, todo dia 15/, 'boleto: 25 dias depois da instalação');
  assert.match(e, /valor_da_fatura: NÃO TEMOS/);
  assert.match(e, /textos_pos_venda.*negociacao\.niointernet\.com\.br\/negociar/);
  assert.ok(!/^pos_handoff: sim/m.test(e), 'a regra pós-handoff não vai junto');
});
caso('motor: cartão vence no dia da instalação', () => {
  const e = String(motor('quando vence?', Object.assign({}, PV, { forma_pagamento: 'cartao' })).ctx.estado || '');
  assert.match(e, /1ª fatura no dia da instalação \(20\/11\/2026\); depois, todo dia 20/);
});
caso('motor: cliente nosso em conversa nova não recebe a abertura de venda', () => {
  const r = motor('Oi', PV, []);
  assert.ok(!r.fixo, 'saiu texto fixo de abertura'); assert.match(String(r.ctx.estado), /primeira_mensagem: nao/);
  assert.strictEqual(r.ctx.posVenda.venda_id, 'v1');
});
caso('motor: sem pos_venda, nada muda (pós-handoff de sempre)', () => {
  const e = String(motor('obrigado', null).ctx.estado || '');
  assert.ok(!/modo_pos_venda/.test(e)); assert.match(e, /^pos_handoff: sim/m);
});
caso('extrair: 2ª via respondida pela Mari — sem time, tag gravada, sem mudar a conversa', () => {
  const r = extrair('A 2ª via sai de 3 jeitos: App Nio, WhatsApp (21) 3605-1000 ou https://negociacao.niointernet.com.br/negociar/ || Se travar em algum passo, me conta aqui que a gente te ajuda 😊\n[POS_VENDA: assunto=fatura; travou=nao]', 'Como tiro a segunda via?');
  assert.ok(!r.handoff, 'chamou o time'); assert.deepStrictEqual(r.tags.pos_venda, { assunto: 'fatura', travou: false, chamou_time: false });
  assert.ok(!/POS_VENDA/.test(r.texto), 'a tag vazou no texto'); assert.deepStrictEqual(r.upd, {}); assert.ok(!r.interativo);
});
caso('extrair: travou no site → time, com o assunto no briefing', () => {
  const r = extrair('Poxa! Já te ajudo com isso 😊\n[POS_VENDA: assunto=fatura; travou=sim]', 'tentei no site e deu erro, não consigo');
  assert.ok(r.handoff, 'não chamou o time'); assert.strictEqual(r.handoff.motivo, 'pedido_humano');
  assert.match(r.handoff.lead.briefing, /2ª via \/ fatura — cliente travou/); assert.strictEqual(r.tags.pos_venda_time, 'sim');
  assert.ok(r.baloes.some((b) => /nosso time/.test(b)), 'o cliente não ficou sabendo que o time vem');
});
caso('extrair: remarcar a visita → time (sempre)', () => {
  const r = extrair('Entendi! Vou chamar o nosso time pra ver isso com você 😊\n[POS_VENDA: assunto=pedido_os; travou=nao]', 'preciso remarcar a visita do técnico');
  assert.ok(r.handoff); assert.match(r.handoff.lead.briefing, /pedido \/ OS/);
});
caso('extrair: downgrade na 1ª vez — firme, sem time', () => {
  const r = extrair('Não é possível mudar para um plano menor. O seu plano tem preço fixo até janeiro de 2030, sem reajuste 😊\n[POS_VENDA: assunto=downgrade; travou=nao]', 'quero baixar meu plano pra um mais barato');
  assert.ok(!r.handoff); assert.ok(!pvV(r).length, JSON.stringify(r.violacoes));
});
caso('extrair: downgrade insistido → time (retenção)', () => {
  const r = extrair('Entendo! Não é possível mudar para um plano menor.\n[POS_VENDA: assunto=downgrade; travou=nao]', 'mas eu quero um plano mais barato mesmo',
    { hist: [{ papel: 'lead', texto: 'quero baixar meu plano' }, { papel: 'mari', texto: 'Não é possível mudar para um plano menor.' }] });
  assert.ok(r.handoff); assert.match(r.handoff.lead.briefing, /insistiu/);
});
caso('extrair: falar em cancelar → time', () => {
  const r = extrair('Entendi.\n[POS_VENDA: assunto=downgrade; travou=nao]', 'se não baixar eu vou cancelar');
  assert.ok(r.handoff); assert.match(r.handoff.lead.briefing, /cancelar/);
});
caso('extrair: "dá para baixar o plano" vira correção', () => {
  const r = extrair('Dá sim para baixar o seu plano pelo App Nio!\n[POS_VENDA: assunto=downgrade; travou=nao]', 'quero baixar meu plano');
  assert.ok(r.corrigir && pvV(r).length, JSON.stringify(r.violacoes));
});
caso('extrair: "vou verificar" vira correção', () => {
  const r = extrair('Vou verificar aqui e já te falo!\n[POS_VENDA: assunto=produto; travou=nao]', 'qual o dia do vencimento?');
  assert.ok(r.corrigir && pvV(r).length, JSON.stringify(r.violacoes));
});
caso('extrair: oferecer fixo depois da compra vira correção', () => {
  const r = extrair('Posso incluir o fixo pra você sim!\n[POS_VENDA: assunto=adicional; travou=nao]', 'quero colocar telefone fixo');
  assert.ok(r.corrigir && pvV(r).length, JSON.stringify(r.violacoes));
});
caso('extrair: valor de fatura vira correção', () => {
  const r = extrair('Sua fatura deste mês é de R$ 99,90.\n[POS_VENDA: assunto=fatura; travou=nao]', 'quanto é minha fatura?');
  assert.ok(r.corrigir && pvV(r).length, JSON.stringify(r.violacoes));
});
caso('extrair: sem a tag, o assunto sai da mensagem do cliente', () => {
  const r = extrair('A mudança para um plano maior é direto com a Nio: pelo App Nio ou pelo WhatsApp da Nio (21) 3605-1000 😊', 'quero aumentar a velocidade, um plano maior');
  assert.strictEqual(r.tags.pos_venda.assunto, 'upgrade'); assert.ok(!r.handoff);
});
caso('extrair: fora do pós-venda nada muda (sem tags.pos_venda)', () => {
  const r = extrair('Imagina, Lara! 💚', 'obrigada', { semPv: true });
  assert.ok(!r.tags.pos_venda); assert.ok(!r.handoff);
});

if (falhas) { console.log(`\n${falhas} falha(s)`); process.exit(1); }
console.log('\ntodos verdes');
