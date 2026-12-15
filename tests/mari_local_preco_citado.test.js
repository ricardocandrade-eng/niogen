// NIOGEN | tests/mari_local_preco_citado.test.js | 15/12/2026 — Claude Code (caso L-1376; Ricardo: "Acredito que ela tenha
// pecado nesse atendimento" → "Sim, consertar"). Sem API: node tests/mari_local_preco_citado.test.js
// O cliente pediu "o plano de 70 reais", que EXISTE em Curitiba (Nio Empresas Fibra 400 Mega, CNPJ/MEI). A Mari só via a tabela de
// pessoa física e respondeu "pode ser de outra região"; ele mandou o print do site e ela repetiu "de outra região"; ele ameaçou
// denunciar. As falas "dela" abaixo são as da conversa real. Roda o 5b · Motor e o 7 · Extrair como o n8n roda.
const fs = require('fs');
const assert = require('assert');
const DIR = process.argv[2] || 'n8n/mari';
const MOTOR = fs.readFileSync(`${DIR}/n05b_motor.js`, 'utf8').replace('__MODELO__', "'modelo-teste'").replace('__HIST_MAX__', '0');
const EXTRAIR = fs.readFileSync(`${DIR}/n07_extrair.js`, 'utf8');
const P = (codigo, nome, portfolio, velocidade_mb, preco, preco_cartao, variante = 'regular') => ({ codigo, nome, portfolio, variante, velocidade_mb,
  preco, preco_cartao, wifi: 'Wi-Fi 5', inclusos: [], internet_5g: null, taxa_habilitacao: 540, isencao_meses: portfolio === 'empresas' ? 24 : 12 });
const REG = [P('V-REG-FIBRA', 'Nio Fibra 600 Mega', 'varejo', 600, 110, 95), P('V-REG-ESS', 'Nio Essencial 800 Mega + 10 GB', 'varejo', 800, 140, 125),
  P('E-REG-FIBRA', 'Nio Empresas Fibra 400 Mega', 'empresas', 400, 70, null), P('E-REG-ESS', 'Nio Empresas Essencial 700 Mega + 10 GB', 'empresas', 700, 110, 95)];
const PC = { regular: [{ codigo: 'V-REG-FIBRA', nome: 'Nio Fibra 600 Mega', preco: 110, preco_cartao: 95 }, { codigo: 'V-REG-ESS', preco: 140, preco_cartao: 125 }],
  btu: [{ codigo: 'V-O50-FIBRA', preco: 55, preco_cartao: null }, { codigo: 'V-O50-ESS', preco: 70, preco_cartao: null }] };
const TX = { abertura_versao: 'b4_241126', abertura_formato: 'botoes', abertura_botoes: 'casa,comercio,cliente',
  abertura_corpo_b4: 'Aqui é a Mari. A partir de R$ {preco_entrada}.', abertura_corpo_b4_sem_preco: 'Aqui é a Mari, da Nio 😊',
  viabilidade_prova_social: 'Boa notícia: passa fibra {no_bairro} ✅ A rede da Nio já está puxada aí' };
const CURITIBA = { id: 'c1', status: 'ativo', etapa: 'planos', segmento: 'varejo', cluster: 'regular', dentro_area: true, cidade: 'Curitiba', uf: 'PR', cep: '80020000',
  numero: '100', complemento: 'Casa 2', elegibilidade: 'ok', telefone: '5541999990000', nio_viab_resultado: 'viavel', cobertura_decisao: 'viavel',
  endereco_cep: { logradouro: 'Rua das Flores', bairro: 'Centro', localidade: 'Curitiba', uf: 'PR' }, dados: { abertura_botao: 'casa', complemento_ok: true } };
