// NIOGEN | extensao/testar_travas.mjs | 12/11/2026 — Claude Code (docs/Prompt_extensao_ate_resumo_121126_0100.md)
// Teste das travas da condução até o Resumo. Roda com `node extensao/testar_travas.mjs`, sem dependências. Tem que dar VERDE
// antes de qualquer commit que mexa em travas.js ou na condução do content.js.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import vm from 'node:vm';

const aqui = dirname(fileURLToPath(import.meta.url));
const ctx = vm.createContext({});
vm.runInContext(readFileSync(join(aqui, 'travas.js'), 'utf8'), ctx);
const T = ctx.NIOGEN_TRAVAS;

let ok = 0, falhou = 0;
function caso(nome, cond) {
  if (cond) { ok += 1; } else { falhou += 1; console.log(`  FALHOU: ${nome}`); }
}
const pode = (alvo) => T.conferirClique(alvo).ok;

// ── 1. lista branca por etapa ──
caso('E1 Avançar', pode({ tipo: 'botao', texto: 'Avançar', etapa: 1 }));
caso('E1 Avançar com seta', pode({ tipo: 'botao', texto: 'Avançar →', etapa: 1 }));
caso('E1 Buscar não', !pode({ tipo: 'botao', texto: 'Buscar', etapa: 1 }));
caso('E1 opção da lista (UF/PDV/matrícula)', pode({ tipo: 'opcao', texto: 'TT837725 - JOYSSE', etapa: 1 }));
caso('E2 Buscar', pode({ tipo: 'botao', texto: 'Buscar', etapa: 2 }));
caso('E2 Avançar', pode({ tipo: 'botao', texto: 'Avançar', etapa: 2 }));
caso('E2 opção de endereço', pode({ tipo: 'opcao', texto: 'Rua São Sebastião, 420 - Centro', etapa: 2 }));
caso('E2 caixa Sem número', pode({ tipo: 'caixa', texto: 'Sem número', etapa: 2 }));
caso('E3 Buscar', pode({ tipo: 'botao', texto: 'Buscar', etapa: 3 }));
caso('E3 opção de lista não', !pode({ tipo: 'opcao', texto: 'qualquer', etapa: 3 }));
caso('E4 Avançar', pode({ tipo: 'botao', texto: 'Avançar', etapa: 4 }));
caso('E4 aceite WhatsApp (caixa)', pode({ tipo: 'caixa', texto: 'Aceito receber comunicações pelo WhatsApp', etapa: 4 }));
caso('E4 Buscar não', !pode({ tipo: 'botao', texto: 'Buscar', etapa: 4 }));
caso('E5 Avançar (até o Resumo)', pode({ tipo: 'botao', texto: 'Avançar', etapa: 5 }));
caso('E5 radio da forma', pode({ tipo: 'caixa', texto: 'Boleto', etapa: 5 }));
caso('E5 Selecionar oferta', pode({ tipo: 'botao', texto: 'Selecionar', etapa: 5 }));
caso('E6 Resumo: nenhum clique (botão)', !pode({ tipo: 'botao', texto: 'Avançar', etapa: 6 }));
caso('E6 Resumo: nenhum clique (caixa)', !pode({ tipo: 'caixa', texto: 'Li e aceito', etapa: 6 }));
caso('E7: nenhum clique', !pode({ tipo: 'botao', texto: 'Avançar', etapa: 7 }));
caso('etapa desconhecida: nada', !pode({ tipo: 'botao', texto: 'Avançar', etapa: null }));
caso('botão fora da lista (Voltar)', !pode({ tipo: 'botao', texto: 'Voltar', etapa: 3 }));

// ── 2. lista negra, em qualquer etapa ──
for (const [texto, etapa] of [['Salvar interesse', 2], ['Seguir fora da área', 2], ['Abrir OS', 5], ['Enviar', 4], ['Enviar link', 5],
  ['Finalizar', 5], ['Confirmar', 5], ['Concluir pedido', 5], ['Ir para o checkout', 5], ['Carregar pedido', 1], ['Reenviar', 4],
  ['Consultar outro CPF', 3], ['Confirmar pedido', 6]]) {
  caso(`lista negra: ${texto} (E${etapa})`, !pode({ tipo: 'botao', texto, etapa }));
  caso(`lista negra mesmo como opção: ${texto}`, !pode({ tipo: 'opcao', texto, etapa: 2 }));
}

