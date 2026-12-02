// NIOGEN | tests/mari_n07_local_referencia_data_cidade.test.js | 01/12/2026 — Claude Code (achados da 1ª bateria completa
// desde ~13/11; Ricardo: "Sim, faz tudo!")
// Sem API: node tests/mari_n07_local_referencia_data_cidade.test.js n8n/mari/n07_extrair.js
// Três comportamentos da Mari vistos na bateria (e dois deles na produção de 01/12):
//  1) referência dita fora de hora ("Apto 403, perto da igreja") não era gravada — a Mari dizia "anotei" e perguntava de novo;
//  2) a pergunta da data saía colada em outra pergunta ou antes de nome/CPF/e-mail, e voltava a cada turno (L-677, cenário ba);
//  3) "Uberlândia a gente atende!" para cidade fora da lista das cidades atendidas (cenário av, P49).
// CPF de teste (dígito verificador certo, de ninguém): 529.982.247-25.
const fs = require('fs');
const assert = require('assert');
const code = fs.readFileSync(process.argv[2] || 'n8n/mari/n07_extrair.js', 'utf8');
function rodar(bruto, msg, historico = [], conversa = {}, ctxExtra = {}) {
  const nodes = {
    '5b · Motor': { ctx: Object.assign({ conversaId: 'c1', t0: Date.now(), turnoIds: [1], promptVersao: 'mari_v7', dentroHorario: true,
      planos: [{ codigo: 'V-REG-FIBRA', nome: 'Nio Fibra', preco: 110, preco_cartao: 95, velocidade_mb: 600, taxa_habilitacao: 540, isencao_meses: 12, portfolio: 'varejo', variante: 'regular' }],
      conversa: Object.assign({ id: 'c1', etapa: 'coleta', cidade: 'Juiz de Fora', cep: '36035130', numero: '123', complemento: 'Apto 403', elegibilidade: 'ok',
        plano_escolhido: 'V-REG-FIBRA', telefone: '5532999990000', dados: { complemento_ok: true } }, conversa) }, ctxExtra) },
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
const chaveBotoes = (r) => ((r.interativo || {}).chave) || null;
const tudo = (r) => [r.texto, ...(r.baloes || []), (r.interativo || {}).corpo].filter(Boolean).join('\n');
const COMPLETO = { nome: 'Ana Teste da Silva', cpf: '52998224725', email: 'anateste@gmail.com', complemento_ok: true, referencia: 'perto da igreja' };

// ── 1) referência fora de hora ──
const r1 = rodar('Boa, anotei a referência! Isso vai ajudar o técnico a achar certinho.', 'Perto da Avenida Rio Branco, atrás da farmácia',
  [{ papel: 'mari', texto: 'Qual destas datas você prefere para a instalação?\n\n[botões: Qua, 02/12 / Qui, 03/12 / Sex, 04/12]' }],
  { forma_pagamento: 'boleto', dados: { nome: 'Ana Teste da Silva', cpf: '52998224725', email: 'anateste@gmail.com', complemento_ok: true } });
caso('referência dita no meio da pergunta da data é gravada', () => assert.match(String(dadosDe(r1).referencia || ''), /avenida rio branco/i, `dados: ${JSON.stringify(dadosDe(r1))}`));
const r2 = rodar('Beleza, Apto 403 anotado, e guardei que é perto da igreja também.', 'Apto 403, perto da igreja',
  [{ papel: 'mari', texto: 'Tem complemento, tipo Casa A ou B, apto, bloco ou loja?' }], { etapa: 'endereco', plano_escolhido: null, dados: {} });
caso('"Apto 403, perto da igreja": a referência entra junto com o complemento', () => assert.match(String(dadosDe(r2).referencia || ''), /perto da igreja/i, `dados: ${JSON.stringify(dadosDe(r2))}`));
const r3 = rodar('Show, já anotei a referência.', 'Não tem complemento. Referência: em frente à padaria',
  [{ papel: 'mari', texto: 'Tem complemento, tipo Casa A ou B, apto, bloco ou loja?' }], { etapa: 'endereco', plano_escolhido: null, dados: {} });
caso('"Referência: em frente à padaria"', () => assert.match(String(dadosDe(r3).referencia || ''), /em frente [àa] padaria/i, `dados: ${JSON.stringify(dadosDe(r3))}`));
const r4 = rodar('Combinado!', 'Não tem', [{ papel: 'mari', texto: 'Tem um ponto de referência perto da sua casa?' }], { dados: { complemento_ok: true } });
caso('"Não tem" não vira referência', () => assert.ok(!dadosDe(r4).referencia || /n[ãa]o tem/i.test(dadosDe(r4).referencia), `gravou ${dadosDe(r4).referencia}`));
const r5 = rodar('Perfeito!', 'Perto do shopping', [], { dados: { referencia: 'ao lado da escola', complemento_ok: true } });
caso('referência já gravada não é trocada', () => assert.ok(!dadosDe(r5).referencia || dadosDe(r5).referencia === 'ao lado da escola', `trocou: ${dadosDe(r5).referencia}`));

// ── 2) pergunta da data ──
const r6 = rodar('Boleto então, R$110 por mês.\n\nMe manda seu nome completo e CPF que eu já adianto aqui.', 'Boleto',
  [{ papel: 'mari', texto: 'Me manda seu nome completo e CPF que eu já adianto aqui.' }], { forma_pagamento: 'boleto', dados: { complemento_ok: true } });
caso('cenário ba: sem nome e CPF, a pergunta da data NÃO sai junto do pedido dos dados', () => {
  assert.notStrictEqual(chaveBotoes(r6), 'data', `botões: ${JSON.stringify(r6.interativo)}`);
  assert.ok(!/qual destas datas/i.test(tudo(r6)), `fala: «${tudo(r6)}»`);
  assert.match(tudo(r6), /nome completo e CPF/i);
});
const r7 = rodar('Fechado, débito automático então.\n\nDébito automático pelo Banco do Brasil ou Nubank? Se for um desses, você vai precisar autorizar no app do banco em até 5 dias.',
  'Débito automático', [], { forma_pagamento: 'dacc', dados: COMPLETO });
caso('L-677: outra pergunta na mesma fala (banco do débito) → a data fica para o próximo turno', () => {
  assert.notStrictEqual(chaveBotoes(r7), 'data', `botões: ${JSON.stringify(r7.interativo)}`);
  assert.match(tudo(r7), /Banco do Brasil ou Nubank\?/);
});
const r8 = rodar('Combinado, boleto então: R$110 por mês.', 'Boleto bancário', [], { forma_pagamento: 'boleto', dados: COMPLETO });
caso('nada pendente (nome, CPF e e-mail na ficha, sem outra pergunta): os botões de data saem', () => assert.strictEqual(chaveBotoes(r8), 'data', `interativo: ${JSON.stringify(r8.interativo)} · fala «${tudo(r8)}»`));
const r9 = rodar('Combinado, boleto então.\n\nQual destas datas você prefere para a instalação?', 'Boleto bancário', [], { forma_pagamento: 'boleto', dados: COMPLETO });
caso('a pergunta da data escrita pelo modelo continua virando botões', () => assert.strictEqual(chaveBotoes(r9), 'data', `interativo: ${JSON.stringify(r9.interativo)}`));

// ── 3) cidade fora da área afirmada como atendida ──
const LISTA = { cidadesAtendidas: ['Juiz de Fora', 'Contagem', 'Cabo Frio', 'Belo Horizonte'] };
const SEM_CIDADE = { etapa: 'abertura', cidade: null, cep: null, numero: null, complemento: null, elegibilidade: null, plano_escolhido: null, dados: { abertura: 'b4_241126' } };
const r10 = rodar('Perfeito, Uberlândia a gente atende!\n\nAgora me passa o CEP e o número da casa que eu já confiro certinho o seu endereço.', 'Uberlândia no Santa Mônica',
  [{ papel: 'mari', texto: 'Me diz a sua cidade que eu já te mostro os planos' }], SEM_CIDADE, LISTA);
caso('cenário av: "Uberlândia a gente atende!" (fora da lista) vira reescrita', () => assert.ok(r10.corrigir, `passou sem reescrita: «${tudo(r10)}»`));
const r11 = rodar('Boa, Cabo Frio a gente atende sim!\n\nMe passa o CEP e o número da casa?', 'Cabo Frio no Peró',
  [{ papel: 'mari', texto: 'Me diz a sua cidade que eu já te mostro os planos' }], SEM_CIDADE, LISTA);
caso('cidade da lista afirmada como atendida não é barrada por esta regra', () => {
  const motivo = JSON.stringify(r11.corrigir || '');
  assert.ok(!/cidades_atendidas/.test(motivo), `barrou cidade atendida: ${motivo}`);
});
const r12 = rodar('Me conta a sua cidade? A gente atende várias cidades, em vários estados.', 'Vocês atendem onde?',
  [], SEM_CIDADE, LISTA);
caso('"a gente atende várias cidades" não é barrado', () => assert.ok(!/cidades_atendidas/.test(JSON.stringify(r12.corrigir || '')), JSON.stringify(r12.corrigir)));
const r13 = rodar('Uberlândia atende certinho!\n\nMe passa seu CEP e o número da casa que eu já confiro tudo pra você?', 'Uberlândia no Santa Mônica',
  [{ papel: 'mari', texto: 'Me diz a sua cidade que eu já te mostro os planos' }], SEM_CIDADE, LISTA);
caso('"Uberlândia atende certinho" (sem "a gente") também vira reescrita', () => assert.ok(r13.corrigir, `passou sem reescrita: «${tudo(r13)}»`));
const r14 = rodar('Entendi! Como você já é cliente Nio, quem te atende é a própria Nio — pelo App Nio ou no 0800 001 1000.', 'Já sou cliente',
  [], SEM_CIDADE, LISTA);
caso('"quem te atende é a própria Nio" (atender a pessoa) não é barrado', () => assert.ok(!/cidades_atendidas/.test(JSON.stringify(r14.corrigir || '')), JSON.stringify(r14.corrigir)));
const PEDIU_CIDADE = Object.assign({}, SEM_CIDADE, { dados: { abertura: 'b4_241126', abertura_pediu_cidade: true } });
const r15 = rodar('Perfeito, então! Me manda o CEP e o número da casa que eu já consulto as opções pra você.', 'Uberlândia no Santa Mônica',
  [{ papel: 'mari', texto: 'Me diz a sua cidade que eu já te mostro os planos' }], PEDIU_CIDADE, LISTA);
caso('depois da pergunta da cidade, resposta sem cidade atendida + pedido de CEP vira reescrita', () => assert.ok(r15.corrigir, `passou sem reescrita: «${tudo(r15)}»`));
const r16 = rodar('Me confirma só uma coisa: qual é a sua cidade?', 'no Santa Mônica',
  [{ papel: 'mari', texto: 'Me diz a sua cidade que eu já te mostro os planos' }], PEDIU_CIDADE, LISTA);
caso('perguntar a cidade de novo (sem pedir CEP) passa', () => assert.ok(!r16.corrigir, JSON.stringify(r16.corrigir)));
const r17 = rodar('Boa! Me passa o CEP e o número da casa?', 'Moro em Contagem',
  [{ papel: 'mari', texto: 'Me diz a sua cidade que eu já te mostro os planos' }], PEDIU_CIDADE, LISTA);
caso('cidade atendida na resposta: pedir o CEP passa', () => assert.ok(!/cidades_atendidas/.test(JSON.stringify(r17.corrigir || '')), JSON.stringify(r17.corrigir)));
console.log(falhas ? `\n${falhas} FALHA(S)` : '\ntudo verde');
process.exit(falhas ? 1 : 0);