const $de = (nodes) => (n) => ({ first: () => ({ json: nodes[n] || {} }), isExecuted: !!nodes[n], all: () => [{ json: nodes[n] || {} }] });
function contexto(msg, historico, conversa, midia) {
  return { '4b · Supabase contexto': { conversa: Object.assign({}, CURITIBA, conversa), planos: (conversa || {}).cluster === null ? [] : REG },
    '4 · Preparar': { consolidado: { mensagem: msg, historico: historico || [], n_mensagens: 1, midia: midia || [] } },
    '5a · Conteúdo Mari': { promptVersao: 'mari_v7', promptBase: 'fixo\n## AGORA E HORARIO_COMERCIAL\n{{ESTADO_ATUAL}}\n{{INTERNAL_DATA}}' },
    '4c · Supabase interativo': { cartoes: [{ plano_codigo: 'V-REG-FIBRA', preco: 110, preco_cartao: 95, nome: 'Nio Fibra 600 Mega', nome_curto: 'Fibra 600 MB' }],
      textos: TX, cidades: [], planos_cidade: PC }, '2 · Entrada': { modo: 'chatwoot' } };
}
function motor(...a) {
  const nodes = contexto(...a);
  return new Function('$', '$input', '$json', '$runIndex', '$getWorkflowStaticData', MOTOR)($de(nodes), { first: () => ({ json: {} }) }, {}, 0, () => ({}))[0].json;
}
function conversa(fala, ...a) {   // motor → a fala do modelo → extrair
  const nodes = contexto(...a);
  nodes['5b · Motor'] = motor(...a);
  const $input = { first: () => ({ json: { content: [{ type: 'text', text: fala }], usage: {}, stop_reason: 'end_turn' } }) };
  return new Function('$', '$input', '$json', '$runIndex', EXTRAIR)($de(nodes), $input, {}, 0)[0].json;
}
const tudo = (r) => JSON.stringify(r.system) + JSON.stringify(r.messages);
const viol = (r) => (r.violacoes || []).join(' | ');
let falhas = 0;
function caso(nome, fn) { try { fn(); console.log(`ok  ${nome}`); } catch (e) { falhas++; console.log(`FALHOU  ${nome}: ${String(e.message).slice(0, 400)}`); } }

const PLANOS = { papel: 'mari', texto: 'A Nio atende Curitiba 🎯 Olha as opções:\n\n[carrossel: Fibra R$110/95 · Essencial R$140/125]' };
const H1 = [{ papel: 'lead', texto: 'Sobre uma instalação daquele plano de 70 reais.' }, { papel: 'mari', texto: 'Oi! Vi que você chegou pelo nosso anúncio 👋' },
  { papel: 'lead', texto: '🏡 Pra minha casa' }, PLANOS];
const NEGOU1 = 'Olha, no plano em Curitiba o mais em conta que eu tenho é o Nio Fibra: 600 Mega, Wi-Fi 5, por R$110 por mês (R$95 no cartão de crédito).\n\nEsse R$70 eu não encontro aqui na tabela — pode ser de alguma promoção de outra região ou período diferente, mas aí eu não consigo confirmar.\n\nQuer seguir com o Nio Fibra por R$95 no cartão (ou R$110 no boleto)?';
const NEGOU2 = 'Ah, entendi — essa página é do Nio Empresas, de outra região, e é pra CNPJ. Pra pessoa física, como é o seu caso, a tabela daqui de Curitiba é a que te passei: Nio Fibra 600 Mega por R$110 (R$95 no cartão).\n\nQuer seguir com o Nio Fibra por R$95 no cartão (ou R$110 no boleto)?';
const CERTA = 'Esse de R$70 existe aqui em Curitiba, sim: é o Nio Fibra de 400 Mega da linha Empresas, pra quem tem CNPJ ou MEI.\n\nVocê tem CNPJ ou MEI?';
const FOTO = [{ tipo: 'imagem', url_ia: 'https://x/y.jpg', url_ia_ate: new Date(Date.now() + 6e5).toISOString() }];