// ── 3. "Continuar" em popup ──
caso('E2 Continuar no modal "disponível"', pode({ tipo: 'botao', texto: 'Continuar', etapa: 2, popup: { texto: 'Viabilidade disponível para o endereço. Velocidade até 1 Giga' } }));
caso('E2 Continuar em "indisponível"', !pode({ tipo: 'botao', texto: 'Continuar', etapa: 2, popup: { texto: 'Viabilidade indisponível' } }));
caso('E2 Continuar sem falar de viabilidade', !pode({ tipo: 'botao', texto: 'Continuar', etapa: 2, popup: { texto: 'Atenção' } }));
caso('E4 Continuar com biometria no texto', !pode({ tipo: 'botao', texto: 'Continuar', etapa: 4,
  popup: { texto: 'Crédito aprovado · Elegível para todas as formas de pagamento · Clique em Continuar para enviar ao cliente o link para Biometria' } }));
caso('E4 Continuar mesmo sem biometria (popup da E4 é do humano)', !pode({ tipo: 'botao', texto: 'Continuar', etapa: 4, popup: { texto: 'Resultado da análise' } }));
caso('E2 Continuar que fala de link', !pode({ tipo: 'botao', texto: 'Continuar', etapa: 2, popup: { texto: 'Disponível. Vamos enviar o link de pagamento' } }));
caso('E3 Tentar novamente (Receita)', pode({ tipo: 'botao', texto: 'Tentar novamente', etapa: 3, popup: { texto: 'OPS, OCORREU UM ERRO!' } }));
caso('E3 Salvar interesse no popup', !pode({ tipo: 'botao', texto: 'Salvar interesse', etapa: 3, popup: { texto: 'Pedido encontrado' } }));
caso('popupSeguro sem biometria', T.popupSeguro('Viabilidade disponível'));
caso('popupSeguro com biometria', !T.popupSeguro('enviar ao cliente o link para Biometria'));

// ── 4. popups classificados ──
caso('popup recompra', T.classificarPopup('Pedido encontrado', 'Já existe outro pedido em andamento', 3) === 'pedido_em_andamento');
caso('popup celular', T.classificarPopup('', 'excede a quantidade de repetições de mesmo número permitidas', 4) === 'contato_repetido');
caso('popup e-mail', T.classificarPopup('Atenção!', 'E-mail inválido. Por favor preencha um e-mail válido', 4) === 'email_invalido');
caso('popup aprovado todas', T.classificarPopup('Resultado da análise de crédito', 'Crédito aprovado Elegível para todas as formas de pagamento', 4) === 'aprovado_todas');
caso('popup só cartão', T.classificarPopup('', 'Crédito aprovado. Elegível somente para cartão', 4) === 'aprovado_cartao');
caso('popup débito na Nio (L-70)', T.classificarPopup('Resultado da análise de crédito', 'Crédito negado CPF/CNPJ com débito na Nio. Consultar outro CPF/CNPJ Salvar interesse', 4) === 'negado_debito');
caso('negado comum segue negado', T.classificarPopup('Resultado da análise de crédito', 'Crédito negado', 4) === 'negado');
caso('popup negado', T.classificarPopup('', 'Crédito não aprovado', 4) === 'negado');
caso('popup Receita', T.classificarPopup('', 'OPS, OCORREU UM ERRO!', 3) === 'receita_retry');
caso('motivo recompra', T.MOTIVO_POPUP.pedido_em_andamento === 'recompra');
// 0383 (L-82): o popup do ENDEREÇO é outro resultado; o do CPF continua pedido_em_andamento
caso('popup pedido no endereço', T.classificarPopup('Indisponível', 'Pedido encontrado Não é possível abrir um pedido para o endereço consultado pois identificamos que já existe um pedido (Nova Fibra) em andamento para o endereço informado.', 2) === 'pedido_endereco');
caso('popup pedido no CPF continua', T.classificarPopup('Pedido encontrado', 'Não é possível abrir um novo pedido, pois já existe outro pedido (Nova Fibra) em andamento para este cliente.', 3) === 'pedido_em_andamento');
caso('motivo recompra (endereço)', T.MOTIVO_POPUP.pedido_endereco === 'recompra');

