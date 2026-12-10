// NIOGEN | tests/ficha_escada_jornada.test.js — 10/12/2026 (Ricardo, L-1308: "a Escada e a Jornada… precisam estar alinhadas,
// inclusive com cores"): a Jornada da Ficha pinta a partir da posição da Escada (docs/assets/ficha.js, escadaPos e trilhaPassos).
// Uso: node tests/ficha_escada_jornada.test.js
const fs = require('fs');
const src = fs.readFileSync(require('path').join(__dirname, '..', 'docs/assets/ficha.js'), 'utf8');
const ini = src.indexOf('  const ESC_ORD = ');
const fim = src.indexOf('  const linhaDet = ');
if (ini < 0 || fim < ini) { console.log('FALHOU: não achei escadaPos/trilhaPassos na ficha.js'); process.exit(1); }
const monta = new Function('d', "const ETAPAS_K = ['viab', 'cred', 'bio', 'os', 'inst'];" + src.slice(ini, fim) + '; return { escadaPos, trilhaPassos };');

const P = (viab, cred = 'no', bio = 'no', os = 'no', inst = 'no') => [viab, cred, bio, os, inst].map((s, i) => ({ nome: ['Viabilidade', 'Crédito', 'Biometria', 'Pedido (OS)', 'Instalação'][i], s, d: '' }));
const lead = (etapa, destino = 'em_andamento') => ({ etapa: destino === 'saida' ? null : etapa, etapa_parou: destino === 'saida' ? etapa : null, destino });
// amarela = a etapa "da vez" (agora, ou esperando com a marca atual) · vermelha = falhou ou parou aqui (Saída)
const cor = (x) => (x.st === 'done' ? 'verde' : x.st === 'fail' || x.parouAqui ? 'vermelha' : x.st === 'now' || (x.st === 'wait' && x.atual) ? 'amarela' : 'cinza');
const pinta = (d, passos) => monta(d).trilhaPassos(passos).map(cor).join(' ');

const casos = [
  ['L-1308 depois da 0521: escada em Viabilidade, portal "sem viabilidade" → Viabilidade amarela (esperando)',
    { lead: lead('viabilidade'), soConversa: true }, P('wa'), 'amarela cinza cinza cinza cinza'],
  ['escada em Viabilidade, portal ainda não consultado → Viabilidade amarela (agora)',
    { lead: lead('viabilidade'), soConversa: true }, P('no'), 'amarela cinza cinza cinza cinza'],
  ['escada em Atendimento (sem CEP) → nenhuma etapa daqui é a da vez (a da vez é o Atendimento)',
    { lead: lead('atendimento'), soConversa: true }, P('no'), 'cinza cinza cinza cinza cinza'],
  ['escada em Pré-qualificado, portal viável → Viabilidade verde, Crédito amarelo',
    { lead: lead('pre_qualificado'), soConversa: true }, P('ok'), 'verde amarela cinza cinza cinza'],
  ['escada em Qualificado, crédito aprovado → Biometria amarela',
    { lead: lead('qualificado'), v: {} }, P('ok', 'ok'), 'verde verde amarela cinza cinza'],
  ['escada em OS aberta sem a viabilidade gravada → a da vez é depois da Viabilidade (Instalação), não a Viabilidade',
    { lead: lead('instalacao'), v: {} }, P('no', 'ok', 'ok', 'ok'), 'cinza verde verde verde amarela'],
  ['pendência aberta na etapa da vez → amarela (esperando)',
    { lead: lead('qualificado'), v: {}, pend: { id: 1 } }, P('ok', 'no'), 'verde amarela cinza cinza cinza'],
  ['crédito negado → Crédito vermelho, nada amarelo',
    { lead: lead('pre_qualificado'), soConversa: true }, P('ok', 'x'), 'verde vermelha cinza cinza cinza'],
  ['Saída em Viabilidade (recusou) → Viabilidade vermelha, como o degrau da Escada',
    { lead: lead('viabilidade', 'saida'), soConversa: true }, P('wa'), 'vermelha cinza cinza cinza cinza'],
  ['Saída em Pré-qualificado → Viabilidade verde, parou no Crédito (vermelho)',
    { lead: lead('pre_qualificado', 'saida'), soConversa: true }, P('ok'), 'verde vermelha cinza cinza cinza'],
  ['Saída em Atendimento → nenhuma etapa daqui em vermelho (o vermelho é do Atendimento)',
    { lead: lead('atendimento', 'saida'), soConversa: true }, P('no'), 'cinza cinza cinza cinza cinza'],
  ['sem a leitura da escada → regra de antes: a primeira não feita',
    { lead: null, soConversa: true }, P('ok', 'no'), 'verde amarela cinza cinza cinza'],
];
let ok = 0;
for (const [nome, d, passos, esperado] of casos) {
  const r = pinta(d, passos);
  const passou = r === esperado;
  ok += passou;
  console.log(passou ? 'ok  ' : 'FALHOU', nome, passou ? '' : `→ ${r} (esperado: ${esperado})`);
}
const pos = monta({ lead: lead('viabilidade', 'saida') }).escadaPos();
const okPos = pos && pos.etapa === 'viabilidade' && pos.ord === 2 && pos.fora === true && monta({ lead: null }).escadaPos() === null;
console.log(okPos ? 'ok  ' : 'FALHOU', 'escadaPos: em Saída usa onde parou; sem lead devolve null');
const total = casos.length + 1;
ok += okPos ? 1 : 0;
console.log(ok === total ? 'tudo verde' : `${total - ok} falha(s)`);
process.exit(ok === total ? 0 : 1);