// ── 1) o motor reconhece o preço da outra tabela ──
caso('1: "Quero o plano de 70 reais" → a tabela Empresas vai junto e o estado manda perguntar do CNPJ', () => {
  const t = tudo(motor('Quero o plano de 70 reais', H1));
  assert.match(t, /E-REG-FIBRA/); assert.match(t, /preco_citado: R\$70[^\n]*EXISTE/); assert.match(t, /CNPJ ou MEI/);
});
caso('1: o preço dito só na 1ª mensagem ainda vale na hora dos planos', () => {
  const t = tudo(motor('Cs 2', H1.slice(0, 3))); assert.match(t, /preco_citado: R\$70[^\n]*EXISTE/); assert.match(t, /E-REG-FIBRA/);
});
caso('1: já perguntou do CNPJ e ele disse só "tenho sim" → a tabela Empresas continua lá', () => {
  assert.match(tudo(motor('Tenho sim', [...H1, { papel: 'lead', texto: 'Quero o plano de 70 reais' }, { papel: 'mari', texto: CERTA }])), /E-REG-FIBRA/);
});
caso('1: disse que não tem CNPJ → o estado manda ser honesto e seguir com pessoa física', () => {
  assert.match(tudo(motor('Não tenho CNPJ', [...H1, { papel: 'mari', texto: CERTA }])), /preco_citado: R\$70[^\n]*NÃO tem CNPJ/);
});
caso('1: foto do anúncio → as duas tabelas e a ordem de procurar nas duas', () => {
  const t = tudo(motor('[Imagem enviada pelo cliente]', [], {}, FOTO)); assert.match(t, /E-REG-FIBRA/); assert.match(t, /foto_do_cliente: /);
});
caso('1: R$ 55 em Curitiba é preço real de outra cidade → o estado confirma isso', () => {
  assert.match(tudo(motor('E o de R$55,00 ?', H1.slice(3))), /preco_citado: R\$55[^\n]*OUTRAS cidades/);
});
caso('1: R$ 63 não existe em lugar nenhum → sem palpite', () => {
  assert.match(tudo(motor('vi por 63 reais', H1.slice(3))), /preco_citado: R\$63[^\n]*não está em nenhuma tabela/);
});
caso('1: respondeu só "Não" à pergunta do CNPJ → vale como sem CNPJ, também no turno seguinte', () => {
  assert.match(tudo(motor('Não', [...H1, { papel: 'mari', texto: CERTA }])), /NÃO tem CNPJ/);
  assert.match(tudo(motor('E agora?', [...H1, { papel: 'mari', texto: CERTA }, { papel: 'lead', texto: 'Não' }, { papel: 'mari', texto: 'Entendi!' }])), /NÃO tem CNPJ/);
});
caso('1: "Não é mei, tenho CNPJ" → tem CNPJ: a tabela Empresas fica', () => {
  const t = tudo(motor('Não é mei, tenho CNPJ', [...H1, { papel: 'mari', texto: CERTA }])); assert.match(t, /E-REG-FIBRA/); assert.doesNotMatch(t, /NÃO tem CNPJ/);
});
caso('1: R$ 63 já respondido não volta no turno seguinte', () => {
  assert.doesNotMatch(tudo(motor('Entendi', [PLANOS, { papel: 'lead', texto: 'vi por 63 reais' }, { papel: 'mari', texto: 'Esse valor não está na tabela daqui. O Fibra sai por R$110.' }])), /preco_citado: /);
});
caso('1: centavos ficam ("49,90 reais")', () => assert.match(tudo(motor('vi por 49,90 reais', [PLANOS])), /preco_citado: R\$49,90/));
for (const m of ['30 reais a mais?', 'Quero o de 95 reais', 'Pago 70 reais na minha internet hoje', 'tenho 70 mega', 'moro no número 70', 'Essencial']) {
  caso(`1 (controle): "${m}" não abre preço citado nem a tabela Empresas`, () => {
    const t = tudo(motor(m, H1.slice(3))); assert.doesNotMatch(t, /preco_citado: /); assert.doesNotMatch(t, /E-REG-FIBRA/);
  });
}
// ── 2) a saída barra o palpite e a negação ──
caso('2: a 1ª negação real vai para a correção', () => {
  const r = conversa(NEGOU1, 'Quero o plano de 70 reais', H1); assert.ok(r.corrigir, r.texto); assert.match(viol(r), /outra região/); assert.match(viol(r), /CNPJ/);
});
caso('2: a 2ª negação real (print do site) vai para a correção', () => {
  const r = conversa(NEGOU2, '[Imagem enviada pelo cliente]', H1.slice(3), {}, FOTO); assert.ok(r.corrigir, r.texto); assert.match(viol(r), /outra região/);
});
caso('2 (controle): a resposta certa passa', () => {
  const r = conversa(CERTA, 'Quero o plano de 70 reais', H1); assert.ok(!r.corrigir, viol(r)); assert.match(r.texto, /Você tem CNPJ ou MEI/);
});
caso('2 (controle): R$ 55 é de outra cidade de verdade → pode dizer', () => {
  const r = conversa('Esse de R$55 é de outra cidade, aqui em Curitiba começa no Nio Fibra por R$110 (R$95 no cartão).\n\nQuer seguir com ele?', 'E o de R$55,00 ?', H1.slice(3));
  assert.ok(!r.corrigir, viol(r));
});
caso('2: L-1150 — palpite sobre anúncio sem confirmação vai para a correção', () => {
  const r = conversa('O plano de R$110 é o Nio Fibra.\n\nPode ser que o anúncio que você viu tenha outras condições ou seja de outra região.\n\nQuer seguir com ele?', 'No anúncio vem falando outra coisa', H1.slice(3));
  assert.match(viol(r), /outra região/);
});
caso('2 (controle): pergunta de endereço com "outra cidade" passa', () => {
  const r = conversa('Esse CEP ainda é de Miradouro, viu? Se for outra cidade, me passa o CEP certo que eu já te mostro os planos.', 'Miradouro', H1.slice(3));
  assert.doesNotMatch(viol(r), /outra região/);
});
caso('2 (controle): repetir o "R$63" que o cliente disse sem R$ passa', () => {
  const r = conversa('Esse valor de R$63 não está na tabela daqui. O plano de entrada é o Nio Fibra por R$110 (R$95 no cartão).\n\nConsegue me mandar o print?', 'vi por 63 reais', H1.slice(3));
  assert.ok(!r.corrigir, viol(r));
});
caso('2: na hora dos planos, o carrossel sem falar do plano de R$ 70 vai para a correção; falando, a pergunta sai', () => {
  const sem = conversa('A Nio atende Curitiba 🎯 Olha as opções:\n\n[CARROSSEL_PLANOS]\n[ENDERECO: complemento=Casa 2]', 'Cs 2', H1.slice(0, 3), { cobertura_decisao: 'consultando', nio_viab_resultado: null });
  assert.match(viol(sem), /CNPJ/);
  const com = conversa(`${CERTA}\n[ENDERECO: complemento=Casa 2]`, 'Cs 2', H1.slice(0, 3));
  assert.ok(!com.corrigir, viol(com)); assert.match(JSON.stringify([com.texto, com.baloes, com.interativo]), /Você tem CNPJ ou MEI/);
  console.log('    saída:', JSON.stringify({ texto: com.texto, inter: com.interativo }).slice(0, 700));
});
caso('2 (controle): sem CNPJ, explicar e seguir com pessoa física passa', () => {
  const r = conversa('Entendi! O de R$70 é só pra CNPJ ou MEI, então pra sua casa fica o Nio Fibra, 600 Mega, por R$95 no cartão.\n\nQuer seguir com ele?', 'Não tenho CNPJ', [...H1, { papel: 'mari', texto: CERTA }]);
  assert.ok(!r.corrigir, viol(r));
});
// ── 3) a abertura responde ao preço ──
const NOVA = { cluster: null, cep: null, numero: null, complemento: null, cidade: null, dentro_area: null, endereco_cep: null, cobertura_decisao: null, nio_viab_resultado: null, etapa: 'abertura', dados: {} };
caso('3: 1ª mensagem com "plano de 70 reais" → a abertura fala dele e mantém os botões', () => {
  const it = motor('Sobre uma instalação daquele plano de 70 reais.', [], NOVA).fixo.interativo;
  assert.match(it.corpo, /plano de R\$ 70/); assert.match(it.corpo, /casa ou empresa/); assert.strictEqual(it.botoes.length, 3); assert.match(it.fallbackTexto, /plano de R\$ 70/);
});
for (const m of ['Oi, quero saber mais', 'Quero o de R$ 95/mês']) {
  caso(`3 (controle): "${m}" → abertura de sempre`, () => assert.doesNotMatch(motor(m, [], NOVA).fixo.interativo.corpo, /que você viu/));
}
// ── 4) viável que chegou depois dos planos ──
caso('4: viável e ainda não dito → o estado manda avisar nesta resposta', () => assert.match(tudo(motor('Qual o prazo?', [PLANOS])), /viabilidade_a_avisar: SIM/));
caso('4 (controle): já avisou → não repete', () => assert.doesNotMatch(tudo(motor('Qual o prazo?', [PLANOS, { papel: 'mari', texto: 'Boa notícia: passa fibra no Centro ✅' }])), /viabilidade_a_avisar/));
caso('4 (controle): ainda consultando → nada', () => assert.doesNotMatch(tudo(motor('Qual o prazo?', [PLANOS], { cobertura_decisao: 'consultando', nio_viab_resultado: null })), /viabilidade_a_avisar/));
// ── 5) ameaça de denúncia → uma pessoa na hora ──
for (const m of ['Negativo, esta sendo veiculado aqui, anúncio mentiroso. VOU DENUNCIAR A EMPRESA', 'isso é propaganda enganosa', 'vou no procon']) {
  caso(`5: "${m.slice(0, 40)}" → urgencia_alta`, () => {
    const r = conversa('Quer seguir com o Nio Fibra por R$95 no cartão?', m, H1);
    assert.ok(!r.corrigir, viol(r)); assert.strictEqual((r.handoff || {}).motivo, 'urgencia_alta'); assert.match(r.texto, /nosso time/); assert.doesNotMatch(r.texto, /Quer seguir/);
    assert.match(r.handoff.lead.briefing, /DEN[UÚ]NCIA/);
  });
}
for (const m of ['Esse anúncio é de verdade?', 'não é golpe não né?', 'esse anúncio é falso?']) {
  caso(`5 (controle): "${m}" não chama o time`, () => { const r = conversa('É de verdade, sim! Quer seguir com o Nio Fibra?', m, H1.slice(3)); assert.ok(!r.handoff, JSON.stringify(r.handoff)); });
}
console.log(falhas ? `\n${falhas} FALHA(S)` : '\ntudo ok'); process.exit(falhas ? 1 : 0);