// ── 5. rede: regras casando com URLs de amostra ──
const B = (url, metodo = 'POST', pos = true) => T.redeBloqueada(url, metodo, pos);
const API = 'https://pap-api.niointernet.com.br/';
caso('rede: checkout/enviar barrado', !!B(`${API}api/portal/aberturaos/checkout/enviar`));
caso('rede: aberturaos POST barrado', !!B(`${API}api/portal/aberturaos/abrir`));
caso('rede: biometria/envio barrado', !!B(`${API}api/portal/biometria/envio`));
caso('rede: pagamento/reenviolink barrado', !!B(`${API}api/portal/pagamento/reenviolink`));
caso('rede: dadosBancarios barrado', !!B(`${API}api/portal/dadosBancarios/salvar`));
caso('rede: SAVE_LEAD barrado', !!B(`${API}api/portal/lead/SAVE_LEAD`));
caso('rede: prevenda barrado', !!B(`${API}api/portal/prevenda/salvar`));
caso('rede: carrinho …/enviar barrado', !!B(`${API}api/portal/carrinho/123/enviar`));
caso('rede: portabilidade (não consulta) barrado', !!B(`${API}api/portal/novafibra/portabilidadenovafibra/salvar`));
caso('rede: portabilidade consulta LIBERADA', !B(`${API}api/portal/novafibra/portabilidadenovafibra/consultaDdd/MG`, 'GET'));
caso('rede: portabilidade consultaOperadoras LIBERADA', !B(`${API}api/portal/novafibra/portabilidadenovafibra/consultaOperadoras`, 'GET'));
caso('rede: leitura do carrinho (GET) liberada', !B(`${API}api/portal/aberturaos/carrinho/98765`, 'GET'));
caso('rede: carrinho POST em aberturaos barrado', !!B(`${API}api/portal/aberturaos/carrinho/98765`, 'POST'));
caso('rede: interesse barrado depois da E2', !!B(`${API}api/portal/interesse/salvar`, 'POST', true));
caso('rede: interesse livre até a E2', !B(`${API}api/portal/interesse/consulta`, 'GET', false));
caso('rede: viabilidade livre', !B(`${API}api/portal/novafibra/viabilidade/consulta`, 'POST'));
caso('rede: crédito livre', !B(`${API}api/portal/novafibra/analiseCredito`, 'POST'));
caso('rede: regras com tabIds', T.regrasRede(42, true).every((r) => r.condition.tabIds.length === 1 && r.condition.tabIds[0] === 42));
caso('rede: interesse só depois da E2', !T.regrasRede(1, false).some((r) => r.condition.regexFilter === 'interesse')
  && T.regrasRede(1, true).some((r) => r.condition.regexFilter === 'interesse'));
