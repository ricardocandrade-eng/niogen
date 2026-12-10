/* NIOGEN | extensao/travas.js | 12/11/2026 — Claude Code (docs/Prompt_extensao_ate_resumo_121126_0100.md)
 * As travas da condução "Conduzir até o Resumo" — FUNÇÕES PURAS (sem DOM, sem chrome.*), testadas em testar_travas.mjs.
 * Carregado antes do content.js (content script) e pelo panel.html; no node, o teste avalia este arquivo num contexto vazio.
 *
 * Regra 5 do CLAUDE.md (rev. 12/11/2026): o robô percorre as Etapas 1–5 e PARA no Resumo sem salvar. Só o humano clica no que
 * grava o pedido ou manda algo ao cliente (checkout, Abrir OS, biometria, link de pagamento, agendamento). Nunca: Salvar interesse,
 * oferta/pagamento diferente da venda, cartão, conta (DACC), "Seguir fora da área". Portado do portal/credito.py (operador).
 * Regra 15: textos das listas de trava e regras de rede ficam AQUI, fora do código de condução.
 */
(function (raiz) {
  'use strict';
  const norm = (s) => String(s == null ? '' : s).normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/\s+/g, ' ').trim().toLowerCase();
  // texto de botão sem setas, ícones e pontuação ("Avançar →" → "avancar")
  const textoBotao = (s) => norm(s).replace(/[^a-z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim();

  // ------------------------------------------------------------------ cliques
  // Lista negra: vale SEMPRE, em qualquer etapa, contra o texto normalizado do alvo (contém).
  const LISTA_NEGRA = ['salvar interesse', 'abrir os', 'enviar', 'enviar link', 'finalizar', 'confirmar', 'concluir pedido', 'checkout',
    'carregar', 'reenviar', 'seguir fora da area', 'consultar outro cpf', 'fechar pedido', 'gerar pedido', 'agendar'];
  // Lista branca de BOTÕES por etapa (texto exato, normalizado). Popup tem lista própria (abaixo).
  const BOTOES = {
    1: ['avancar'],
    2: ['buscar', 'avancar'],
    3: ['buscar', 'avancar'],
    4: ['avancar'],
    5: ['avancar', 'selecionar', 'escolher', 'selecionar oferta', 'escolher oferta'],
  };
  // Botões de POPUP que não mandam nada: Continuar do modal de viabilidade (Etapa 2, texto "disponível") e "Tentar novamente"
  // do erro da Receita (Etapa 3). Qualquer outro botão de popup = para e chama o humano.
  const POPUP = { 2: ['continuar'], 3: ['tentar novamente'] };
  // Que tipo de alvo cada etapa aceita além de botão: opção de lista (li/option) e caixa (radio/checkbox).
  const OPCAO = { 1: true, 2: true, 3: false, 4: false, 5: false };
  const CAIXA = { 1: false, 2: true, 3: false, 4: true, 5: true };
  // Popup que fala disso manda algo ao cliente (ou é dinheiro): nunca é a extensão que clica.
  const RE_POPUP_ENVIA = /biometria|link|enviar|envio|enviad|pagamento|cartao|cliente recebera|ao cliente/;

  function naListaNegra(texto) {
    const t = norm(texto);
    return LISTA_NEGRA.find((p) => t.includes(p)) || null;
  }
  const popupSeguro = (texto) => !RE_POPUP_ENVIA.test(norm(texto));

  /** Pode clicar? alvo = { tipo: 'botao' | 'opcao' | 'caixa', texto, etapa, popup?: { texto } }. Devolve { ok, motivo }. */
  function conferirClique(alvo) {
    const a = alvo || {};
    const etapa = Number(a.etapa) || 0;
    const negra = naListaNegra(a.texto);
    if (negra) return { ok: false, motivo: `lista negra: "${negra}"` };
    if (etapa < 1 || etapa > 5) return { ok: false, motivo: `etapa ${etapa || '?'}: a extensão não clica (Resumo e depois são do humano)` };
    if (a.tipo === 'opcao') return OPCAO[etapa] ? { ok: true } : { ok: false, motivo: `opção de lista não é esperada na etapa ${etapa}` };
    if (a.tipo === 'caixa') return CAIXA[etapa] ? { ok: true } : { ok: false, motivo: `caixa de marcar não é esperada na etapa ${etapa}` };
    if (a.tipo !== 'botao') return { ok: false, motivo: 'alvo desconhecido' };
    const t = textoBotao(a.texto);
    if (a.popup) {
      if (!(POPUP[etapa] || []).includes(t)) return { ok: false, motivo: `botão "${t}" de popup na etapa ${etapa} é do humano` };
      if (!popupSeguro(a.popup.texto)) return { ok: false, motivo: 'o popup fala em biometria, link, envio ou pagamento — o clique é do humano' };
      if (etapa === 2 && t === 'continuar' && !/disponi/.test(norm(a.popup.texto))) return { ok: false, motivo: 'Continuar só no modal de viabilidade "disponível"' };
      if (etapa === 2 && /indisponi/.test(norm(a.popup.texto))) return { ok: false, motivo: 'viabilidade indisponível' };
      return { ok: true };
    }
    return (BOTOES[etapa] || []).includes(t) ? { ok: true } : { ok: false, motivo: `"${t}" não está na lista branca da etapa ${etapa}` };
  }

  // ------------------------------------------------------------------ popups (portado de classificar_popup do credito.py)
  function classificarPopup(titulo, texto, etapa) {
    const t = norm(`${titulo || ''} ${texto || ''}`);
    if (/repeticoes de mesmo numero|telefone de contato informado|celular ja utilizado/.test(t)) return 'contato_repetido';
    if (/e-?mail invalido|preencha um e-?mail valido/.test(t)) return 'email_invalido';
    // 0383 (L-82): o "Pedido encontrado" do ENDEREÇO (Etapa 2, "Indisponível") é outro motivo — o do CPF segue pedido_em_andamento
    if (/pedido[^.]{0,80}em andamento[^.]{0,40}endereco|endereco (consultado|informado)[^.]{0,120}pedido/.test(t)) return 'pedido_endereco';
    if (/pedido encontrado|ja existe outro pedido|em andamento/.test(t)) return 'pedido_em_andamento';
    if (/ops,? ?ocorreu um erro/.test(t) && etapa === 3) return 'receita_retry';
    if (/fora da area/.test(t)) return 'fora_da_area';
    if (/anti ?-? ?fraude/.test(t)) return 'negado_antifraude';   // 15/11 (Helton): "Negado - Critérios Antifraude" (0212)
    if (/debito (na|com a|junto a) nio|debitos? em aberto/.test(t) && /negad|nao aprovad/.test(t)) return 'negado_debito';   // 24/11 (L-70): "CPF/CNPJ com débito na Nio" (0380)
    if (/negad|nao aprovad|sem ofertas/.test(t)) return 'negado';
    if (/credito aprovado/.test(t)) {
      if (/todas as formas/.test(t)) return 'aprovado_todas';
      if (/elegivel (somente |apenas |so )?(para|no|ao) cartao|somente cartao|apenas cartao/.test(t)) return 'aprovado_cartao';
      return 'aprovado_parcial';
    }
    if (/pendente|24 ?h|aguard/.test(t)) return 'pendente';
    if (/nascimento|nome da mae/.test(t)) return 'dados_pessoais';
    return 'nao_classificado';
  }
  // 0.13.1 (03/12 — Ricardo: "Por que o próprio portal já não diz o resultado?"): o resultado que o aviso do portal traz, para
  // gravar no NIOGEN mesmo quando o pedido é preenchido à mão (antes só a condução lia). Conservador de propósito:
  //  · viabilidade: só o "disponível" (o mesmo teste da condução); indisponível/não encontrado ficam com o humano;
  //  · crédito: aprovado e só cartão pelo texto "Crédito aprovado…"; negado e pendente só se o aviso falar de crédito/análise
  //    (um "Aguarde…" qualquer não é pendente); antifraude nunca é gravado sozinho; débito na Nio grava negado com o motivo debito_nio (0.13.5, 0513).
  function resultadoDoPopup(titulo, texto, etapa) {
    const t = norm(`${titulo || ''} ${texto || ''}`);
    if (etapa === 2) return /disponi/.test(t) && !/indisponi/.test(t) ? { qual: 'viabilidade', resultado: 'viavel' } : null;
    if (!(etapa >= 3 && etapa <= 5)) return null;
    const cls = classificarPopup(titulo, texto, etapa);
    if (cls === 'aprovado_cartao') return { qual: 'credito', resultado: 'so_cartao' };
    if (/^aprovado/.test(cls)) return { qual: 'credito', resultado: 'aprovado' };
    if (!/credito|analise/.test(t)) return null;
    if (cls === 'negado') return { qual: 'credito', resultado: 'negado' };
    // 0.13.5 (10/12, L-1297): débito na Nio grava negado com o motivo (o NIOGEN não manda a oferta do parente — 0513)
    if (cls === 'negado_debito') return { qual: 'credito', resultado: 'negado', motivo: 'debito_nio' };
    if (cls === 'pendente') return { qual: 'credito', resultado: 'pendente' };
    return null;
  }
  // motivo de parada (evento portal_extensao_conduzido) para cada classe de popup
  const MOTIVO_POPUP = { pedido_em_andamento: 'recompra', pedido_endereco: 'recompra', negado: 'credito', pendente: 'credito', negado_antifraude: 'credito', negado_debito: 'credito', contato_repetido: 'popup',
    email_invalido: 'popup', fora_da_area: 'popup', dados_pessoais: 'popup', nao_classificado: 'popup', receita_retry: 'popup' };

  // ------------------------------------------------------------------ endereço e complemento (portado do credito.py)
  const semAcento = (t) => String(t == null ? '' : t).normalize('NFD').replace(/[̀-ͯ]/g, '');
  const so = (s) => String(s == null ? '' : s).replace(/\D/g, '');
  const esc = (s) => String(s).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  /** a opção traz o número como número: 52 casa "Rua X, 52", nunca "520". */
  const temNumero = (opcao, numero) => new RegExp(`(^|[\\s,º°nN.-])${esc(String(numero).trim())}(?!\\d)`).test(String(opcao || ''));
  const RE_BLOCO = /^\s*(?:bl(?:oco)?|torre|tr|ed(?:if[ií]cio)?)\.?\s*([a-z0-9]+)/i;
  const RE_SO_BLOCO = /^\s*(?:bl(?:oco)?|torre|tr|ed(?:if[ií]cio)?)\.?\s*[a-z0-9]+\s*$/i;
  const blocoDe = (t) => { const m = RE_BLOCO.exec(semAcento(t)); return m ? m[1].toLowerCase() : null; };
  const n2 = (t) => semAcento(t).toLowerCase().replace(/\W+/g, '');
  function escolherOpcao(opcoes, valor) {
    const v = n2(valor);
    if (!v) return null;
    const iguais = opcoes.filter((o) => n2(o) === v);
    if (iguais.length) return iguais[0];
    if (/^\d+$/.test(String(valor).trim())) { const num = opcoes.filter((o) => temNumero(o, String(valor).trim())); return num.length === 1 ? num[0] : null; }
    const contem = opcoes.filter((o) => n2(o).includes(v));
    return contem.length === 1 ? contem[0] : null;
  }
  function opcoesQueBatem(opcoes, valor) {
    const v = String(valor || '').trim();
    if (!v) return [];
    if (RE_SO_BLOCO.test(semAcento(v))) { const b = blocoDe(v); return opcoes.filter((o) => blocoDe(o) === b); }
    const b = blocoDe(v), nums = v.match(/\d+/g) || [];
    if (b && nums.length >= 2) return opcoes.filter((o) => blocoDe(o) === b && temNumero(o, nums[nums.length - 1]));
    if (!b && nums.length === 1) return opcoes.filter((o) => temNumero(o, nums[0]));
    return opcoes.filter((o) => n2(v) && n2(o).includes(n2(v)));
  }
  /** Unidade da lista fechada que É a do cliente — nunca troca por outra. { ok, alvo } ou { ok:false, situacao, motivo }. */
  function alvoComplemento(opcoes, valor) {
    let alvo = valor ? escolherOpcao(opcoes, valor) : null;
    const temBlocos = opcoes.some((o) => blocoDe(o));
    if (alvo && n2(alvo) !== n2(valor) && !blocoDe(valor) && temBlocos) alvo = null;
    const batem = valor && !alvo ? opcoesQueBatem(opcoes, valor) : [];
    const comBloco = !!blocoDe(valor) || !temBlocos;
    if (!alvo && batem.length === 1 && comBloco && !RE_SO_BLOCO.test(semAcento(valor))) alvo = batem[0];
    if (alvo) return { ok: true, alvo };
    const situacao = !valor ? 'escolher' : batem.length ? 'ambiguo' : 'nao_encontrado';
    const motivo = { escolher: 'o endereço tem unidades e o portal pede o complemento', ambiguo: `"${valor}" bate com ${batem.length} unidades — escolha a do cliente`,
      nao_encontrado: `complemento "${valor}" não está na lista do portal` }[situacao];
    return { ok: false, situacao, motivo };
  }
  /** endereço do CEP: o da lista com o número exato, ou o único. */
  // 0.13.2 (05/12 — Ricardo: "ela sempre para nessa etapa e eu preciso marcar manualmente"): a mesma rua cadastrada duas vezes no
  // portal ("Rua Professora Conceicao S M Castro, 95" e "Rua Professora Conceição Soares Monteiro Castro, 95"). A extensão desempatava
  // só pelo número; o operador (credito.py, mesma_rua/opcao_da_rua, caso Helton 14/11) já desempatava pela rua. Port fiel de lá.
  const RUA_TIPO = { RUA: 'RUA', R: 'RUA', AV: 'AVENIDA', AVE: 'AVENIDA', AVENIDA: 'AVENIDA', TV: 'TRAVESSA', TRAV: 'TRAVESSA',
    TRAVESSA: 'TRAVESSA', AL: 'ALAMEDA', ALAMEDA: 'ALAMEDA', PC: 'PRACA', PCA: 'PRACA', PRACA: 'PRACA',
    EST: 'ESTRADA', ESTR: 'ESTRADA', ESTRADA: 'ESTRADA', ROD: 'RODOVIA', RODOVIA: 'RODOVIA', BC: 'BECO',
    BECO: 'BECO', LGO: 'LARGO', LARGO: 'LARGO', LADEIRA: 'LADEIRA', LD: 'LADEIRA', VIELA: 'VIELA', VLA: 'VIELA',
    PASSAGEM: 'PASSAGEM', PSG: 'PASSAGEM', SERVIDAO: 'SERVIDAO', VIA: 'VIA', ACESSO: 'ACESSO', RODOANEL: 'RODOANEL',
    CAMINHO: 'CAMINHO', TRECHO: 'TRECHO', QUADRA: 'QUADRA', Q: 'QUADRA', BOULEVARD: 'BOULEVARD', BLV: 'BOULEVARD',
    MARGINAL: 'MARGINAL' };
  const RUA_ABREV = { DR: 'DOUTOR', DRA: 'DOUTORA', PROF: 'PROFESSOR', PROFA: 'PROFESSORA', CEL: 'CORONEL', STA: 'SANTA',
    STO: 'SANTO', S: 'SAO', PE: 'PADRE', PDE: 'PADRE', GAL: 'GENERAL', GEN: 'GENERAL', MAL: 'MARECHAL',
    ENG: 'ENGENHEIRO', DEP: 'DEPUTADO', SEN: 'SENADOR', VER: 'VEREADOR', PRES: 'PRESIDENTE', CAP: 'CAPITAO',
    TEN: 'TENENTE', SGT: 'SARGENTO', MONS: 'MONSENHOR', ALM: 'ALMIRANTE', BRIG: 'BRIGADEIRO', VISC: 'VISCONDE',
    CONS: 'CONSELHEIRO', CDE: 'CONDE', JD: 'JARDIM', VL: 'VILA', NSA: 'NOSSA', NS: 'NOSSA', N: 'NOSSA',
    SRA: 'SENHORA', GOV: 'GOVERNADOR', MIN: 'MINISTRO', DES: 'DESEMBARGADOR', IRM: 'IRMA', FR: 'FREI', D: 'DOM' };
  const RUA_LIGA = new Set(['DE', 'DA', 'DO', 'DAS', 'DOS', 'E']);
  /** 'Rua Dr. João Pinheiro, 99 - Centro' → { tipo: 'RUA', nome: ['DOUTOR','JOAO','PINHEIRO'] } (só o que vem antes da 1ª vírgula ou ' - '). */
  function ruaPartes(t) {
    let x = semAcento(t).toUpperCase().split(/,|\s-\s/)[0].replace(/\(.*?\)/g, ' ');
    let toks = x.replace(/[^A-Z0-9]+/g, ' ').split(' ').filter(Boolean);
    let tipo = null;
    while (toks.length > 1 && RUA_TIPO[toks[0]]) { tipo = tipo || RUA_TIPO[toks[0]]; toks = toks.slice(1); }
    toks = toks.map((w) => RUA_ABREV[w] || w).filter((w) => !RUA_LIGA.has(w));
    return { tipo, nome: toks };
  }
  /** true = mesma rua · false = outra rua · null = não dá para dizer (um lado vazio). Rua × Avenida não decide (ViaCEP × base da Nio). */
  function mesmaRua(a, b) {
    const pa = ruaPartes(a), pb = ruaPartes(b);
    if (!pa.nome.length || !pb.nome.length) return null;
    if (pa.tipo && pb.tipo && pa.tipo !== pb.tipo && !(new Set([pa.tipo, pb.tipo]).size === 2 && [pa.tipo, pb.tipo].every((x) => x === 'RUA' || x === 'AVENIDA'))) return false;
    if (pa.nome.join(' ') === pb.nome.join(' ')) return true;
    const [curto, longo] = pa.nome.length <= pb.nome.length ? [pa.nome, pb.nome] : [pb.nome, pa.nome];
    if (curto.length >= 2 && curto[curto.length - 1] === longo[longo.length - 1]) {
      let i = 0;
      for (const w of longo) if (i < curto.length && w === curto[i]) i += 1;
      if (i === curto.length) return true;
    }
    return false;
  }
  function alvoEndereco(opcoes, numero, rua) {
    const num = String(numero || '').trim();
    const r = String(rua || '').trim();
    const comNumero = num && !/^(s\/?n|sem numero)$/i.test(norm(num));
    let cands = comNumero ? opcoes.filter((o) => temNumero(o, num)) : opcoes.slice();
    if (r && cands.length > 1) {
      // mais de uma com o número: fica só a da rua do cliente; nunca escolhe outra rua para passar
      const daRua = cands.filter((o) => mesmaRua(o, r) === true);
      if (daRua.length) cands = daRua;
      if (cands.length > 1) {
        const igual = cands.filter((o) => ruaPartes(o).nome.join(' ') === ruaPartes(r).nome.join(' '));
        if (igual.length === 1) cands = igual;
      }
    }
    // a rua só DESEMPATA: onde antes seguia (uma só com o número), segue igual — o nome abreviado do portal pode não bater com o do ViaCEP
    if (comNumero) {
      if (cands.length === 1) return { ok: true, alvo: cands[0] };
      if (cands.length > 1) return { ok: false, motivo: `${cands.length} endereços com o número ${num}${r ? ' na rua do cliente' : ''} — escolha você` };
    } else if (r && cands.length === 1 && opcoes.length > 1) return { ok: true, alvo: cands[0] };
    if (opcoes.length === 1) return { ok: true, alvo: opcoes[0] };
    return { ok: false, motivo: 'CEP com mais de um endereço e nenhum com o número da venda — escolha você' };
  }

  // ------------------------------------------------------------------ Etapa 5: forma de pagamento e oferta
  // valores do radio-group do portal (credito.py): BOLETO · CREDITO · DACC. DACC = conta corrente: o humano digita → para.
  function formaDaVenda(forma) {
    const f = norm(forma);
    // 0.11.1 (L-248, 23/11): venda sem forma = o cliente ainda não escolheu. O rádio que o portal já deixa marcado não é a escolha dele.
    if (!f) return { ok: false, motivo: 'sem_forma', texto: 'A venda ainda não tem a forma de pagamento: pergunte ao cliente e marque você a forma no portal (o que o portal já deixa marcado não é a escolha dele).' };
    if (f === 'boleto') return { ok: true, valor: 'BOLETO' };
    if (f === 'cartao' || f === 'credito' || f === 'cartao de credito') return { ok: true, valor: 'CREDITO' };
    if (f === 'dacc' || f.includes('debito')) return { ok: false, motivo: 'dacc', texto: 'Venda em DACC (débito em conta): banco, agência e conta são você que digita.' };
    return { ok: false, motivo: 'oferta', texto: `forma de pagamento "${forma || '—'}" da venda não reconhecida` };
  }
  // "R$ 1.234,56" → 1234.56
  const preco = (s) => { const m = /R\$\s*([\d.]+,\d{2})/.exec(String(s || '')); return m ? Number(m[1].replace(/\./g, '').replace(',', '.')) : null; };
  // velocidade em Mb ("1 Giga" → 1000, "700 Mega" → 700)
  function megas(s) {
    const t = norm(s);
    const g = /(\d+(?:[.,]\d+)?)\s*(giga|gbps|gb)\b/.exec(t); if (g) return Math.round(Number(g[1].replace(',', '.')) * 1000);
    const m = /(\d{2,4})\s*(mega|mbps|mb)\b/.exec(t); return m ? Number(m[1]) : null;
  }
  function lerOferta(texto) {
    const linhas = String(texto || '').split(/\r?\n/).map((x) => x.trim()).filter(Boolean);
    const t = norm(texto);
    return { nome: linhas[0] || '', megas: megas(texto), preco: preco(texto), fidelidade: /sem fidelidade/.test(t) ? false : /com fidelidade/.test(t) ? true : null };
  }
  /** Casa a oferta da venda entre os cartões da tela por nome, velocidade e R$/mês da config_planos.
   *  venda = { nomes: [...], megas, precos: [...] }. Exatamente uma → { ok, i }; nenhuma ou várias → para. */
  function casarOferta(cartoes, venda) {
    const nomes = (venda.nomes || []).map(textoBotao).filter(Boolean);
    const precos = (venda.precos || []).filter((x) => x != null).map(Number);
    const casa = (o) => {
      const nomeOk = nomes.some((n) => textoBotao(o.nome) === n || textoBotao(o.nome).includes(n) || n.includes(textoBotao(o.nome)));
      const velOk = !venda.megas || o.megas === Number(venda.megas);
      const precoOk = !precos.length || (o.preco != null && precos.some((p) => Math.abs(p - o.preco) < 0.005));
      return nomeOk && velOk && precoOk && o.megas != null && o.preco != null;
    };
    const idx = cartoes.map((o, i) => (casa(o) ? i : -1)).filter((i) => i >= 0);
    if (idx.length === 1) return { ok: true, i: idx[0] };
    return { ok: false, motivo: 'oferta', texto: idx.length ? `${idx.length} ofertas casam com a venda — escolha você` : 'nenhuma oferta da tela casa com o plano, a velocidade e o preço da venda' };
  }

  // ------------------------------------------------------------------ rede (declarativeNetRequest, regras de sessão por aba)
  // Mesmas rotas do credito.py (rede_bloqueada) + as do prompt. Só pedidos de API/documento; liberadas: consultas da
  // portabilidade (a tela da Etapa 5 quebra sem elas) e a LEITURA do carrinho (GET), se o Resumo precisar.
  const TIPOS = ['xmlhttprequest', 'main_frame', 'sub_frame', 'websocket', 'other', 'ping'];
  const BLOQUEIOS = [
    { id: 1, re: 'aberturaos' },
    { id: 2, re: 'checkout' },
    { id: 3, re: 'carrinho/.*enviar' },
    { id: 4, re: 'biometria' },
    { id: 5, re: '/pagamento/' },
    { id: 6, re: 'reenviolink' },
    { id: 7, re: 'dadosbancarios' },
    { id: 8, re: 'save_lead' },
    { id: 9, re: 'prevenda' },
    { id: 10, re: 'portabilidade' },
    { id: 11, re: 'interesse', posEtapa2: true },
  ];
  const LIBERADOS = [
    // Sem repetição contada ({n,m}): o Chrome (RE2) recusa regex que passe de 2 KB compilada — a 0.6.0 caiu nisso
    // ("Rule with id 7401 … exceeded the 2KB memory limit"). [^/?]* = um segmento só, então …/enviar continua barrado.
    { id: 101, re: 'portabilidadenovafibra/consulta[^/?]*(/[^/?]*)?(\\?.*)?$' },
    { id: 102, re: 'aberturaos/carrinho(/[^/?]*)?(\\?.*)?$', metodos: ['get'] },
  ];
  const ID_BASE = 7300;   // faixa das regras de sessão da condução (não colide com nada; a extensão não tem outras)
  function regrasRede(tabId, posEtapa2) {
    const cond = (r) => ({ regexFilter: r.re, isUrlFilterCaseSensitive: false, resourceTypes: TIPOS, tabIds: [tabId],
      ...(r.metodos ? { requestMethods: r.metodos } : {}) });
    return [
      ...BLOQUEIOS.filter((r) => !r.posEtapa2 || posEtapa2).map((r) => ({ id: ID_BASE + r.id, priority: 1, action: { type: 'block' }, condition: cond(r) })),
      ...LIBERADOS.map((r) => ({ id: ID_BASE + r.id, priority: 2, action: { type: 'allow' }, condition: cond(r) })),
    ];
  }
  const idsRegras = () => [...BLOQUEIOS, ...LIBERADOS].map((r) => ID_BASE + r.id);
  /** O que as regras fazem com uma URL (para o teste e o log): caminho barrado ou null. Liberado ganha do bloqueio (prioridade 2). */
  function redeBloqueada(url, metodo, posEtapa2) {
    const u = String(url || '').toLowerCase();
    const m = String(metodo || 'GET').toLowerCase();
    if (LIBERADOS.some((r) => new RegExp(r.re, 'i').test(u) && (!r.metodos || r.metodos.includes(m)))) return null;
    const b = BLOQUEIOS.find((r) => (!r.posEtapa2 || posEtapa2) && new RegExp(r.re, 'i').test(u));
    return b ? b.re : null;
  }

  // ------------------------------------------------------------------ texto que vai para o NIOGEN (sem CPF/telefone/e-mail)
  const redigir = (s) => String(s || '').replace(/[\w.+-]+@[\w-]+\.[\w.]+/g, '<email>').replace(/\d[\d.\-/() ]{5,}\d/g, '<num>').slice(0, 400);

  // 20/11 (revisão da extensão): o crédito lido pelas formas de pagamento liberadas na Etapa 5 (BOLETO / CREDITO / DACC).
  function creditoPelasFormas(livres) {
    const l = (livres || []).map((x) => String(x || '').toUpperCase());
    if (!l.length) return null;
    if (l.length === 1 && l[0] === 'CREDITO') return 'so_cartao';
    if (l.includes('BOLETO') || l.includes('DACC')) return 'aprovado';
    return null;
  }

  // 20/11 (etapa C do plano "o retorno do portal grava sozinho"): o nº da OS que o portal mostra no modal do fim do pedido.
  // Só lê o texto. Aceita "OS 12345678", "Nº da OS: 12345678", "Ordem de serviço 12345678"; sem esse rótulo, só um número de 8 a
  // 10 dígitos sozinho num texto que fala de OS/pedido. Nunca CPF, CEP ou telefone (formatos e tamanhos diferentes).
  function lerOS(texto) {
    const t = String(texto || '');
    const m = t.match(/(?:n[ºo°.]?\s*(?:da\s*)?os\b|\bos\s*(?:n[ºo°.]?)?\s*[:#-]?|ordem\s+de\s+servi[cç]o\s*(?:n[ºo°.]?)?\s*[:#-]?)\s*(\d{6,12})\b/i);
    if (m) return m[1];
    if (!/\b(os|ordem de servi[cç]o|pedido)\b/i.test(t)) return null;
    const nums = (t.match(/(?<![\d.\-/])\d{8,10}(?![\d.\-/])/g) || []);
    return nums.length === 1 ? nums[0] : null;
  }
  // período que o humano tocou no calendário do portal: manhã → 08:00, tarde → 13:00; o resto não se grava (formulário à mão).
  function periodoDoTexto(texto) {
    const t = norm(texto);
    if (!t || t.length > 40) return null;
    if (/manha|\b0?8\s*(:|h)\s*0?0?\b|\b0?8h\b/.test(t)) return '08:00';
    if (/tarde|\b13\s*(:|h)\s*0?0?\b|\b13h\b/.test(t)) return '13:00';
    return null;
  }
  // dia que o humano tocou no calendário: pela data do aria-label (se houver) ou pelo dia + mês/ano do cabeçalho; sem cabeçalho,
  // o mês corrente (dia que já passou = mês seguinte). Devolve AAAA-MM-DD ou null.
  const MESES = ['janeiro', 'fevereiro', 'marco', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
  const MES_EN = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
  function diaDoCalendario(dia, rotulo, cabecalho, hojeISO) {
    const d = Number(dia);
    if (!(d >= 1 && d <= 31)) return null;
    const pad = (n) => String(n).padStart(2, '0');
    const iso = (a, m, x) => `${a}-${pad(m)}-${pad(x)}`;
    const r = norm(rotulo);
    let m = r.match(/(\d{4})-(\d{2})-(\d{2})/);
    if (m) return iso(m[1], Number(m[2]), Number(m[3]));
    m = r.match(/(\d{1,2})\/(\d{1,2})\/(\d{4})/);
    if (m) return iso(m[3], Number(m[2]), Number(m[1]));
    const acharMes = (s) => { const t = norm(s); let i = MESES.findIndex((x) => t.includes(x)); if (i < 0) i = MESES.findIndex((x) => new RegExp(`\\b${x.slice(0, 3)}\\b`).test(t)); if (i < 0) i = MES_EN.findIndex((x) => new RegExp(`\\b${x}\\b`).test(t)); return i; };
    const acharAno = (s) => { const y = norm(s).match(/\b(20\d{2})\b/); return y ? Number(y[1]) : null; };
    const hoje = hojeISO ? new Date(`${hojeISO}T12:00:00`) : new Date();
    let mes = acharMes(rotulo), ano = acharAno(rotulo);
    if (mes < 0) { mes = acharMes(cabecalho); ano = acharAno(cabecalho) || ano; }
    if (mes < 0) {
      mes = hoje.getMonth(); ano = hoje.getFullYear();
      if (d < hoje.getDate()) { mes += 1; if (mes > 11) { mes = 0; ano += 1; } }
    }
    if (!ano) ano = hoje.getFullYear() + (mes < hoje.getMonth() ? 1 : 0);
    return iso(ano, mes + 1, d);
  }
  const FORMA_RADIO = { BOLETO: 'boleto', CREDITO: 'cartao', DACC: 'dacc' };
  // 0.11.1 (L-248): a forma que vai com a OS é a do pedido que o humano gravou — a que ele tocou no portal; sem toque, a que estava
  // marcada na Etapa 5 na última leitura. Ela corrige a da venda (a porta grava a forma da OS por cima).
  const formaNaOS = (tocada, lida) => tocada || lida || null;
  // 0.11.2 (L-259, 23/11): a leitura do complemento casava com a caixa "Sem complemento" (checkbox, value "on") e gravava "on" na
  // ficha. Só campo de texto serve, e "on"/"off" nunca é complemento.
  const campoDeTexto = (tipo) => !/^(checkbox|radio|hidden|button|submit|reset|file|image)$/i.test(String(tipo || 'text').trim());
  const complementoLido = (valor) => {
    const t = String(valor == null ? '' : valor).trim();
    return !t || /^(on|off|true|false)$/i.test(t) || /^(selecione|escolha|sem complemento)/i.test(t) ? '' : t;
  };

  raiz.NIOGEN_TRAVAS = { norm, textoBotao, LISTA_NEGRA, BOTOES, POPUP, naListaNegra, popupSeguro, conferirClique, classificarPopup, MOTIVO_POPUP,
    temNumero, escolherOpcao, alvoComplemento, alvoEndereco, ruaPartes, mesmaRua, formaDaVenda, lerOferta, casarOferta, megas, preco,
    regrasRede, idsRegras, redeBloqueada, redigir, so, creditoPelasFormas, resultadoDoPopup, lerOS, periodoDoTexto, diaDoCalendario, FORMA_RADIO, formaNaOS,
    campoDeTexto, complementoLido };
})(typeof globalThis !== 'undefined' ? globalThis : window);
