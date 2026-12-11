// NIOGEN | tests/mari_n07_local_decisor_retorno.test.js | 11/12/2026 — Claude Code (caso L-1318, Elenice; Ricardo: "Esse lead
// apresentou mais de um decisor e a Mari aceitou e nada fez. Se eu não visse, se perderia...")
// Sem API: node tests/mari_n07_local_decisor_retorno.test.js n8n/mari/n07_extrair.js
// As falas abaixo são as da conversa real (11/12, 09h10–09h19), com o [HANDOFF] remontado das tags do turno.
//  1) "Vou ver com meu marido e te retorno" → a Mari respondeu com o roteiro do "vou pensar" ("Ficou alguma dúvida…"), sem
//     oferecer o resumo para ele encaminhar (Bloco 4b) → agora é correção;
//  2) "Obrigada" → despedida "Quando vocês decidirem, é só me chamar" e NADA gravado (sem data, o C3 do banco não marca espera;
//     a pausa do "vou ver" ainda cancela as cutucadas de 24 h; sobrava só o template D3, três dias depois) → agora o motor
//     marca um retorno combinado (a Mari chama ~20 h depois, dentro da janela de 24 h, 9h–20h) e a despedida diz quando.
const fs = require('fs');
const assert = require('assert');
const code = fs.readFileSync(process.argv[2] || 'n8n/mari/n07_extrair.js', 'utf8');
const RealDate = Date;
function comRelogio(iso, fn) {   // relógio fixo: o retorno padrão depende da hora da conversa
  const fixo = new RealDate(iso).getTime();
  class FakeDate extends RealDate {
    constructor(...a) { if (a.length) super(...a); else super(fixo); }
    static now() { return fixo; }
  }
  global.Date = FakeDate;
  try { return fn(); } finally { global.Date = RealDate; }
}
function rodar(bruto, msg, historico = [], conversa = {}) {
  const nodes = {
    '5b · Motor': { ctx: { conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', dentroHorario: true,
      planos: [
        { codigo: 'V-REG-ESS', nome: 'Nio Essencial', preco: 140, preco_cartao: 125, velocidade_mb: 800, taxa_habilitacao: 540, isencao_meses: 12, portfolio: 'varejo', variante: 'regular' },
        { codigo: 'V-REG-SUPER', nome: 'Nio Super', preco: 170, preco_cartao: 155, velocidade_mb: 1000, taxa_habilitacao: 540, isencao_meses: 12, portfolio: 'varejo', variante: 'regular' }],
      conversa: Object.assign({ id: 'c1', status: 'ativo', etapa: 'planos', cidade: 'Divinópolis', uf: 'MG', cep: '35500256', numero: '296', elegibilidade: 'ok',
        plano_escolhido: null, telefone: '5537999990000', nio_viab_resultado: 'viavel', cobertura_decisao: 'viavel',
        dados: { complemento_ok: true } }, conversa) } },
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
const semAcento = (s) => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
const HANDOFF = (motivo) => `[HANDOFF]\nmotivo_handoff: ${motivo}\nbriefing_humano: "RESUMO: Cliente avaliou Essencial e Super, vai decidir com o marido e disse que retorna."\n[/HANDOFF]`;
const horaSP = (iso) => Number(new Intl.DateTimeFormat('en-GB', { timeZone: 'America/Sao_Paulo', hour: '2-digit', hour12: false }).format(new RealDate(iso)));
const diaSP = (iso) => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Sao_Paulo' }).format(new RealDate(iso));

const HIST = [
  { papel: 'mari', texto: 'O Nio Super, por exemplo: 1 Giga de internet, Wi-Fi 6, 20 GB de internet 5G com chamadas ilimitadas e ainda vem com Globoplay Padrão com Anúncios por 12 meses, de brinde.\n\nFica R$170 por mês (R$155 no cartão).\n\nQuer esse ou prefere o Essencial, sem o Globoplay?' },
];
const HIST2 = [...HIST, { papel: 'lead', texto: 'Vou ver com meu marido e te retorno' },
  { papel: 'mari', texto: 'Claro! Ficou alguma dúvida no preço, no plano ou na instalação que eu possa esclarecer agora?' }];
const JA_CONTORNOU = { dados: { complemento_ok: true, objecoes: { consultar_alguem: 1 }, objecoes_n: 1 } };

// ── 1) o 1º "vou ver com meu marido" ganha o resumo para encaminhar ──
const c1 = rodar('Claro! Ficou alguma dúvida no preço, no plano ou na instalação que eu possa esclarecer agora?', 'Vou ver com meu marido e te retorno', HIST);
caso('1: "vou ver com meu marido" respondido com o roteiro do "vou pensar" vai para a correção', () => {
  assert.strictEqual(c1.corrigir, true, JSON.stringify(c1).slice(0, 300));
  assert.match(viol(c1), /resumo/);
});
const c1b = rodar('Claro! Quer que eu te mande um resuminho do plano, com o preço e o que vem incluso, pra você mostrar pra ele?\n\n[OBJECAO: consultar_alguem]',
  'Vou ver com meu marido e te retorno', HIST);
caso('1 (controle): oferecendo o resumo para ele encaminhar, passa', () => assert.ok(!/resumo pra/.test(viol(c1b)), viol(c1b)));
const c1c = rodar('Claro, sem pressa! Quer que eu já deixe o endereço conferido pra vocês decidirem?', 'Vou falar com minha esposa primeiro', HIST2, JA_CONTORNOU);
caso('1 (controle): no 2º contorno a regra do resumo não vale', () => assert.ok(!/resumo pra/.test(viol(c1c)), viol(c1c)));
const c1d = rodar('Claro! Te espero por aqui.', 'Vou ver com meu marido o CPF dele e ja te mando', HIST);
caso('1 (controle): "vou ver com meu marido o CPF dele" é coleta de dado, não objeção', () => assert.ok(!/resumo pra/.test(viol(c1d)), viol(c1d)));

// ── 2) aceitou o "outro decide" sem data → retorno combinado, com hora, e a despedida diz quando ──
const DESPEDIDA = `Imagina! Vou deixar tudo anotado aqui, viu? Quando vocês decidirem, é só me chamar que eu já sigo com você\n\n${HANDOFF('multiplos_decisores')}`;
const AGORA = '2026-12-11T12:10:36Z';   // 09h10 em Brasília, a hora real do "Obrigada"
const r2 = comRelogio(AGORA, () => rodar(DESPEDIDA, 'Obrigada', HIST2, JA_CONTORNOU));
caso('2: a despedida não vai para a correção', () => assert.ok(!r2.corrigir, viol(r2)));
caso('2: o motor marca o retorno (no upd e no handoff que vai ao banco)', () => {
  assert.ok(r2.upd && r2.upd.agendamento_retorno, `sem agendamento_retorno: ${JSON.stringify(r2.upd)}`);
  assert.strictEqual(((r2.handoff || {}).lead || {}).agendamento_retorno, r2.upd.agendamento_retorno);
  assert.strictEqual((r2.handoff || {}).motivo, 'multiplos_decisores');
});
caso('2: o retorno cai dentro da janela de 24 h (até 22h30 depois) e entre 9h e 20h', () => {
  const ms = new RealDate(r2.upd.agendamento_retorno).getTime() - new RealDate(AGORA).getTime();
  assert.ok(ms > 60 * 60e3 && ms <= 22.5 * 3600e3, `retorno a ${(ms / 3600e3).toFixed(1)} h`);
  const h = horaSP(r2.upd.agendamento_retorno);
  assert.ok(h >= 9 && h <= 20, `hora ${h}`);
});
caso('2: escreveu às 09h10 → o retorno é hoje, 19h (amanhã 9h já estaria fora da janela)', () => {
  assert.strictEqual(diaSP(r2.upd.agendamento_retorno), '2026-12-11');
  assert.strictEqual(horaSP(r2.upd.agendamento_retorno), 19);
});
caso('2: a despedida diz quando a Mari chama e não diz "é só me chamar"', () => {
  const t = semAcento(tudo(r2));
  assert.ok(!/so me chamar|so chamar/.test(t), tudo(r2));
  assert.match(t, /hoje[^.!?]{0,40}eu te chamo aqui/);
  assert.match(t, /o que voces decidiram/);
  assert.match(tudo(r2), /Vou deixar tudo anotado aqui, viu\?/);   // o resto da fala dela fica
});
const r2t = comRelogio('2026-12-11T17:30:00Z', () => rodar(DESPEDIDA, 'Obrigada', HIST2, JA_CONTORNOU));   // 14h30
caso('2: escreveu às 14h30 → amanhã de manhã, 10h30', () => {
  assert.strictEqual(diaSP(r2t.upd.agendamento_retorno), '2026-12-12');
  assert.strictEqual(horaSP(r2t.upd.agendamento_retorno), 10);
  assert.match(semAcento(tudo(r2t)), /amanha de manha eu te chamo aqui/);
});
const r2n = comRelogio('2026-12-12T01:40:00Z', () => rodar(DESPEDIDA, 'Obrigada', HIST2, JA_CONTORNOU));   // 22h40
caso('2: escreveu às 22h40 → amanhã no começo da noite, 18h40', () => {
  assert.strictEqual(diaSP(r2n.upd.agendamento_retorno), '2026-12-12');
  assert.strictEqual(horaSP(r2n.upd.agendamento_retorno), 18);
  assert.match(semAcento(tudo(r2n)), /amanha no comeco da noite eu te chamo aqui/);
});
const r2m = comRelogio('2026-12-11T14:00:00Z', () => rodar(DESPEDIDA, 'Obrigada', HIST2, JA_CONTORNOU));   // 11h00
caso('2: escreveu às 11h → amanhã de manhã, 9h (22 h depois, ainda na janela)', () => {
  assert.strictEqual(diaSP(r2m.upd.agendamento_retorno), '2026-12-12');
  assert.strictEqual(horaSP(r2m.upd.agendamento_retorno), 9);
});

// ── controles: o que já funcionava não muda ──
const rData = comRelogio(AGORA, () => rodar(
  `Combinado! Deixei tudo anotado e, perto do dia 20/12, a gente te chama aqui pra fechar com calma\n\n[AGENDAMENTO_RETORNO: 2026-12-20 09:00]\n${HANDOFF('multiplos_decisores')}`,
  'Temos até dia 20/12 para decidir', HIST));
caso('controle: com a data do cliente (P45) vale a data dele, sem retorno padrão', () => {
  assert.ok(String(rData.upd.agendamento_retorno).startsWith('2026-12-20T09:00'), String(rData.upd.agendamento_retorno));
  assert.ok(!/eu te chamo aqui pra saber/.test(tudo(rData)), tudo(rData));
});
const rJa = comRelogio('2026-12-11T12:19:19Z', () => rodar(`Combinado! Qualquer coisa é só chamar aqui\n\n${HANDOFF('multiplos_decisores')}`, 'Ok',
  [...HIST2, { papel: 'lead', texto: 'Obrigada' }, { papel: 'mari', texto: 'Imagina! Vou deixar tudo anotado aqui, viu?\n\nHoje no começo da noite eu te chamo aqui pra saber o que vocês decidiram, tá?' }],
  Object.assign({ agendamento_retorno: '2026-12-11T19:00:00-03:00' }, JA_CONTORNOU)));
caso('controle: o "Ok" depois da despedida não remarca o retorno nem repete a frase', () => {
  assert.ok(!rJa.upd.agendamento_retorno, String(rJa.upd.agendamento_retorno));
  assert.ok(!/eu te chamo aqui pra saber/.test(tudo(rJa)), tudo(rJa));
});
const rCaindo = comRelogio(AGORA, () => rodar(
  `Não quero tomar mais do seu tempo! Deixei tudo anotado. Quando quiser retomar, é só mandar um oi aqui\n\n${HANDOFF('interesse_caindo')}`, 'Obrigada',
  HIST2, JA_CONTORNOU));
caso('controle: "interesse caindo" continua como está (sem retorno padrão)', () => assert.ok(!rCaindo.upd.agendamento_retorno, String(rCaindo.upd.agendamento_retorno)));

const rSo = comRelogio('2026-12-11T17:30:00Z', () => rodar(`Combinado! Qualquer coisa é só chamar aqui\n\n${HANDOFF('multiplos_decisores')}`, 'Ok', HIST2, JA_CONTORNOU));
caso('2: despedida "Combinado! Qualquer coisa é só chamar aqui" → fica o "Combinado!" + quando a Mari chama', () => {
  assert.ok(!/so chamar/.test(semAcento(tudo(rSo))), tudo(rSo));
  assert.match(tudo(rSo), /Combinado!\n\nAmanhã de manhã eu te chamo aqui pra saber o que vocês decidiram, tá\?/);
  assert.ok(rSo.upd.agendamento_retorno);
});
function rodarCom(textos, bruto, msg, historico, conversa) {   // com a chave de config_mari_textos
  const antes = code;
  const cod = antes.replace('const ctx = motor.ctx;', `const ctx = motor.ctx; ctx.inter = Object.assign({}, ctx.inter, { textos: ${JSON.stringify(textos)} });`);
  assert.notStrictEqual(cod, antes, 'não achei "const ctx = motor.ctx;" no nó');
  const nodes = { '5b · Motor': { ctx: { conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', dentroHorario: true, planos: [],
      conversa: Object.assign({ id: 'c1', status: 'ativo', etapa: 'planos', cidade: 'Divinópolis', cep: '35500256', numero: '296', elegibilidade: 'ok',
        plano_escolhido: null, telefone: '5537999990000', dados: { complemento_ok: true } }, conversa) } },
    '4 · Preparar': { consolidado: { mensagem: msg, historico } }, '2 · Entrada': { modo: 'chatwoot' } };
  const $ = (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
  const $input = { first: () => ({ json: { content: [{ type: 'text', text: bruto }], usage: {}, stop_reason: 'end_turn' } }) };
  return new Function('$', '$input', '$json', '$runIndex', cod)($, $input, {}, 0)[0].json;
}
const rOff = comRelogio(AGORA, () => rodarCom({ decisor_retorno_horas: '0' }, DESPEDIDA, 'Obrigada', HIST2, JA_CONTORNOU));
caso('chave decisor_retorno_horas = 0 desliga (volta ao que era)', () => {
  assert.ok(!rOff.upd.agendamento_retorno, String(rOff.upd.agendamento_retorno));
  assert.match(tudo(rOff), /é só me chamar/);
});
const r12 = comRelogio('2026-12-11T17:30:00Z', () => rodarCom({ decisor_retorno_horas: '12' }, DESPEDIDA, 'Obrigada', HIST2, JA_CONTORNOU));   // 14h30 + 12 h = 02h30 → 9h
caso('chave decisor_retorno_horas = 12 troca o tempo (14h30 → amanhã 9h)', () => {
  assert.strictEqual(diaSP(r12.upd.agendamento_retorno), '2026-12-12');
  assert.strictEqual(horaSP(r12.upd.agendamento_retorno), 9);
});

console.log(falhas ? `\n${falhas} FALHA(S)` : '\ntudo ok');
process.exit(falhas ? 1 : 0);
