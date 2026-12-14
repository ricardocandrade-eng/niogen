/* NIOGEN | docs/assets/semnome.js | 14/12/2026 — Claude Code / Opus 5.5
 * O nome do dono da conta não aparece em tela nenhuma do NIOGEN (pedido de 14/12/2026): onde o banco diz "por <nome>", a tela
 * mostra "pelo time". Troca só o que se LÊ, num lugar só (o fetch do Supabase, no app.js), para valer também nos registros antigos.
 * O banco continua guardando quem fez (criado_por, nota, registro). Não mexe em: nome e fala de cliente, mensagem ainda não enviada
 * (reenviar mandaria o texto trocado) e chatwoot_agente_nome (a tela Equipe grava de volta; é o vínculo com o Chatwoot).
 * Teste: node tests/semnome.test.js */
(function (raiz) {
  const P = 'Ricardo', C = `${P} Andrade`;
  const R = (s, f) => new RegExp(s.replace(/@C/g, C).replace(/@P/g, P), f || 'g');
  const COMPLETO = [
    [R('\\b([Pp])or @C\\b'), '$1elo time'], [R('\\b([Dd])e @C\\b'), '$1o time'], [R('\\bpara @C\\b'), 'para o time'],
    [R('\\ba @C\\b'), 'ao time'], [R('\\b([Cc])om @C\\b'), '$1om o time'], [R('\\bo @C\\b'), 'o time'], [R('@C\\b'), 'time'],
  ];
  const PRIMEIRO = [
    [R('(ligação|ligou) (?:de|por) @P\\b(?! [A-ZÀ-Ú])'), '$1 do time'],
    [R('(NIOGEN|[Ee]squentada|pulada|marcad[ao]|feita|registrad[ao]|encerrad[ao]|agendad[ao]|descartad[ao]|adiad[ao]) (?:por|pelo) @P\\b(?! [A-ZÀ-Ú])'), '$1 pelo time'],
    [R('— @P(?= ·|\\]|\\.|$)'), '— time'],
    [R('\\((?:OK do )?@P,? (?=\\d\\d/\\d\\d)'), '('],
    [R('(^|— )@P,? (?=\\d\\d/\\d\\d)'), '$1'],
    [R('((?:[Aa]vis|[Ff]al|[Cc]onfirm|[Pp]e[çd]|[Pp]ergunt)\\p{L}*(?: com| a)?) ?o @P\\b', 'gu'), '$1 o responsável'],
    [R('((?:[Pp]edido|[Dd]ecisão|OK) d|(?:[Aa]utorizad|[Aa]provad|[Aa]gendad)[ao]s? pel)o @P\\b'), '$1o responsável'],
  ];
  const troca = (s, l) => l.reduce((t, [a, b]) => t.replace(a, b), s);
  const ASSINA = R('\\b(Aqui é|[Ss]ou) (o )?@P(?: Andrade)?\\b');
  const assinatura = (s) => s.replace(ASSINA, '$1 [atendente]');
  const CLIENTE = new Set(['cliente_nome', 'nome_contato', 'dados', 'titular', 'titular_nome', 'chatwoot_agente_nome', 'email', 'campanha_nome', 'logradouro', 'rua', 'lugar']);
  const AUTOR = /(^|_)(por|quem|dono|autor|agente|vendedor|responsavel|usuario)(_nome)?$/;
  function texto(s, chave) {
    if (!s.includes(P)) return s;
    if (AUTOR.test(chave || '') && (s === P || s === C)) return 'Time';
    if (s === C) return 'Time';
    return assinatura(troca(troca(s, COMPLETO), PRIMEIRO));
  }
  function limpar(v, chave) {
    if (typeof v === 'string') return texto(v, chave);
    if (Array.isArray(v)) return v.map((x) => limpar(x, chave));
    if (!v || typeof v !== 'object') return v;
    if (v.papel === 'lead' || v.direcao === 'in' || (v.tipo === 'mensagem' && v.status && v.status !== 'feita')) return v;   // fala do cliente · mensagem que ainda pode ser reenviada
    const fala = v.papel === 'mari' || v.papel === 'humano' || v.direcao === 'out' || v.tipo === 'mensagem';
    const guia = typeof v.markdown === 'string';
    const usuario = 'perfil' in v;
    const o = {};
    Object.keys(v).forEach((k) => {
      const x = v[k];
      if (CLIENTE.has(k)) o[k] = x;
      else if (k === 'nome' && !usuario) o[k] = x;   // "nome" solto é de cliente, plano ou parceiro
      else if (fala && typeof x === 'string' && ['texto', 'content'].includes(k)) o[k] = assinatura(x);
      else if (fala && k === 'payload' && x && typeof x === 'object') o[k] = { ...x, ...(typeof x.content === 'string' ? { content: assinatura(x.content) } : {}) };
      else if (guia && k === 'markdown') o[k] = x.replace(R('\\b@P(?: Andrade)?\\b'), 'responsável');
      else o[k] = limpar(x, k);
    });
    return o;
  }
  async function buscar(url, op) {
    const r = await fetch(url, op);
    const u = String((url && url.url) || url);
    if (!/\/(rest|functions)\/v1\//.test(u) || !/json/.test(r.headers.get('content-type') || '')) return r;
    const t = await r.text();
    let corpo = t;
    if (t.includes(P)) { try { corpo = JSON.stringify(limpar(JSON.parse(t), '')); } catch (e) { corpo = t; } }
    return new Response([204, 205, 304].includes(r.status) ? null : corpo, { status: r.status, statusText: r.statusText, headers: r.headers });
  }
  raiz.NGSemNome = { limpar, buscar };
  if (typeof module !== 'undefined') module.exports = raiz.NGSemNome;
})(typeof window !== 'undefined' ? window : globalThis);
