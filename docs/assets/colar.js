/* NIOGEN | docs/assets/colar.js | 09/12/2026 10h40 — Claude Code (pedido do Ricardo: "colar esses dados pelo Niogen, Pocket e
 * Extensão para que os sistemas relacionem aos campos")
 * Leitor do texto que o vendedor PAP manda corrido no WhatsApp ("NOME : …", "*CPF:* …", "( X ) Boleto", várias fichas
 * separadas por "====="). Só lê: devolve as fichas com os campos achados e o que está errado ou faltando. Quem grava é o
 * formulário de sempre (Nova venda do NIOGEN, Enviar venda do Pocket), pela mesma função do banco e com as mesmas travas.
 * Roda no aparelho: o texto não sai para nenhum serviço (nem IA). Sem dependência: funciona no NIOGEN, no Pocket e no Node (teste).
 * Uso: NGColar.ler(texto) → [ficha] · NGColar.planoPorTexto(lista, ficha, { nome, preco, velocidade }) → plano ou null.
 */
(function (raiz) {
  'use strict';

  const semAcento = (s) => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '');
  const dig = (s) => String(s || '').replace(/\D/g, '');
  const rotulo = (s) => semAcento(s).toLowerCase().replace(/[^a-z0-9/ ]+/g, ' ').replace(/\s+/g, ' ').trim();

  // rótulo normalizado (sem acento, sem pontuação) → campo. A ordem importa: o primeiro que casa vence.
  const ROTULOS = [
    // "conta" só sozinha ou "conta corrente": sem o $ o rótulo "CONTATO" (telefone) era jogado fora (11/12)
    ['ignorar', /^(dados (necessarios|para debito)|banco|agencia|conta( corrente)?$|obs(ervacao)?$)/],
    ['vendedor', /^(vendedor|vendedora|consultor|consultora)\b/],
    ['nascimento', /nascimento|^data nasc|^nasc/],
    ['mae', /\bmae\b|^nome da mae|^filiacao/],
    ['doc', /^cpf ?\/ ?cnpj$|^documento$/],
    ['cnpj', /^cnpj\b/],
    ['cpf', /^cpf\b/],
    ['whatsapp', /whats|^zap$|^celular$|^tel(efone)? (whats|celular)/],
    ['contato', /^(telefone )?contato$|^tel(efone)?( fixo| 2| recado)?$|^outro telefone/],
    ['email', /^e ?mail$/],
    ['referencia', /referencia/],
    ['complemento', /^compl/],
    ['numero', /^(numero|n|no|num|n o)$/],
    ['logradouro', /^(endereco|rua|logradouro|end)$/],
    ['bairro', /^bairro$/],
    ['cep', /^cep$/],
    ['forma', /pagamento|^forma$/],
    ['plano', /^plano\b/],
    ['valor', /^valor\b|^preco$/],
    ['agendamento', /agendamento|data (p\/? ?|para |da )?instalacao|preferencia de data|^data$/],
    ['horario', /horario|periodo|turno/],
    ['cidade', /^cidade$/],
    ['uf', /^(estado|uf)$/],
    ['nome', /^(nome( completo)?( do cliente| do titular)?|cliente|titular|razao social)$/],
  ];
  const campoDe = (r) => { for (const [c, re] of ROTULOS) if (re.test(r)) return c; return null; };

  // Uma linha "rótulo : valor" (com ou sem os dois pontos). Devolve { campo, valor } ou null.
  function lerLinha(linha) {
    const l = linha.replace(/\*/g, '').replace(/\s+/g, ' ').trim();
    if (!l) return null;
    const m = l.match(/^([^:：]{1,45}?)\s*[:：]\s*(.*)$/);
    if (m) {
      const c = campoDe(rotulo(m[1]));
      if (c) return { campo: c, valor: m[2].trim() };
    }
    // sem dois pontos: "Cnpj 20.388.757/0009-69", "Número 18", "CEP 36052340" — as 1 a 4 primeiras palavras são o rótulo
    // (rótulo nunca tem número nem parêntese: "HORARIO INSTALAÇÃO ( ) 8 ao 12" é rótulo "HORARIO INSTALAÇÃO")
    const p = l.split(' ');
    let max = 0;
    while (max < Math.min(4, p.length - 1) && !/[\d()]/.test(p[max])) max++;
    for (let n = max; n >= 1; n--) {
      const c = campoDe(rotulo(p.slice(0, n).join(' ')));
      // "Rua Tal 10" sem dois pontos: "Rua" é parte do endereço, não rótulo
      if (c) return { campo: c, valor: (c === 'logradouro' && /^rua$/i.test(p[0]) ? p : p.slice(n)).join(' ').trim() };
    }
    if (p.length <= 4) { const c = campoDe(rotulo(l)); if (c) return { campo: c, valor: '' }; }
    return null;
  }

  // "( X ) Boleto   (  ) Débito Automático" → "Boleto"; sem nenhum X → null
  function marcado(txt) {
    const re = /\(\s*([xX✓✔*])\s*\)\s*([^()]+)/g;
    let m; const achou = [];
    while ((m = re.exec(txt))) achou.push(m[2].trim());
    return achou.length ? achou[0] : null;
  }
  const temCaixas = (t) => /\(\s*[xX✓✔*]?\s*\)/.test(t);

  function forma(txt) {
    const t = rotulo(temCaixas(txt) ? (marcado(txt) || '') : txt);
    if (!t) return null;
    if (/boleto/.test(t)) return 'boleto';
    if (/debito|dacc|conta/.test(t)) return 'dacc';
    if (/cart|credito/.test(t)) return 'cartao';
    return null;
  }
  function horario(txt) {
    const t = rotulo(temCaixas(txt) ? (marcado(txt) || '') : txt);
    if (!t) return null;
    if (/manha|\b(7|8|9)\b/.test(t)) return 'manhã';
    if (/tarde|\b(12|13|14)\b/.test(t)) return 'tarde';
    return null;
  }

  function cpfValido(c) {
    if (!/^\d{11}$/.test(c) || /^(\d)\1{10}$/.test(c)) return false;
    for (const n of [9, 10]) {
      let s = 0;
      for (let i = 0; i < n; i++) s += Number(c[i]) * (n + 1 - i);
      if (((s * 10) % 11) % 10 !== Number(c[n])) return false;
    }
    return true;
  }
  function cnpjValido(c) {
    if (!/^\d{14}$/.test(c) || /^(\d)\1{13}$/.test(c)) return false;
    const calc = (n) => { let s = 0, p = n - 7; for (let i = 0; i < n; i++) { s += Number(c[i]) * p--; if (p < 2) p = 9; } const r = s % 11; return r < 2 ? 0 : 11 - r; };
    return calc(12) === Number(c[12]) && calc(13) === Number(c[13]);
  }
  // telefone: só dígitos, sem o 55; letra no meio é erro de digitação (não some calada)
  function telefone(txt) {
    const bruto = String(txt || '').trim();
    if (!bruto) return { num: '', erro: null };
    let d = dig(bruto);
    if (d.length >= 12 && d.startsWith('55')) d = d.slice(2);
    if (d.length === 11 && d[0] === '0') d = d.slice(1);
    const letra = /[a-z]/i.test(bruto.replace(/whats(app)?|cel(ular)?|tel(efone)?|fixo/gi, ''));
    const erro = letra ? `tem letra ("${bruto}")` : d.length < 10 || d.length > 11 ? `${d.length} números (precisa DDD + número)` : null;
    return { num: d, erro };
  }
  // "1 gb 200" · "1gb" · "500 mega" · "700MB R$ 130" → { mb, preco }
  function plano(txt) {
    const t = semAcento(String(txt || '')).toLowerCase().replace(',', '.');
    let mb = null, preco = null;
    const g = t.match(/(\d+(?:\.\d+)?)\s*(gb|giga|g)\b/);
    const m = t.match(/(\d{2,4})\s*(mb|mega|m)\b/);
    if (g) mb = Math.round(Number(g[1]) * 1000);
    else if (m) mb = Number(m[1]);
    const resto = t.replace(g ? g[0] : m ? m[0] : '', ' ');
    const v = resto.match(/(?:r\$\s*)?(\d{2,4}(?:\.\d{2})?)/);
    if (v && Number(v[1]) >= 50) preco = Number(v[1]);
    return { mb, preco };
  }
  const nomeBonito = (s) => String(s || '').replace(/\s+/g, ' ').trim();

  // 28/12 (Ricardo: "não reconhece todos os dados"): vendedor que manda sem rótulo — nome na 1ª linha, endereço numa frase só,
  // CEP sozinho. O rótulo sempre vence; aqui só se preenche o que faltou, e o que foi deduzido vira nota para conferir.
  const UFS = 'AC|AL|AP|AM|BA|CE|DF|ES|GO|MA|MT|MS|MG|PA|PB|PR|PE|PI|RJ|RN|RS|RO|RR|SC|SP|SE|TO';
  const VIA = /^(rua|r\.|avenida|av\b|travessa|tv\b|alameda|al\.|estrada|rodovia|praca|beco|servidao|largo|viela)/i;
  const COMPL = /^(apto?|apartamento|casa|bloco|bl|fundos|sala|loja|sobrado|andar|lote|lt|quadra|qd)\b/i;
  const CEP_FMT = /(?:\bcep\s*:?\s*)?\b(\d{2}\.?\d{3}-\d{3}|\d{8})(?!\d)/i;
  const NAO_NOME = /\b(boleto|cartao|debito|credito|pix|plano|giga|mega|manha|tarde|bom dia|boa noite|segue|ficha|venda|vendas|dados|pedido|instalacao|instalar|agendar|agendamento|favor|obrigad[oa]|cliente|cadastro|confirmad[oa]|bairro|cidade|endereco|vencimento|urgente|contrato|internet|fibra)\b/;
  const pareceData = (d) => /^(0[1-9]|[12]\d|3[01])(0[1-9]|1[0-2])(19[2-9]\d|20[01]\d)$/.test(d);

  function acharCep(txt) {
    const m = String(txt || '').match(CEP_FMT);
    if (!m) return null;
    const d = dig(m[1]);
    if (/^\d{8}$/.test(m[1]) && !/cep/i.test(m[0]) && pareceData(d)) return null;
    return { cep: d, resto: (txt.slice(0, m.index) + ' ' + txt.slice(m.index + m[0].length)).replace(/\s+/g, ' ').trim() };
  }

  // "Rua Tal num 10 no bairro Centro, em Canoas - RS" → { logradouro, numero, complemento, bairro, cidade, uf } (só o que achar)
  function lerEndereco(txt) {
    const t = String(txt || '').normalize('NFC').replace(/\s+/g, ' ').trim();
    const s = semAcento(t);   // mesmo comprimento do t: as posições valem para os dois
    const r = {};
    let m = s.match(/[\s,\-–]+(?:numero|num|n[º°o]?)\s*[.:]?\s*[º°]?\s*(\d{1,6}(?:\s?[a-z])?)(?![\da-z])/i)
      || s.match(/[\s,\-–]+(s\s?\/\s?n)[º°o]?(?![a-z])/i)
      || s.match(/\s*,\s*(\d{1,6}[a-z]?)(?![\da-z])(?!\s+de\s)/i);
    if (!m) {
      // número sem marca: "Rua Tal 10" ou "Rua Tal 10 Centro"; nunca o do nome da rua ("Rua 13", "Rua 25 de Março", "quadra 5", "BR 101")
      const re = /\s(\d{1,6}[a-z]?)(?=$|[\s,\-–])(?!\s+de\s)/gi;
      let x;
      while ((x = re.exec(s))) {
        const antes = s.slice(0, x.index).replace(VIA, '').trim();
        if (!/[a-z]{2}/i.test(antes) || /\b(quadra|qd|lote|lt|bloco|bl|apto?|apartamento|casa|sala|loja|km|br|[a-z]{2}-?)$/i.test(antes)) continue;
        m = x; break;
      }
    }
    let resto = '';
    if (m) {
      r.numero = m[1].replace(/\s/g, '').toUpperCase();
      r.logradouro = t.slice(0, m.index).replace(/[\s,\-–]+$/, '');
      resto = t.slice(m.index + m[0].length);
    } else {
      const b = s.search(/[\s,\-–]+(no\s+)?bairro\b/i);
      if (b > 0) { r.logradouro = t.slice(0, b).trim(); resto = t.slice(b); }
    }
    const u = resto.match(new RegExp('(?:^|[\\s,/\\-–(]+)(' + UFS + ')[\\s.)]*$')) || resto.match(new RegExp('\\s*[/\\-–,]\\s*(' + UFS + ')[\\s.)]*$', 'i'));
    if (u) { r.uf = u[1].toUpperCase(); resto = resto.slice(0, u.index); }
    const partes = resto.replace(/(^|[\s,])(?:no\s+)?bairro\s*:?\s+/i, '$1|B|').replace(/\s+(?:em|na cidade de|cidade(?: de)?)\s+/i, '|,C|')
      .split(/[,;–]|\s-\s|\/|(?=\|B\|)/).map((p) => p.replace(/^[\s\-|.]+(?=[^BC|])|[\s\-|.]+$/g, '').trim()).filter(Boolean);
    const soltos = [];
    for (const p of partes) {
      const k = p.match(/^\|?([BC])\|\s*(.+)$/);
      if (k) { const c = k[1] === 'B' ? 'bairro' : 'cidade'; if (!r[c]) r[c] = k[2]; }
      else if (COMPL.test(semAcento(p))) r.complemento = r.complemento ? r.complemento + ', ' + p : p;
      else if (/[a-zà-ú]{3}/i.test(p)) soltos.push(p.replace(/^em\s+/i, ''));
    }
    // sem rótulo: "…, Centro, Canoas - RS" = bairro e cidade; um só com UF é a cidade, sem UF é o bairro
    if (!r.cidade && soltos.length && (r.bairro || soltos.length > 1 || r.uf)) r.cidade = soltos.pop();
    if (!r.bairro && soltos.length) r.bairro = soltos[0];
    return r;
  }

  function completar(f, soltas) {
    const deduzido = [];
    const por = (c, v, diz) => { if (!v || f[c]) return false; f[c] = v; if (diz) deduzido.push(diz); return true; };
    let iEnd = f.iEnd === undefined ? Infinity : f.iEnd;
    const nomes = [];
    for (const { i, txt } of soltas) {
      let t = txt;
      const n = rotulo(t);
      const em = t.match(/[^\s:<>]+@[^\s<>]+/);
      if (em) { por('email', em[0], 'e-mail'); continue; }
      if (/^(no |em )?(boleto( bancario)?|cartao( de credito)?|debito( automatico| em conta)?)$/.test(n)) { por('forma', t); continue; }
      if (/^\d+([.,]\d+)?\s*(giga|gb|g|mega|mb)s?\b/i.test(t)) { por('plano', t); continue; }
      if (VIA.test(semAcento(t)) && !f.logradouro) { f.logradouro = t; iEnd = i; deduzido.push('endereço'); continue; }
      const doc = t.match(/\d{2}\.?\d{3}\.?\d{3}\/\d{4}-?\d{2}|\d{3}\.\d{3}\.\d{3}-\d{2}|(?<!\d)\d{14}(?!\d)/);
      if (doc) {
        por(dig(doc[0]).length === 14 ? 'cnpj' : 'cpf', doc[0], dig(doc[0]).length === 14 ? 'CNPJ' : 'CPF');
        t = t.replace(doc[0], ' ').replace(/\b(cnpj|cpf)\b\s*:?/i, ' ').replace(/\s+/g, ' ').replace(/^[\s\-–,:]+|[\s\-–,:]+$/g, '');
        if (!t) continue;
      }
      if (/^[\d\s().+\-]+$/.test(t)) {
        const c = acharCep(t);
        if (c && !c.resto) { if (por('cep', c.cep, 'CEP')) iEnd = Math.min(iEnd, i); continue; }
        const d = dig(t);
        if (d.length === 11 && !f.cpf && !/[()+\s]/.test(t) && cpfValido(d)) { por('cpf', d, 'CPF'); continue; }
        if (d.length >= 10 && d.length <= 13) { if (!f.whatsapp && !f.contato) por('whatsapp', t, 'WhatsApp'); continue; }
        if (d.length <= 5 && i === iEnd + 1 && !lerEndereco(f.logradouro).numero) por('numero', t, 'número');
        continue;
      }
      const c = acharCep(t);
      if (c) { por('cep', c.cep, 'CEP'); iEnd = Math.min(iEnd, i); continue; }
      const empresa = /\b(ltda|me|mei|eireli|epp|s\/?a)\b\.?$/i.test(t);
      if (!NAO_NOME.test(n.replace(/\//g, ' ')) && (empresa || !/\d/.test(t)) && /^[^:?!]{5,80}$/.test(t) && /[a-zà-ú]{2,}\S*\s+\S*[a-zà-ú]/i.test(t)) nomes.push({ i, t });
    }
    // nome: a primeira linha solta antes do endereço (depois dele, linha solta costuma ser bairro ou cidade)
    const nm = nomes.find((x) => x.i < iEnd);
    if (nm) por('nome', nm.t, 'nome');

    if (f.logradouro) {
      const c = acharCep(f.logradouro);
      if (c) { por('cep', c.cep); f.logradouro = c.resto.replace(/[\s,\-–]+$/, ''); }
      if (!f.numero) {
        const e = lerEndereco(f.logradouro);
        if (e.logradouro) f.logradouro = e.logradouro;
        por('numero', e.numero, 'número');
        for (const k of ['complemento', 'bairro', 'cidade', 'uf']) por(k, e[k]);
      }
    }
    delete f.iEnd;
    f.deduzido = deduzido;
  }

  // Um bloco de texto → uma ficha
  function lerBloco(bloco) {
    const linhas = bloco.split(/\r?\n/);
    const f = { bruto: bloco.trim() };
    const soltas = [];   // linhas sem rótulo nenhum
    let ultimo = null;
    for (let i = 0; i < linhas.length; i++) {
      const lido = lerLinha(linhas[i]);
      if (lido) {
        let { campo, valor } = lido;
        // valor na linha de baixo ("Nome da mãe,:" ↵ "Victoria …") ou continuação de caixas ("( ) 8 ao 12" ↵ "() 13 as 18")
        let j = i + 1;
        while (j < linhas.length) {
          const prox = linhas[j].replace(/\*/g, '').trim();
          if (!prox) { if (valor) break; j++; continue; }
          if (lerLinha(linhas[j])) break;
          if (!valor || (temCaixas(valor) && temCaixas(prox))) { valor = valor ? `${valor} ${prox}` : prox; i = j; j++; continue; }
          break;
        }
        if (campo !== 'ignorar' && valor && !(campo in f)) { f[campo] = valor; if (campo === 'logradouro') f.iEnd = i; }
        ultimo = campo;
      } else if (ultimo && /^\(/.test(linhas[i].trim()) && f[ultimo] && temCaixas(f[ultimo])) {
        f[ultimo] += ' ' + linhas[i].trim();
      } else {
        const txt = linhas[i].replace(/\*/g, '').replace(/\s+/g, ' ').trim();
        if (txt) soltas.push({ i, txt });
      }
    }
    completar(f, soltas);
    return montarFicha(f);
  }

  function montarFicha(f) {
    const avisos = [];   // vermelho: precisa corrigir antes de enviar
    const notas = [];    // cinza: conferir
    if (f.deduzido && f.deduzido.length) notas.push(`Lido sem rótulo, conferir: ${f.deduzido.join(', ')}`);
    const docs = [f.cpf, f.cnpj, f.doc].filter(Boolean).map(dig);
    let cpf = docs.find((d) => d.length === 11) || '';
    let cnpj = docs.find((d) => d.length === 14) || '';
    for (const d of docs) if (d.length !== 11 && d.length !== 14) avisos.push(`Documento com ${d.length} números ("${d}")`);
    if (cpf && !cpfValido(cpf)) avisos.push(`CPF ${cpf} não confere (dígito errado)`);
    if (cnpj && !cnpjValido(cnpj)) avisos.push(`CNPJ ${cnpj} não confere (dígito errado)`);
    // tipo da venda: só com CPF é Pessoa; com CNPJ quem decide é o backoffice (MEI ou Empresa — a Nio pede CNPJ e CPF)
    const segmento = cpf && !cnpj ? 'PF' : null;

    let zap = telefone(f.whatsapp);
    const contato = telefone(f.contato);
    // 11/12 (Ricardo: "quando o campo Whatsapp vier em branco, preencher com o número do campo Telefone"): WhatsApp em branco
    // usa o telefone de contato. Só quando o WhatsApp não veio — WhatsApp com erro continua aviso, não é trocado calado.
    let zapDoContato = false;
    if (!String(f.whatsapp || '').trim() && contato.num && !contato.erro) { zap = contato; zapDoContato = true; notas.push('WhatsApp veio em branco: usei o telefone de contato'); }
    if (zap.erro) avisos.push(`WhatsApp ${zap.erro}`);
    if (!zap.num) avisos.push('Falta o WhatsApp');
    if (contato.erro && !zapDoContato) notas.push(`Telefone de contato ${contato.erro}`);

    const nome = nomeBonito(f.nome);
    if (!nome) avisos.push('Falta o nome');
    else if (!/\S+\s+\S+/.test(nome)) avisos.push('Nome sem sobrenome');
    if (!cpf && !cnpj) avisos.push('Falta CPF ou CNPJ');

    const email = String(f.email || '').trim().toLowerCase().replace(/\s+/g, '');
    if (email && !/^[^@\s]+@[^@\s]+\.[a-z]{2,}$/.test(email)) avisos.push(`E-mail estranho ("${email}")`);
    else if (/^\.|\.@|\.\./.test(email)) avisos.push(`E-mail com ponto fora do lugar ("${email}")`);

    const cep = dig(f.cep);
    if (!cep) avisos.push('Falta o CEP');
    else if (cep.length !== 8) avisos.push(`CEP com ${cep.length} números`);
    const numero = String(f.numero || '').trim();
    if (!numero) avisos.push('Falta o número da casa');

    const pl = plano(`${f.plano || ''} ${f.valor || ''}`);
    const fp = f.forma ? forma(f.forma) : null;
    if (!fp) notas.push('Forma de pagamento não veio: escolher');
    const nasc = String(f.nascimento || '').match(/(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})/);

    return {
      vendedor: nomeBonito(f.vendedor) || null,
      nome: nome || null,
      cpf: cpf || null,
      cnpj: cnpj || null,
      segmento,                       // 'PF' ou null (backoffice escolhe)
      whatsapp: zap.num || null,
      contato: contato.num || null,
      email: email || null,
      nascimento: nasc ? `${nasc[1].padStart(2, '0')}/${nasc[2].padStart(2, '0')}/${nasc[3].length === 2 ? '19' + nasc[3] : nasc[3]}` : null,
      mae: nomeBonito(f.mae) || null,
      cep: cep || null,
      logradouro: nomeBonito(f.logradouro) || null,
      numero: numero || null,
      complemento: nomeBonito(f.complemento) || null,
      bairro: nomeBonito(f.bairro) || null,
      cidade: nomeBonito(f.cidade) || null,
      uf: (String(f.uf || '').trim().slice(0, 2).toUpperCase()) || null,
      referencia: nomeBonito(f.referencia) || null,
      forma: fp,
      plano_texto: nomeBonito([f.plano, f.valor].filter(Boolean).join(' · ')) || null,
      plano_mb: pl.mb,
      plano_preco: pl.preco,
      horario: f.horario ? horario(f.horario) : null,
      agendamento: nomeBonito(f.agendamento) || null,   // só sugestão do vendedor: a data vale a que o portal da Nio mostrar
      avisos,
      notas,
      bruto: f.bruto,
    };
  }

  // Texto inteiro → fichas. Separador: linha de "===", "---" ou "___" (3 ou mais). Bloco sem nome e sem documento é descartado.
  function ler(texto) {
    const blocos = String(texto || '').split(/^\s*[=_\-–—]{3,}\s*$/m);
    return blocos.map(lerBloco).filter((f) => f.nome || f.cpf || f.cnpj);
  }

  // O plano da lista que bate com a ficha: velocidade (no nome ou na velocidade) e preço. Só devolve se houver UM candidato.
  // acesso: { nome: (p) => texto, preco: (p) => número, velocidade: (p) => texto opcional }
  function planoPorTexto(lista, ficha, acesso) {
    if (!ficha || (!ficha.plano_mb && !ficha.plano_preco)) return null;
    const mbDe = (p) => {
      const t = semAcento(`${acesso.velocidade ? acesso.velocidade(p) || '' : ''} ${acesso.nome(p) || ''}`).toLowerCase();
      const g = t.match(/(\d+(?:[.,]\d+)?)\s*(giga|gb)\b/); if (g) return Math.round(Number(g[1].replace(',', '.')) * 1000);
      const m = t.match(/(\d{2,4})\s*(mega|mb)\b/); return m ? Number(m[1]) : null;
    };
    let c = (lista || []).slice();
    if (ficha.plano_mb) c = c.filter((p) => mbDe(p) === ficha.plano_mb);
    if (ficha.plano_preco) {
      const porPreco = c.filter((p) => Math.abs(Number(acesso.preco(p)) - ficha.plano_preco) < 0.5);
      if (porPreco.length || !ficha.plano_mb) c = porPreco;
    }
    return c.length === 1 ? c[0] : null;
  }

  // Texto do post-it / observação com o que não tem campo no formulário (nada se perde).
  function extras(f, segmento) {
    const l = [];
    if (f.vendedor) l.push(`Vendedor: ${f.vendedor}`);
    if (segmento && segmento !== 'PF' && f.cpf) l.push(`CPF do responsável: ${f.cpf}`);
    if (segmento === 'PF' && f.cnpj) l.push(`CNPJ informado: ${f.cnpj}`);
    if (f.nascimento) l.push(`Nascimento: ${f.nascimento}`);
    if (f.mae) l.push(`Mãe: ${f.mae}`);
    if (f.contato && f.contato !== f.whatsapp) l.push(`Outro telefone: ${f.contato}`);
    if (f.agendamento) l.push(`Data pedida pelo vendedor: ${f.agendamento} (vale a que o portal da Nio mostrar)`);
    if (f.plano_texto) l.push(`Plano escrito: ${f.plano_texto}`);
    return l.join(' · ');
  }

  const API = { ler, planoPorTexto, extras, cpfValido, cnpjValido };
  if (typeof module === 'object' && module.exports) module.exports = API;
  else raiz.NGColar = API;
})(typeof window !== 'undefined' ? window : globalThis);
