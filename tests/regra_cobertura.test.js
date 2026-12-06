// NIOGEN | tests/regra_cobertura.test.js | 05/12/2026 — Claude Code / Opus 5.5
// A regra única da cobertura (docs/assets/app.js, entre <regra-cobertura> e </regra-cobertura>): todos os cenários do quadro
// combinado com o Ricardo em 05/12, inclusive os dois casos reais (26385-360/60 "Fundos" e L-957 961A). Roda sem navegador:
//   node tests/regra_cobertura.test.js
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, '..', 'docs', 'assets', 'app.js'), 'utf8');
const ini = src.indexOf('// <regra-cobertura>'), fim = src.indexOf('// </regra-cobertura>');
if (ini < 0 || fim < 0) throw new Error('marcadores da regra não encontrados em app.js');
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const regra = new Function('esc', `${src.slice(ini, fim)}\nreturn regraCobertura;`)(esc);

const P = (resultado, extra) => ({ estado: 'pronto', resultado, ...(extra || {}) });
const M = (situacao, precisao) => ({ situacao, precisao: precisao || 'provavel' });
const casos = [
  // [nome, entrada, chave esperada]
  ['portal viável', { portal: P('viavel'), dfv: 'sem' }, 'vender'],
  ['portal viável + mancha bloqueada confirmada (decisão 1: vender)', { portal: P('viavel'), dfv: 'sem', mancha: M('bloqueada', 'confirmada') }, 'vender'],
  ['viável com unidade emprestada', { portal: P('viavel', { uac: true }), dfv: 'viavel' }, 'vender_unidade'],
  ['viabilidade parcial', { portal: P('sem_viabilidade', { cadastro: true }), dfv: 'sem' }, 'cadastro_endereco'],
  ['pede a unidade', { portal: P('complemento_fora_lista', { situacao: 'escolher' }), dfv: 'viavel' }, 'escolher_unidade'],
  ['unidade fora da lista sem leitura da fachada', { portal: P('complemento_fora_lista', { situacao: 'nao_encontrado' }), dfv: 'elegivel' }, 'cadastro_unidade'],
  ['caso 26385-360/60 Fundos: fachada sem viabilidade com unidade emprestada', { portal: P('complemento_fora_lista', { situacao: 'nao_encontrado', fachadaSem: 'Casa 1' }), dfv: 'elegivel' }, 'elegivel_200m'],
  ['outra rua', { portal: P('rua_divergente'), dfv: 'viavel' }, 'escolher_rua'],
  ['já tem Nio (decisão 3: conferir)', { portal: P('posse'), dfv: 'viavel' }, 'conferir_posse'],
  ['já tem pedido no endereço', { portal: P('pedido_endereco'), dfv: 'viavel' }, 'conferir_posse'],
  ['sem viab + DFV fachada viável', { portal: P('sem_viabilidade'), dfv: 'viavel' }, 'conferir_fachada'],
  ['sem viab + DFV 200 m', { portal: P('sem_viabilidade'), dfv: 'elegivel', mancha: M('livre') }, 'elegivel_200m'],
  ['sem viab + DFV 200 m + mancha bloqueada provável', { portal: P('sem_viabilidade'), dfv: 'elegivel', mancha: M('bloqueada') }, 'elegivel_200m'],
  ['sem viab + DFV 200 m + mancha bloqueada confirmada (decisão 2: conferir antes)', { portal: P('sem_viabilidade'), dfv: 'elegivel', mancha: M('bloqueada', 'confirmada') }, 'conferir_200m'],
  ['sem viab + DFV 200 m + fora confirmada (decisão 2)', { portal: P('sem_viabilidade'), dfv: 'elegivel', mancha: M('fora', 'confirmada') }, 'conferir_200m'],
  ['sem viab + DFV vazio + livre', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('livre') }, 'elegivel_mancha'],
  ['sem viab + DFV vazio + borda provável', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('conferir_no_mapa') }, 'colar_coordenada'],
  ['sem viab + DFV vazio + borda confirmada', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('conferir_no_mapa', 'confirmada') }, 'elegivel_mancha'],
  ['sem viab + DFV vazio + semi', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('semi', 'confirmada') }, 'mancha_semi'],
  ['sem viab + DFV vazio + bloqueada provável: nunca descarta', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('bloqueada') }, 'colar_coordenada'],
  ['sem viab + DFV vazio + fora provável: nunca descarta', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('fora') }, 'colar_coordenada'],
  ['sem viab + DFV vazio + bloqueada confirmada: o único descarte', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('bloqueada', 'confirmada') }, 'sem_cobertura'],
  ['sem viab + DFV vazio + fora confirmada: descarte', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('fora', 'confirmada') }, 'sem_cobertura'],
  ['sem viab + DFV fora do ar + fora confirmada: não descarta', { portal: P('sem_viabilidade'), dfv: null, mancha: M('fora', 'confirmada') }, 'repetir_portal'],
  ['sem viab + DFV vazio + mancha sem ponto', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('sem_ponto') }, 'colar_coordenada'],
  ['sem viab + DFV vazio + mancha fora do ar', { portal: P('sem_viabilidade'), dfv: 'sem', mancha: null, manchaEstado: 'erro' }, 'colar_coordenada'],
  ['portal fora + DFV viável: nunca vende', { portal: { estado: 'erro' }, dfv: 'viavel' }, 'repetir_portal'],
  ['portal fora + DFV 200 m', { portal: { estado: 'erro' }, dfv: 'elegivel' }, 'elegivel_200m'],
  ['portal fora + DFV vazio + fora confirmada: não descarta', { portal: { estado: 'erro' }, dfv: 'sem', mancha: M('fora', 'confirmada') }, 'repetir_portal'],
  ['caso L-957: cliente 961A, consulta do 961 viável', { numCliente: '961A', numConsultado: '961', portal: P('viavel', { lista: [] }), dfv: 'viavel' }, 'elegivel_200m'],
  ['961A com "Casa A" na lista do 961: é a unidade dele', { numCliente: '961A', numConsultado: '961', portal: P('viavel', { lista: ['Casa A', 'Casa B'] }), dfv: 'viavel' }, 'vender'],
  // 06/12 (L-1160, CEP 79800-000 = Dourados inteira): CEP geral da cidade — sem a coordenada da casa, nunca 200 m nem descarte
  ['CEP geral + DFV "200 m" sem coordenada → conferir', { cepGeral: true, portal: P('sem_viabilidade'), dfv: 'elegivel', mancha: { situacao: 'sem_ponto', cep_geral: true } }, 'cep_geral'],
  ['CEP geral + coordenada a 120 m da viável → 200 m', { cepGeral: true, distViavel: 120, portal: P('sem_viabilidade'), dfv: 'elegivel', mancha: M('livre', 'confirmada') }, 'elegivel_200m'],
  ['CEP geral + coordenada a 900 m + mancha livre confirmada → mancha', { cepGeral: true, distViavel: 900, portal: P('sem_viabilidade'), dfv: 'elegivel', mancha: M('livre', 'confirmada') }, 'elegivel_mancha'],
  ['CEP geral + coordenada a 900 m + fora confirmada → sem cobertura', { cepGeral: true, distViavel: 900, portal: P('sem_viabilidade'), dfv: 'elegivel', mancha: M('fora', 'confirmada') }, 'sem_cobertura'],
  ['CEP geral + DFV vazio sem coordenada → conferir', { cepGeral: true, portal: P('sem_viabilidade'), dfv: 'sem', mancha: { situacao: 'sem_ponto', cep_geral: true } }, 'cep_geral'],
  ['CEP geral + DFV vazio + mancha livre provável (ponto antigo) → conferir', { cepGeral: true, portal: P('sem_viabilidade'), dfv: 'sem', mancha: M('livre') }, 'cep_geral'],
  ['CEP geral + portal viável → vender', { cepGeral: true, portal: P('viavel'), dfv: 'elegivel' }, 'vender'],
  ['961A digitado direto e o portal deu erro', { numConsultado: '961A', portal: { estado: 'erro' }, dfv: 'elegivel' }, 'numero_letra'],
  ['número diferente (vizinha) + DFV vazio + bloqueada provável', { numCliente: '120', numConsultado: '118', portal: P('viavel'), dfv: 'sem', mancha: M('bloqueada') }, 'colar_coordenada'],
  ['portal consultando', { portal: { estado: 'rodando' }, dfv: 'viavel' }, 'consultando'],
  ['DFV consultando', { portal: P('sem_viabilidade'), dfv: undefined }, 'consultando'],
];
let falhas = 0;
for (const [nome, ent, esperado] of casos) {
  const r = regra(ent);
  const ok = r.chave === esperado && (r.trilha.length > 0 || esperado === 'consultando');
  if (!ok) falhas += 1;
  console.log(`${ok ? 'ok   ' : 'FALHA'} ${nome} → ${r.chave} (${r.resp || '—'})${ok ? '' : ` · esperado ${esperado}`}`);
}
// nunca descarta em dúvida: "sem_cobertura" só com portal sem viabilidade, DFV sem nenhuma e mancha confirmada bloqueada/fora
for (const [nome, ent] of casos) {
  const r = regra(ent);
  if (r.chave === 'sem_cobertura' && !(ent.portal.resultado === 'sem_viabilidade' && (ent.dfv === 'sem' || (ent.cepGeral && ent.distViavel > 200)) && ent.mancha && ent.mancha.precisao === 'confirmada')) {
    falhas += 1; console.log(`FALHA descarte indevido: ${nome}`);
  }
}
console.log(falhas ? `\n${falhas} falha(s)` : `\n${casos.length} cenários ok`);
process.exit(falhas ? 1 : 0);