caso('rede: ids na faixa da condução', T.regrasRede(1, true).every((r) => T.idsRegras().includes(r.id)));
caso('rede: regexFilter sem lookahead (RE2)', T.regrasRede(1, true).every((r) => !/\(\?[=!<]/.test(r.condition.regexFilter)));
// 0.6.1: o Chrome recusou a 7401 (> 2 KB compilada) por causa de {1,40}. Sem repetição contada e regex curta.
caso('rede: regexFilter sem repetição contada {n,m} (limite de 2 KB do Chrome)', T.regrasRede(1, true).every((r) => !/\{\d/.test(r.condition.regexFilter) && r.condition.regexFilter.length <= 80));
caso('rede: consulta da portabilidade liberada (com id e query)', B('https://x/api/portabilidadenovafibra/consultaPlanos/ABC-12?uf=MG', 'GET') === null);
caso('rede: portabilidade fora da consulta barrada', B('https://x/api/portabilidadenovafibra/consultaPlanos/1/salvar') !== null);
caso('rede: leitura do carrinho liberada (GET com id)', B('https://x/api/aberturaos/carrinho/9f3a?x=1', 'GET') === null);
caso('rede: carrinho/<id>/enviar barrado mesmo em GET', B('https://x/api/aberturaos/carrinho/9f3a/enviar', 'GET') !== null);
caso('rede: carrinho em POST barrado', B('https://x/api/aberturaos/carrinho/9f3a', 'POST') !== null);

// ── 6. forma de pagamento e oferta ──
caso('DACC para', !T.formaDaVenda('dacc').ok && T.formaDaVenda('dacc').motivo === 'dacc');
caso('boleto → BOLETO', T.formaDaVenda('boleto').valor === 'BOLETO');
caso('cartão → CREDITO', T.formaDaVenda('cartao').valor === 'CREDITO');
caso('venda sem forma para (o rádio do portal não é a escolha do cliente)', !T.formaDaVenda('').ok && T.formaDaVenda(null).motivo === 'sem_forma');
caso('forma da OS: a tocada vence a lida', T.formaNaOS('cartao', 'boleto') === 'cartao');
caso('forma da OS: sem toque, a marcada na Etapa 5', T.formaNaOS(null, 'cartao') === 'cartao');
caso('forma da OS: nada lido → nada', T.formaNaOS(null, undefined) === null);
const cartoes = [
  T.lerOferta('NIO FIBRA ESSENCIAL\n500 Mega\nR$ 99,99/mês\nCom fidelidade'),
  T.lerOferta('NIO FIBRA ULTRA\n1 Giga\nR$ 149,99/mês\nCom fidelidade'),
  T.lerOferta('NIO FIBRA ULTRA\n1 Giga\nR$ 159,99/mês\nSem fidelidade'),
];
caso('oferta lida (giga → 1000)', cartoes[1].megas === 1000 && cartoes[1].preco === 149.99);
caso('oferta única casa', T.casarOferta(cartoes, { nomes: ['Nio Fibra Ultra'], megas: 1000, precos: [149.99] }).i === 1);
caso('oferta ambígua para', !T.casarOferta(cartoes, { nomes: ['Nio Fibra Ultra'], megas: 1000, precos: [149.99, 159.99] }).ok);
caso('oferta ausente para', !T.casarOferta(cartoes, { nomes: ['Nio Fibra Super'], megas: 700, precos: [119.99] }).ok);
caso('oferta com preço errado para', !T.casarOferta(cartoes, { nomes: ['Nio Fibra Essencial'], megas: 500, precos: [89.99] }).ok);

// ── 7. endereço e complemento (52 ≠ 520; nunca troca de unidade) ──
caso('endereço pelo número exato', T.alvoEndereco(['Rua A, 520 - Centro', 'Rua A, 52 - Centro'], '52').alvo === 'Rua A, 52 - Centro');
caso('endereço único', T.alvoEndereco(['Rua A - Centro'], '').alvo === 'Rua A - Centro');
caso('endereço sem número claro para', !T.alvoEndereco(['Rua A, 10', 'Rua B, 20'], '30').ok);
// 0.13.2 (05/12, CEP 36705-120): a mesma rua cadastrada duas vezes — a rua da venda desempata
const LEOP = ['Rua Professora Conceicao S M Castro, 95 - Arthur Leao, Leopoldina - MG',
  'Rua Professora Conceição Soares Monteiro Castro, 95 - Arthur Leão, Leopoldina - MG'];
const RUA_LEOP = 'Rua Professora Conceição Soares Monteiro Castro';
caso('dois com o número, sem rua: para como antes', !T.alvoEndereco(LEOP, '95').ok);
caso('dois com o número, rua desempata', T.alvoEndereco(LEOP, '95', RUA_LEOP).alvo === LEOP[1]);
caso('rua desempata entre ruas diferentes', T.alvoEndereco(['Rua Álvaro Cruz, 99 - Centro', 'Rua Alvaro Coelho De Andrade Lemos, 99 - Centro'], '99', 'Rua Alvaro Coelho de Andrade Lemos').alvo === 'Rua Alvaro Coelho De Andrade Lemos, 99 - Centro');
caso('dois com o número e nenhum da rua: para', !T.alvoEndereco(['Rua A, 10', 'Rua B, 10'], '10', 'Rua C').ok);
caso('duas iguais da mesma rua: para (nunca adivinha)', !T.alvoEndereco(['Rua A, 10 - Centro', 'Rua A, 10 - Fundos'], '10', 'Rua A').ok);
caso('um só com o número segue mesmo com rua abreviada', T.alvoEndereco(['Rua Prof C S M Castro, 95', 'Rua B, 20'], '95', RUA_LEOP).alvo === 'Rua Prof C S M Castro, 95');
caso('Avenida × Rua não decide', T.mesmaRua('Avenida Corcovado, 10', 'Rua Corcovado') === true);
caso('Travessa × Rua é outra rua', T.mesmaRua('Travessa Corcovado, 10', 'Rua Corcovado') === false);
caso('Dr. por extenso', T.mesmaRua('R. Dr. João Pinheiro, 99', 'Rua Doutor João Pinheiro') === true);
caso('sem número: a rua escolhe a única dela', T.alvoEndereco(['Rua A - Centro', 'Rua B - Centro'], 'S/N', 'Rua B').alvo === 'Rua B - Centro');
caso('complemento 403 → Apartamento 403', T.alvoComplemento(['Apartamento 1403', 'Apartamento 403'], '403').alvo === 'Apartamento 403');
caso('complemento fora da lista para', !T.alvoComplemento(['Apartamento 101'], '205').ok);
caso('complemento com blocos sem bloco para', !T.alvoComplemento(['Bloco 1 - Apartamento 205', 'Bloco 2 - Apartamento 205'], '205').ok);
caso('complemento com bloco dito casa', T.alvoComplemento(['Bloco 1 - Apartamento 205', 'Bloco 2 - Apartamento 205'], 'Bloco 2 apto 205').alvo === 'Bloco 2 - Apartamento 205');

// ── 8. texto redigido para o NIOGEN ──
caso('redigir tira CPF, celular e e-mail', !/\d{6}|@/.test(T.redigir('CPF 123.456.789-09, cel (32) 99999-8888, a@b.com.br')));

// ── 9. crédito pelas formas liberadas na Etapa 5 (20/11: nunca "aprovado" às cegas) ──
caso('só cartão liberado → so_cartao', T.creditoPelasFormas(['CREDITO']) === 'so_cartao');
caso('boleto liberado → aprovado', T.creditoPelasFormas(['BOLETO', 'CREDITO']) === 'aprovado');
caso('débito liberado → aprovado', T.creditoPelasFormas(['dacc']) === 'aprovado');
caso('nenhuma liberada → não grava', T.creditoPelasFormas([]) === null);

// ── 10. etapa C (20/11): OS e agenda lidas do portal, sem clicar ──
caso('OS com rótulo', T.lerOS('Pedido realizado com sucesso! Nº da OS: 12242686') === '12242686');
caso('OS "OS 12345678"', T.lerOS('OS 12345678 aberta') === '12345678');
caso('OS ordem de serviço', T.lerOS('Ordem de serviço nº 98765432 gerada') === '98765432');
caso('OS sem rótulo, número único em texto de pedido', T.lerOS('Pedido concluído ' + String.fromCharCode(10) + '12242686') === '12242686');
caso('CPF não vira OS', T.lerOS('Pedido do CPF 123.456.789-09 concluído') === null);
caso('texto sem OS nem pedido não lê', T.lerOS('Viabilidade disponível 12345678') === null);
caso('dois números soltos não lê', T.lerOS('Pedido 12345678 e 87654321') === null);
caso('período manhã', T.periodoDoTexto('Manhã') === '08:00');
caso('período 13:00 - 17:00', T.periodoDoTexto('13:00 - 17:00') === '13:00');
caso('período texto longo não lê', T.periodoDoTexto('Escolha a data e o período da instalação de manhã ou à tarde, por favor') === null);
caso('dia pelo aria-label', T.diaDoCalendario('21', '21 de novembro de 2026', '', '2026-11-20') === '2026-11-21');
caso('dia pelo cabeçalho', T.diaDoCalendario('3', '', 'Dezembro 2026', '2026-11-20') === '2026-12-03');
caso('dia sem cabeçalho, já passou → mês seguinte', T.diaDoCalendario('2', '', '', '2026-11-20') === '2026-12-02');
caso('dia sem cabeçalho, ainda vem → este mês', T.diaDoCalendario('25', '', '', '2026-11-20') === '2026-11-25');
caso('dia inválido', T.diaDoCalendario('42', '', '', '2026-11-20') === null);

// ── 11. 0.11.2 (L-259, 23/11): a caixa "Sem complemento" (checkbox, value "on") não é o complemento ──
const tenta = (f) => { try { return f(); } catch (e) { return false; } };
caso('caixa de marcar não é campo de texto', tenta(() => T.campoDeTexto('checkbox') === false && T.campoDeTexto('radio') === false && T.campoDeTexto('hidden') === false));
caso('input de texto (ou sem tipo) é campo de texto', tenta(() => T.campoDeTexto('text') === true && T.campoDeTexto('') === true && T.campoDeTexto(undefined) === true));
caso('complemento "on" não é lido', tenta(() => T.complementoLido('on') === '' && T.complementoLido(' ON ') === '' && T.complementoLido('off') === ''));
caso('complemento "Selecione" / "Sem complemento" não é lido', tenta(() => T.complementoLido('Selecione') === '' && T.complementoLido('Sem complemento') === ''));
caso('complemento de verdade é lido', tenta(() => T.complementoLido(' Apto 302 ') === 'Apto 302' && T.complementoLido('Casa B') === 'Casa B' && T.complementoLido('Onix 2') === 'Onix 2'));
caso('complemento vazio', tenta(() => T.complementoLido('') === '' && T.complementoLido(null) === ''));

// ── 12. 0.13.1 (03/12): o resultado lido do aviso do portal, com o pedido preenchido à mão ──
const res = (ti, tx, e) => { const r = T.resultadoDoPopup(ti, tx, e); return r ? `${r.qual}:${r.resultado}` : null; };
caso('viabilidade disponível → viável', res('Viabilidade', 'Endereço disponível para instalação', 2) === 'viabilidade:viavel');
caso('viabilidade indisponível não é gravada sozinha', res('Viabilidade', 'Endereço indisponível', 2) === null);
caso('crédito aprovado (todas as formas) → aprovado', res('Resultado da análise de crédito', 'Crédito aprovado Elegível para todas as formas de pagamento', 4) === 'credito:aprovado');
caso('crédito só cartão → só cartão', res('', 'Crédito aprovado. Elegível somente para cartão', 4) === 'credito:so_cartao');
caso('crédito negado → negado', res('Resultado da análise de crédito', 'Crédito negado', 4) === 'credito:negado');
caso('análise pendente → pendente', res('Resultado da análise de crédito', 'Análise pendente. Retorno em até 24h', 3) === 'credito:pendente');
caso('"Aguarde…" não é crédito pendente', res('', 'Aguarde, carregando', 4) === null);
caso('antifraude não é gravado sozinho', res('Resultado da análise de crédito', 'Negado - Critérios Antifraude', 4) === null);
caso('débito na Nio → negado com motivo debito_nio (0.13.5, L-1297)', res('Análise de crédito', 'Negado: CPF/CNPJ com débito na Nio', 4) === 'credito:negado'
  && T.resultadoDoPopup('Análise de crédito', 'Negado: CPF/CNPJ com débito na Nio', 4).motivo === 'debito_nio');
caso('negado comum vai sem motivo', !T.resultadoDoPopup('Resultado da análise de crédito', 'Crédito negado', 4).motivo);
caso('pedido em andamento não vira crédito', res('Pedido encontrado', 'Já existe outro pedido em andamento', 3) === null);
caso('fora das etapas 2 a 5 não lê', res('', 'Crédito aprovado para todas as formas', 6) === null && res('', 'disponível', 1) === null);

console.log(`\n${falhou ? 'VERMELHO' : 'VERDE'} — ${ok} ok, ${falhou} falharam`);
process.exit(falhou ? 1 : 0);
