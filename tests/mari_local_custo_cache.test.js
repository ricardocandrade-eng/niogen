// NIOGEN | tests/mari_local_custo_cache.test.js | 07/12/2026 — Claude Code / Opus 5.5 (custo da API — Ricardo: "Temos que atacar o gargalo primeiro")
// Sem API: node tests/mari_local_custo_cache.test.js
// Confere, rodando o código do nó "5b · Motor" como o n8n roda, os três cortes de custo da Mari (sem trocar de modelo):
//   1. o histórico de versões do prompt fica fora dos marcadores PROMPT:INICIO/FIM (não vai mais ao modelo);
//   2. o prompt fixo vai com cache de 1 h (era 5 min);
//   3. a lista das cidades atendidas sai do estado (sem cache) e vai num bloco próprio do system, com cache de 1 h.
// Para ver vermelho contra o código antigo: MOTOR_JS=<arquivo antigo> PROMPT_MD=<prompt antigo> node tests/...
const fs = require('fs');
const assert = require('assert');
const MOTOR = fs.readFileSync(process.env.MOTOR_JS || 'n8n/mari/n05b_motor.js', 'utf8')
  .replace('__MODELO__', "'modelo-teste'").replace('__HIST_MAX__', '30');
const PROMPT = fs.readFileSync(process.env.PROMPT_MD || 'mari/prompt_mari_v7.md', 'utf8');

// o texto que o build (deploy_mari.py ler_prompt) manda ao motor: só o que está entre os marcadores
const ini = PROMPT.indexOf('<!-- PROMPT:INICIO -->'), fim = PROMPT.indexOf('<!-- PROMPT:FIM -->');
const corpo = PROMPT.slice(ini, fim);

function motor(msg, conv) {
  const nodes = {
    '4b · Supabase contexto': { conversa: Object.assign({ id: 'c1', status: 'ativo', etapa: 'abertura',
      dados: { abertura: 'b3_191126', abertura_botao: 'planos', abertura_pediu_cidade: true } }, conv), planos: [] },
    '4 · Preparar': { consolidado: { mensagem: msg, historico: [{ papel: 'lead', texto: 'Oi' }, { papel: 'mari', texto: 'Me diz a sua cidade' }], n_mensagens: 1 } },
    '5a · Conteúdo Mari': { promptVersao: 'mari_v7', promptBase: corpo.replace('<!-- PROMPT:INICIO -->', '') },
    '4c · Supabase interativo': { cartoes: [], textos: { abertura_versao: 'b3_191126', abertura_formato: 'botoes' },
      cidades: [{ cidade: 'Contagem', cluster: 'regular' }, { cidade: 'Juiz de Fora', cluster: 'regular' }, { cidade: 'Ipatinga', cluster: 'btu' }],
      planos_cidade: {} },
  };
  const $ = (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
  return new Function('$', '$input', '$json', '$runIndex', '$getWorkflowStaticData', MOTOR)($, { first: () => ({ json: {} }) }, {}, 0, () => ({}))[0].json;
}

// 1. histórico de versões fora do que vai ao modelo
assert.ok(ini >= 0 && fim > ini, 'marcadores do prompt');
assert.ok(!/System prompt MARI v7 —/.test(corpo), 'o histórico de versões ainda está dentro do PROMPT:FIM (vai ao modelo em toda resposta)');
assert.ok(!/^v[2-7] \(/m.test(corpo), 'linha de histórico de versão (v2…v7) dentro do PROMPT:FIM');
assert.ok(/\{\{INTERNAL_DATA\}\}/.test(corpo), 'o {{INTERNAL_DATA}} continua dentro do prompt');

// 2 e 3. antes do CEP (sem cidade resolvida): fixo com cache 1 h, cidades num bloco com cache 1 h, estado sem a lista
const r1 = motor('Cabo Frio no pêro', {});
const sys1 = r1.system || [];
assert.deepStrictEqual(sys1[0] && sys1[0].cache_control, { type: 'ephemeral', ttl: '1h' }, 'o prompt fixo deve ir com cache de 1 h');
const blocoCid = sys1.find((b) => /\[CIDADES_ATENDIDAS\]/.test(b.text));
assert.ok(blocoCid, 'a lista das cidades deve ir num bloco próprio do system');
assert.match(blocoCid.text, /Contagem, Juiz de Fora, Ipatinga/, 'a lista inteira no bloco');
assert.deepStrictEqual(blocoCid.cache_control, { type: 'ephemeral', ttl: '1h' }, 'o bloco das cidades deve ir com cache de 1 h');
assert.ok(sys1.indexOf(blocoCid) < sys1.length - 1, 'o bloco das cidades vem antes da parte que muda a cada resposta');
const e1 = String((r1.ctx || {}).estado || '');
assert.ok(!/Contagem, Juiz de Fora/.test(e1), 'a lista não deve mais ir no estado (parte sem cache)');
assert.match(e1, /cidades_atendidas: a lista está no bloco \[CIDADES_ATENDIDAS\]/, 'o estado aponta para o bloco');
assert.match(e1, /NÃO peça CEP/, 'a ordem de não pedir CEP continua');
assert.deepStrictEqual((r1.ctx || {}).cidadesAtendidas, ['Contagem', 'Juiz de Fora', 'Ipatinga'], 'o 7 · Extrair continua recebendo a lista');
const sysDin = sys1[sys1.length - 1];
assert.ok(!sysDin.cache_control, 'a parte dinâmica não leva cache');
assert.ok(sys1.filter((b) => b.cache_control).length <= 4, 'no máximo 4 pontos de cache');

// 4. cidade já resolvida (cluster) → sem bloco de cidades; o fixo continua com cache de 1 h
const r2 = motor('quero o mais barato', { cep: '32000000', cidade: 'Contagem', cluster: 'regular', dentro_area: true, etapa: 'planos' });
const sys2 = r2.system || [];
assert.deepStrictEqual(sys2[0] && sys2[0].cache_control, { type: 'ephemeral', ttl: '1h' }, 'fixo com cache de 1 h também depois do CEP');
assert.ok(!sys2.some((b) => /\[CIDADES_ATENDIDAS\]/.test(b.text)), 'com a cidade resolvida, o bloco das cidades não vai');

console.log('ok — mari_local_custo_cache (4 casos)');
