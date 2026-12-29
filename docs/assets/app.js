/* NIOGEN | docs/assets/app.js | 03/11/2026 · 04/11 componentes do padrão de telas (período, KPIs, abas, ordenação, gaveta)
 * Cliente Supabase, sessão, rótulos do funil, formatação e componentes comuns (toast, modais).
 * Depende de: config.js (window.NIOGEN_CONFIG) e supabase-js v2 (window.supabase), carregados antes.
 */
(function () {
  'use strict';

  // Limpa BOM, espaço e quebra de linha que um secret mal gravado deixa na chave (vira erro de header no fetch).
  const limpa = (s) => String(s || '').replace(/[^\x21-\x7E]/g, '');
  const cfg = { supabaseUrl: limpa((window.NIOGEN_CONFIG || {}).supabaseUrl), supabaseAnonKey: limpa((window.NIOGEN_CONFIG || {}).supabaseAnonKey) };
  if (!cfg.supabaseUrl || !cfg.supabaseAnonKey) {
    document.addEventListener('DOMContentLoaded', () => {
      document.body.innerHTML = '<div class="login"><div class="login-box"><strong>config.js ausente</strong>' +
        '<span class="painel-sub">Copie docs/config.example.js para docs/config.js e preencha a URL e a chave anon do Supabase Nio.</span></div></div>';
    });
    throw new Error('NIOGEN: config.js ausente');
  }

  const sb = window.supabase.createClient(cfg.supabaseUrl, cfg.supabaseAnonKey, {
    auth: { persistSession: true, autoRefreshToken: true },
    ...(window.NGSemNome ? { global: { fetch: window.NGSemNome.buscar } } : {}),   // 14/12: as telas mostram "time" no lugar do nome do dono da conta
  });

  // 18/11 (0298, fase 2 passo 6 — "só admin, com motivo"): ação só do admin sem motivo → a porta responde "MOTIVO_ADMIN: …".
  // A tela pergunta o motivo, prepara (porta_motivo_preparar) e repete a MESMA chamada — vale para todo botão de toda tela.
  const rpcBruto = sb.rpc.bind(sb);
  const ehMotivoAdmin = (r) => !!(r && r.error && /^MOTIVO_ADMIN:/.test(String(r.error.message || '')));
  const ENCADEIA = ['select', 'eq', 'neq', 'in', 'is', 'order', 'limit', 'single', 'maybeSingle', 'abortSignal', 'returns'];
  function rpcComMotivo(fn, args, opts, cadeia = []) {
    const montar = () => cadeia.reduce((bld, [k, a]) => bld[k](...a), rpcBruto(fn, args, opts));
    const alvo = montar();
    return new Proxy(alvo, {
      get(t, k) {
        if (k === 'then') {
          return (ok, ko) => t.then(async (r) => {
            if (!ehMotivoAdmin(r) || fn === 'porta_motivo_preparar') return r;
            const frase = String(r.error.message).replace(/^MOTIVO_ADMIN:\s*/, '');
            const fd = await modal(`<h3>Motivo da ação do admin</h3><p>${esc(frase)}</p>
              <label class="campo">Por quê?<textarea name="motivo" rows="3" required minlength="5" maxlength="500" placeholder="ex.: cliente aprovado em nova consulta de crédito"></textarea></label>`);
            if (!fd) return { data: null, error: { message: 'Ação cancelada: o admin precisa dizer o motivo.' } };
            const pr = await rpcBruto('porta_motivo_preparar', { p_motivo: String(fd.get('motivo') || '').trim() });
            if (pr.error) return { data: null, error: pr.error };
            return montar();   // a mesma chamada, agora com o motivo preparado
          }).then(ok, ko);
        }
        const val = Reflect.get(t, k);
        if (typeof val === 'function' && ENCADEIA.includes(k)) return (...a) => rpcComMotivo(fn, args, opts, [...cadeia, [k, a]]);
        return typeof val === 'function' ? val.bind(t) : val;
      },
    });
  }
  sb.rpc = rpcComMotivo;

  const TZ = 'America/Sao_Paulo';

  const STATUS = [
    // 0089 (Ricardo, 09/11): UMA jornada de 5 etapas com os mesmos nomes em toda tela. Os ids do banco não mudam:
    // 0_qualificado é a etapa 2 (sem pedido) ou a 3 (com pedido) — quem separa é etapaDe(venda). Venda = OS aberta (0096); o agendamento vem depois.
    { id: '0_qualificado', curto: 'Lead qualificado', col: 'Lead qualificado (ainda não é venda)', chip: 'info' },
    { id: '1_vendido', curto: 'Ativação/Agenda', col: 'Ativação/Agenda', chip: '', oculto: true },
    { id: '2_aguardando_instalacao', curto: 'Ativação/Agenda', col: 'Ativação/Agenda', chip: '' },
    { id: '3_instalado', curto: 'Instalada', col: 'Instalada', chip: 'ok' },
    { id: '4_ativo_provisorio', curto: 'Instalada', col: 'Instalada', chip: 'ok', oculto: true },
    { id: '5_comissao_firme', curto: 'Instalada', col: 'Instalada', chip: 'ok', oculto: true },
    { id: 'saida', curto: 'Saída', col: 'Saída · motivo obrigatório', chip: 'dim' },
  ];
  const STATUS_MAP = Object.fromEntries(STATUS.map((s) => [s.id, s]));

  // A jornada (0089; nomes do Ricardo 09/11 ~23h55): 1 Conversa · 2 Lead qualificado · 3 Biometria · 4 Ativação/Agenda · 5 Instalada · Saída.
  // A etapa 1 (conversa sem venda) não tem venda: aparece só no Live (v_jornada). Ids curtos ficam nas URLs.
  const JORNADA = [
    { n: 1, id: 'conversa', nome: 'Conversa', cor: '#6B8AFD' },
    { n: 2, id: 'qualificado', nome: 'Lead qualificado', cor: '#5FB3F9' },
    { n: 3, id: 'pedido', nome: 'Pedido (OS)', cor: '#E3B341' },   // 0194: crédito aprovado, falta gravar a OS e a agenda
    { n: 4, id: 'vendido', nome: 'Ativação/Agenda', cor: '#32E000' },
    { n: 5, id: 'instalado', nome: 'Instalada', cor: '#2EA043' },
  ];
  const ETAPAS = [
    { id: 'qualificado', n: 2, nome: 'Lead qualificado', status: ['0_qualificado'] },
    { id: 'pedido', n: 3, nome: 'Pedido (OS)', status: ['0_qualificado'] },
    { id: 'vendido', n: 4, nome: 'Ativação/Agenda', status: ['1_vendido', '2_aguardando_instalacao'] },
    { id: 'instalado', n: 5, nome: 'Instalada', status: ['3_instalado', '4_ativo_provisorio', '5_comissao_firme'] },
    { id: 'saida', n: 0, nome: 'Saída', status: ['saida'] },
  ];
  // 0111 (Ricardo, 10/11): etapa 3 (Biometria) = crédito aprovado no portal — o nº do pedido só existe na OS (OS = pedido).
  // O nº gravado antes da OS (vendas antigas) continua valendo. Mesma regra da jornada_etapa do banco.
  const naBiometria = (v) => !!v && (String(v.nio_pedido || '').trim() !== '' || ['aprovado', 'so_cartao'].includes(v.credito_resultado));
  // etapaDe(venda) — com a venda separa a etapa 2 da 3 pelo crédito aprovado; com só o status, 0_qualificado = Lead qualificado.
  const etapaDe = (x) => {
    const obj = x && typeof x === 'object';
    const st = obj ? x.status : x;
    if (st === '0_qualificado') return obj && (x.jornada_etapa === 3 || naBiometria(x)) ? ETAPAS[1] : ETAPAS[0];
    return ETAPAS.find((e) => e.status.includes(st)) || { id: '', n: null, nome: st || '—', status: [] };
  };
  // ---------- v_jornada (0090): a regra única de "precisa de ação" ----------
  // nivel do banco → cor das telas: agora = vermelho · hoje = amarelo · espera = azul (terceiro) · ok/fora = cinza.
  const NIVEL_COR = { agora: 'bad', hoje: 'warn', espera: 'espera', ok: 'ok', fora: 'dim' };
  // 11/11 (Live lenta): barra lateral e tela pediam v_jornada / oportunidades_abertas ao mesmo tempo, cada uma por si.
  // memo() junta pedidos simultâneos e guarda o resultado por TTL curto; limparCache() após qualquer ação que muda dado.
  const _memo = new Map();
  function memo(chave, fn, ttl = 15000) {
    const m = _memo.get(chave);
    if (m && Date.now() - m.t < ttl) return m.p;
    const p = Promise.resolve().then(fn);
    const reg = { t: Date.now(), p };
    _memo.set(chave, reg);
    p.then((r) => { if (r && (r.error || r.erro) && _memo.get(chave) === reg) _memo.delete(chave); }, () => { if (_memo.get(chave) === reg) _memo.delete(chave); });
    return p;
  }
  // 13/11 (Supabase sem orçamento de disco — Ricardo: "Aliviar a carga"): as três leituras mais pesadas que TODA aba repete
  // (jornada_live ~1,3 s de banco, oportunidades_abertas ~0,9 s, parceiro_oportunidades_abertas ~0,8 s e grava) passam a ser
  // divididas entre as abas abertas e entre uma tela e a próxima: a resposta fica no localStorage por COMP_MS e quem chegar
  // depois usa a mesma. Depois de uma ação (limparCache), esta aba busca na hora e a resposta nova vale para todas.
  const COMP_MS = 45000;
  let compPularAte = 0;
  function compartilhado(chave, fn) {
    const k = `niogen.comp.${chave}`;
    const uid = (usuarioAtual || {}).id || '';
    if (Date.now() > compPularAte) {
      try {
        const x = JSON.parse(localStorage.getItem(k) || 'null');
        if (x && x.uid === uid && Date.now() - x.t < COMP_MS) return Promise.resolve({ data: x.data, error: null, compartilhado: true });
      } catch (e) { /* sem armazenamento: busca normal */ }
    }
    return Promise.resolve().then(fn).then((r) => {
      if (r && !r.error) { try { localStorage.setItem(k, JSON.stringify({ t: Date.now(), uid, data: r.data })); } catch (e) { /* cheio ou bloqueado */ } }
      return r;
    });
  }
  let jornadaUlt = null;   // { t, v }: a última jornada que chegou (a que a tela está mostrando) — zera junto com o cache
  const limparCache = () => { _memo.clear(); jornadaUlt = null; compPularAte = Date.now() + 5000; };
  const jornada = () => memo('jornada', jornadaBusca);
  const rpcOportunidades = () => memo('op_abertas', () => compartilhado('op_abertas', () => sb.rpc('oportunidades_abertas')));
  // 27/11 (memória do banco — Ricardo: "Sim, tira"): na Live 2.0 a tela e o menu pediam a live2_fila cada um por si, na mesma carga
  // (205 chamadas em 3 h contra ~100 da jornada). memo() junta os dois pedidos; 5 s só para cobrir a mesma carga — depois de uma
  // ação a tela chama limparCache() e a fila vem nova, e a atualização de 1 em 1 minuto sempre busca de novo.
  // 27/11 (Ricardo: "Sim, guarda"): em toda tela o menu chamava a live2_fila inteira (~0,6 s de banco, ~30 KB) só para pintar o
  // número. Agora o NÚMERO (tarefas e quantas urgentes — nenhum dado de cliente) fica guardado no navegador por 1 min e vale para
  // todas as abas: fora da Live 2.0 o menu usa o guardado; na Live 2.0 ele vem sempre da fila que a tela acabou de buscar, e
  // toda fila nova regrava o número. Depois de uma ação (limparCache) esta aba busca na hora, como no compartilhado().
  const FILA2_MENU_MS = 60000;
  const FILA2_MENU_K = 'niogen.comp.fila2_menu';
  const fila2Conta = (f) => ({ n: f.length, quentes: f.filter((x) => x.risco || Number(x.urg) >= 4).length });
  const fila2 = () => memo('live2_fila', () => Promise.resolve(sb.rpc('live2_fila')).then((r) => {
    const f = r && !r.error && r.data && r.data.fila;
    if (f) { try { localStorage.setItem(FILA2_MENU_K, JSON.stringify({ t: Date.now(), uid: (usuarioAtual || {}).id || '', ...fila2Conta(f) })); } catch (e) { /* cheio ou bloqueado */ } }
    return r;
  }), 5000);
  async function fila2Menu() {
    const naLive2 = /\/live2\.html$/.test(location.pathname);
    if (!naLive2 && Date.now() > compPularAte) {
      try {
        const x = JSON.parse(localStorage.getItem(FILA2_MENU_K) || 'null');
        if (x && x.uid === ((usuarioAtual || {}).id || '') && Date.now() - x.t < FILA2_MENU_MS) return { n: Number(x.n) || 0, quentes: Number(x.quentes) || 0, guardado: true };
      } catch (e) { /* sem armazenamento: busca normal */ }
    }
    const r = await fila2();
    const f = r && !r.error && r.data && r.data.fila;
    return f ? fila2Conta(f) : null;
  }
  // Volta à aba: só recarrega se a última carga tem mais de `ms` (trocar de aba não dispara leitura pesada à toa).
  function aoVoltarAba(fn, ms = 60000) {
    let ult = Date.now();
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState === 'visible' && Date.now() - ult > ms) { ult = Date.now(); fn(); }
    });
    return () => { ult = Date.now(); };
  }
  // Rotina que só precisa rodar de tempos em tempos, valendo para todas as abas e telas: true = é a vez desta (e já marca a hora).
  function aCada(chave, ms) {
    const k = `niogen.acada.${chave}`;
    try { if (Date.now() - Number(localStorage.getItem(k) || 0) < ms) return false; localStorage.setItem(k, String(Date.now())); } catch (e) { /* sem armazenamento: roda */ }
    return true;
  }
  // 14/11 (0190 — Supabase engasgado, Ricardo: "cortar carga"): os timers refaziam jornada, oportunidades, conferir etc.
  // a cada 30–60 s mesmo sem nada gravado. mudou(chave) lê o carimbo do banco (live_carimbo, ~1 ms, um pedido a cada 10 s
  // somando as telas da aba) e diz se vale refazer: true se o carimbo mudou desde a última vez que `chave` refez, se passou
  // `maxMs` (prazos vencem com o relógio) ou se o carimbo falhou (na dúvida, refaz como antes).
  const _carimboVisto = new Map();
  let carimboDesligado = false;
  async function mudou(chave, maxMs = 5 * 60000) {
    let c = null;
    if (!carimboDesligado) {
      try {
        const r = await memo('carimbo', () => sb.rpc('live_carimbo'), 10000);
        if (r && !r.error && r.data != null) c = String(r.data);
        else if (r && r.error && ['PGRST202', '42883'].includes(String(r.error.code))) carimboDesligado = true;
      } catch (e) { /* refaz */ }
    }
    const v = _carimboVisto.get(chave);
    if (c !== null && v && v.c === c && Date.now() - v.t < maxMs) return false;
    _carimboVisto.set(chave, { c, t: Date.now() });
    return true;
  }
  // Leitura que muda pouco (ex.: resumo da base DFV, que só muda quando a Nio manda base nova): guardada no navegador por `ms`.
  async function guardado(chave, ms, fn) {
    const k = `niogen.guardado.${chave}`;
    try { const x = JSON.parse(localStorage.getItem(k) || 'null'); if (x && Date.now() - x.t < ms) return { data: x.data, error: null }; } catch (e) { /* busca */ }
    const r = await fn();
    if (r && !r.error) { try { localStorage.setItem(k, JSON.stringify({ t: Date.now(), data: r.data })); } catch (e) { /* ok */ } }
    return r;
  }
  const jornadaMonta = (dados) => {
    const data = (dados || []).map((j) => (j.nome ? { ...j, nome: nomeLegivel(j.nome, j.telefone) } : j));   // 16/11: nome legível
    return jornadaMonta2(data);
  };
  const jornadaMonta2 = (data) => ({
    lista: (data || []).filter((j) => j.etapa > 0), todas: data || [],
    porVenda: Object.fromEntries((data || []).filter((j) => j.venda_id).map((j) => [j.venda_id, j])),
    porConversa: Object.fromEntries((data || []).filter((j) => j.conversa_id).map((j) => [j.conversa_id, j])),
  });
  // 11/11 (0121): admin/backoffice leem pela RPC jornada_live (definer, sem o custo do RLS linha a linha); os outros perfis
  // (e qualquer falha da RPC) seguem pela view, com o RLS de sempre.
  const SNAP_JORNADA = 'niogen.jornada.snap';
  let rpcJornada = true;
  async function jornadaBusca() {
    let r = null;
    if (rpcJornada && usuarioAtual && ['admin', 'backoffice'].includes(usuarioAtual.perfil)) {
      r = await compartilhado('jornada', () => sb.rpc('jornada_live'));
      if (r.error) { if (['PGRST202', '42883'].includes(String(r.error.code))) rpcJornada = false; r = null; }
    }
    if (!r) r = await compartilhado('jornada_view', () => sb.from('v_jornada').select('*'));
    if (r.error) return { erro: msgErro(r.error), lista: [], porVenda: {}, porConversa: {} };
    try { sessionStorage.setItem(SNAP_JORNADA, JSON.stringify({ t: Date.now(), uid: (usuarioAtual || {}).id || null, data: r.data || [] })); } catch (e) { /* sem armazenamento: só não pinta na hora */ }
    jornadaUlt = { t: Date.now(), v: jornadaMonta(r.data) };
    return jornadaUlt.v;
  }
  // A última jornada vista nesta aba (até 10 min): a tela pinta na hora com ela e troca pelo dado novo assim que chega.
  function jornadaSnap() {
    try {
      const s = JSON.parse(sessionStorage.getItem(SNAP_JORNADA) || 'null');
      if (!s || !Array.isArray(s.data) || Date.now() - s.t > 10 * 60000 || s.uid !== ((usuarioAtual || {}).id || null)) return null;
      return jornadaMonta(s.data);
    } catch (e) { return null; }
  }
  // Uma linha da jornada (por venda ou por conversa) a partir da carga compartilhada — ficha e conversa não pedem a v_jornada
  // de novo: usam a que o Live/menu acabou de buscar (ou entram no mesmo pedido em andamento).
  // Abrir uma linha usa a jornada que a tela já tem (até 90 s; toda ação zera o cache e o Live se refaz a cada 60 s) em vez
  // de esperar uma busca nova. jornadaEspia: a mesma linha, só se estiver em memória (sem buscar) — para adiantar consultas.
  const linhaDe = (j, { venda, conversa, conversaComVenda }) => {
    if (!j || j.erro) return null;
    if (venda) return j.porVenda[venda] || null;
    if (conversaComVenda) return j.todas.find((x) => x.conversa_id === conversaComVenda && x.venda_id) || null;
    return j.todas.find((x) => x.conversa_id === conversa) || null;
  };
  const jornadaEmMemoria = () => (jornadaUlt && Date.now() - jornadaUlt.t < 90000 ? jornadaUlt.v : null);
  const jornadaEspia = (q) => linhaDe(jornadaEmMemoria(), q);
  async function jornadaLinha(q) {
    return linhaDe(jornadaEmMemoria() || await jornada(), q);
  }
  // 0107: 🔥 oportunidades (v_oportunidades) — fora as conversas que já estão em "Para fazer" (v_jornada.precisa_acao):
  // oportunidade nunca entra no contador de obrigação nem repete uma linha que já pede ação.
  // 0108: pela RPC oportunidades_abertas (definer, porta admin/backoffice) — a view lida com RLS levava ~6 s.
  // pronta: a mesma chamada já disparada pela tela (em paralelo com a v_jornada).
  async function oportunidades(j, pronta) {
    const { data, error } = await (pronta || rpcOportunidades());
    if (error) return { erro: msgErro(error), lista: [] };
    const acao = new Set(((j && j.lista) || []).filter((x) => x.precisa_acao && x.conversa_id).map((x) => x.conversa_id));
    return { lista: (data || []).filter((o) => !acao.has(o.conversa_id)) };
  }
  // 0102 (10/11, papel das 3 telas): Conversas deveria contar SEMPRE 0 — cliente esperando há 3 min ou mais que NÃO está no
  // Live (antiga Minha vez) é furo da v_jornada. Devolve os ids (selo "deveria estar na Minha vez") e grava o rastro em mari_erros
  // (no_n8n = 'jornada_furo', 1 linha por conversa por dia — o banco deduplica).
  async function furosJornada(j) {
    const jj = j || await jornada();
    if (jj.erro) return { ids: new Set(), erro: jj.erro };
    const naVez = new Set(jj.lista.filter((x) => x.precisa_acao).map((x) => x.conversa_id).filter(Boolean));
    const rc = await sb.from('v_conversas').select('id').eq('encerrada', false).gte('esperando_min', 3).limit(500);
    if (rc.error) return { ids: new Set(), erro: msgErro(rc.error) };
    const ids = (rc.data || []).map((x) => x.id).filter((id) => !naVez.has(id));
    if (ids.length) sb.rpc('jornada_furo_registrar', { p_conversas: ids }).then(() => {}, () => {});
    return { ids: new Set(ids) };
  }
  // 0102 (Ricardo, 10/11 10h29): o teto 2/dia · 15/mês acabou. Virou config_regras.contato_teto_dia / contato_teto_mes,
  // nulo = sem teto (valor atual). As telas só mostram "contatos hoje N · mês M" e só marcam teto se alguém configurar um.
  let tetoCache = null;
  async function tetoContato() {
    if (tetoCache) return tetoCache;
    const { data } = await sb.from('config_regras').select('chave, valor').in('chave', ['contato_teto_dia', 'contato_teto_mes']);
    const v = (k) => { const x = (data || []).find((r) => r.chave === k); return x && typeof x.valor === 'number' ? x.valor : null; };
    tetoCache = { dia: v('contato_teto_dia'), mes: v('contato_teto_mes') };
    return tetoCache;
  }
  const noTetoContato = (hoje, mes, t) => !!t && ((t.dia != null && (hoje || 0) >= t.dia) || (t.mes != null && (mes || 0) >= t.mes));
  const contatosTxt = (hoje, mes, t) => `hoje ${hoje || 0}${t && t.dia != null ? `/${t.dia}` : ''} · mês ${mes || 0}${t && t.mes != null ? `/${t.mes}` : ''}`;
  // Rótulo do botão do próximo passo (v_jornada.botao) — o mesmo do Live.
  const BOTAO_PASSO = { assumir: 'Assumir', responder: 'Responder', viabilidade: 'Viabilidade', pedido: 'Gravar pedido', credito: 'Crédito', biometria: 'Biometria',
    os: 'OS e agenda', agendar: 'Agendar', os_agendar: 'OS e agenda', cartao: 'Cartão', reagendar: 'Reagendar', docs: 'Documentos', pendencia: 'Pendência', conferencia: 'Conferir', manual: 'Mandar à mão', abrir: 'Abrir' };
  // Linha da v_jornada → o mesmo formato do proximoPasso ({txt, nivel, acao, espera}).
  const passoJornada = (j) => (j ? { txt: j.o_que_fazer, nivel: NIVEL_COR[j.nivel] || 'dim', acao: !!j.precisa_acao, espera: j.nivel === 'espera', botao: j.botao } : null);
  const ordemJornada = (a, b) => (({ agora: 0, hoje: 1, espera: 2, ok: 3, fora: 4 })[a.nivel] - ({ agora: 0, hoje: 1, espera: 2, ok: 3, fora: 4 })[b.nivel])
    || (new Date(a.desde || 0) - new Date(b.desde || 0));

  const ORIGENS = {
    meta_ads: 'Meta Ads', instagram: 'Instagram · Mari', facebook: 'Facebook · Mari', fila_vero: 'Fila Vero', rua: 'Rua / PAP',
    indicacao: 'Indicação Cliente', site: 'Site', outro: 'Evento / outro', parceiro_pap: 'Parceiro PAP',
  };
  // Origem para exibir: "Parceiro PAP · <nome>" (o nome vem de v_funil.parceiro_nome; o vendedor não lê a tabela parceiros e vê só "Parceiro PAP").
  const origemTxt = (v) => {
    if (!v) return '—';
    if (v.origem === 'parceiro_pap') return v.parceiro_nome ? `Parceiro PAP · ${v.parceiro_nome}` : 'Parceiro PAP';
    return comAgencia(v, ORIGENS[v.origem] || v.origem || '—');
  };
  // 11/12 (0528, Ricardo: "coloque ao lado se é da agência … em todos os lugares que aparecem a origem"): "Meta Ads · <nome>", com o
  // nome da agência dona da campanha ou Dharma. Vem de meta_origem_agencias() (id da conversa ou da venda → nome). Sem anúncio
  // identificado, ou sem a leitura, fica só "Meta Ads".
  let agOrigem = {};
  const agGuardar = (data) => Object.entries(data || {}).forEach(([nome, ids]) => (ids || []).forEach((id) => { agOrigem[id] = nome; }));
  // listas: todas de uma vez (dividida entre as abas, como a jornada) · ficha: só a conversa ou a venda, se ainda não se sabe
  const origemAgencias = () => memo('origem_ag', () => compartilhado('origem_ag', () => sb.rpc('meta_origem_agencias'))
    .then((r) => { if (r && !r.error) { agOrigem = {}; agGuardar(r.data); } return r; }), 60000).catch(() => null);
  const origemAgenciaDe = ({ conversa, venda }) => (agOrigem[venda] || agOrigem[conversa] ? Promise.resolve()
    : Promise.resolve(sb.rpc('meta_origem_agencias', venda ? { p_venda: venda } : { p_conversa: conversa })).then((r) => { if (r && !r.error) agGuardar(r.data); }, () => {}));
  const agenciaDe = (v) => (v && v.origem === 'meta_ads' && (agOrigem[v.venda_id] || agOrigem[v.conversa_id] || agOrigem[v.id])) || '';
  const comAgencia = (v, txt) => (agenciaDe(v) ? `${txt} · ${agenciaDe(v)}` : txt);
  // filtro de origem: "meta_ads" = todos os anúncios · "meta_ads|<nome>" = só os dessa agência (ou Dharma)
  const origemChave = (v) => (agenciaDe(v) ? `meta_ads|${agenciaDe(v)}` : (v && v.origem) || '');
  const origemBate = (v, filtro) => v.origem === filtro || origemChave(v) === filtro;
  const origemOpcoes = (itens, opcoesBase) => opcoesBase.flatMap(([k, n]) => (k !== 'meta_ads' ? [[k, n]]
    : [[k, n], ...[...new Set(itens.map(agenciaDe).filter(Boolean))].sort((a, b) => a.localeCompare(b, 'pt-BR')).map((a) => [`meta_ads|${a}`, `${n} · ${a}`])]));
  // ---------- Programa Parceiro PAP (prompt 25): rótulos únicos das telas ----------
  const PARCEIRO_STATUS = { aguardando: 'Aguardando aprovação', ativo: 'Ativo', suspenso: 'Suspenso', desligado: 'Desligado' };
  const PARCEIRO_FORMA = { diario: 'Diário', quinzenal: 'Quinzenal' };
  // Lista fechada da conferência (check vendas_conferencia_motivo_check, 0038). O parceiro vê estes rótulos (F4).
  const MOTIVOS_CONFERENCIA = {
    cliente_nao_confirmou: 'Cliente não confirmou a compra', cliente_nao_atende: 'Cliente não atende', dados_divergentes: 'Dados divergentes',
    sem_cobertura: 'Sem cobertura', fora_da_area: 'Fora da área de atuação', ja_cliente_nio: 'Já é cliente Nio',
    ja_tem_pedido_nio: 'Já tem pedido na Nio', cancelou_30d: 'Cancelou a Nio há menos de 30 dias', suspeita_fraude: 'Suspeita de fraude', outro: 'Outro motivo',
  };
  const CONFERENCIA_STATUS = { pendente: 'Em conferência', aprovada: 'Aprovada', reprovada: 'Reprovada', devolvida: 'Devolvida ao parceiro' };
  const PAGAMENTO_TIPO = { comissao_instalacao: '1ª parte da comissão (instalação)', comissao: 'Comissão', premio_degrau: 'Ajuda de custo (degrau)', bonus_boas_vindas: 'Bônus de boas-vindas', largada_abatimento: 'Abatimento da largada', incentivo_quinzenal: 'Incentivo quinzenal (antigo)' };
  const PAGAMENTO_STATUS = { previsto: 'Previsto', pago: 'Pago', cancelado: 'Cancelado' };
  const FORMAS = { boleto: 'Boleto', cartao: 'Cartão', dacc: 'DACC' };
  const SEGMENTOS = { PF: 'PF · Varejo', MEI: 'PJ · MEI', NMEI: 'PJ · NMEI' };
  // Venda remota (05/11): não existe biometria em campo. A própria Nio manda o LINK ao cliente (WhatsApp + e-mail) na hora
  // em que o pedido é aberto no portal (prompt 19); o portal mostra Pendente · com Risco · Validada. "Não enviada" = sem pedido.
  const BIOMETRIA = { nao_enviada: 'link ainda não saiu (sai com a OS)', pendente: 'pendente (link enviado pela Nio)', com_risco: 'com risco', validada: 'validada' };
  const CREDITO = { pendente: 'pendente (24 h)', aprovado: 'aprovado', so_cartao: 'aprovado só no cartão', negado: 'negado' };
  // Viabilidade oficial do portal (nível A em espera: hoje registrada à mão na ficha). Nunca nega venda sozinha (05/11 10h05):
  // ≠ viável = conferir manualmente no portal (variações de CEP/rua/número); quem decide sem cobertura é o humano.
  const VIAB_NIO = { viavel: 'Viável', sem_viabilidade: 'Sem viabilidade', nao_encontrado: 'Endereço não encontrado', posse: 'Endereço já tem Nio (posse)', indisponivel: 'Portal não respondeu' };
  const PORTAL_PAP_NOVO_PEDIDO = 'https://pap.niointernet.com.br/administrativo/novo-pedido';
  // 06/11 (prompt 27): os 4 estados que o backoffice registra na ficha ("Não consultado" = nada gravado).
  const VIAB_PORTAL_REGISTRO = { viavel: 'Viável', sem_viabilidade: 'Sem viabilidade', nao_encontrado: 'Endereço não encontrado' };
  const fmtCep = (c) => { const d = String(c || '').replace(/\D/g, ''); return d.length === 8 ? `${d.slice(0, 5)}-${d.slice(5)}` : (d || '?'); };
  // Trava 0 → 1 (0048; 0393): só o portal libera — Viável. Não vence.
  const portalViavel = (v) => !!v && v.nio_viab_resultado === 'viavel';   // 0393 (Ricardo, 25/11): viabilidade do portal não vence

  // ---------- ajuda ao passar o mouse (prompt 27) ----------
  // Um único dicionário: o que é e o que fazer. Tela Mari, ficha e menu usam daqui (title= + ⓘ via NG.dicaTxt).
  const ajuda = {
    op_consultar: 'Consulta pelo operador: abre a Consulta de cobertura já com o CEP, o número e o CPF deste lead. A viabilidade roda sozinha no portal e no DFV; o crédito você dispara com um clique. O resultado aparece na hora — grave na ficha o que o operador respondeu.',
    // Live › ⚠ Conferir (0153)
    conf_secao: 'Conferir: o que ficou parado ou saiu do trilho. Não é a fila do dia — é o que ninguém estava vendo. Resolva cada linha ou dispense; a seção some quando estiver vazia.',
    conf_acao_falhou: 'Um botão seu (resolver, etiqueta, atribuir, nota ou mensagem) falhou 3 vezes no Chatwoot, então o NIOGEN e o Chatwoot estão diferentes. O que fazer: Tentar de novo. Se já foi resolvido de outro jeito, Dispensar.',
    conf_fora_niogen: 'Alguém resolveu, respondeu, atribuiu ou adiou esta conversa direto no Chatwoot. O que fazer: resolvida → registre a Saída (ou reabra); respondida → responda pelo NIOGEN; atribuída → Assumir pelo NIOGEN ou Devolver para a Mari; adiada → use ⏸ Aguardar, com data. "Visto" tira a linha quando não há mais nada a fazer (o cliente já está em Saída, ou a resposta pelo Chatwoot bastou).',
    conf_dono_parado: 'A conversa tem dono (você ou o time) e ninguém fala há mais de 24 h. Enquanto ela tem dono, a Mari e os lembretes ficam parados. O que fazer: retomar o cliente, Devolver para a Mari ou registrar a Saída. A linha some quando alguém falar.',
    conf_handoff_parado: 'A Mari passou esta conversa para o time (o cliente pediu uma pessoa, teve objeção ou urgência) e ninguém assumiu. A Mari está calada e o cliente está sem resposta. O que fazer: Assumir e responder, Devolver para a Mari ou registrar a Saída.',
    conf_pos_venda: 'Cliente já instalado escreveu. É pós-venda: a Mari não responde cliente instalado, para não tentar vender de novo. O que fazer: abrir e responder você. Se for suporte da Nio, passe o canal da Nio (App Nio ou 0800).',
    conf_cancelar_nio: 'A venda foi para Saída, mas o pedido continua aberto na Nio. Enquanto ele existir, o CPF e o endereço ficam presos: outro pedido vira recompra (multa de R$ 500) e o técnico pode aparecer na casa do cliente. O que fazer: cancelar o pedido no portal PAP e apertar "Cancelei no portal".',
    conf_silencio_qualificado: 'Lead qualificado, ainda sem pedido na Nio, e o cliente não fala há mais de 15 dias. O que fazer: tentar de novo (mensagem ou ligação) ou registrar a Saída · Sem resposta. Se ele escrever depois, a conversa volta de onde parou.',
    conf_silencio_com_pedido: 'O cliente sumiu há mais de 15 dias e já existe pedido aberto na Nio. Esta venda não sai sozinha. O que fazer: ligar e insistir; se não der, cancelar o pedido no portal e registrar a Saída na ficha.',
    conf_volta_hoje: 'Na Saída ficou combinada uma data de volta, e ela chegou. O que fazer: abrir, retomar o contato e, se o cliente quiser seguir, reabrir.',
    conf_cancelei: 'Confirma que o pedido já foi cancelado no portal da Nio. A linha some.',
    conf_semresp: 'Registra a Saída · Sem resposta desta venda. Se o cliente escrever de novo, ela volta.',
    conf_docs_prazo: 'Venda instalada sem os documentos entregues à Nio. O contrato dá 15 dias depois da instalação. O que fazer: entregar os documentos e gravar a data na ficha (Instalação › Docs entregues).',
    conf_tentar: 'Põe a ação de volta na fila: o Chatwoot recebe em até 1 minuto.',
    conf_dispensar: 'Tira a linha sem refazer a ação. Use só se o caso já foi resolvido de outro jeito.',
    conf_visto: 'Tira a linha. A conversa continua como está no Chatwoot.',
    conf_conferir_unidade: 'Unidade a confirmar (0233). A fibra chega no endereço, mas a unidade que o cliente disse não está igual na lista fechada da Nio (ex.: "Casa 1" × "Casa A"), ou ele disse que não é nenhuma, ou o endereço não tem unidade cadastrada. A Mari mostra a lista ao cliente; se ele não escolher, confirme com ele. Nunca escolha outra unidade para o pedido passar. Não é nenhuma → peça o cadastro à Nio pelo formulário. Depois, "Conferi". Prazo: 4 h.',
    conf_conferir_rua: 'Portal: outra rua (0202). O portal consultou uma rua diferente da do cliente (CEP com mais de uma rua) ou disse "sem viabilidade" com a fachada viável no DFV. O que fazer: abra o cliente, refaça a viabilidade na Cobertura tocando na rua do cliente; se o portal mantiver o "não" na rua certa, peça a liberação. Depois, "Conferi". Prazo: 4 h. A Mari não nega nada ao cliente enquanto isso.',
    // situação da conversa
    sit_andamento: 'Em andamento: a Mari ainda está conversando com o cliente. Nada a fazer — acompanhe pela conversa.',
    sit_qualificada: 'Qualificada: a Mari juntou os dados e passou para o time (a venda nasceu em 0 · Qualificado). Próximo passo: consultar a viabilidade no portal e abrir o pedido.',
    sit_humano: 'Precisa de humano: a Mari parou e pediu alguém do time (pedido do cliente, objeção, urgência, cliente Nio reclamando). Responda pelo Chatwoot.',
    sit_encerrada: 'Encerrada: a conversa terminou sem venda (recusa, fora de área, sem contato…). Nada a fazer, a não ser que o cliente volte.',
    sit_venda: 'A situação vem da venda que a Mari criou: a etapa atual dela em Vendas (Qualificado, Vendido…) ou a Saída com o motivo. Abra a venda para ver o próximo passo.',
    // Chatwoot
    cw_aresolver: 'A resolver: a conversa está aberta no Chatwoot (aberta ou pendente). Alguém do time precisa responder ou resolver.',
    cw_resolvida: 'Resolvida: a conversa foi fechada no Chatwoot. Se o cliente escrever de novo, ela reabre e a Mari volta a atender.',
    cw_adiada: 'Adiada: a conversa foi adiada (snooze) no Chatwoot e volta sozinha na data marcada.',
    cw_atribuida: 'Quem está com a conversa no Chatwoot (agente e/ou time). Sem ninguém atribuído, a Mari responde; com alguém, ela fica quieta.',
    cw_etiquetas: 'Etiquetas da conversa no Chatwoot. handoff = a Mari passou para o time · handoff-venda = dados completos, abrir o pedido · handoff-humano = alguém precisa responder já · nao-contatar = a Mari e a cadência param.',
    cw_sync: 'Quando o NIOGEN leu o status do Chatwoot pela última vez.',
    // colunas e indicadores da tela Mari
    col_contato: 'Nome que o cliente informou à Mari ou, antes disso, o nome do perfil do WhatsApp (sem nome, o telefone), e a origem da conversa (anúncio, Instagram, Facebook…).',
    col_local: 'Bairro e cidade do endereço que o cliente passou.',
    col_situacao: 'Uma situação por conversa. Com venda criada, é a etapa da venda; sem venda, é o ponto em que a Mari está.',
    col_chatwoot: 'Status no Chatwoot (A resolver / Resolvida), quem está atribuído e as etiquetas.',
    col_plano: 'Plano e forma de pagamento que o cliente escolheu na conversa.',
    col_valor: 'Valor mensal do plano na forma de pagamento escolhida (tabela vigente).',
    col_proximo: 'O que fazer agora. Vermelho = atrasado ou com erro · amarelo = hoje · cinza = esperando o cliente.',
    col_ultima: 'Há quanto tempo foi a última mensagem (do cliente ou da Mari).',
    etapa: 'Etapa da Mari na conversa: abertura → endereço → elegibilidade → planos → coleta → resumo → handoff. Retomada = o time devolveu a conversa para ela.',
    origem: 'De onde o cliente veio: (IG) = link do Instagram, (FB) = botão da página, "Vi o anúncio" = Meta Ads, sem marca = direto.',
    dfv_pista: 'DFV = foto da base da Nio (03/11). É só uma pista: "não achou" pode ser endereço escrito diferente. Quem decide a viabilidade é o portal PAP.',
    // ficha · viabilidade e portal
    viab_portal: 'Viabilidade oficial: o resultado da consulta do endereço no portal PAP (etapa 2 do Novo Pedido). Só "Viável" libera a venda. Não vence: vale enquanto o endereço for o mesmo.',
    viab_consultar: 'Abre o portal PAP numa aba nova e copia "CEP número" para colar na busca de viabilidade.',
    viab_registrar: 'Depois de consultar no portal, registre aqui o que ele respondeu. Fica gravado com a data e quem registrou.',
    portal_dados: 'Tudo o que o portal pede no Novo Pedido, na ordem das etapas. Copie campo a campo ou tudo de uma vez. Em vermelho = falta (peça ao cliente antes de abrir o pedido).',
    // cadência (prompt 28)
    cad_bolinhas: 'Cadência da Mari: até 4 cutucadas na janela de 24 h do WhatsApp (F1 15 min · F2 2 h, em que ela se apresenta como Mariana · F3 6 h depois da última fala da Mari · F5 ~20 h depois da mensagem do cliente); depois D3, D7 e D15 por template. Acesa = enviada · piscando = próxima · apagada = futura. Passe o mouse em cada uma para ver o texto exato. Só das 9h às 21h, todo dia. Sem resposta 48 h depois do D15, a conversa SEM venda se encerra sozinha; venda criada nunca sai sozinha.',
    // 13/11 (4a): faixa "Lembretes da Mari" na ficha única — só leitura
    cad_faixa: 'Lembretes da Mari: as mensagens automáticas que ela manda quando o cliente para de responder. ✓ = já saiu (clique para ler o texto) · bolinha cheia = o próximo, com dia e hora · tracejado = não saiu (passou a hora ou a janela fechou). O que fazer: nada, enquanto estiver "andando". Se estiver parada, a linha de baixo diz por quê e o botão destrava.',
    cad_janela: 'Janela de 24 h: depois que o cliente fala, o WhatsApp deixa a Mari mandar mensagem livre por 24 h. Ela cutuca até 4 vezes: 15 min, 2 h (como Mariana) e 6 h depois da última fala dela e ~20 h depois da mensagem do cliente — só das 9h às 21h. O cliente respondeu: a rodada recomeça.',
    cad_retomada: 'Retomada: se o cliente não volta, a Mari manda template no D3, D7 e D15 contados da última mensagem dele. Entre o D3 e o D6 o vendedor liga. 48 h depois do D15 sem resposta, a conversa sem venda vai para Saída · Sem resposta. Venda criada não recebe D3, D7 nem D15: segue pelo time.',
    cad_venda: 'Lembretes da venda: com o pedido feito, a Mari lembra a biometria no D+1 do pedido (no D+3 sem biometria, o time liga) e avisa a instalação assim que ela é agendada, com um lembrete na véspera. Saem mesmo com a conversa com o time; só "não contatar" para.',
    // 13/11 (4b): Funil de vendas, Painel e Live apontando para a Leads
    funil_tela: 'Funil de vendas: até onde os leads do período chegaram (largura), quantos passaram de um degrau para o outro (↓ %) e onde saíram (chips vermelhos, por motivo). É só relatório: todo clique abre a lista na tela Leads com o mesmo recorte. O que fazer: ache o degrau que mais perde e abra a lista dele.',
    funil_k_leads: 'Leads: quem entrou no período (conversa ou venda), menos teste e duplicada. Comparado ao período anterior do mesmo tamanho.',
    funil_k_qualif: 'Qualificados: chegaram em Qualificado ou além (dados completos, endereço viável, crédito não negado), menos quem saiu como Já é cliente Nio ou Crédito negado.',
    funil_k_inst: 'Instaladas: leads do período que a Nio já instalou. Embaixo, o mês inteiro contra a meta (a mesma conta do Painel). É o que paga comissão.',
    funil_k_jogo: 'Em jogo agora: a comissão prevista dos leads qualificados que ainda estão em andamento — o dinheiro que depende do nosso time. O que fazer: clique e trabalhe a lista; cada venda que chega à instalação vira comissão.',
    funil_k_sai: 'Saíram: leads do período que foram para Saída, com o motivo que mais aparece. O que fazer: nos chips do funil, veja em que degrau e por quê.',
    painel_escada: 'Escada: quantos leads do período chegaram até cada degrau — a mesma conta da tela Leads, do Funil de vendas e da ficha. Clique num degrau para ver a lista.',
    painel_conta: 'A conta fecha: todo dia às 7h10 o NIOGEN confere sozinho se os números batem — a soma dos destinos é o total de leads, todo lead em andamento tem status e de quem é a vez, toda saída tem motivo, toda venda tem o nº do pedido, toda OS aberta foi lida na Nio, toda instalada tem a comissão prevista lançada — e compara com a Nio e com o Chatwoot. Vermelho: alguma conta não fechou; abra “ver os pontos”, faça o que cada linha diz e clique em “Conferir de novo”. Amarelo: fecha, mas há pontos para olhar hoje. A meta é ficar 7 dias seguidos fechando.',
    painel_vez: 'Leads em andamento por "de quem é a vez". Vez do nosso time = a próxima ação é nossa. Prazo estourado = alguém (nós, o cliente ou a Nio) passou do prazo. O que fazer: comece pelos atrasados.',
    painel_saidas: 'Saídas do período pela lista única de motivos (a mesma da ficha e da Leads). O que fazer: motivo que cresce é sinal — Fachada, ajuste o anúncio; Recusou, veja o porquê.',
    live_leads: 'Todos os leads, com ou sem venda, na tela Leads: em que degrau está cada um, de quem é a vez e o prazo. A Live mostra só o que pede ação agora.',
    live_na_mira: 'Na mira (0206): conversas em que o cliente escreveu nos últimos 30 min e o lead está em Viabilidade, Pré-qualificado ou Qualificado — as mais quentes para fechar. A Mari continua atendendo. Acompanhar marca que você está de olho: a linha fica aqui até 3 dias e acende (escreveu) quando o cliente mandar mensagem nova. Não assume a conversa nem muda a cadência.',
    live_funil: 'Funil de vendas: o relatório do período — onde os leads chegam e onde saem.',
    leads_recorte: 'Recorte vindo do Funil de vendas (origem, cidade ou período de entrada). Os outros filtros valem por cima dele. Tirar o recorte volta para todos os leads.',
    cad_anteriores: 'Lembretes de rodadas anteriores: os que saíram antes da última mensagem do cliente. Quando ele responde, a contagem recomeça. Clique para ver todos no Histórico.',
    cad_avisos_venda: 'Avisos automáticos da Mari para esta venda: BIO1 = lembrete da biometria no D+1 do pedido · BIO3 = no D+3 sem biometria o nosso time liga (não é mensagem) · INSTALACAO = aviso assim que a instalação é agendada · VESPERA = lembrete na véspera. Passe o mouse para ver o texto.',
    interesse_futuro: 'Interesse futuro: a venda está em Saída e o cliente pediu para voltarmos a falar na data. A conversa ganha a etiqueta interesse-futuro no Chatwoot e uma nota privada com a data; o backoffice retoma por lá. A cadência não manda nada para ela.',
    // menu lateral
    menu_mari: 'Conversas esperando alguém do time: handoff da Mari, A resolver no Chatwoot e a última mensagem é do cliente. Vermelho = alguma passou de 15 min em horário de contato.',
    menu_vendas: 'Vendas novas em 0 · Qualificado desde a última vez que você abriu Vendas, mais as que precisam de ação (venda em espera só conta na data de revisão).',
    // 13/11 — ficha única (etapa 4a): as três trilhas no topo, a saída única e as ações que vieram da gaveta
    tr_escada: 'Escada: em que ponto da venda o lead está (6 degraus), o status dentro do degrau, de quem é a vez e o prazo. O que fazer: se a vez é do nosso time, faça o que o status pede antes do prazo. Se é da Mari, do cliente ou da Nio, só acompanhe. Em venda com OS aberta, o degrau “OS aberta ⟳” é clicável: o Operador de OS lê no portal da Nio como está a OS (uns 15 segundos) e mostra numa janela o status, o agendamento, a pendência, o motivo de cancelamento e o que fazer. Use antes de falar com o cliente; não precisa clicar toda hora, a leitura já é automática ao longo do dia. No fim da linha, “Pagamento” mostra a comissão desta venda na Nio: cinza antes de instalar, amarelo enquanto aguarda (dentro do prazo de estorno, esperando o extrato ou o pagamento), verde quando a Nio pagou e vermelho se a Nio estornou. Clique nele para ver os valores e as datas. Ele não é um degrau do funil: não entra na conta do Funil nem do Painel.',
    tr_os: 'OS: o que já foi feito no portal da Nio para este pedido — viabilidade, crédito, biometria, pedido (OS) e instalação. O que fazer: clique numa etapa para ver o detalhe e rodar o operador de viabilidade ou de crédito. Para saber como a OS está na Nio agora, clique no degrau “OS aberta ⟳” da Escada, no topo.',
    ops_varrer: 'Varrer OS abertas: manda o Operador de OS ler agora, no portal da Nio, todas as OS em andamento (uns 12 segundos por OS, uma de cada vez). Use quando precisar do retrato de todas na hora, por exemplo antes de ligar para os clientes do dia. Só roda uma varredura por vez e há um intervalo mínimo entre uma e outra, igual para toda a equipe: enquanto não libera, o botão mostra a hora. A leitura automática continua sozinha (as de hoje a cada 15 minutos, todas de hora em hora).',
    ops_os_agora: 'Consultar esta OS agora: o Operador de OS lê no portal da Nio como está esta OS (uns 15 segundos) e mostra numa janela o status, o agendamento, a pendência e o que fazer. O selo “Nio:” do cartão é atualizado. Se o operador estiver ocupado com uma consulta de crédito, tente de novo em 1 minuto.',
    tr_dinheiro: 'Dinheiro: se esta venda virou comissão. Prevista nasce na instalação; em risco nos primeiros 30 dias (cancelou e reativou = estorno de 100 %); firme depois disso; no extrato quando a Nio lança; paga quando o dinheiro entra. O que fazer: clique para ver as datas. Em risco: acompanhe a 1ª fatura. Diferença no extrato: conteste dentro do prazo.',
    din_antes: 'A comissão só nasce quando a Nio instala. Até lá o valor é só previsão. O que fazer: levar a venda até a instalação.',
    din_estados: {
      em_risco: 'Em risco: instalada há menos de 30 dias, ou cancelada depois de instalar. Se o cliente cancelar e reativar nesse prazo, a Nio estorna 100 %. O que fazer: confirmar que o cliente está usando e que a 1ª fatura foi paga.',
      firme: 'Firme: passou dos 30 dias sem cancelamento. Falta a Nio lançar no extrato. O que fazer: conferir no próximo extrato.',
      no_extrato: 'No extrato: a Nio lançou a comissão desta venda. O que fazer: se o valor veio diferente do previsto, contestar dentro do prazo.',
      paga: 'Paga: o dinheiro desta venda entrou. Nada a fazer.',
      estornada: 'Estornada: a Nio descontou a comissão desta venda. O que fazer: conferir o motivo; se for indevido, contestar dentro do prazo.',
      contestada: 'Contestada: há uma contestação aberta na Nio para esta venda. O que fazer: acompanhar a resposta.',
    },
    vez: {
      mari: 'A vez é da Mari: ela está cuidando. Nada a fazer, a não ser que ela peça uma pessoa.',
      time: 'A vez é do nosso time: a próxima ação é nossa. Faça o que o status pede antes do prazo.',
      cliente: 'A vez é do cliente: estamos esperando ele responder ou fazer algo (ex.: a biometria). Os lembretes saem sozinhos.',
      nio: 'A vez é da Nio: o pedido está com ela (instalação ou pendência). Só acompanhe o prazo.',
    },
    saida_form: 'Saída: encerra o lead com o motivo. Vale para conversa e para venda, e é o mesmo motivo que aparece na tela Leads e nas contas do funil. O que fazer: escolha o motivo certo; em Recusou, diga o porquê.',
    saida_sub: 'Porquê: o detalhe do motivo. Em "Recusou" é obrigatório — é o que mostra se perdemos por preço, concorrente ou momento.',
    saida_volta: 'Volta em: se o cliente deu uma data (ou a rede pode chegar), marque o dia. O lead volta sozinho para a Live nesse dia, como "Hora de voltar". Sem data, ele só volta se o cliente escrever.',
    saida_portal: 'Esta venda tem pedido ou OS aberta na Nio. Sair aqui não cancela lá. O que fazer: cancele o pedido no portal PAP e marque "Sim". Se marcar "Ainda não", a linha "Cancelar na Nio" fica na Live até alguém confirmar — pedido esquecido aberto vira instalação indevida.',
    saida_reabrir: 'Reabrir: tira o lead da Saída (Recusou e Não contatar também) e devolve para o degrau onde ele parou. A conversa reabre no Chatwoot e a Mari volta a responder. Use quando o cliente voltou a querer ou a saída foi marcada por engano. Só não reabre quem escreveu SAIR ou PARAR e não falou mais.',
    lead_registrar: 'Registrar no lead: grava no lead (ainda sem venda) o que o operador acabou de ler no portal. Viável faz o lead passar da Viabilidade. O crédito fica guardado para quando a venda for aberta; o degrau Qualificado só vem com a venda. Sem registrar, a leitura some ao fechar a ficha. Sem viabilidade não se grava aqui: use Saída › Fachada não atendida.',
    ficha_auditar: 'Auditar: o Claude lê esta conversa (até 7 dias) e aponta o que a Mari errou e como corrigir. Use quando a conversa andou mal e você quer saber por quê.',
    pend_hist: 'Histórico de pendências: as esperas que esta venda já teve, com o motivo, quanto durou e como terminou. Mostra se a venda vive parada pelo mesmo motivo.',
    contato_autorizou: 'Marque quando foi o cliente que pediu ou autorizou este contato. Fica escrito no histórico — é a prova se alguém reclamar de insistência.',
    ficha_selo_conv: 'Selo da conversa: como ela está no Chatwoot (aberta ou resolvida), com quem está e se a janela de 24 h do WhatsApp ainda está aberta. Janela fechada: só template.',
    ficha_fora: 'Alguém agiu direto no Chatwoot e o NIOGEN ficou diferente. O que fazer: acerte por aqui (Saída ou Reabrir) — o atendimento é só pelo NIOGEN.',
    hist_briefing: 'Briefing do handoff: o resumo que a Mari escreveu quando passou a conversa para o time — o que o cliente quer e o que falta.',
    hist_erros: 'Erros da Mari: falhas técnicas do robô nesta conversa (uma mensagem que não saiu, um nó que quebrou). Se o cliente ficou sem resposta por causa disso, responda à mão.',
    ficha_chave: 'A ficha única (tela cheia, igual em todas as telas, com as três trilhas) é o padrão para todos. Esta chave traz a gaveta antiga de volta só neste navegador. Use só se algo faltar na ficha única — e avise o responsável, para a ação voltar.',
    // 13/11 — tela Operações (etapa 4c): o que é cada bloco e número, e o que fazer
    ops_tela: 'Operações: tudo que já passou pelo crédito e ainda não fechou 30 dias de instalado. O que fazer: comece pelos cartões vermelhos, depois os amarelos. Cada cartão diz quem é, onde está, quanto vale de comissão e o que fazer. Clique para abrir a ficha.',
    ops_hoje_num: 'Instalam hoje: visitas marcadas para hoje e a comissão prevista delas. O que fazer: confira no bloco Hoje se todos confirmaram; quem não confirmou, ligue antes do turno.',
    ops_risco: 'Em risco: comissão prevista das vendas ainda não instaladas que podem cair — pediu para remarcar, pendência aberta, data que passou sem baixa, sem data há mais de 4 h, biometria parada há 72 h ou visita de hoje sem confirmação. O que fazer: abra os cartões vermelhos e amarelos e resolva o que cada um pede.',
    ops_meta: 'Instaladas no mês contra a meta: a mesma conta do Painel (data da instalação, dias úteis sem domingo e feriado). O que fazer: se o ritmo por dia está acima do que vem instalando, falta agendar mais — veja Sem data e Biometria.',
    ops_prazo: 'Da OS à instalação: média de dias entre abrir a OS e a instalação, nas vendas já instaladas. O que fazer: se subir, ofereça ao cliente a primeira data livre na hora de agendar.',
    ops_primeira: 'Instalou na 1ª visita: das instaladas com a OS lida na Nio, quantas saíram sem a Nio trocar a data do agendamento. Quem lê é o Operador de OS (Consulta OS do portal) e o OSAB. Número baixo: ver no bloco Pendências por que as visitas estão sendo remarcadas. Sem número: ainda não há instalada com OS lida.',
    ops_hoje: 'Hoje: instalações marcadas para hoje, por turno. O que fazer: quem não confirmou, ligue antes do turno; quem pediu para remarcar, reagende agora; com pendência, resolva antes da visita. O selo “Nio:” mostra o estado da OS lido no portal pelo Operador de OS (a Nio não mostra o técnico a caminho); vermelho é exceção: faça o que o cartão diz. Depois da visita não precisa marcar nada: vira Instalada quando o Operador de OS ler “Concluído” ou o OSAB confirmar.',
    ops_amanha: 'Amanhã: instalações de amanhã, pela resposta ao lembrete da véspera. O que fazer: reagende quem pediu para remarcar; ligue para quem não respondeu depois do lembrete; quem confirmou, nada a fazer.',
    ops_remarcar: 'Pediu para remarcar: o cliente respondeu "Preciso remarcar" ao lembrete. O que fazer: combine outra data agora e reagende no portal, antes de a Nio mandar o técnico à toa.',
    ops_nao_respondeu: 'Não respondeu: o lembrete da véspera ainda não saiu ou o cliente não respondeu. O que fazer: se o lembrete já saiu, ligue ou mande mensagem para confirmar a visita.',
    ops_confirmou: 'Confirmou: o cliente respondeu "Tudo certo" ou "Confirmo". O que fazer: nada.',
    ops_semdata: 'Sem data: biometria validada esperando abrir a OS, ou OS aberta sem data de instalação. O contrato com a Nio dá 4 horas para agendar; o relógio conta da biometria validada e fica vermelho quando estoura. O que fazer: abra a OS no portal e agende com o cliente — comece pelo relógio mais alto.',
    ops_pend: 'Pendências: vendas travadas, separadas por quem destrava. O que fazer: no que depende do nosso time, resolva hoje; no que depende da Nio, do Rogério ou do cliente, cobre na data de revisão (o cartão fica vermelho no dia).',
    ops_pend_nio: 'A Nio destrava: pendência que veio no OSAB ou que depende da Nio. O que fazer: trate com a Nio e reagende; se não tiver solução, registre a Saída "Nio não instalou" pela ficha.',
    ops_pend_rogerio: 'O Rogério destrava: depende de resposta dele. O que fazer: cobre na data de revisão.',
    ops_pend_cliente: 'O cliente destrava: falta algo do cliente (documento, presença, decisão). O que fazer: fale com ele na data de revisão.',
    ops_pend_time: 'Nosso time destrava: depende de nós. O que fazer: resolva hoje e encerre a pendência na ficha.',
    ops_pend_data: 'A data passou sem baixa: a instalação estava marcada, o dia passou e a Nio não confirmou no OSAB. O que fazer: confira no portal — se instalou, importe o OSAB; se não instalou, reagende com o cliente.',
    ops_bio: 'Biometria: pedido feito no portal, esperando o cliente fazer a biometria pelo link que a Nio manda. Com 24 h o cartão fica amarelo (avise o cliente); com 72 h fica vermelho (ligue). Sem biometria não há instalação nem comissão.',
    ops_rec: 'Recém-instaladas: instaladas nos últimos 30 dias. Mostra a 1ª fatura (quando o extrato da Nio for importado) e a janela de estorno: cancelar e reativar em até 30 dias estorna 100 % da comissão. O que fazer: entregue os documentos no prazo e, se a 1ª fatura atrasar, ligue para o cliente. Documentos: na venda remota não há documento a entregar (o aceite é a biometria da Nio), então o prazo de 15 dias está desligado.',
    // pendência com terceiro (0064)
    pendencia:'Em espera: a venda depende de um terceiro (Nio, Rogério, cliente) e fica na etapa com o motivo e a data de revisão. Sai de "Precisam de ação" até a data; na data volta em vermelho para todos. A cadência da Mari fica pausada. Só admin/backoffice abre e encerra.',
  };
  const opcoes = (mapa, atual, vazio = '—') => `<option value="">${vazio}</option>${Object.entries(mapa).map(([k, t]) => `<option value="${k}" ${atual === k ? 'selected' : ''}>${t}</option>`).join('')}`;
  const PERFIS = { admin: 'Admin', vendedor: 'Vendedor', backoffice: 'Backoffice', agencia: 'Agência' };

  const MOTIVOS_SAIDA = [
    'Sem cobertura', 'Já é cliente Nio', 'Concorrente', 'Preço', 'Sem contato (cadência esgotada)',
    'Desistiu', 'Reprovado na biometria', 'Crédito negado', 'Fora da área', 'Interesse futuro (com data)',
  ];

  // 0147: etapa e destino únicos de cada conversa (nomes em config_funil, lidos uma vez por página).
  let funilCache = null;
  async function funilNomes() {
    if (funilCache) return funilCache;
    const { data } = await sb.from('config_funil').select('tipo, codigo, nome, ordem, saida');
    funilCache = { etapa: {}, destino: {}, saidas: [] };
    (data || []).sort((x, y) => x.ordem - y.ordem).forEach((r) => {
      funilCache[r.tipo][r.codigo] = r.nome;
      if (r.tipo === 'destino' && r.saida && r.codigo !== 'instalada') funilCache.saidas.push([r.codigo, r.nome]);
    });
    return funilCache;
  }
  const FUNIL_ALERTA = {
    resolvida_fora_niogen: 'Resolvida no Chatwoot sem destino: registre o destino aqui no NIOGEN',
    mensagem_fora_niogen: 'Respondida direto no Chatwoot: responda pelo NIOGEN',
    atribuida_fora_niogen: 'Atribuída direto no Chatwoot: a Mari calou — assuma pelo NIOGEN ou devolva para a Mari',   // 0153
    adiada_fora_niogen: 'Adiada direto no Chatwoot: use ⏸ Aguardar no NIOGEN, com data de volta',
  };

  // ---------- formatação ----------
  const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  // 07/12 (varredura): coluna date (AAAA-MM-DD) virava meia-noite UTC = 21h do dia anterior em São Paulo, e fmtData mostrava
  // um dia antes em 7 pontos (volta, revisar, em espera até, "Por dia" da Live 2.0). Data pura → meio-dia de São Paulo.
  const dt = (v) => (v ? (/^\d{4}-\d{2}-\d{2}$/.test(String(v)) ? new Date(`${v}T12:00:00-03:00`) : new Date(v)) : null);
  const parts = (d, opts) => new Intl.DateTimeFormat('pt-BR', { timeZone: TZ, ...opts }).format(d);
  const fmtData = (v) => (v ? parts(dt(v), { day: '2-digit', month: '2-digit' }) : '—');
  const fmtDataAno = (v) => (v ? parts(dt(v), { day: '2-digit', month: '2-digit', year: 'numeric' }) : '—');
  const fmtHora = (v) => (v ? parts(dt(v), { hour: '2-digit', minute: '2-digit' }) : '—');
  const fmtDataHora = (v) => (v ? `${fmtData(v)} ${fmtHora(v)}` : '—');
  const fmtDiaSemana = (v) => (v ? parts(dt(v), { weekday: 'short' }).replace('.', '') : '');
  const fmtMoeda = (v) => (v == null ? '—'
    : 'R$ ' + Number(v).toLocaleString('pt-BR', { minimumFractionDigits: Number(v) % 1 ? 2 : 0, maximumFractionDigits: 2 }));
  // Coluna date do banco (AAAA-MM-DD) → DD/MM/AAAA, sem passar por Date (evita virar o dia anterior no fuso).
  const fmtDiaISO = (v) => (v ? String(v).slice(0, 10).split('-').reverse().join('/') : '—');
  const fmtNum = (v) => (v == null ? '—' : Number(v).toLocaleString('pt-BR', { maximumFractionDigits: 0 }));
  const fmtHoras = (h) => {
    if (h == null) return '—';
    const t = Math.max(0, Math.round(Number(h) * 60));
    return `${Math.floor(t / 60)}h${String(t % 60).padStart(2, '0')}`;
  };
  // Data (AAAA-MM-DD) no fuso de São Paulo.
  const diaSP = (v) => parts(v ? dt(v) : new Date(), { year: 'numeric', month: '2-digit', day: '2-digit' }).split('/').reverse().join('-');
  const diasEntre = (a, b) => Math.floor((dt(b) - dt(a)) / 86400000);
  // Janela de instalação: o horário gravado indica o período (antes do meio-dia = manhã).
  const janela = (v) => (v ? (Number(parts(dt(v), { hour: '2-digit', hour12: false })) < 12 ? '8–12h' : '13–17h') : '');
  // 16/11 (conversa 119, nome "♞🇩̳̿͟͞🇦̳̿͟͞🇳̳̿͟͞ ♜" virou quadradinhos no Live e o Ricardo não achou o cliente): nome do WhatsApp
  // com letra "enfeitada" vira letra comum — letras de bandeira (🇩🇦🇳 → DAN), negrito/itálico/círculo matemáticos (NFKC),
  // traços e sublinhados empilhados (marcas que sobram depois do NFC; acento de nome de verdade já vem junto da letra) e
  // símbolos/emoji. Sem letra nenhuma no fim → o telefone. Só a exibição muda; o banco guarda o nome como veio.
  const fmtFone = (t) => {
    const d = String(t || '').replace(/\D/g, '').replace(/^55(?=\d{10,11}$)/, '');
    if (d.length === 11) return `(${d.slice(0, 2)}) ${d.slice(2, 7)}-${d.slice(7)}`;
    if (d.length === 10) return `(${d.slice(0, 2)}) ${d.slice(2, 6)}-${d.slice(6)}`;
    return d;
  };
  function nomeLegivel(nome, telefone) {
    const orig = String(nome || '').trim();
    let s = orig.replace(/[\u{1F1E6}-\u{1F1FF}]/gu, (ch) => String.fromCharCode(65 + ch.codePointAt(0) - 0x1F1E6));
    try { s = s.normalize('NFKC').normalize('NFC'); } catch (e) { /* navegador antigo: segue */ }
    s = s.replace(/\p{M}/gu, '').replace(/[^\p{L}\p{N}\s.'’-]/gu, ' ').replace(/\s+/g, ' ').trim();
    if (!/\p{L}/u.test(s)) return fmtFone(telefone) || orig || '—';
    return s;
  }
  const primeiroNome = (nome) => {
    const p = String(nome || '').trim().split(/\s+/);
    return p.length > 1 ? `${p[0]} ${p[p.length - 1][0]}.` : p[0] || '—';
  };

  // ---------- validação ----------
  function cpfValido(cpf) {
    const s = cpf.replace(/\D/g, '');
    if (s.length !== 11 || /^(\d)\1+$/.test(s)) return false;
    let d = 0;
    for (let i = 0; i < 9; i++) d += Number(s[i]) * (10 - i);
    d = (d * 10) % 11 % 10;
    if (d !== Number(s[9])) return false;
    d = 0;
    for (let i = 0; i < 10; i++) d += Number(s[i]) * (11 - i);
    d = (d * 10) % 11 % 10;
    return d === Number(s[10]);
  }
  function cnpjValido(cnpj) {
    const s = cnpj.replace(/\D/g, '');
    if (s.length !== 14 || /^(\d)\1+$/.test(s)) return false;
    const calc = (len) => {
      const pesos = len === 12 ? [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2] : [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
      const soma = pesos.reduce((acc, p, i) => acc + Number(s[i]) * p, 0);
      const r = soma % 11;
      return r < 2 ? 0 : 11 - r;
    };
    return calc(12) === Number(s[12]) && calc(13) === Number(s[13]);
  }
  const documentoValido = (v) => {
    const n = String(v || '').replace(/\D/g, '');
    return n.length === 11 ? cpfValido(n) : n.length === 14 ? cnpjValido(n) : false;
  };
  const soDigitos = (v) => String(v || '').replace(/\D/g, '');

  // ---------- erros e toasts ----------
  function msgErro(e) {
    if (!e) return 'Erro desconhecido';
    const m = e.message || String(e);
    if (/duplicate key.*nio_pedido/i.test(m)) return 'Esse nº de pedido já está em outra venda.';
    if (/parceiros_cpf_unico/i.test(m)) return 'Já existe um parceiro com esse CPF.';
    if (/parceiros_whatsapp_unico/i.test(m)) return 'Já existe um parceiro com esse WhatsApp.';
    if (/row-level security/i.test(m)) return 'Sem permissão para essa venda ou operação.';
    return m;
  }
  function toast(texto, tipo) {
    let box = document.querySelector('.toasts');
    if (!box) {
      box = document.createElement('div');
      box.className = 'toasts';
      box.setAttribute('role', 'status');
      box.setAttribute('aria-live', 'polite');
      document.body.appendChild(box);
    }
    const el = document.createElement('div');
    el.className = 'toast' + (tipo ? ' ' + tipo : '');
    el.textContent = texto;
    box.appendChild(el);
    setTimeout(() => el.remove(), tipo === 'bad' ? 7000 : 4000);
  }

  // ---------- botão "Atualizar" (09/11, pedido do Ricardo): busca dados frescos sem F5 ----------
  // Uso: NG.botaoAtualizar(() => carregar()) depois do login. Entra no começo de .cab-acoes (ou em opts.alvo), gira enquanto
  // busca, não deixa clicar duas vezes e também refaz os contadores do menu (NGSidebar.avisos). Filtros, aba e vista ficam.
  function botaoAtualizar(fn, { alvo } = {}) {
    const box = alvo || document.querySelector('.cab .cab-acoes');
    if (!box) return null;
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'btn btn-atualizar';
    b.title = 'Buscar os dados de novo, sem recarregar a página';
    b.innerHTML = '<span class="ico" aria-hidden="true">↻</span><span class="txt">Atualizar</span>';
    b.addEventListener('click', async () => {
      if (b.classList.contains('girando')) return;
      b.classList.add('girando');
      b.setAttribute('aria-busy', 'true');
      try {
        limparCache();
        await Promise.all([fn(), window.NGSidebar && NGSidebar.avisos ? NGSidebar.avisos() : null]);
        const h = fmtHora(new Date().toISOString());
        b.title = `Atualizado às ${h} — clique para buscar de novo`;
        toast(`Atualizado às ${h}`, 'ok');
      } catch (e) {
        toast(msgErro(e), 'bad');
      } finally {
        b.classList.remove('girando');
        b.removeAttribute('aria-busy');
      }
    });
    box.prepend(b);
    return b;
  }

  // ---------- fluxo único do backoffice (0082): um botão por momento; o banco grava a venda e enfileira o Chatwoot ----------
  // momento: assumir · viabilidade · pedido · biometria · agendar · parar · devolver_mari. vendaId pode ser null quando
  // dados.conversa_id vem (conversa sem venda: assumir/parar/devolver). Devolve o jsonb da RPC ({resumo, aviso, …}) ou null.
  const MOMENTOS = {
    assumir: 'Assumida', viabilidade: 'Viabilidade registrada', pedido: 'Pedido gravado', biometria: 'Biometria',
    os: 'OS aberta (venda)', agendar: 'Instalação agendada', os_agendar: 'OS + agendamento (venda)', reagendar: 'Instalação reagendada', parar: 'Cliente pediu para parar', devolver_mari: 'Devolvida para a Mari',
  };
  async function momento(vendaId, qual, dados = {}) {
    const { data, error } = await sb.rpc('backoffice_momento', { p_venda: vendaId || null, p_momento: qual, p_dados: dados || {} });
    if (error) { toast(msgErro(error), 'bad'); return null; }
    toast(data.aviso ? `${data.resumo} · ${data.aviso}` : data.resumo, data.aviso ? 'bad' : 'ok');
    limparCache();
    if (window.NGSidebar && NGSidebar.avisos) NGSidebar.avisos();
    return data;
  }

  // Fila "Live": desde a 0090 vem inteira da v_jornada (NG.jornada) — a mesma regra do menu, do Funil, do Painel e da Mari.

  // ---------- comissão: prevista / paga · M-10 · downgrade ----------
  // Único lugar dos textos de explicação (Funil, Venda, Painel, Vendas e Tabela usam daqui).
  // Desde 04/11 (decisão do Ricardo no padrão de telas) a comissão aparece só como "prevista" (antes do pagamento) ou
  // "paga" (no extrato). As regras de estorno (Rogério + contrato, 04/11) seguem no banco e na Tabela e política.
  const TEXTOS_COMISSAO = {
    // Contrato, Anexo I 1.2.2.2 (texto do Ricardo, 04/11) · apuração no próprio 10º mês (decisão A3 do Ricardo, 12/11/2026).
    m10: 'Apurado no 10º mês após a ativação, se o cliente chegar a ele ativo, com todas as faturas emitidas até lá pagas '
      + '(nenhuma com mais de 15 dias de atraso) e sem downgrade. Não entra na comissão prevista.',
    m10Nao: (motivo) => `Não elegível ao bônus M-10: ${motivo}.`,
    downgrade: (ate) => `Downgrade até ${ate} desconta só a diferença de comissão.`,
  };
  const textoComissao = (chave, arg) => {
    const t = TEXTOS_COMISSAO[chave];
    return typeof t === 'function' ? t(arg) : t;
  };
  // Rótulo com explicação: title= no desktop; o ⓘ abre o mesmo texto ao tocar (celular).
  function dicaTxt(texto) {
    const t = esc(texto);
    return `<button type="button" class="dica" data-dica="${t}" title="${t}" aria-label="O que é isso?">ⓘ</button>`;
  }
  function dica(chave, arg) { return dicaTxt(textoComissao(chave, arg)); }
  function rotulo(texto, chave, arg) {
    return `<span class="com-rot" title="${esc(textoComissao(chave, arg))}">${esc(texto)}</span>${dica(chave, arg)}`;
  }
  // Aviso de downgrade (venda instalada/ativa, até ativação + 180 d).
  function avisoDowngrade(v) {
    if (!v || !v.downgrade_ate || !['3_instalado', '4_ativo_provisorio', '5_comissao_firme'].includes(v.status)) return '';
    if (new Date(v.downgrade_ate) <= new Date()) return '';
    return textoComissao('downgrade', fmtData(v.downgrade_ate));
  }

  // ---------- DFV Nio (nível 1: consulta manual registrada na venda) ----------
  // Único lugar dos textos do DFV (venda de rua, Venda, Funil e Painel usam daqui).
  const DFV_OPCOES = {
    nao_consultado: 'Não consultado',
    viavel: 'Viável',
    viavel_predio: 'Viável (prédio — unidade confirma no portal)',
    sem_viabilidade: 'Sem viabilidade',
    nao_encontrado: 'Endereço não encontrado',
  };
  const TEXTOS_DFV = {
    regra: 'O portal PAP dá a palavra final (viabilidade oficial no pedido). Nunca dizer ao cliente "cobertura confirmada" com base no DFV.',
    // 06/11 (prompt 27, 0048): quem decide é o PORTAL. O DFV é pista — não libera nem nega a venda.
    trava: 'Para registrar a venda (0 → 1) vale só a viabilidade do portal PAP: Viável (não vence). O DFV é só uma pista — não libera nem nega a venda.',
    como: 'Usuário PARCEIRO · senhas com o responsável · filtre UF, município e CEP',
    opcoes: {
      nao_consultado: 'Ninguém consultou o DFV para este endereço ainda. Consulte antes de abrir o pedido no portal.',
      viavel: 'Casa com viabilidade "Viável" e HP livre ≥ 1: endereço atendido e com porta livre. Segue para o pedido no portal.',
      viavel_predio: 'Prédio atendido com HP livre ≥ 1; a unidade só se confirma no portal. Segue para o pedido e anote o apto.',
      sem_viabilidade: 'A fachada existe, mas a viabilidade não é "Viável" (restrição técnica ou pendência). Não decide a venda: confira no portal (variações de CEP, rua e número) — quem manda é o portal.',
      nao_encontrado: 'A fachada não aparece no DFV (pode ser CEP, rua ou número escrito diferente na base). Não decide a venda: confira no portal — quem manda é o portal.',
    },
    jaTemNio: 'Casa com HCS = 1 e HP livre = 0 indica Nio no endereço: pergunte ao cliente e confira no portal. Só é saída "Já é cliente Nio" se o cliente confirmar (aí, vender seria estorno 100 %).',
    placar: 'Das vendas que entraram no mês, quantas tiveram o DFV consultado e deram viável. Toda qualificada deve ser consultada antes de abrir o pedido no portal.',
    faixa: 'Faixa de aprovação de crédito do bairro (últimos 2 meses). Não se fala disso com o cliente: serve para o Placar e o risco de FPD.',
  };
  const DFV_OK = ['viavel', 'viavel_predio'];
  // Conta Nio no Chatwoot (nunca a da Vero). Vazio = links para o Chatwoot desligados.
  const CHATWOOT_NIO_ACCOUNT = '195428';   // conta "Nio Atendimento" (modo chatwoot desde 04/11)
  const linkChatwoot = (conversa) => (CHATWOOT_NIO_ACCOUNT && conversa
    ? `https://app.chatwoot.com/app/accounts/${CHATWOOT_NIO_ACCOUNT}/conversations/${encodeURIComponent(conversa)}` : null);
  // 02/12 (0467, Ricardo: "coloca o número na conversa e nas listas"): em qual número o cliente fala com a gente — a caixa do
  // Chatwoot de cada conversa (conversa_caixa). Cache por id de conversa do Chatwoot; quem desenha chama carregarCaixas(ids) e,
  // se voltou true (achou algo novo), redesenha. Sem caixa conhecida: nada aparece.
  const NUMERO_CAIXA = { 153431: '1265', 162399: '0150' };
  const caixas = new Map();
  const caixaTentou = new Map();   // sem caixa ainda (conversa nova): tenta de novo depois de 1 min
  async function carregarCaixas(ids) {
    const agora = Date.now();
    const falta = [...new Set((ids || []).filter(Boolean).map(String))].filter((i) => !caixas.has(i) && agora - (caixaTentou.get(i) || 0) > 60000);
    if (!falta.length) return false;
    falta.forEach((i) => caixaTentou.set(i, agora));
    let novo = false;
    const lotes = [];
    for (let i = 0; i < falta.length; i += 200) lotes.push(falta.slice(i, i + 200));
    await Promise.all(lotes.map(async (lote) => {
      const { data, error } = await sb.from('conversa_caixa').select('chatwoot_conversation_id, inbox_id').in('chatwoot_conversation_id', lote);
      if (error) return;
      (data || []).forEach((r) => { caixas.set(String(r.chatwoot_conversation_id), String(r.inbox_id)); novo = true; });
    }));
    return novo;
  }
  // Listas que só têm o id da conversa do NIOGEN (Live): acha o id do Chatwoot de cada uma e depois a caixa.
  const cwDaConversa = new Map();
  async function carregarCaixasConversas(ids) {
    const falta = [...new Set((ids || []).filter(Boolean).map(String))].filter((i) => !cwDaConversa.has(i));
    let novo = false;
    if (falta.length) {
      const lotes = [];
      for (let i = 0; i < falta.length; i += 200) lotes.push(falta.slice(i, i + 200));
      await Promise.all(lotes.map(async (lote) => {
        const { data, error } = await sb.from('mari_conversas').select('id, chatwoot_conversation_id').in('id', lote);
        if (!error) (data || []).forEach((r) => { if (r.chatwoot_conversation_id) cwDaConversa.set(String(r.id), String(r.chatwoot_conversation_id)); });
      }));
    }
    const cws = (ids || []).map((i) => cwDaConversa.get(String(i))).filter(Boolean);
    if (await carregarCaixas(cws)) novo = true;
    return novo || (falta.length > 0 && falta.some((i) => numeroConversa(cwDaConversa.get(i))));
  }
  const chipNumeroConversa = (id) => (id ? chipNumero(cwDaConversa.get(String(id))) : '');
  const numeroConversa = (cw) => (cw ? NUMERO_CAIXA[caixas.get(String(cw))] || '' : '');
  const chipNumero = (cw) => {
    const n = numeroConversa(cw);
    return n ? `<span class="chip num-${n}" title="${n === '0150' ? 'O cliente fala com a gente no 32 2888-0150 (número do disparo da Fila Vero)' : 'O cliente fala com a gente no 31 2888-1265 (número da Mari)'}">📞 ${n}</span>` : '';
  };
  function dfvValido(v) {
    return DFV_OK.includes(v.dfv_viabilidade);   // 0395 (Ricardo, 25/11): o DFV não vence
  }
  // Selo: verde viável · amarelo não consultado / dispensado · vermelho sem viabilidade ou não encontrado.
  function seloDfv(v) {
    if (!v || v.status === 'saida') return '';
    const selo = (txt, cls, texto) => `<span class="chip selo ${cls}" data-dica="${esc(texto)}" title="${esc(texto)}">${esc(txt)}</span>`;
    const quando = v.dfv_consultado_em ? fmtData(v.dfv_consultado_em) : '';
    if (DFV_OK.includes(v.dfv_viabilidade)) {
      return selo(`DFV viável ${quando}${v.dfv_origem === 'auto' ? ' · auto' : ''}`, 'ok', `${TEXTOS_DFV.opcoes[v.dfv_viabilidade]} ${TEXTOS_DFV.regra}`);
    }
    if (v.dfv_resultado === 'endereco_ocupado') return selo('DFV: endereço já tem Nio', 'bad', DFV_RESULTADO.endereco_ocupado);
    if (v.dfv_viabilidade === 'sem_viabilidade' || v.dfv_viabilidade === 'nao_encontrado') {
      return selo(`DFV: ${v.dfv_viabilidade === 'sem_viabilidade' ? 'sem viabilidade' : 'não encontrado'}`, 'bad', TEXTOS_DFV.opcoes[v.dfv_viabilidade]);
    }
    if (v.dfv_dispensado) return selo('DFV dispensado (admin)', 'warn', `Admin dispensou a consulta: ${v.dfv_dispensa_motivo || '—'}`);
    return selo('DFV não consultado', 'warn', `${TEXTOS_DFV.opcoes.nao_consultado} ${TEXTOS_DFV.trava}`);
  }
  // 11/11: link qualquer de config_links por chave (só logado lê; o repo é público). Ex.: 'nio_cadastro_unidade' (Forms da Nio).
  const linksCache = {};
  async function linkConfig(chave) {
    if (!(chave in linksCache)) {
      const { data } = await sb.from('config_links').select('url').eq('chave', chave).maybeSingle();
      linksCache[chave] = (data && data.url) || null;
    }
    return linksCache[chave];
  }
  // Link e acesso do DFV vêm do banco (config_links, só para logado) — nunca do repo, que é público.
  let dfvCache;
  async function dadosDfv() {
    if (dfvCache === undefined) {
      const { data } = await sb.from('config_links').select('url, acesso').eq('chave', 'dfv_sudeste').maybeSingle();
      dfvCache = { url: (data && data.url) || null, acesso: (data && data.acesso) || null };
    }
    return dfvCache;
  }
  // ---------- DFV nível 3: consulta automática na base nio_hp (dfv_consultar) ----------
  // Resposta crua da função → valor do seletor (a mesma tabela do trigger vendas_antes_cobertura).
  const DFV_MAPA = {
    viavel: 'viavel', viavel_predio: 'viavel_predio', endereco_ocupado: 'sem_viabilidade',
    sem_porta_livre: 'sem_viabilidade', nao_encontrado: 'nao_encontrado',
  };
  const DFV_RESULTADO = {
    viavel: 'Viável na base DFV: fachada com porta livre.',
    viavel_predio: 'Prédio na base DFV: escolha a unidade (complemento) para conferir a porta.',
    endereco_ocupado: 'DFV indica Nio no endereço (casa com HC = 1): pergunte ao cliente e confira no portal. Só encerra como "Já é cliente Nio" se o cliente confirmar.',
    sem_porta_livre: 'Na base DFV, mas sem porta livre (HP livre = 0): confira no portal — quem manda é o portal.',
    nao_encontrado: 'Fora da base DFV: sem viabilidade hoje (a Nio só exporta endereços viáveis). Confira CEP e número.',
    precisa_numero: 'CEP na base DFV: informe o número da fachada para consultar.',
  };
  // Rótulo curto e cor (classe do chip) de cada resposta — tela Cobertura e selos.
  const DFV_ROTULO = {
    viavel: ['Viável', 'ok'], viavel_predio: ['Viável (prédio)', 'ok'], endereco_ocupado: ['Endereço já tem Nio', 'bad'],
    sem_porta_livre: ['Sem porta livre', 'bad'], nao_encontrado: ['Não encontrado', 'bad'], precisa_numero: ['Precisa do número', 'warn'],
  };
  // Faixa de crédito da Nio → código do seletor (igual a dfv_faixa_codigo no banco).
  const faixaCodigo = (t) => (!t ? null : /^maior/i.test(t) ? '>70' : /^entre/i.test(t) ? '50-70' : /^menor/i.test(t) ? '<50' : 'nao_informado');
  const baseDe = (particao) => (particao ? fmtDiaISO(particao).slice(0, 5) : '');
  async function dfvConsultar(cep, numero, complemento) {
    const { data, error } = await sb.rpc('dfv_consultar', { p_cep: cep || '', p_numero: numero || '', p_complemento: complemento || null });
    if (error) throw error;
    return (data || [])[0] || null;
  }
  // Cobertura ao vivo (11/11): edge function dfv-consulta → operador DFV na VPS (painel DFV Sudeste da Nio, todas as
  // cidades). Se o operador não responder, a própria função cai na dfv_consultar e devolve { fonte: 'base_congelada', rpc }.
  // Consulta-só: nada é gravado. A venda (ligarDfvAuto) segue na dfv_consultar até a próxima rodada.
  async function dfvAoVivo(e) {
    const { data, error } = await sb.functions.invoke('dfv-consulta', { body: e });
    if (error) {
      let m = error.message;
      try { const c = await error.context.json(); if (c && c.error) m = c.error; } catch (_) { /* corpo não-JSON */ }
      throw new Error(m);
    }
    return data;
  }

  // ---------- 20/11 (L-219, Cintia): a mesma decisão portal × DFV e o mesmo Forms da Nio na Cobertura e na Ficha ----------
  // "Não podemos perder venda num endereço desses. Na dúvida, precisa indicar ao usuário que investigue." (Ricardo)
  // O que o DFV diz para o resgate: 'viavel' (esta fachada na base) · 'elegivel' (há viáveis no CEP) · 'sem' · null (sem resposta)
  function dfvVeredito(r) {
    if (!r) return null;
    if (r.fonte === 'base_congelada') {
      const x = r.rpc || {};
      return ['viavel', 'viavel_predio'].includes(x.resultado) ? 'viavel' : x.resultado === 'nao_encontrado' ? 'sem' : 'elegivel';
    }
    if (r.match === 'exato') return 'viavel';
    return r.total_fachadas_no_cep ? 'elegivel' : 'sem';
  }
  // Forms "Tratamento nacional de endereço - NIO" (11/11, Ricardo): o mesmo para liberação (200 m), fachada e unidade.
  // Ficam para a pessoa: a coordenada (Maps) e a foto da fachada. Valores das listas = texto exato do Forms.
  const FORMS_NIO = {   // TODO regra 15: mover para config no Supabase (parceiro_id) quando houver 2º parceiro
    executivo: 'ROGERIO PEREIRA PACHECO', canal: 'PAP', empresa: 'DHARMA', sap: '1069521',   // SAP = código do PDV
    e: { sap: 98401140, executivo: 1446139771, canal: 1657894342, email: 1046842637, empresa: 1496414418, uf: 81810683, cep: 1307779506,
      cidade: 1889792069, tipoLog: 559365206, logradouro: 1115141868, bairro: 2063972096, numero: 1765507466, complemento: 1597331614,
      vizinhos: 386386775, obs: 1647236246,
      coordenada: 2105371171 },   // 27/11: campo "Digite a coordenada do endereço" (lido do Forms na sessão do Ricardo); a foto (upload) não aceita link
  };
  const UF_NOME = { AC: 'Acre', AL: 'Alagoas', AP: 'Amapá', AM: 'Amazonas', BA: 'Bahia', CE: 'Ceará', DF: 'Distrito Federal', ES: 'Espírito Santos',
    GO: 'Goiás', MA: 'Maranhão', MT: 'Mato Grosso', MS: 'Mato Grosso do Sul', MG: 'Minas Gerais', PA: 'Pará', PB: 'Paraíba', PR: 'Paraná',
    PE: 'Pernambuco', PI: 'Piauí', RJ: 'Rio de Janeiro', RN: 'Rio Grande do Norte', RS: 'Rio Grande do Sul', RO: 'Rondônia', RR: 'Roraima',
    SC: 'Santa Catarina', SP: 'São Paulo', SE: 'Sergipe', TO: 'Tocantins' };
  const TIPO_LOG = [[/^(r|rua)\.?$/i, 'Rua'], [/^(av|avenida)\.?$/i, 'Avenida'], [/^(al|alameda)\.?$/i, 'Alameda'], [/^beco$/i, 'Beco'],
    [/^(tv|trav|travessa)\.?$/i, 'Travessa'], [/^(rod|rodovia)\.?$/i, 'Rodovia'], [/^servid[aã]o$/i, 'Servidão']];
  const tituloEnd = (t) => String(t || '').toLowerCase().replace(/(^|[\s(-])([a-zà-ú])/g, (m, a, b) => a + b.toUpperCase()).replace(/ (De|Da|Do|Das|Dos|E)(?= )/g, (m) => m.toLowerCase());
  const compDfv = (f) => [f.complemento, f.complemento2, f.complemento3].filter(Boolean).join(' · ');
  const cepHifen = (c) => { const n = soDigitos(c); return n.length === 8 ? `${n.slice(0, 5)}-${n.slice(5)}` : n; };   // o Forms quer 00000-000
  // motivo: 'liberacao' (200 m) · 'fachada' (a própria fachada viável no DFV, portal diz não) · 'cadastro' (unidade fora da lista)
  // o: { end: {cep, numero, complemento}, portal: s do operador (endereco.resolvido, consultado_em, opcoes), dfv: resposta do dfv-consulta, email }
  // 02/12 (Ricardo: "o botão Ver resposta da Nio já podia abrir com a url montada… CEP e número da fachada já montados"):
  // a página de acompanhamento da Nio (config_links.nio_acompanhar_liberacao) abre já na consulta do CEP e do número.
  // A mesma montagem roda no banco (_url_resposta_form, 0465) para o botão da Live 2.0.
  function urlRespostaNio(base, cep, numero) {
    if (!base) return null;
    const c = soDigitos(cep);
    if (c.length !== 8) return base;
    const n = String(numero || '').replace(/[^0-9A-Za-z]/g, '');
    return `${base}${base.includes('?') ? '&' : '?'}fonte=nacional&cep=${cepHifen(c)}${n ? `&numero_fachada=${encodeURIComponent(n)}` : ''}`;
  }
  // 02/12 (Ricardo: "a cidade precisa ter cada palavra iniciada com maiúscula, exemplo: Juiz De Fora e sem qualquer acento")
  const cidadeForms = (t) => String(t || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/\s+/g, ' ').trim()
    .replace(/(^|[\s'-])([a-z])/g, (m, a, b) => a + b.toUpperCase());
  function formsNioUrl(base, motivo, o) {
    if (!base) return null;
    const e = o.end || {};
    const s = o.portal || {};
    const r = (o.dfv && o.dfv.fonte !== 'base_congelada') ? o.dfv : {};
    // "Rua Almirante Barroso, 170 - Paineiras, Juiz De Fora - MG" (portal) → rua, bairro, cidade, UF; senão, o DFV
    const m = String((s.endereco && s.endereco.resolvido) || '').match(/^(.+?),\s*[^,]*?-\s*(.+?),\s*(.+?)\s*-\s*([A-Z]{2})\s*$/);
    // 02/12 (Ricardo: "o formulário tem vindo sem o nome da cidade e bairro"): sem portal nem DFV, vale o endereço do cliente
    // (ViaCEP da conversa ou a venda: o.end.rua/bairro/cidade/uf)
    let rua = (m && m[1]) || tituloEnd(r.logradouro || (r.fachada || {}).logradouro || e.rua);
    const bairro = cidadeForms((m && m[2]) || r.bairro || e.bairro); // 02/12: bairro no mesmo padrão da cidade (Ricardo)
    const cidade = cidadeForms((m && m[3]) || (r.entrada || {}).municipio || e.cidade);
    const uf = (m && m[4]) || String((r.entrada || {}).uf || e.uf || '').toUpperCase();
    let tipo = '';
    const pal = String(rua || '').split(/\s+/);
    const achado = TIPO_LOG.find(([re]) => re.test(pal[0] || ''));
    if (achado) { tipo = achado[1]; rua = pal.slice(1).join(' '); } else if (rua) tipo = 'Outros';
    const alvo = parseInt(String(e.numero || '').replace(/\D/g, ''), 10);
    const viz = (r.fachadas_no_cep || []).map((x) => ({ n: String(x.numero || ''), c: compDfv(x), d: Math.abs((parseInt(String(x.numero).replace(/\D/g, ''), 10) || 1e9) - (alvo || 0)) }))
      .filter((x) => x.n && x.n !== String(e.numero)).sort((a, b) => a.d - b.d).slice(0, 6);
    const quando = s.consultado_em ? fmtHora(s.consultado_em) : '';
    const fach = r.fachada || null;
    const obs = motivo === 'cadastro'
      ? `Pedido de cadastro da unidade "${e.complemento || '—'}". Portal PAP (viabilidade${quando ? `, ${quando}` : ''}): a unidade não está na lista do endereço${s.opcoes && s.opcoes.lista ? ` (${s.opcoes.lista.length} unidades cadastradas)` : ''}. Enviado pelo NIOGEN (Dharma Telecom).`
      : motivo === 'mancha'   // 0492 (P169): portal sem viabilidade, DFV sem nada a 200 m, endereço dentro de uma célula livre
        ? `Pedido de liberação: endereço dentro da mancha da Nio${manchaCelula(o.mancha) ? ` (célula ${manchaCelula(o.mancha)})` : ''}. Portal PAP (viabilidade${quando ? `, ${quando}` : ''}): sem viabilidade neste número. DFV (painel Sudeste): nenhuma fachada viável a 200 m. Mancha (Performance Canais): ${(o.mancha || {}).situacao === 'conferir_no_mapa' ? `a ${fmtNum(Math.round((o.mancha || {}).livre_perto_m || 0))} m da borda de célula que vende` : 'célula sem restrição de vendas'}${(o.mancha || {}).celula && o.mancha.celula.ocupacao != null ? `, ocupação ${Math.round(Number(o.mancha.celula.ocupacao) * 100)}%` : ''}. Enviado pelo NIOGEN (Dharma Telecom).`
      : motivo === 'fachada'
        ? `Pedido de liberação/cadastro da fachada. Portal PAP (viabilidade${quando ? `, ${quando}` : ''}): sem viabilidade neste número. DFV (painel Sudeste): esta fachada consta como viável${fach ? ` (${fach.logradouro || ''}, ${fach.numero || e.numero || ''}${fach.celula ? ` · célula ${fach.celula}` : ''})` : ''}. Enviado pelo NIOGEN (Dharma Telecom).`
        : `Pedido de liberação pela regra dos 200 m. Portal PAP (viabilidade${quando ? `, ${quando}` : ''}): sem viabilidade neste número. DFV (painel Sudeste): ${viz.length ? `fachada viável mais próxima no CEP: nº ${viz[0].n}` : 'fachadas viáveis no CEP'}. Enviado pelo NIOGEN (Dharma Telecom).`;
    const v = {
      coordenada: FORMS_NIO.e.coordenada ? coordLer(e) : '',
      sap: FORMS_NIO.sap, executivo: FORMS_NIO.executivo, canal: FORMS_NIO.canal, email: o.email || '', empresa: FORMS_NIO.empresa,
      uf: UF_NOME[uf] || '', cep: cepHifen(e.cep), cidade, tipoLog: tipo, logradouro: rua, bairro, numero: e.numero || '0', complemento: e.complemento || '',
      vizinhos: viz.length ? `Viáveis no DFV (mesmo CEP): ${viz.map((x) => `nº ${x.n}${x.c ? ` ${x.c}` : ''}`).join(', ')}` : '',
      obs,
    };
    const u = new URL(base);
    u.searchParams.set('usp', 'pp_url');
    Object.entries(v).forEach(([k, val]) => { if (val && FORMS_NIO.e[k]) u.searchParams.set(`entry.${FORMS_NIO.e[k]}`, val); });
    return u.toString();
  }

  // ---- Coordenada da fachada do cliente (27/11, Ricardo, caso L-449: "o link aproximado serve para referência, porque eu já clico
  // nele e tento localizar a fachada exata") — o Forms da Nio pede "-21.766439758166563, -43.38820185767233". O DFV só tem a
  // coordenada das fachadas VIÁVEIS (a do cliente não está na lista): a tela dá o link do endereço no Maps, a viável mais perto como
  // referência e um campo para colar a coordenada achada, que vai no link do formulário. Fica só neste navegador (por CEP + número);
  // nada é gravado no banco. Com a coordenada colada, a distância real até a viável mais próxima (regra dos 200 m) aparece na hora.
  const COORD_RE = /(-?\d{1,2}\.\d{4,})\s*,?\s*(-?\d{1,3}\.\d{4,})/;   // também acha o "@-21.76,-43.38" de um link do Maps
  function coordNormalizar(txt) {
    const m = String(txt || '').match(COORD_RE);
    if (!m || Math.abs(Number(m[1])) > 90 || Math.abs(Number(m[2])) > 180) return '';
    return `${m[1]}, ${m[2]}`;
  }
  const coordChave = (e) => `ng-coord:${soDigitos((e || {}).cep)}|${String((e || {}).numero || '').trim().toUpperCase()}`;
  function coordLer(e) { try { return coordNormalizar(localStorage.getItem(coordChave(e))); } catch (_) { return ''; } }
  function coordGuardar(chave, txt) { try { if (txt) localStorage.setItem(chave, txt); else localStorage.removeItem(chave); } catch (_) { /* aba privada: vale só na tela */ } }
  const coordNum = (x) => { const n = x == null || x === '' ? NaN : Number(String(x).replace(',', '.')); return Number.isFinite(n) && n !== 0 ? n : null; };
  const mapsBusca = (q) => `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(q)}`;
  function metrosEntre(a, b, c, d2) {   // haversine
    const rad = (g) => g * Math.PI / 180;
    const h = Math.sin(rad(c - a) / 2) ** 2 + Math.cos(rad(a)) * Math.cos(rad(c)) * Math.sin(rad(d2 - b) / 2) ** 2;
    return 2 * 6371000 * Math.asin(Math.sqrt(h));
  }
  const coordFach = new Map();   // chave → fachadas viáveis do CEP com lat/long (para a distância)
  function coordDistancia(chave, coord) {
    const m = String(coord || '').match(COORD_RE);
    const lista = coordFach.get(chave) || [];
    if (!m || !lista.length) return null;
    let melhor = null;
    lista.forEach((f) => { const d = metrosEntre(Number(m[1]), Number(m[2]), f.lat, f.lon); if (!melhor || d < melhor.d) melhor = { d, f }; });
    return melhor;
  }
  function coordStatus(chave, bruto, coord) {
    if (!String(bruto || '').trim()) return ['', ''];   // 05/12 noite: a instrução foi para o ⓘ do título
    if (!coord) return ['Formato esperado: -21.766439758166563, -43.38820185767233', 'bad'];
    const p = coordDistancia(chave, coord);
    const dist = p ? ` · ${fmtNum(Math.round(p.d))} m da viável mais próxima (nº ${p.f.numero})${p.d <= 200 ? ' — dentro dos 200 m' : ' — fora dos 200 m'}` : '';
    return [`${FORMS_NIO.e.coordenada ? '✓ Vai preenchida no formulário' : '✓ Guardada — cole no campo da coordenada do formulário'}${dist}`, p && p.d > 200 ? 'warn' : 'ok'];
  }
  // o: { end: {cep, numero, complemento}, portal: s do operador, dfv: resposta do dfv-consulta } → HTML do bloco (o mesmo nas duas telas)
  function coordBloco(o) {
    const e = o.end || {};
    if (soDigitos(e.cep).length !== 8) return '';
    const s = o.portal || {};
    const r = (o.dfv && o.dfv.fonte !== 'base_congelada') ? o.dfv : {};
    const chave = coordChave(e);
    const m = String((s.endereco && s.endereco.resolvido) || '').match(/^(.+?),\s*[^,]*?-\s*(.+?),\s*(.+?)\s*-\s*([A-Z]{2})\s*$/);
    const rua = m ? m[1] : tituloEnd(r.logradouro || (r.fachada || {}).logradouro);
    const bairro = m ? m[2] : tituloEnd(r.bairro);
    const cidade = m ? tituloEnd(m[3]) : tituloEnd((r.entrada || {}).municipio);
    const uf = m ? m[4] : String((r.entrada || {}).uf || '').toUpperCase();
    const onde = [[rua, e.numero].filter(Boolean).join(', '), bairro, [cidade, uf].filter(Boolean).join(' - '), cepHifen(e.cep)].filter(Boolean).join(', ');
    // viáveis do CEP com coordenada, a mais perto pela numeração primeiro (referência para achar a casa do cliente no mapa)
    const alvo = parseInt(String(e.numero || '').replace(/\D/g, ''), 10);
    const viz = (r.fachadas_no_cep || []).map((x) => ({ numero: String(x.numero || ''), lat: coordNum(x.lat), lon: coordNum(x.lon),
      d: Math.abs((parseInt(String(x.numero).replace(/\D/g, ''), 10) || 1e9) - (alvo || 0)) }))
      .filter((x) => x.lat != null && x.lon != null).sort((a, b) => a.d - b.d);
    coordFach.set(chave, viz);
    const ref = cepGeral(e.cep) ? null : (viz.find((x) => x.numero && x.numero !== String(e.numero || '')) || null);   // 06/12: CEP geral = outra rua
    const salva = coordLer(e);
    const [txt, cor] = coordStatus(chave, salva, salva);
    return `<div class="ng-coord" data-ng-coord-bloco="${esc(chave)}">
      <div class="ng-coord-t"><b>Coordenada da casa</b>${dicaTxt('O ponto da mancha veio do CEP (ou de uma casa vizinha no DFV), que é aproximado. Abra o endereço no Maps, ache a casa do cliente, clique nela com o botão direito e copie a coordenada (o 1º item do menu); cole aqui. A regra refaz com o ponto certo e o formulário da Nio vai com ela preenchida (a Nio pede a coordenada e a foto da fachada).')}</div>
      <div class="ng-coord-l"><a class="btn btn-sm" href="${esc(mapsBusca(onde))}" target="_blank" rel="noopener noreferrer" title="${esc(onde)} — ponto aproximado: localize a casa exata do cliente">📍 Abrir o endereço no Maps ↗</a>
        ${ref ? `<a class="ng-coord-ref" href="${esc(mapsBusca(`${ref.lat},${ref.lon}`))}" target="_blank" rel="noopener noreferrer" title="Coordenada desta fachada no DFV: ${esc(`${ref.lat}, ${ref.lon}`)}">viável mais próxima no DFV: nº ${esc(ref.numero)} ↗</a>` : ''}</div>
      <div class="ng-coord-l"><input type="text" class="inp" data-ng-coord value="${esc(salva)}" placeholder="Cole aqui a coordenada copiada do Maps" autocomplete="off" spellcheck="false" aria-label="Coordenada da fachada do cliente">
        <button type="button" class="btn btn-sm" data-ng-coord-copiar title="Copia no formato do formulário">Copiar</button></div>
      <span class="ng-coord-st ${cor}" data-ng-coord-st>${esc(txt)}</span>
    </div>`;
  }
  // Colou/digitou a coordenada: guarda, mostra a distância e acerta o link do formulário que já está na tela (sem redesenhar: o foco fica)
  document.addEventListener('input', (ev) => {
    const inp = ev.target && ev.target.matches && ev.target.matches('[data-ng-coord]') ? ev.target : null;
    if (!inp) return;
    const bloco = inp.closest('[data-ng-coord-bloco]');
    const chave = bloco.dataset.ngCoordBloco;
    const coord = coordNormalizar(inp.value);
    coordGuardar(chave, coord);
    const st = bloco.querySelector('[data-ng-coord-st]');
    const [txt, cor] = coordStatus(chave, inp.value, coord);
    st.textContent = txt;
    st.className = `ng-coord-st ${cor}`;
    // 0492 (P169): a tela que mostra a mancha ouve a coordenada colada (refaz o ponto e grava pela função do banco)
    document.dispatchEvent(new CustomEvent('ng-coord', { detail: { chave, coord } }));
    if (FORMS_NIO.e.coordenada) document.querySelectorAll('a[data-forms-nio]').forEach((a) => {
      try { const u = new URL(a.href); if (coord) u.searchParams.set(`entry.${FORMS_NIO.e.coordenada}`, coord); else u.searchParams.delete(`entry.${FORMS_NIO.e.coordenada}`); a.href = u.toString(); } catch (_) { /* link sem URL */ }
    });
  });
  document.addEventListener('click', async (ev) => {
    const b = ev.target && ev.target.closest ? ev.target.closest('[data-ng-coord-copiar]') : null;
    if (!b) return;
    const inp = b.closest('[data-ng-coord-bloco]').querySelector('[data-ng-coord]');
    const coord = coordNormalizar(inp.value);
    if (!coord) { toast('Cole primeiro a coordenada copiada do Maps.', 'bad'); inp.focus(); return; }
    inp.value = coord;
    try { await navigator.clipboard.writeText(coord); toast('Coordenada copiada.', 'ok'); } catch (_) { inp.select(); toast('Selecionada — Ctrl+C para copiar.', 'ok'); }
  });
  // ---- Mancha da Nio (0492, P169, 04/12) — as células da rede da Nio (CSV do Time de Performance Canais, importado toda madrugada
  // pelo n8n "mancha_nio"). A mancha NÃO é viabilidade: só diz se vale pedir a liberação quando o portal disse não e o DFV não tem
  // nada a 200 m. O ponto do endereço, nesta ordem: coordenada colada pelo atendente (confirmada) → fachada do DFV (confirmada) →
  // a que o robô gravou → o CEP no OpenStreetMap (provável; só o CEP sai daqui). O mini-mapa lê só a célula e as vizinhas (700 m).
  const OCUP_URL = 'https://timercs.github.io/kmz/ocup.html';
  const MANCHA_ST = {
    livre: ['✓ célula livre', 'ok'], conferir_no_mapa: ['na borda: conferir no mapa', 'warn'], semi: ['célula semi bloqueada', 'warn'],
    bloqueada: ['✕ célula bloqueada', 'bad'], fora: ['✕ fora da mancha', 'bad'], sem_carga: ['mancha não carregada aqui', 'mute'],
    sem_ponto: ['sem coordenada', 'mute'] };
  // (06/12) no CEP geral da cidade o rótulo diz por que não há ponto
  function manchaCelula(m) {
    const c = (m && (m.celula || m.proxima)) || null;
    return c ? String(c.nome || c.celula || '').trim() : '';
  }
  function manchaRotulo(m) {   // [rótulo, cor, detalhe]
    if (!m) return ['consultando…', 'mute', ''];
    if (m.cep_geral) return ['CEP geral: cole a coordenada', 'warn', 'o CEP vale para a cidade inteira'];
    const [rot, cls] = MANCHA_ST[m.situacao] || [String(m.situacao || '—'), 'mute'];
    const ocup = m.celula && m.celula.ocupacao != null ? `ocupação ${Math.round(Number(m.celula.ocupacao) * 100)}%` : '';
    const det = m.situacao === 'fora' ? `${fmtNum(Math.round(m.distancia_m || 0))} m da célula mais próxima`
      : m.situacao === 'conferir_no_mapa' ? `${fmtNum(Math.round(m.livre_perto_m || 0))} m da borda de uma célula que vende`
        : [manchaCelula(m), ocup].filter(Boolean).join(' · ');
    return [rot, cls, det];
  }
  // de onde veio o ponto (06/12, L-1151: o rótulo dizia "(CEP)" também quando o ponto era o da vizinha do DFV)
  const manchaOrigem = (m) => (!m || ['sem_ponto', 'sem_carga'].includes(m.situacao) ? ''
    : m.precisao !== 'provavel' ? (m.origem === 'dfv' ? 'ponto da fachada no DFV' : 'ponto confirmado')
      : m.origem === 'rua' ? `ponto provável (vizinha nº ${m.ref || '?'} no DFV)` : 'ponto provável (CEP)');
  const manchaSelo = (m) => (m && m.precisao === 'provavel' && !['sem_ponto', 'sem_carga'].includes(m.situacao)
    ? '<span class="fc-pill warn" title="O pino veio só do CEP: cole a coordenada da casa (Maps) para confirmar">provável · confirme com a coordenada do Maps</span>' : '');
  const geoMem = new Map();
  async function geoCep(cep) {
    const c = soDigitos(cep);
    if (c.length !== 8) return null;
    if (geoMem.has(c)) return geoMem.get(c);
    let g = null;
    try {   // 1ª fonte: AwesomeAPI (CEP brasileiro; 12 de 12 no teste de 04/12, contra 2 de 12 do OSM e da BrasilAPI)
      const w = await (await fetch(`https://cep.awesomeapi.com.br/json/${c}`)).json();
      if (w && w.lat && w.lng) g = { lat: Number(w.lat), lon: Number(w.lng), origem: 'tela' };
    } catch (_) { /* tenta a outra fonte */ }
    if (!g) try {
      const r = await fetch(`https://nominatim.openstreetmap.org/search?${new URLSearchParams({ postalcode: `${c.slice(0, 5)}-${c.slice(5)}`, country: 'Brazil', format: 'json', limit: '1' })}`,
        { headers: { 'Accept-Language': 'pt-BR' } });
      const a = (await r.json())[0];
      if (a && a.lat && a.lon) g = { lat: Number(a.lat), lon: Number(a.lon), origem: 'tela' };
    } catch (_) { /* tenta a outra fonte */ }
    if (!g) {
      try {
        const b = await (await fetch(`https://brasilapi.com.br/api/cep/v2/${c}`)).json();
        const k = b && b.location && b.location.coordinates;
        if (k && k.latitude && k.longitude) g = { lat: Number(k.latitude), lon: Number(k.longitude), origem: 'tela' };
      } catch (_) { /* sem coordenada: a mancha não decide */ }
    }
    geoMem.set(c, g);
    return g;
  }
  // CEP geral da cidade (termina em 000: um CEP para a cidade inteira) — 06/12, caso L-1160
  const cepGeral = (cep) => /^\d{5}000$/.test(soDigitos(cep));
  // o que a regra única precisa além do portal/DFV/mancha: CEP geral e a distância medida (coordenada colada → viável mais perto)
  function regraExtra(e, r) {
    const out = { cepGeral: cepGeral((e || {}).cep), distViavel: null };
    const c = coordLer(e || {}).split(',').map((x) => coordNum(x.trim()));
    if (c.length !== 2 || c[0] == null || c[1] == null || !r || r.fonte === 'base_congelada') return out;
    (r.fachadas_no_cep || []).forEach((x) => { const la = coordNum(x.lat), lo = coordNum(x.lon);
      if (la != null && lo != null) { const d = metrosEntre(c[0], c[1], la, lo); if (out.distViavel == null || d < out.distViavel) out.distViavel = d; } });
    return out;
  }
  // o: { end: {cep, numero, uf}, dfv, gravada: cobertura_detalhe.mancha } → { m, viz, p }
  async function manchaConsultar(o) {
    const e = o.end || {};
    let p = null;
    const colada = coordLer(e).split(',').map((x) => coordNum(x.trim()));
    if (colada.length === 2 && colada[0] != null && colada[1] != null) p = { lat: colada[0], lon: colada[1], origem: 'atendente', precisao: 'confirmada' };
    // 06/12 (L-1160, CEP 79800-000 = Dourados inteira; Ricardo: "Sim, siga"): no CEP geral da cidade nenhum ponto automático
    // vale — a fachada/vizinha do DFV pode ser de outra rua e o ponto do CEP é o centro da cidade. Só a coordenada colada.
    if (!p && cepGeral(e.cep)) return { m: { situacao: 'sem_ponto', cep_geral: true }, viz: [], p: null };
    const f = (o.dfv && o.dfv.fonte !== 'base_congelada' && o.dfv.fachada) || null;
    if (!p && f && coordNum(f.lat) != null && coordNum(f.lon) != null) p = { lat: coordNum(f.lat), lon: coordNum(f.lon), origem: 'dfv', precisao: 'confirmada' };
    // 06/12 (L-1151, Ricardo: "pela ficha deu célula livre e pelo Cobertura deu fora da mancha"): a ficha usava o ponto gravado pela
    // Mari, o da viável mais próxima pela numeração (nº 4000 para a casa 6900, uns 2,9 km pela numeração métrica), e a Cobertura o
    // do CEP. Regra única nas duas telas: a vizinha do DFV só vale como ponto se estiver a até 200 números da casa; senão, o CEP.
    const alvo = parseInt(String(e.numero || '').replace(/\D/g, ''), 10);
    const rDfv = o.dfv && o.dfv.fonte !== 'base_congelada' ? o.dfv : null;
    if (!p && rDfv && Number.isFinite(alvo)) {
      const viz = (rDfv.fachadas_no_cep || []).map((x) => ({ n: String(x.numero || ''), k: parseInt(String(x.numero || '').replace(/\D/g, ''), 10), lat: coordNum(x.lat), lon: coordNum(x.lon) }))
        .filter((x) => Number.isFinite(x.k) && x.lat != null && x.lon != null && Math.abs(x.k - alvo) <= 200).sort((a, b) => Math.abs(a.k - alvo) - Math.abs(b.k - alvo));
      if (viz[0]) p = { lat: viz[0].lat, lon: viz[0].lon, origem: 'rua', precisao: 'provavel', ref: viz[0].n };
    }
    const g = o.gravada;
    if (!p && g && g.lat != null && g.lon != null && g.origem !== 'rua') p = { lat: Number(g.lat), lon: Number(g.lon), origem: g.origem || 'cep', precisao: g.precisao || 'provavel' };
    if (!p) { const x = await geoCep(e.cep); if (x) p = { ...x, precisao: 'provavel' }; }
    if (!p) return { m: { situacao: 'sem_ponto' }, viz: [], p: null };
    const [a, b] = await Promise.all([sb.rpc('mancha_ponto', { p_lat: p.lat, p_lon: p.lon }),
      sb.rpc('mancha_vizinhas', { p_lat: p.lat, p_lon: p.lon, p_raio_m: 700 })]);
    if (a.error) throw a.error;
    return { m: { ...(a.data || {}), origem: p.origem, precisao: p.precisao, lat: p.lat, lon: p.lon, ref: p.ref || null }, viz: (b && b.data) || [], p };
  }
  // mini-mapa em SVG: a célula do ponto e as vizinhas, cor = ocupação (preto = bloqueada), pino no centro, régua de 100 m
  function manchaMapa(r, uf) {
    const p = r && r.p;
    if (!p) return '';
    const W = 400, H = 190;
    const kx = Math.cos(p.lat * Math.PI / 180);
    let half = 350;   // metros do centro à borda (horizontal); cresce até caber a célula do ponto, no máximo 1,5 km
    const cont = (r.viz || []).find((c) => c.contem);
    if (cont) (cont.pontos || []).forEach(([lo, la]) => { half = Math.max(half, Math.abs((lo - p.lon) * 111320 * kx) * 1.3, Math.abs((la - p.lat) * 110574) * 1.3 * W / H); });
    half = Math.min(half, 1500);
    const s = (W / 2) / half;
    const X = (lo) => (W / 2 + (lo - p.lon) * 111320 * kx * s).toFixed(1);
    const Y = (la) => (H / 2 - (la - p.lat) * 110574 * s).toFixed(1);
    const cor = (c) => (c.status === 'bloqueada' ? '#05070A' : c.status === 'semi' ? '#E8A33C'
      : Number(c.ocupacao) >= 0.9 ? '#E07B39' : Number(c.ocupacao) >= 0.7 ? '#D9C24A' : '#3FA66B');
    const polys = (r.viz || []).slice().sort((a, b) => (a.contem ? 1 : 0) - (b.contem ? 1 : 0)).map((c) => `<polygon points="${(c.pontos || []).map(([lo, la]) => `${X(lo)},${Y(la)}`).join(' ')}" fill="${cor(c)}" fill-opacity="${c.status === 'bloqueada' ? 0.9 : c.contem ? 0.6 : 0.32}" stroke="${c.contem ? '#E9EDF3' : c.status === 'bloqueada' ? '#AEB7C2' : '#5B6673'}" stroke-width="${c.contem ? 1.6 : 0.8}"${c.status === 'bloqueada' ? ' stroke-dasharray="4 3"' : ''}><title>${esc(c.nome || '')} · ${esc(c.status)}${c.ocupacao != null ? ` · ocupação ${Math.round(Number(c.ocupacao) * 100)}%` : ''}</title></polygon>`).join('');
    const regua = Math.max(8, Math.round(100 * s));
    const leg = { atendente: 'coordenada colada', dfv: 'fachada do DFV', rua: 'vizinha no DFV', cep: 'CEP (provável)', tela: 'CEP (provável)', resgate: 'CEP (provável)' }[p.origem] || p.origem;
    const u = String(uf || '').toUpperCase();
    return `<div class="ng-mapa"><div class="ng-mapa-t"><b>Mapa da mancha</b><a href="${esc(OCUP_URL)}" target="_blank" rel="noopener noreferrer" data-ng-copiar="${p.lat.toFixed(6)}, ${p.lon.toFixed(6)}" data-ng-uf="${esc(u)}" title="Abre o mapa da Nio e copia a coordenada do ponto: lá, escolha a UF e cole na busca (o mapa da Nio não aceita a posição no link). Mapa completo da Nio (Performance Canais)">ver grande ↗</a></div>
      <svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Mapa da mancha da Nio em volta do endereço"><rect width="${W}" height="${H}" fill="#1A2029"/>${polys}
        <circle cx="${W / 2}" cy="${H / 2}" r="6" fill="#F4706B" stroke="#FFFFFF" stroke-width="2"/>
        <line x1="10" y1="${H - 10}" x2="${10 + regua}" y2="${H - 10}" stroke="#AEB7C2" stroke-width="2"/><text x="${14 + regua}" y="${H - 6}" fill="#AEB7C2" font-size="10">100 m</text></svg>
      <small>● pino = ${esc(leg)} · cor = ocupação · preto = bloqueada${(r.viz || []).length ? '' : ' · nenhuma célula a 700 m'}</small></div>`;
  }

  // 05/12 (Ricardo: "ver grande" deveria abrir na área exata): o mapa da Nio não lê posição no link (só a busca por texto e a UF
  // na lista) — o clique copia "lat, lon" e avisa o que fazer lá.
  document.addEventListener('click', (ev) => {
    const a = ev.target.closest && ev.target.closest('[data-ng-copiar]');
    if (!a) return;
    const uf = a.dataset.ngUf ? ` escolha ${a.dataset.ngUf} na lista e` : ' escolha a UF na lista e';
    const aviso = () => toast(`Coordenada copiada (${a.dataset.ngCopiar}). No mapa da Nio,${uf} cole na busca de endereço.`, 'ok');
    try { navigator.clipboard.writeText(a.dataset.ngCopiar).then(aviso, () => {}); } catch (e) { /* sem área de transferência: só abre */ }
  });

  // Portal disse "sem viabilidade": o que o DFV muda. {chave, rot, cor, txt, motivoForms} — o texto é o mesmo nas duas telas.
  // chave: 'conferir_fachada' (DFV tem esta fachada) · 'elegivel_200m' · 'sem_cobertura' · 'sem_dfv' (DFV não respondeu: investigar)
  // 20/11 (Ricardo: "Portal: Sem viabilidade · DFV: Fachada viável e em seguida as orientações"): passos[] = o que fazer, em ordem.
  // o.cadastro: o portal mostrou "Viabilidade parcial · tratamento especial · cadastro do endereço" (operador marca cadastro_endereco).
  // <regra-cobertura>
  // 05/12 (Ricardo: "Isso precisa ser mais assertivo" · "a regra tenda para uma consulta humana em caso de dúvida e nunca de descarte"):
  // a REGRA ÚNICA da cobertura — a Cobertura e a Ficha mostram a mesma resposta, com o caminho (trilha) que levou a ela.
  // Passo 0: o endereço consultado é o do cliente? (961A ≠ 961: o portal só aceita dígitos) · 1 portal · 2 DFV · 3 mancha.
  // Respostas: vender · vender_unidade · pedir (OS espera a Nio) · conferir · escolher · sem_cobertura (o ÚNICO descarte: portal não,
  // DFV sem nenhuma viável e mancha bloqueada/fora com ponto CONFIRMADO). Decisões do Ricardo (05/12): portal viável + mancha
  // bloqueada = vender (o portal manda) · elegível 200 m + mancha bloqueada/fora confirmada = conferir antes · já tem Nio/pedido = conferir.
  // o: { numCliente, numConsultado, portal: {estado, resultado, cadastro, uac, fachadaSem, situacao, lista, velocidade, rua, motivo},
  //      dfv: 'viavel'|'elegivel'|'sem'|null (undefined = consultando), mancha: {situacao, precisao, livre_perto_m, distancia_m} | null,
  //      manchaEstado: 'rodando'|'pronto'|'erro'|null }
  function regraCobertura(o) {
    const t = [];
    const p = (o && o.portal) || {};
    const R = (chave, resp, cor, rot, txt, extra) => ({ chave, resp, cor, rot, txt, trilha: t, ...(extra || {}) });
    const nrm = (x) => String(x || '').toUpperCase().replace(/[^0-9A-Z]/g, '');
    const nc = nrm(o.numCliente), nq = nrm(o.numConsultado);
    let res = p.resultado;
    let dv = o.dfv;
    let viz = false;
    // ---------------------------------------------------------------- passo 0: o endereço consultado é o do cliente?
    if (nc && nq && nc !== nq) {
      const letra = nc.replace(/^\d+/, '');
      const temUnid = letra && (p.lista || []).some((u) => String(u || '').trim().toUpperCase().split(/\s+/).pop() === letra);
      if (temUnid) t.push(`O cliente é o ${o.numCliente} e o portal não aceita letra no número, mas a unidade "${letra}" está na lista do ${o.numConsultado}: é a unidade dele.`);
      else {
        viz = true;
        t.push(`O cliente é o ${o.numCliente}, mas a consulta foi do ${o.numConsultado}${letra ? ' (o portal só aceita dígitos)' : ''}: é outra casa, e o resultado dela não vale para o cliente.`);
      }
    } else if (nq && /[A-Z]/.test(nq.replace(/^\d+/, '')) && p.estado !== 'pronto') {
      const dig = nq.match(/^\d+/), letra = nq.replace(/^\d+/, '');
      t.push(`O número ${o.numConsultado} tem letra, e o portal só aceita dígitos.`);
      if (dig) return R('numero_letra', 'Escolher', 'info', 'Consulte o número sem a letra',
        `Consulte o <b>${esc(dig[0])}</b> e procure a unidade "<b>${esc(letra)}</b>" (ex.: Casa ${esc(letra)}) na lista do portal. Está lá → é a unidade do cliente. Não está → o ${esc(o.numConsultado)} é outra casa: vale a regra dos 200 m (nunca venda pelo resultado do ${esc(dig[0])}).`);
    } else if (nc || nq) t.push('O endereço consultado é o do cliente.');
    if (!p.estado || p.estado === 'rodando') return R('consultando', '', 'info', 'Consultando o portal…', 'O portal decide primeiro; o DFV e a mancha completam.');
    // ---------------------------------------------------------------- passo 1: portal
    const LIDOS = ['viavel', 'sem_viabilidade', 'complemento_fora_lista', 'rua_divergente', 'posse', 'pedido_endereco'];
    const caido = p.estado === 'erro' || !LIDOS.includes(res);
    if (viz) {
      res = 'sem_viabilidade';
      if (dv === 'viavel') dv = 'elegivel';
      t.push('Para o cliente, conta como "sem viabilidade" com uma casa viável ao lado: regra dos 200 m.');
    } else if (caido) {
      t.push(`O portal não decidiu${p.motivo ? ` (${String(p.motivo).slice(0, 80)})` : ''}: o DFV e a mancha indicam o caminho, mas nunca "vender" nem "sem cobertura".`);
    } else if (res === 'viavel') {
      if (p.uac) {
        t.push('Portal: viável na fachada, consultada com outra unidade da lista (a do cliente não bateu).');
        return R('vender_unidade', 'Vender', 'ok', 'Viável no endereço · confirme a unidade',
          `A fibra chega${p.velocidade ? ` (até <b>${esc(p.velocidade)}</b>)` : ''}. Confirme com o cliente qual é a unidade dele na lista do portal — nunca outra para o pedido passar. Se a dele não existe: <b>peça o cadastro da unidade</b> pelo formulário (a venda espera a Nio).`, { motivoForms: 'cadastro' });
      }
      t.push('Portal: viável para o endereço do cliente — o portal manda; DFV e mancha não mudam isso.');
      return R('vender', 'Vender', 'ok', 'Viável no portal', `Endereço com viabilidade oficial da Nio${p.velocidade ? ` · até <b>${esc(p.velocidade)}</b>` : ''}. Abra o pedido.`);
    } else if (res === 'sem_viabilidade' && p.cadastro) {
      t.push('Portal: viabilidade parcial — a Nio precisa cadastrar o endereço.');
      return R('cadastro_endereco', 'Pedir à Nio', 'warn', 'Pedir à Nio: cadastro do endereço',
        'Não é sem cobertura: <b>peça o cadastro do endereço</b> pelo formulário (falta a coordenada do mapa e a foto da fachada). A venda espera a resposta da Nio.', { motivoForms: 'fachada' });
    } else if (res === 'complemento_fora_lista') {
      if (p.fachadaSem) {
        res = 'sem_viabilidade';
        t.push(`Portal: a unidade do cliente não está na lista, e a fachada consultada com "${p.fachadaSem}" deu sem viabilidade — vale como sem viabilidade (cadastrar a unidade não resolve).`);
      } else if (['escolher', 'ambiguo'].includes(p.situacao)) {
        t.push(p.situacao === 'escolher' ? 'Portal: o endereço tem unidades e pede a do cliente.' : 'Portal: o complemento bate com mais de uma unidade.');
        return R('escolher_unidade', 'Escolher', 'info', 'Escolha a unidade do cliente', 'Toque na unidade do cliente — a consulta refaz com ela. Nunca escolha outra para a consulta passar.');
      } else {
        t.push(p.situacao === 'nenhuma' ? 'Portal: nenhuma unidade cadastrada neste endereço.' : 'Portal: a unidade do cliente não está na lista, e a fachada não pôde ser lida com outra unidade.');
        return R('cadastro_unidade', 'Pedir à Nio', 'warn', 'Pedir à Nio: cadastro da unidade',
          `${dv === 'viavel' ? 'O DFV tem esta fachada como viável. ' : dv === 'elegivel' ? 'O DFV tem casas viáveis neste CEP. ' : ''}Confirme a unidade com o cliente; se ela é mesmo essa, <b>peça o cadastro da unidade</b> pelo formulário. A venda espera a resposta da Nio.`, { motivoForms: 'cadastro' });
      }
    } else if (res === 'rua_divergente') {
      t.push(`Portal: consultou outra rua${p.rua ? ` (${p.rua})` : ''}, não a do cliente.`);
      return R('escolher_rua', 'Escolher', 'info', 'O portal consultou outra rua', 'A viabilidade dessa rua não vale para o cliente. Toque no endereço do cliente na lista ou confira o endereço com ele e consulte de novo.');
    } else if (res === 'posse' || res === 'pedido_endereco') {
      t.push(res === 'posse' ? 'Portal: este endereço já tem Nio.' : 'Portal: já existe pedido Nio neste endereço.');
      return R('conferir_posse', 'Conferir', 'info', res === 'posse' ? 'Conferir: o endereço já tem Nio' : 'Conferir: já tem pedido Nio no endereço',
        'Pode ser o próprio cliente ou outro morador. Pergunte a ele antes de qualquer coisa — nunca abra outro pedido e não descarte sem conferir.');
    } else t.push('Portal: sem viabilidade.');
    // ---------------------------------------------------------------- passo 2: DFV
    if (dv === undefined) return R('consultando', '', 'info', 'Consultando o DFV…', 'O portal disse não: o DFV procura casas viáveis perto.');
    const m = o.mancha || null;
    const sit = m && m.situacao, conf = m && m.precisao === 'confirmada';
    const ruim = sit === 'bloqueada' || sit === 'fora';
    if (dv === 'viavel') {
      t.push('DFV: esta fachada está na base de viáveis.');
      if (caido) return R('repetir_portal', 'Conferir', 'info', 'Conferir: repita o portal', 'O DFV tem a fachada como viável, mas o portal não respondeu. Tente o portal de novo antes de vender.');
      return R('conferir_fachada', 'Conferir', 'info', 'Conferir a rua, depois pedir a liberação da fachada',
        `${p.rua ? `O portal consultou <b>${esc(p.rua)}</b>: ` : ''}confira se é a rua do cliente. Não é → consulte de novo com a rua certa. É → <b>peça a liberação da fachada</b> pelo formulário (a venda espera a Nio).`, { motivoForms: 'fachada' });
    }
    // 06/12 (L-1160): CEP geral da cidade — "casas viáveis no CEP" podem estar em qualquer bairro: sem a coordenada da casa não
    // há regra dos 200 m. Com ela, a distância medida decide (até 200 m = 200 m; mais longe = a mancha, como se o DFV não tivesse nada).
    let longe = false;
    if (dv === 'elegivel' && o.cepGeral) {
      t.push('O CEP é o geral da cidade: as casas viáveis dele podem estar em qualquer bairro.');
      if (o.distViavel == null) return R('cep_geral', 'Conferir', 'info', 'Conferir: CEP geral da cidade',
        'Este CEP vale para a cidade inteira: as casas viáveis dele podem estar em qualquer bairro. Abra o endereço no Maps, ache a casa do cliente e cole a coordenada — a ferramenta mede a distância até a casa viável mais perto e refaz a resposta. Não descarte.', { coord: true });
      if (o.distViavel > 200) { longe = true; dv = 'sem'; t.push(`Com a coordenada da casa: ${Math.round(o.distViavel).toLocaleString('pt-BR')} m da casa viável mais perto — fora dos 200 m.`); }
      else t.push(`Com a coordenada da casa: ${Math.round(o.distViavel).toLocaleString('pt-BR')} m da casa viável mais perto — dentro dos 200 m.`);
    }
    if (dv === 'elegivel') {
      t.push('DFV: este número não está na base, mas há casas viáveis no CEP (regra dos 200 m).');
      if (ruim && conf) {
        t.push(`Mancha: ${sit === 'bloqueada' ? 'célula bloqueada' : 'fora da mancha'} com o ponto confirmado — chance baixa.`);
        return R('conferir_200m', 'Conferir', 'info', 'Conferir antes de pedir a liberação',
          'O DFV tem casa viável perto, mas a casa do cliente cai fora do que a Nio vende. Confira no mapa a distância até a casa viável e com o time antes de mandar o formulário.', { motivoForms: 'liberacao' });
      }
      if (m && sit) t.push(`Mancha: ${sit === 'livre' ? 'célula livre' : sit === 'semi' ? 'célula semi bloqueada' : sit === 'conferir_no_mapa' ? 'perto da borda' : sit === 'bloqueada' ? 'célula bloqueada' : sit === 'fora' ? 'fora da mancha' : 'sem ponto'}${conf ? '' : ' (ponto provável)'} — só informação.`);
      return R('elegivel_200m', 'Pedir à Nio', 'warn', 'Pedir à Nio: liberação pelos 200 m',
        'Confira no mapa se a casa viável mais perto fica a até 200 m do cliente e <b>peça a liberação</b> pelo formulário (coordenada da casa e foto da fachada). A venda espera a Nio — a OS não sai antes.', { motivoForms: 'liberacao' });
    }
    if (!longe) t.push(dv === 'sem' ? 'DFV: nenhuma casa viável no CEP.' : 'DFV: não respondeu — o pior resultado possível é "conferir".');
    // ---------------------------------------------------------------- passo 3: mancha
    if (!m && o.manchaEstado !== 'erro') return R('consultando', '', 'info', 'Consultando a mancha…', 'Portal e DFV disseram não: a mancha da Nio decide se vale pedir a liberação.');
    if (o.cepGeral && !conf) {
      t.push('O CEP é o geral da cidade: sem a coordenada da casa, a mancha não tem ponto.');
      return R('cep_geral', 'Conferir', 'info', 'Conferir: CEP geral da cidade', 'Este CEP vale para a cidade inteira. Abra o endereço no Maps, ache a casa do cliente e cole a coordenada — a regra refaz com o ponto certo. Não descarte.', { coord: true });
    }
    if (sit === 'livre') {
      t.push(`Mancha: célula livre${conf ? '' : ' (ponto provável)'}.`);
      return R('elegivel_mancha', 'Pedir à Nio', 'warn', 'Pedir à Nio: dentro da mancha', 'Não é viabilidade: <b>peça a liberação</b> pelo formulário (motivo "dentro da mancha"). A venda espera a Nio.', { motivoForms: 'mancha' });
    }
    if (sit === 'conferir_no_mapa') {
      t.push('Mancha: perto da borda de uma célula que vende.');
      if (conf) return R('elegivel_mancha', 'Pedir à Nio', 'warn', 'Pedir à Nio: dentro da mancha', 'Com a coordenada da casa, ela fica na borda de uma célula que vende: <b>peça a liberação</b> (motivo "dentro da mancha").', { motivoForms: 'mancha' });
      return R('colar_coordenada', 'Conferir', 'info', 'Conferir: cole a coordenada da casa', 'O ponto veio só do CEP. Abra o endereço no Maps, ache a casa e cole a coordenada — a regra refaz com o ponto certo.', { coord: true });
    }
    if (sit === 'semi') {
      t.push('Mancha: célula semi bloqueada.');
      return R('mancha_semi', 'Conferir', 'info', 'Conferir com a Nio: célula semi bloqueada', 'Abra a pendência para conferir com a Nio (revisar em 2 dias). Não descarte.');
    }
    if (ruim) {
      t.push(`Mancha: ${sit === 'bloqueada' ? 'célula bloqueada' : 'fora da mancha'}${conf ? ' (ponto confirmado)' : (m.origem === 'rua' ? ` (ponto provável, da vizinha nº ${m.ref || '?'} no DFV)` : ' (ponto provável, só do CEP)')}.`);
      if (!conf) return R('colar_coordenada', 'Conferir', 'info', 'Conferir: cole a coordenada da casa', 'O ponto veio só do CEP, que erra. Antes de descartar, abra o endereço no Maps e cole a coordenada da casa — a regra refaz com o ponto certo.', { coord: true });
      if (caido || dv !== 'sem') { t.push('Falta uma fonte (portal ou DFV): não descarta.'); return R('repetir_portal', 'Conferir', 'info', 'Conferir: repita a consulta que faltou', 'Portal ou DFV não respondeu. Repita antes de decidir.'); }
      return R('sem_cobertura', 'Sem cobertura', 'bad', 'Sem cobertura', 'Portal, DFV e mancha (ponto confirmado) dizem não. Confira o CEP e o número com o cliente; estando certos, Saída › Fachada não atendida.');
    }
    t.push('Mancha: sem ponto ou fora do ar.');
    return R('colar_coordenada', 'Conferir', 'info', 'Conferir no mapa', 'A mancha não achou o ponto da casa. Cole a coordenada (Maps) ou confira no mapa antes de decidir.', { coord: true });
  }
  // </regra-cobertura>
  function semViabDecisao(ver, o) {
    const d = semViabDecisao0(ver, o);
    const ruaP = String((o && o.ruaPortal) || '');
    const liberar = 'Peça a liberação pelo formulário da Nio (já abre preenchido — falta só a coordenada do mapa e a foto da fachada).';
    const marcar = 'Marque "Enviei o pedido à Nio": o lead espera a resposta da Nio (2 dias) e volta para você no prazo.';
    const acompanhar = 'Acompanhe a resposta no site da Nio (login do PDV). Liberou → consulte o portal de novo.';
    if (o && o.cadastro) {
      return { chave: 'cadastro_endereco', cor: 'warn', motivoForms: 'fachada', rot: 'Viabilidade parcial: a Nio precisa cadastrar o endereço',
        txt: 'O portal respondeu <b>"Viabilidade parcial · Endereço com tratamento especial · Será necessário efetuar o cadastro do endereço"</b>. Não é sem cobertura: <b>peça o cadastro à Nio pelo formulário</b> (já abre preenchido — falta a coordenada do mapa e a foto da fachada).',
        passos: [liberar, marcar, acompanhar] };
    }
    const mc = (o && o.mancha) || {};
    d.passos = d.chave === 'elegivel_mancha' ? [
      mc.situacao === 'conferir_no_mapa' ? `O ponto está a ${fmtNum(Math.round(mc.livre_perto_m || 0))} m da borda de uma célula que vende: abra o endereço no Maps, ache a casa e cole a coordenada (e tire a foto da fachada).`
        : 'Abrir o endereço no Maps e copiar a coordenada da casa (e a foto da fachada).',
      'Pedir liberação (formulário): já vem preenchido, motivo "dentro da mancha".',
      'Tocar "Enviei o pedido à Nio". Liberou → consultar o portal de novo.']
      : d.chave === 'mancha_semi' ? ['Abrir pendência: "célula semi bloqueada", Revisar em 2 dias.', 'Avisar o cliente uma vez: estamos confirmando com a Nio.']
      : d.chave === 'conferir_fachada' ? [`Confira se a rua que o portal consultou${ruaP ? ` (${ruaP})` : ''} é a do cliente. Não é → consulte de novo com a rua certa.`, liberar, marcar, acompanhar]
      : d.chave === 'elegivel_200m' ? ['Confira no mapa (Cobertura) se a casa viável mais perto fica a até 200 m do cliente.', liberar, marcar, acompanhar]
        : d.chave === 'sem_cobertura' ? ['Confira o CEP e o número com o cliente e consulte de novo.',
          ...(mc.situacao === 'bloqueada' || mc.situacao === 'fora' ? [`Mancha da Nio: ${mc.situacao === 'bloqueada' ? 'célula bloqueada' : 'fora da mancha'} — não há o que pedir.`] : []),
          'Se estiverem certos: Registrar a Saída › Fachada não atendida.', 'Se o cliente tiver outro endereço, consultar o novo.']
          : ['Abra a Cobertura e confira no mapa da Nio (DFV) se há casa viável perto.', 'Não encerre antes disso.'];
    return d;
  }
  function semViabDecisao0(ver, o) {
    const ruaP = String((o && o.ruaPortal) || '');
    const ruaD = String((o && o.ruaDfv) || '');
    if (ver === 'viavel') return { chave: 'conferir_fachada', cor: 'warn', motivoForms: 'fachada', rot: 'Não perca: DFV tem esta fachada viável',
      txt: `O portal diz <b>sem viabilidade</b>, mas o DFV tem <b>esta fachada como viável</b>${ruaD ? ` (${esc(ruaD)})` : ''}. ${ruaP ? `O portal consultou <b>${esc(ruaP)}</b> — ` : ''}confira se é a rua do cliente: se não for, consulte de novo escolhendo a rua certa; se for, <b>peça a liberação da fachada à Nio pelo formulário</b> (já abre preenchido — falta só a coordenada do mapa e a foto da fachada) e acompanhe a resposta da Nio.` };
    if (ver === 'elegivel') return { chave: 'elegivel_200m', cor: 'warn', motivoForms: 'liberacao', rot: 'Elegível pelos 200 m',
      txt: 'O portal diz <b>sem viabilidade</b>, mas o DFV tem <b>fachadas viáveis neste CEP</b>: a Nio instala até 200 m da última casa viável. Confira a distância no mapa e <b>peça a liberação pelo formulário</b> (já abre preenchido — falta a coordenada e a foto da fachada).' };
    // 0492 (P169): DFV sem nada perto → a MANCHA da Nio decide se vale pedir liberação (o.mancha = resultado do mancha_ponto)
    const mc = (o && o.mancha) || null;
    const sit = mc && mc.situacao;
    if ((ver === 'sem' || ver === null) && (sit === 'livre' || sit === 'conferir_no_mapa')) {
      const cel = manchaCelula(mc);
      return { chave: 'elegivel_mancha', cor: 'warn', motivoForms: 'mancha', rot: 'Não perca: endereço dentro da mancha da Nio',
        txt: `O portal diz <b>sem viabilidade</b> e o DFV não tem casa viável a 200 m, mas o endereço ${sit === 'livre' ? `cai numa <b>célula livre</b> da mancha da Nio${cel ? ` (${esc(cel)})` : ''}` : `fica a <b>${fmtNum(Math.round(mc.livre_perto_m || 0))} m da borda</b> de uma célula que vende — confira o ponto exato no mapa`}. Não é viabilidade: <b>peça a liberação pelo formulário</b> (motivo "dentro da mancha").` };
    }
    if ((ver === 'sem' || ver === null) && sit === 'semi') return { chave: 'mancha_semi', cor: 'warn', rot: 'Célula semi bloqueada: conferir com a Nio',
      txt: `O portal diz <b>sem viabilidade</b> e o endereço cai numa <b>célula semi bloqueada</b> da mancha da Nio${manchaCelula(mc) ? ` (${esc(manchaCelula(mc))})` : ''}. Não descarte: abra a pendência para conferir com a Nio.` };
    if (ver === 'sem') return { chave: 'sem_cobertura', cor: 'bad', rot: 'Sem cobertura',
      txt: 'O portal diz sem viabilidade e o DFV não tem nenhuma fachada viável neste CEP. Confira o CEP e o número com o cliente antes de encerrar.' };
    return { chave: 'sem_dfv', cor: 'warn', rot: 'Sem viabilidade no portal — investigue',
      txt: 'O DFV não respondeu para checar a fachada e os 200 m. <b>Não encerre ainda:</b> abra a Cobertura e confira no mapa.' };
  }

  // 11/11: Consulta de crédito (edge function credito-consulta → operador de crédito no niogen-portal). Assíncrona:
  // creditoIniciar devolve {job_id, posicao_fila, estado}; a tela chama creditoStatus a cada 3 s. Só admin/backoffice.
  async function creditoFn(corpo) {
    const { data, error } = await sb.functions.invoke('credito-consulta', { body: corpo });
    if (error) {
      let m = error.message;
      let extra = {};
      try { const c = await error.context.json(); if (c && c.error) { m = c.error; extra = c; } } catch (_) { /* corpo não-JSON */ }
      const e = new Error(m);
      e.naoInstalado = !!extra.nao_instalado;
      e.status = error.context && error.context.status;
      throw e;
    }
    return data;
  }
  const creditoIniciar = (dados) => creditoFn({ acao: 'iniciar', ...dados });
  const creditoStatus = (jobId) => creditoFn({ acao: 'status', job_id: jobId });
  // 11/11 ~21h (consulta unificada): viabilidade oficial do portal SÓ até a Etapa 2 (sem CPF). Mesmo job/polling do crédito.
  const viabIniciar = (endereco) => creditoFn({ acao: 'viabilidade', endereco });
  // 11/11 ~22h30: print da tela do portal quando a viabilidade não saiu ({tipo, base64, em}). Só admin/backoffice.
  const portalPrint = (jobId, parte) => creditoFn({ acao: 'print', job_id: jobId, ...(parte ? { parte } : {}) });   // 25/11: parte 'viab'
  // 0181 (etapa 6c): "meu" pelo vínculo do usuário com o agente do Chatwoot (usuarios.chatwoot_agente_nome, editado em
  // Configurações › Equipe); sem vínculo, vale o nome do usuário no NIOGEN, como antes.
  const ehMeu = (donoNome) => { const u = usuarioAtual || {}; const n = String(donoNome || '').trim().toLowerCase();
    return !!n && [u.chatwoot_agente_nome, u.nome].some((x) => String(x || '').trim().toLowerCase() === n); };
  // 13/11 (etapa 3): "Consultar OS agora" — o Operador de OS lê o andamento da OS de UMA venda na Consulta OS do portal (~15 s).
  // O CPF e o nº da OS saem do banco, na edge function; daqui vai só o id da venda. A leitura que mudou já volta gravada.
  async function osConsultar(vendaId, aoAndar) {
    let s = await creditoFn({ acao: 'os', venda_id: vendaId });
    const fim = Date.now() + 90 * 1000;
    while (s && !['pronto', 'erro'].includes(s.estado)) {
      if (Date.now() > fim) throw new Error('O portal demorou demais. Tente de novo em 1 minuto.');
      if (aoAndar) aoAndar(s);
      await new Promise((r) => setTimeout(r, 3000));
      s = await creditoFn({ acao: 'os_status', job_id: s.job_id, venda_id: vendaId });
    }
    return s || {};
  }
  // Modal da consulta de UMA OS (ficha: degrau Instalação da Escada; Operações: "⟳ OS agora" do cartão). Abre na hora com a
  // última leitura guardada e manda o operador ler; em ~15 s troca pelo resultado. Fechar antes não cancela: a leitura
  // termina e fica gravada. Resolve com { mudou } quando o modal fecha.
  function osModal(vendaId, nome) {
    return new Promise((resolve) => {
      const dlg = document.createElement('dialog');
      dlg.className = 'modal os-modal';
      dlg.innerHTML = `<form method="dialog"><h3>OS na Nio${nome ? ` · ${esc(primeiroNome(nome))}` : ''}</h3><div data-os-corpo></div>
        <div class="acoes"><button type="submit" class="btn btn-acc" value="ok">Fechar</button></div></form>`;
      document.body.appendChild(dlg);
      const corpo = dlg.querySelector('[data-os-corpo]');
      let mudou = false;
      let aberto = true;
      let velha = null;
      const lin = (k, v) => (v ? `<div class="os-l"><span>${esc(k)}</span><b>${esc(v)}</b></div>` : '');
      const dataBR = (iso) => { const m = String(iso || '').match(/^(\d{4})-(\d{2})-(\d{2})/); return m ? `${m[3]}/${m[2]}/${m[1]}` : ''; };
      const quadroVelho = () => (velha ? `<div class="os-q velha"><h4>Última leitura guardada · ${esc(fmtDataHora(velha.mudou_em))}</h4>
          ${lin('Estado', velha.estado_nome)}${lin('Status na Nio', velha.status_ordem)}
          ${lin('Agendamento', [dataBR(velha.agendamento_data), velha.janela].filter(Boolean).join(' · '))}${lin('Pendência', velha.pendencia)}
          ${lin('Motivo do cancelamento', velha.motivo_cancelamento)}</div>` : '');
      const pinta = (s, erro) => {
        if (!aberto) return;
        if (erro) { corpo.innerHTML = `<div class="os-fazer bad">${esc(erro)}</div>${quadroVelho()}`; return; }
        if (!s) { corpo.innerHTML = `<div class="os-lendo">Lendo na Nio… leva uns 15 segundos. Pode fechar: a leitura continua.</div>${quadroVelho()}`; return; }
        const r = osResumo(s);
        if (s.resultado !== 'lida') { corpo.innerHTML = `<div class="os-fazer ${r.cls}">${esc(r.txt)}</div>${quadroVelho()}`; return; }
        const l = s.leitura || {}, g = s.registro || {};
        const oQue = g.ok === false ? g.erro : g.efeito ? `Mudou: ${g.efeito}.` : g.mudou === false ? 'Nada mudou desde a última leitura.' : 'Leitura gravada.';
        corpo.innerHTML = `<div class="os-q"><h4>${s.cache ? 'Leitura de' : 'Lido agora ·'} ${s.consultado_em ? esc(fmtDataHora(s.consultado_em)) : ''}${s.cache ? ' · a mesma OS só é lida de novo depois de 10 min' : ''}</h4>
            ${lin('Status na Nio', l.status_ordem)}${lin('Agendamento', l.agendamento)}${lin('Situação do agendamento', l.status_agendamento)}
            ${lin('Pendência', l.pendencia)}${lin('Caso aberto na Nio', l.caso)}${lin('Motivo do cancelamento', l.motivo_cancelamento)}</div>
          <div class="os-fazer ${g.excecao || g.ok === false ? 'bad' : ''}">${g.excecao && g.acao ? `<b>O que fazer:</b> ${esc(g.acao)}<br>` : ''}${esc(oQue)}</div>`;
      };
      dlg.addEventListener('close', () => { aberto = false; dlg.remove(); resolve({ mudou }); });
      pinta(null);
      dlg.showModal();
      sb.from('v_os_andamento').select('estado_nome, status_ordem, agendamento_data, janela, pendencia, motivo_cancelamento, mudou_em')
        .eq('venda_id', vendaId).order('mudou_em', { ascending: false }).limit(1)
        .then(({ data }) => { velha = (data || [])[0] || null; if (aberto && corpo.querySelector('.os-lendo')) pinta(null); });
      osConsultar(vendaId).then((s) => { mudou = !!(s && s.registro && s.registro.mudou === true); pinta(s); if (!aberto && mudou) limparCache(); })
        .catch((err) => pinta(null, err.naoInstalado ? 'Operador fora do ar — consulte direto no portal.' : msgErro(err)));
    });
  }
  // 0194 (Ricardo, 14/11): degrau Biometria → o robô do GED360 (n8n) lê o Relatório Detalhado AGORA (~10 s) e grava; o modal mostra
  // a biometria desta venda. Fechar antes não cancela. Resolve com { mudou } (status da biometria mudou → a ficha recarrega).
  const BIO_RES = { 'APROVADO': 'Aprovada', 'APROVADA': 'Aprovada', 'CONCLUIDO': 'Concluída', 'CONCLUÍDO': 'Concluída' };
  function bioModal(vendaId, nome, opts) {
    opts = opts || {};   // 15/11: { conversaId } = lead sem venda, lê pelo CPF da conversa
    return new Promise((resolve) => {
      const dlg = document.createElement('dialog');
      dlg.className = 'modal os-modal';
      dlg.innerHTML = `<form method="dialog"><h3>Biometria na Nio${nome ? ` · ${esc(primeiroNome(nome))}` : ''}</h3><div data-bio-corpo></div>
        <div class="acoes"><button type="submit" class="btn btn-acc" value="ok">Fechar</button></div></form>`;
      document.body.appendChild(dlg);
      const corpo = dlg.querySelector('[data-bio-corpo]');
      let aberto = true;
      let mudou = false;
      const lin = (k, v) => (v ? `<div class="os-l"><span>${esc(k)}</span><b>${esc(v)}</b></div>` : '');
      dlg.addEventListener('close', () => { aberto = false; dlg.remove(); resolve({ mudou }); });
      corpo.innerHTML = '<div class="os-lendo">Lendo no GED360… leva uns 10 segundos. Pode fechar: a leitura continua.</div>';
      dlg.showModal();
      const antes = vendaId ? sb.from('vendas').select('biometria_status').eq('id', vendaId).maybeSingle() : Promise.resolve({ data: {} });
      creditoFn(vendaId ? { acao: 'bio', venda_id: vendaId } : { acao: 'bio', conversa_id: opts.conversaId }).then(async (r) => {
        const a = ((await antes).data || {}).biometria_status;
        const v = r.venda || {};
        mudou = !!(v.biometria_status && v.biometria_status !== a);
        if (!aberto) { if (mudou) limparCache(); return; }
        const bs = r.biometrias || [];
        const st = BIOMETRIA[v.biometria_status] || v.biometria_status || '—';
        const q = bs.length ? bs.map((b) => `<div class="os-q${b.casada ? '' : ' velha'}"><h4>Protocolo ${esc(b.protocolo || '—')}${b.casada ? '' : ' · ainda não casado com a venda'}</h4>
            ${lin('Resultado no GED360', BIO_RES[String(b.resultado || '').toUpperCase()] || b.resultado || 'sem resultado ainda')}
            ${lin('Enviada em', b.data_envio ? fmtDataHora(b.data_envio) : '')}${lin('Conferida em', b.data_conferencia ? fmtDataHora(b.data_conferencia) : '')}
            ${b.alerta ? `<div class="os-fazer warn">${esc(b.alerta)}</div>` : ''}</div>`).join('')
          : '<div class="os-fazer warn">O GED360 ainda não tem biometria com este CPF (últimos 15 dias). Se o cliente diz que já fez, peça o print e confira o CPF — se o pedido saiu no CPF de um parente, use ⋯ › Trocar o titular.</div>';
        corpo.innerHTML = `${r.erro ? `<div class="os-fazer bad">${esc(r.erro)}${/simult/i.test(r.erro) ? ' — alguém está no GED360 com o login do robô: saia do GED360 e tente de novo em 1 minuto' : ''} · mostrando a última leitura guardada.</div>` : `<div class="os-q"><h4>Lido agora · ${esc(fmtDataHora(new Date().toISOString()))}${r.linhas != null ? ` · ${esc(r.linhas)} biometrias no relatório` : ''}</h4></div>`}
          ${q}${!vendaId ? '<div class="os-fazer">Lido pelo CPF da conversa (ainda sem venda no NIOGEN).</div>' : `<div class="os-fazer ${v.biometria_status === 'validada' ? '' : 'warn'}">Na venda: <b>${esc(st)}</b>${mudou ? ' — mudou agora' : ''}${v.biometria_status === 'validada' ? '. A Mari segue com o cliente (no cartão, o aviso do cadastro do cartão).' : ''}</div>`}`;
      }).catch((err) => { if (aberto) corpo.innerHTML = `<div class="os-fazer bad">${esc(err.naoInstalado ? 'Leitura na hora ainda não instalada — confira no GED360.' : msgErro(err))}</div>`; });
    });
  }
  // O que dizer depois da leitura: { txt, cls ('ok' | 'warn' | 'bad'), mudou }.
  function osResumo(s) {
    if (!s || s.resultado === 'erro' || s.estado === 'erro') return { txt: `A leitura não saiu: ${(s && s.motivo) || 'erro no operador'}. Confira direto no portal.`, cls: 'bad', mudou: false };
    if (s.resultado === 'nao_encontrada') return { txt: 'A Nio não achou esta OS com este CPF. Confira o nº da OS e o CPF da venda.', cls: 'warn', mudou: false };
    const l = s.leitura || {}, g = s.registro || {};
    const partes = [`Na Nio: ${l.status_ordem || 'sem status'}`, l.agendamento ? `agendada ${l.agendamento}` : '', l.pendencia ? `pendência: ${l.pendencia}` : '',
      l.motivo_cancelamento ? `motivo: ${l.motivo_cancelamento}` : '', g.efeito || (g.mudou === false ? 'nada mudou desde a última leitura' : ''),
      g.excecao && g.acao ? g.acao : '', g.ok === false ? g.erro : ''].filter(Boolean);
    return { txt: partes.join(' · '), cls: g.excecao || g.ok === false ? 'bad' : 'ok', mudou: g.mudou === true };
  }

  // Bloco "Cobertura (DFV)": os mesmos campos na venda de rua e no detalhe da venda.
  function dfvCampos(v) {
    v = v || {};
    const opt = (lista, atual) => lista.map(([val, txt]) => `<option value="${val}" ${val === (atual ?? '') ? 'selected' : ''}>${esc(txt)}</option>`).join('');
    const todas = Object.entries(DFV_OPCOES).map(([k, t]) => `${t}: ${TEXTOS_DFV.opcoes[k]}`).join(' · ');
    const auto = v.dfv_origem === 'auto';
    return `
      <div class="dfv-auto">
        <span class="chip ${auto ? 'info' : ''}" data-dfv-origem>${auto ? `automático · base de ${esc(baseDe(v.dfv_particao))}` : v.dfv_origem === 'manual' ? 'manual' : 'base DFV'}</span>
        <span class="nota-campo" data-dfv-msg>${auto && v.dfv_resultado ? esc(DFV_RESULTADO[v.dfv_resultado] || '') : 'Preenche sozinho ao informar CEP e número.'}</span>
        <button type="button" class="btn btn-sm" data-dfv-consultar>Consultar de novo</button>
      </div>
      <div class="dfv-opcoes" data-dfv-opcoes hidden></div>
      <input type="hidden" name="dfv_origem" value="${esc(v.dfv_origem || '')}">
      <input type="hidden" name="dfv_resultado" value="${esc(v.dfv_resultado || '')}">
      <input type="hidden" name="dfv_particao" value="${esc(v.dfv_particao || '')}">
      <div class="grade2">
        <label class="campo"><span>Viabilidade no DFV ${dicaTxt(todas)}</span>
          <select name="dfv_viabilidade">${opt(Object.entries(DFV_OPCOES), v.dfv_viabilidade || 'nao_consultado')}</select></label>
        <label class="campo"><span>Faixa de aprovação ${dicaTxt(TEXTOS_DFV.faixa)}</span>
          <select name="dfv_faixa_credito">${opt([['', '—'], ['<50', 'menor que 50 %'], ['50-70', '50 a 70 %'], ['>70', 'maior que 70 %'], ['nao_informado', 'não informado']], v.dfv_faixa_credito)}</select></label>
        <label class="campo">Classificação
          <select name="dfv_classificacao">${opt([['', '—'], ['ALTO', 'Alto'], ['MEDIO', 'Médio'], ['BAIXO', 'Baixo']], v.dfv_classificacao)}</select></label>
        <div class="junto dfv-hp">
          <label class="campo">HP livre<input type="number" min="0" name="dfv_hp_livre" value="${v.dfv_hp_livre ?? ''}"></label>
          <label class="campo">HCs<input type="number" min="0" name="dfv_hcs" value="${v.dfv_hcs ?? ''}"></label>
        </div>
      </div>
      <details class="dfv-manual">
        <summary>Consulta manual no painel da Nio (fallback)</summary>
        <div class="dfv-topo">
          <a class="btn btn-sm dfv-link" data-dfv-link target="_blank" rel="noopener noreferrer" href="#">Abrir DFV Sudeste ↗</a>
          <a class="btn btn-sm" data-dfv-tela target="_blank" rel="noopener" href="cobertura.html">Consultar na tela de cobertura ↗</a>
          <span class="nota-campo" data-dfv-acesso>${esc(TEXTOS_DFV.como)}</span>
        </div>
        <span class="nota-campo">Mudou algum campo acima à mão? A consulta passa a valer como manual.</span>
      </details>
      <span class="nota-campo">${esc(TEXTOS_DFV.regra)} ${dicaTxt(TEXTOS_DFV.jaTemNio)}</span>`;
  }
  function dfvLer(root) {
    const val = (n) => { const el = root.querySelector(`[name="${n}"]`); return el ? el.value : ''; };
    const num = (n) => (val(n) === '' ? null : Number(val(n)));
    const vi = val('dfv_viabilidade') || 'nao_consultado';
    return {
      dfv_viabilidade: vi,
      dfv_faixa_credito: val('dfv_faixa_credito') || null,
      dfv_classificacao: val('dfv_classificacao') || null,
      dfv_hp_livre: num('dfv_hp_livre'),
      dfv_hcs: num('dfv_hcs'),
      dfv_origem: vi === 'nao_consultado' ? null : (val('dfv_origem') || 'manual'),
      dfv_resultado: val('dfv_resultado') || null,
      dfv_particao: val('dfv_particao') || null,
    };
  }
  // Escreve no bloco o que a base respondeu (origem auto). Devolve a resposta.
  function dfvPreencher(root, r) {
    const set = (n, v) => { const el = root.querySelector(`[name="${n}"]`); if (el) el.value = v ?? ''; };
    const msg = root.querySelector('[data-dfv-msg]');
    const selo = root.querySelector('[data-dfv-origem]');
    const ops = root.querySelector('[data-dfv-opcoes]');
    ops.hidden = true;
    ops.innerHTML = '';
    if (!r) return r;
    msg.textContent = DFV_RESULTADO[r.resultado] || r.resultado;
    if (r.resultado === 'precisa_numero') return r;
    set('dfv_viabilidade', DFV_MAPA[r.resultado] || 'nao_encontrado');
    set('dfv_faixa_credito', faixaCodigo(r.faixa_credito));
    set('dfv_classificacao', ['ALTO', 'MEDIO', 'BAIXO'].includes(r.classificacao) ? r.classificacao : '');
    set('dfv_hp_livre', r.hp_livre);
    set('dfv_hcs', r.hc_tot);
    set('dfv_origem', 'auto');
    set('dfv_resultado', r.resultado);
    set('dfv_particao', r.particao || '');
    selo.className = 'chip info';
    selo.textContent = `automático · base de ${baseDe(r.particao)}`;
    if (r.resultado === 'viavel_predio' && Array.isArray(r.opcoes) && r.opcoes.length) {
      ops.innerHTML = `<span class="nota-campo">${fmtNum(r.opcoes.length)} unidades nesta fachada · ${fmtNum(r.hp_livre)} portas livres. Toque na do cliente:</span>
        <div class="dfv-opcoes-lista">${r.opcoes.slice(0, 120).map((o) => `<button type="button" class="chip ${o.hp_livre >= 1 ? 'ok' : 'bad'}" data-dfv-comp="${esc(o.complemento || '')}"
          title="HP livre ${o.hp_livre ?? '—'} · HC ${o.hc_tot ?? '—'}">${esc(o.complemento || `nº ${o.numero} (sem complemento)`)}</button>`).join('')}</div>
        ${r.opcoes.length > 120 ? '<span class="nota-campo">Lista cortada em 120: digite o complemento e toque em "Consultar de novo".</span>' : ''}`;
      ops.hidden = false;
    }
    return r;
  }
  // Liga o bloco: consulta (botão / chamada externa), escolha de unidade do prédio e mudança manual.
  // endereco() → {cep, numero, complemento}; aoEscolher(complemento) grava o complemento escolhido; aoMudar(resposta|null).
  function ligarDfvAuto(root, endereco, { aoEscolher, aoMudar } = {}) {
    let seq = 0;
    async function consultar() {
      const e = endereco();
      const msg = root.querySelector('[data-dfv-msg]');
      if (soDigitos(e.cep).length !== 8 || !String(e.numero || '').trim()) {
        msg.textContent = 'Informe CEP e número para consultar a base DFV.';
        return null;
      }
      const meu = ++seq;
      msg.textContent = 'Consultando a base DFV…';
      try {
        const r = await dfvConsultar(e.cep, e.numero, e.complemento);
        if (meu !== seq) return null;
        dfvPreencher(root, r);
        if (aoMudar) aoMudar(r);
        return r;
      } catch (err) {
        msg.textContent = `Base DFV indisponível (${msgErro(err)}) — use a consulta manual.`;
        return null;
      }
    }
    root.querySelector('[data-dfv-consultar]').addEventListener('click', consultar);
    // Tela Cobertura em nova aba com o endereço atual (a venda de rua não perde o que foi digitado).
    root.querySelectorAll('[data-dfv-tela]').forEach((a) => {
      const montarHref = () => {
        const e = endereco();
        const q = new URLSearchParams(Object.entries({ cep: soDigitos(e.cep), numero: String(e.numero || '').trim(), complemento: String(e.complemento || '').trim() })
          .filter(([, v]) => v));
        a.href = `cobertura.html${q.toString() ? '?' + q : ''}`;
      };
      a.addEventListener('mousedown', montarHref);
      a.addEventListener('click', montarHref);
    });
    root.querySelector('[data-dfv-opcoes]').addEventListener('click', async (ev) => {
      const b = ev.target.closest('[data-dfv-comp]');
      if (!b) return;
      if (aoEscolher) await aoEscolher(b.dataset.dfvComp);
      consultar();
    });
    root.querySelectorAll('select, input[type=number]').forEach((el) => el.addEventListener('change', () => {
      root.querySelector('[name="dfv_origem"]').value = 'manual';
      root.querySelector('[name="dfv_resultado"]').value = '';
      root.querySelector('[name="dfv_particao"]').value = '';
      const selo = root.querySelector('[data-dfv-origem]');
      selo.className = 'chip';
      selo.textContent = 'manual';
      if (aoMudar) aoMudar(null);
    }));
    return consultar;
  }
  async function ligarLinkDfv(root) {
    const { url, acesso } = await dadosDfv();
    root.querySelectorAll('[data-dfv-link]').forEach((a) => {
      if (url) { a.href = url; return; }
      a.title = 'Link do DFV ainda não cadastrado no NIOGEN — peça ao Ricardo';
      a.addEventListener('click', (e) => { e.preventDefault(); toast(a.title, 'bad'); });
    });
    if (!acesso) return;
    // Senhas mascaradas até alguém tocar em "mostrar" (tela de celular na rua).
    root.querySelectorAll('[data-dfv-acesso]').forEach((el) => {
      const sen = (n) => `<code class="dfv-senha" data-senha="${esc(acesso[n] || '')}">••••</code>`;
      el.innerHTML = `Usuário <strong>${esc(acesso.usuario || '')}</strong> · Senha 1 ${sen('senha1')} · Senha 2 ${sen('senha2')} `
        + '<button type="button" class="btn btn-sm btn-ghost" data-mostrar-senha>mostrar</button>'
        + (acesso.passos ? `<span class="dfv-passos">${esc(acesso.passos)}</span>` : '');
      el.querySelector('[data-mostrar-senha]').addEventListener('click', (ev) => {
        const ver = ev.currentTarget.textContent === 'mostrar';
        el.querySelectorAll('[data-senha]').forEach((c) => { c.textContent = ver ? c.dataset.senha : '••••'; });
        ev.currentTarget.textContent = ver ? 'esconder' : 'mostrar';
      });
    });
  }

  document.addEventListener('click', (ev) => {
    const b = ev.target.closest('[data-dica]');
    const aberto = document.querySelector('.dica-pop');
    if (aberto) aberto.remove();
    if (!b || (aberto && aberto.dataset.de === b.dataset.dica)) return;
    ev.preventDefault();
    ev.stopPropagation();
    const pop = document.createElement('div');
    pop.className = 'dica-pop';
    pop.setAttribute('role', 'tooltip');
    pop.dataset.de = b.dataset.dica;
    pop.textContent = b.dataset.dica;
    document.body.appendChild(pop);
    const r = b.getBoundingClientRect();
    const larg = Math.min(300, window.innerWidth - 24);
    pop.style.width = `${larg}px`;
    pop.style.left = `${Math.max(12, Math.min(r.left + r.width / 2 - larg / 2, window.innerWidth - larg - 12)) + window.scrollX}px`;
    pop.style.top = `${r.bottom + 6 + window.scrollY}px`;
  }, true);

  // ---------- sessão ----------
  let usuarioAtual = null;
  // 23/11 (0361): o perfil `agencia` (a agência da Meta Ads) só abre estas telas; qualquer outra, pedida pelo endereço, volta
  // para o Meta Ads. É conforto de tela: quem segura o dado é o banco (para tudo o que já existia, a agência não tem perfil).
  const TELAS_AGENCIA = ['metaads.html', 'tabela.html', 'funil_anuncio.html', 'conversas_agencia.html'];   // 25/11: o Placar (resultado da empresa) saiu — Ricardo
  // 14/12: o Destino das conversas (link do Canais) faltava na lista e a agência era devolvida para o Canais
  function foraDaAgencia(u) {
    if (!u || u.perfil !== 'agencia') return false;
    const aqui = (location.pathname.split('/').pop() || 'index.html').toLowerCase();
    if (TELAS_AGENCIA.includes(aqui)) return false;
    location.replace('metaads.html');
    return true;
  }
  // 23/11: "ver como a Agência" — só para admin e só nesta aba. Troca o DESENHO da tela pelo da agência (menu, colunas, blocos);
  // o banco continua lendo como admin. Entra por ?como=agencia (link no Meta Ads), sai pelo botão da faixa ou por ?como=eu.
  const COMO = 'ng.como';
  function comoAgencia(u) {
    try {
      const q = new URLSearchParams(location.search).get('como');
      if (q === 'agencia') {
        sessionStorage.setItem(COMO, 'agencia');
        // 0507: com mais de uma agência, a prévia diz QUAL (?ag=<id>); sem isso, as campanhas de todas as agências juntas
        const ag = new URLSearchParams(location.search).get('ag');
        if (ag) sessionStorage.setItem(COMO + '.ag', ag); else sessionStorage.removeItem(COMO + '.ag');
      }
      if (q === 'eu') { sessionStorage.removeItem(COMO); sessionStorage.removeItem(COMO + '.ag'); }
      if (q) history.replaceState(null, '', location.pathname);
      if (!u || u.perfil !== 'admin' || sessionStorage.getItem(COMO) !== 'agencia') return u;
    } catch (e) { return u; }
    const faixa = () => {
      if (document.getElementById('ng-previa')) return;
      const d = document.createElement('div');
      d.id = 'ng-previa';
      d.style.cssText = 'position:fixed;left:50%;bottom:14px;transform:translateX(-50%);z-index:9999;background:#b45309;color:#fff;font:600 13px/1.2 system-ui,sans-serif;padding:8px 8px 8px 16px;border-radius:999px;box-shadow:0 4px 16px rgba(0,0,0,.45);display:flex;gap:12px;align-items:center;white-space:nowrap';
      d.innerHTML = '<span>Você está vendo como a Agência</span><button type="button" style="background:#fff;color:#7c2d12;border:0;border-radius:999px;padding:7px 12px;font:inherit;cursor:pointer">Voltar à minha visão</button>';
      d.querySelector('button').addEventListener('click', () => { try { sessionStorage.removeItem(COMO); sessionStorage.removeItem(COMO + '.ag'); } catch (e) { /* */ } location.href = 'metaads.html'; });
      document.body.appendChild(d);
    };
    if (document.body) faixa(); else document.addEventListener('DOMContentLoaded', faixa);
    let previaAgencia = null;
    try { previaAgencia = sessionStorage.getItem(COMO + '.ag') || null; } catch (e) { /* */ }
    return { ...u, perfil: 'agencia', previa: true, previaAgencia };
  }
  async function exigirLogin() {
    const { data } = await sb.auth.getSession();
    if (!data.session) {
      // 15/11: guarda a tela pedida (aviso do celular, atalho do app) para o login voltar a ela
      try { const aqui = location.pathname.split('/').pop() + location.search + location.hash; if (/^[a-z]+\.html/i.test(aqui) && !/^index\.html/i.test(aqui)) sessionStorage.setItem('ng.voltar', aqui); } catch (e) { /* */ }
      location.replace('index.html');
      return new Promise(() => {});
    }
    const uid = data.session.user.id;
    const busca = () => sb.from('usuarios').select('*').eq('id', uid).maybeSingle();
    // 11/11: o perfil já visto neste navegador libera a tela na hora (antes eram ~0,5 s parados antes de qualquer dado);
    // a conferência no banco segue em segundo plano: perfil desativado sai, perfil alterado recarrega. O RLS continua valendo.
    let guardado = null;
    try { guardado = JSON.parse(localStorage.getItem(EU_CACHE) || 'null'); } catch (e) { guardado = null; }
    if (guardado && guardado.id === uid && guardado.u && guardado.u.ativo) {
      usuarioAtual = comoAgencia({ ...guardado.u, email: data.session.user.email });
      if (foraDaAgencia(usuarioAtual)) return new Promise(() => {});
      busca().then(async ({ data: u, error }) => {
        if (error) return;
        if (!u || !u.ativo) { limparLocal(); await sb.auth.signOut(); location.replace('index.html?erro=perfil'); return; }
        const mudou = JSON.stringify(u) !== JSON.stringify(guardado.u);
        try { localStorage.setItem(EU_CACHE, JSON.stringify({ id: uid, u })); } catch (e) { /* sem armazenamento */ }
        if (mudou && ['perfil', 'nome', 'parceiro_id'].some((k) => u[k] !== guardado.u[k])) location.reload();
      }, () => {});
      return usuarioAtual;
    }
    const { data: u, error } = await busca();
    if (error) {
      // Falha de rede/configuração não é "sem perfil": mostra o erro real e mantém a sessão.
      location.replace('index.html?erro=' + encodeURIComponent(msgErro(error)));
      return new Promise(() => {});
    }
    if (!u || !u.ativo) {
      limparLocal();
      await sb.auth.signOut();
      location.replace('index.html?erro=perfil');
      return new Promise(() => {});
    }
    try { localStorage.setItem(EU_CACHE, JSON.stringify({ id: uid, u })); } catch (e) { /* sem armazenamento */ }
    usuarioAtual = comoAgencia({ ...u, email: data.session.user.email });
    if (foraDaAgencia(usuarioAtual)) return new Promise(() => {});
    return usuarioAtual;
  }
  const EU_CACHE = 'niogen.eu';
  function limparLocal() {
    try { localStorage.removeItem(EU_CACHE); sessionStorage.removeItem(SNAP_JORNADA); } catch (e) { /* sem armazenamento */ }
  }
  async function sair() {
    limparLocal();
    await sb.auth.signOut();
    location.replace('index.html');
  }

  // ---------- modais ----------
  // Cria um <dialog> com o HTML dado; resolve com FormData ao confirmar ou null ao cancelar.
  function modal(html, aoAbrir) {
    return new Promise((resolve) => {
      const d = document.createElement('dialog');
      d.className = 'modal';
      d.innerHTML = `<form method="dialog">${html}<div class="acoes"><button type="button" class="btn btn-ghost" data-cancelar>Cancelar</button><button type="submit" class="btn btn-acc" value="ok">Confirmar</button></div></form>`;
      document.body.appendChild(d);
      const form = d.querySelector('form');
      let resultado = null;
      form.addEventListener('submit', (ev) => {
        if (!form.reportValidity()) { ev.preventDefault(); return; }
        resultado = new FormData(form);
      });
      d.querySelector('[data-cancelar]').addEventListener('click', () => d.close());
      d.addEventListener('close', () => { d.remove(); resolve(resultado); });
      if (aoAbrir) aoAbrir(d);
      d.showModal();
    });
  }

  function amanhaISO() {
    const d = new Date(Date.now() + 86400000);
    return diaSP(d);
  }

  // Pede data + período; devolve ISO com fuso -03:00 (manhã 08:00, tarde 13:00) ou null.
  async function pedirAgendamento(titulo, venda) {
    const fd = await modal(`
      <h3>${esc(titulo)}</h3>
      <p>${esc(venda.cliente_nome)} · ${esc(venda.cidade || '')} · ${esc(venda.plano_nome || '')}</p>
      <label class="campo">Data da instalação<input type="date" name="data" required value="${amanhaISO()}"></label>
      <label class="campo">Período<select name="periodo"><option value="08:00">Manhã · 8–12h</option><option value="13:00">Tarde · 13–17h</option></select></label>
    `);
    if (!fd) return null;
    return `${fd.get('data')}T${fd.get('periodo')}:00-03:00`;
  }

  // 0111: venda = OS aberta no portal — o nº do pedido É a OS (um ID só, gravado nas duas colunas).
  async function pedirPedidoBiometria(venda) {
    const fd = await modal(`
      <h3>Registrar a venda (OS aberta)</h3>
      <p>Venda é a OS aberta no portal da Nio — o nº do pedido é o número da OS. O banco confere também a viabilidade do portal e o crédito.</p>
      <label class="campo">Nº do pedido (OS)<input type="text" name="os" value="${esc(venda.nio_os || venda.nio_pedido || '')}" autocomplete="off"></label>
    `);
    if (!fd) return null;
    const os = String(fd.get('os') || '').trim();
    return { nio_pedido: os || null, nio_os: os || null };
  }

  // 13/11 (etapa 4a): uma lista só de motivos de saída — a da config_lead (0156), a mesma da ficha, da tela Leads e das contas do
  // funil. O porquê (sub-motivo) segue a decisão D4. Quem grava é a lead_sair (0157), nunca a tela.
  const SAIDA_SUBS = { recusou: ['preço', 'concorrente', 'momento', 'desistiu', 'outro'], ja_cliente_nio: ['cliente ativo', 'suporte'],
    nio_nao_instalou: ['inviabilidade', 'pendência sem solução', 'outro'],
    credito_negado: ['sem aprovação', 'só cartão, sem cartão'] };   // 18/11 (caso Maria Fernanda)
  const SAIDA_SO_VENDA = ['reprovado_biometria', 'nio_nao_instalou', 'venda_indevida_fraude'];
  let saidaCache = null;
  async function saidaLista() {
    if (saidaCache) return saidaCache;
    const { data, error } = await sb.from('config_lead').select('codigo, nome, ordem, volta, ajuda').eq('tipo', 'saida').order('ordem');
    if (error) return [];
    saidaCache = data || [];
    return saidaCache;
  }
  // A linha que a lead_sair grava na venda (motivo_saida = "Nome · porquê"), para quem precisa criar a venda já em Saída (Nova venda).
  async function saidaCampos(codigo, sub, volta, obs) {
    const k = (await saidaLista()).find((x) => x.codigo === codigo);
    if (!k) throw new Error(`Motivo de saída desconhecido: ${codigo}`);
    return { motivo_saida: k.nome + (sub ? ` · ${sub}` : '') + (obs ? ` — ${obs}` : ''), saida_motivo: k.codigo, saida_sub: sub || null, interesse_futuro_em: volta || null };
  }
  // 0402/0404 (L-377, L-29): a OS que morre sozinha na Nio (Aguardando Pagamento → Draft, ou Cancelado) não se cancela no portal.
  // Vale o estado traduzido OU o texto da Nio (leitura antiga ficou sem tradução). Devolve o status para o aviso, ou null.
  async function osMorreDe(vendaId) {
    try {
      const { data } = await sb.from('v_os_andamento').select('estado, status_ordem').eq('venda_id', vendaId).order('mudou_em', { ascending: false }).limit(1);
      const o = (data || [])[0];
      if (!o) return null;
      const txt = String(o.status_ordem || '').trim();
      return ['aguardando_pagamento', 'rascunho', 'cancelada'].includes(o.estado) || /^(draft|aguardando pagamento|cancelad)/i.test(txt) ? (txt || o.estado) : null;
    } catch (e) { return null; }   // sem a leitura da OS, a pergunta de sempre
  }
  const AVISO_OS_MORRE = (s) => /^draft|^cancelad/i.test(String(s))
    ? `O pedido na Nio já está em <b>${esc(s)}</b>: não foi pra frente e não precisa ser cancelado no portal.`
    : `O pedido na Nio está em <b>${esc(s)}</b>: não precisa (nem dá para) cancelar no portal. Sem o cartão cadastrado ele vira Draft sozinho em cerca de 48 h. Se o cliente pagar depois, a Live avisa.`;
  // Arrastar para Saída no Quadro: o mesmo formulário da ficha (motivo · porquê · volta · observação · cancelou no portal?).
  async function pedirSaida(venda, pre) {   // pre (0399): motivo já escolhido (ex.: 'recusou', sugerido na conversa)
    const lista = (await saidaLista()).filter((x) => x.codigo !== 'nao_contatar');
    if (!lista.length) { toast('A lista de motivos de saída não carregou. Tente de novo.', 'bad'); return null; }
    let aberto = !!(String(venda.nio_pedido || '').trim() || String(venda.nio_os || '').trim());
    // 0402 (L-377 e Miriam): OS em Aguardando Pagamento, Draft ou Cancelada não se cancela no portal — sem cartão ela vira Draft sozinha.
    const osMorre = aberto && venda.id ? await osMorreDe(venda.id) : null;
    if (osMorre) aberto = false;
    const amanha = somaDias(diaSP(), 1);
    const fd = await modal(`
      <h3>Saída: encerrar com motivo</h3>
      <p>${esc(venda.cliente_nome)} · o motivo vale para a tela Leads e para as contas do funil. ${dicaTxt(ajuda.saida_form)}</p>
      <label class="campo">Motivo<select name="motivo" required><option value="">Escolher…</option>${lista.map((x) => `<option value="${esc(x.codigo)}" data-ajuda="${esc(x.ajuda || '')}" data-volta="${esc(x.volta || '')}">${esc(x.nome)}</option>`).join('')}</select></label>
      <span class="nota-campo" data-saida-ajuda hidden></span>
      <div class="campo" data-saida-sub hidden><span>Porquê ${dicaTxt(ajuda.saida_sub)}</span><select name="sub" aria-label="Porquê"></select></div>
      <div class="campo"><span>Volta em (opcional) ${dicaTxt(ajuda.saida_volta)}</span><input type="date" name="volta" min="${amanha}" aria-label="Volta em"></div>
      <label class="campo">Observação (opcional)<input type="text" name="obs" maxlength="200"></label>
      ${aberto ? `<div class="campo"><span><b>Cancelou o pedido no portal?</b> ${dicaTxt(ajuda.saida_portal)}</span>
        <label class="check"><input type="radio" name="cancelou" value="sim" required> Sim, já cancelei no portal PAP</label>
        <label class="check"><input type="radio" name="cancelou" value="nao"> Ainda não — deixar a linha "Cancelar na Nio" na Live</label></div>` : ''}
      ${osMorre ? `<p class="nota-campo">${AVISO_OS_MORRE(osMorre)}</p>` : ''}
    `, (d) => {
      const sel = d.querySelector('[name=motivo]');
      const aj = d.querySelector('[data-saida-ajuda]');
      const box = d.querySelector('[data-saida-sub]');
      const sub = box.querySelector('select');
      const volta = d.querySelector('[name=volta]');
      sel.addEventListener('change', () => {
        const op = sel.selectedOptions[0];
        aj.hidden = !sel.value;
        aj.textContent = sel.value ? `${op.dataset.ajuda}${op.dataset.volta ? ` Volta: ${op.dataset.volta}.` : ''}` : '';
        const subs = SAIDA_SUBS[sel.value] || [];
        box.hidden = !subs.length;
        sub.innerHTML = subs.length ? `<option value="">Escolher…</option>${subs.map((x) => `<option>${esc(x)}</option>`).join('')}` : '';
        sub.required = sel.value === 'recusou';
        if (sel.value === 'fachada_nao_atendida' && !volta.value) { volta.value = somaDias(diaSP(), 90); volta.dataset.auto = '1'; }
        else if (sel.value !== 'fachada_nao_atendida' && volta.dataset.auto) { volta.value = ''; delete volta.dataset.auto; }
      });
      if (pre && [...sel.options].some((x) => x.value === pre)) { sel.value = pre; sel.dispatchEvent(new Event('change')); }
    });
    if (!fd) return null;
    return { motivo: fd.get('motivo'), sub: fd.get('sub') || null, volta: fd.get('volta') || null, obs: String(fd.get('obs') || '').trim() || null,
      cancelou: osMorre ? false : (aberto ? fd.get('cancelou') === 'sim' : null) };   // 0402: a porta exige a resposta com pedido aberto; aqui é "não cancelei" e o Conferir não cobra
  }

  // Muda o status; os campos extras exigidos por cada destino são pedidos antes.
  // O banco é a autoridade: a mensagem do RAISE do trigger volta como toast.
  async function moverStatus(venda, destino) {
    if (destino === venda.status) return false;
    let campos = { status: destino };
    if (destino === '1_vendido' && venda.status === '0_qualificado') {
      const extra = await pedirPedidoBiometria(venda);
      if (!extra) return false;
      campos = { ...campos, ...extra };
    } else if (destino === '2_aguardando_instalacao') {
      const quando = await pedirAgendamento('Registrar agendamento', venda);
      if (!quando) return false;
      campos.instalacao_agendada_para = quando;
    } else if (destino === 'saida') {
      // 13/11 (4a): a saída é sempre pela função (lead_sair) — a mesma da ficha. Nada de gravar status direto.
      const s = await pedirSaida(venda);
      if (!s) return false;
      const { data, error } = await sb.rpc('lead_sair', { p_conversa: null, p_venda: venda.id, p_motivo: s.motivo, p_sub: s.sub, p_volta: s.volta, p_obs: s.obs, p_cancelou_portal: s.cancelou });
      if (error) { toast(msgErro(error), 'bad'); return false; }
      toast(`${primeiroNome(venda.cliente_nome)} ${(data && data.resumo) || '→ Saída'}`, 'ok');
      return true;
    }
    // 18/11 (0295, fase 2 passo 3): a etapa não é mais gravada direto pela tela (o banco recusa). O Quadro não arrasta desde a 0089;
    // quem chegar aqui é mandado para a ficha, onde cada passo tem o seu botão (e o admin, ⋯ › Mover para, com o motivo).
    void campos;
    toast('A etapa só anda pelos botões da ficha (ou, para o admin, ⋯ › Mover para, com o motivo).', 'bad');
    return false;
  }

  // ---------- dados comuns ----------
  async function carregarUsuarios() {
    const { data } = await sb.from('usuarios').select('id, nome, perfil').eq('ativo', true).neq('perfil', 'agencia').order('nome');   // 0361: a agência não é do time
    return data || [];
  }
  function preencherSelect(sel, valores, rotuloTodos) {
    sel.innerHTML = `<option value="">${esc(rotuloTodos)}</option>` +
      valores.map(([v, r]) => `<option value="${esc(v)}">${esc(r)}</option>`).join('');
  }

  // ---------- padrão de telas (04/11): período, KPIs, abas, ordenação, etapa, gaveta ----------
  const pad2 = (n) => String(n).padStart(2, '0');
  // São Paulo não tem horário de verão desde 2019: meia-noite local = 03:00 UTC.
  const inicioDiaSP = (dia) => new Date(`${dia}T00:00:00-03:00`);
  const somaDias = (dia, n) => { const d = new Date(`${dia}T12:00:00-03:00`); d.setUTCDate(d.getUTCDate() + n); return diaSP(d); };
  const PERIODOS = [['hoje', 'Hoje'], ['7', 'Últimos 7 dias'], ['mes', 'Este mês'], ['mesant', 'Mês passado'], ['tudo', 'Tudo'], ['custom', 'Período…']];
  // Período → {inicio, fim} (Date, fim exclusivo = 00:00 do dia seguinte ao último) + {de, ate} (AAAA-MM-DD), em America/Sao_Paulo.
  // "tudo" (ou datas vazias no Período…) devolve null na ponta aberta.
  function periodo(valor, de, ate) {
    const hoje = diaSP();
    let a = null, b = null;
    if (valor === 'hoje') { a = hoje; b = hoje; }
    else if (valor === '7') { a = somaDias(hoje, -6); b = hoje; }
    else if (valor === 'mes') { a = `${hoje.slice(0, 8)}01`; b = hoje; }
    else if (valor === 'mesant') {
      const primeiro = `${hoje.slice(0, 8)}01`;
      b = somaDias(primeiro, -1);
      a = `${b.slice(0, 8)}01`;
    } else if (valor === 'custom') { a = de || null; b = ate || null; }
    return { valor, de: a, ate: b, inicio: a ? inicioDiaSP(a) : null, fim: b ? inicioDiaSP(somaDias(b, 1)) : null };
  }
  const noPeriodo = (v, p) => {
    if (!p || (!p.inicio && !p.fim)) return true;
    if (!v) return false;
    const t = new Date(v).getTime();
    return (!p.inicio || t >= p.inicio.getTime()) && (!p.fim || t < p.fim.getTime());
  };
  // Seletor de Período (Hoje · 7 dias · Este mês · Mês passado · Tudo · Período… com de/até). Devolve {valor() → periodo, el}.
  function filtroPeriodo(el, { padrao = 'mes', aoMudar } = {}) {
    el.classList.add('periodo');
    el.innerHTML = `<select class="sel" aria-label="Período">${PERIODOS.map(([v, t]) => `<option value="${v}" ${v === padrao ? 'selected' : ''}>${t}</option>`).join('')}</select>
      <span class="datas" hidden><input class="sel" type="date" aria-label="De"> até <input class="sel" type="date" aria-label="Até"></span>`;
    const sel = el.querySelector('select');
    const datas = el.querySelector('.datas');
    const [de, ate] = el.querySelectorAll('input');
    const valor = () => periodo(sel.value, de.value, ate.value);
    sel.addEventListener('change', () => {
      datas.hidden = sel.value !== 'custom';
      if (sel.value === 'custom' && !de.value && !ate.value) { const h = diaSP(); de.value = `${h.slice(0, 8)}01`; ate.value = h; }
      if (aoMudar) aoMudar(valor());
    });
    [de, ate].forEach((i) => i.addEventListener('change', () => aoMudar && aoMudar(valor())));
    return { el, valor, get rotulo() { return sel.options[sel.selectedIndex].text; } };
  }

  // Cartão de KPI: {rot, val, de (meta), nota, pct (0–100, barra), cls (warn/bad), dica (texto do ⓘ)}.
  function kpi({ rot, val, de, nota, pct, cls, dica: d }) {
    return `<div class="kpi ${cls || ''}">
      <span class="rot">${esc(rot)}${d ? dicaTxt(d) : ''}</span>
      <span class="val">${val}${de != null ? ` <small>/ ${esc(de)}</small>` : ''}</span>
      ${pct != null ? `<div class="barra"><i style="width:${Math.max(0, Math.min(100, pct))}%"></i></div>` : ''}
      ${nota ? `<span class="nota">${nota}</span>` : ''}
    </div>`;
  }

  // Abas em pílula: itens [{id, nome, n, alerta}]. aoEscolher(id) ao clicar.
  function abasPilulas(el, itens, ativa, aoEscolher) {
    el.classList.add('abas', 'pilulas');
    el.setAttribute('role', 'tablist');
    el.innerHTML = itens.map((a) => `<button type="button" role="tab" class="aba${a.alerta ? ' alerta' : ''}${a.cls ? ` ${a.cls}` : ''}${a.id === ativa ? ' ativa' : ''}"${a.dica ? ` title="${esc(a.dica)}"` : ''}
      aria-selected="${a.id === ativa}" data-aba="${esc(a.id)}">${esc(a.nome)}<b>${fmtNum(a.n)}</b></button>`).join('');
    if (!el.dataset.ligado) {
      el.dataset.ligado = '1';
      el.addEventListener('click', (ev) => { const b = ev.target.closest('[data-aba]'); if (b && el._aoEscolher) el._aoEscolher(b.dataset.aba); });
    }
    el._aoEscolher = aoEscolher;
  }

  // Ordenação por coluna: <th data-ord="chave">. estado = {chave, dir (1 ↑ · -1 ↓)}; aoMudar() redesenha.
  function ligarOrdenacao(thead, estado, aoMudar) {
    const setas = () => thead.querySelectorAll('th[data-ord]').forEach((th) => {
      let s = th.querySelector('.seta');
      if (!s) { s = document.createElement('span'); s.className = 'seta'; th.appendChild(s); }
      const on = th.dataset.ord === estado.chave;
      s.textContent = on ? (estado.dir > 0 ? '↑' : '↓') : '↕';
      th.setAttribute('aria-sort', on ? (estado.dir > 0 ? 'ascending' : 'descending') : 'none');
    });
    thead.addEventListener('click', (ev) => {
      const th = ev.target.closest('th[data-ord]');
      if (!th) return;
      if (estado.chave === th.dataset.ord) estado.dir = -estado.dir;
      else { estado.chave = th.dataset.ord; estado.dir = th.dataset.dir === 'desc' ? -1 : 1; }
      setas();
      aoMudar();
    });
    setas();
  }
  // Ordena uma cópia; vazio sempre no fim. chaves = {coluna: (item) => valor}.
  function ordenar(lista, chaves, estado) {
    const f = chaves[estado.chave];
    if (!f) return lista.slice();
    return lista.slice().sort((a, b) => {
      const x = f(a), y = f(b);
      const vx = x == null || x === '', vy = y == null || y === '';
      if (vx || vy) return vx === vy ? 0 : vx ? 1 : -1;
      const c = typeof x === 'string' ? x.localeCompare(y, 'pt-BR', { sensitivity: 'base' }) : x - y;
      return c * estado.dir;
    });
  }

  // Pílula da etapa (uma por linha) e "próximo passo" ({txt, nivel: bad | warn | ok | dim}).
  const pilulaEtapa = (x) => { const e = etapaDe(x); return `<span class="pill ${e.id}">${esc(e.nome)}</span>`; };
  const proxPasso = (p) => (p && p.txt ? `<span class="prox ${p.nivel || 'ok'}">${esc(p.txt)}</span>` : '<span class="prox dim">—</span>');
  // ---------- próximo passo da venda (Vendas, Instalações, Painel e ficha usam daqui) ----------
  // {txt, nivel, acao (entra em "Precisam de ação"), resolver (o formulário da ficha que resolve o passo)}.
  // Sinais do banco: horas_sem_agendamento, biometria_em, nio_pendencia_*, dfv_ok, docs_prazo_em, nio_venda_valida e o
  // último contato (contatos_cliente, ou a entrada quando não há nenhum). ultimoContatoEm = data do último contato ou null.
  const ATIVAS_INST = ['1_vendido', '2_aguardando_instalacao', '3_instalado'];
  // ---------- pendência com terceiro (0064) ----------
  // Os motivos vêm de config_motivos_pendencia; aqui só o rótulo de "quem destrava" (enum do banco).
  const QUEM_DESTRAVA = { nio: 'Nio', rogerio: 'Rogério', cliente: 'cliente', interno: 'nosso time' };
  const RESULTADO_PENDENCIA = { destravou: 'Destravou', saida: 'Virou Saída', cancelada: 'Cancelada' };
  const diaCurto = (iso) => (iso ? `${fmtDiaSemana(`${String(iso).slice(0, 10)}T12:00:00-03:00`)} ${fmtDiaISO(iso).slice(0, 5)}` : '—');
  // v = linha da v_funil (colunas pend_*). null = sem pendência aberta (ou venda em Saída).
  function pendencia(v) {
    if (!v || !v.pend_id || v.status === 'saida') return null;
    const r = String(v.pend_revisar_em || '').slice(0, 10);
    return {
      id: v.pend_id, motivo: v.pend_motivo, nome: v.pend_motivo_nome || v.pend_motivo, quem: v.pend_quem,
      quemTxt: QUEM_DESTRAVA[v.pend_quem] || v.pend_quem || '—', descricao: v.pend_descricao, desde: v.pend_desde,
      revisar_em: r, revisoes: Number(v.pend_revisoes || 0), saida_sugerida: v.pend_saida_sugerida,
      vencida: !!r && r <= diaSP(), diaTxt: diaCurto(r),
    };
  }
  function proximoPasso(v, ultimoContatoEm) {
    const hoje = diaSP();
    const dd = (x) => fmtData(x);
    if (v.status === 'saida') {
      const volta = v.interesse_futuro_em ? ` · volta ${fmtDiaISO(v.interesse_futuro_em).slice(0, 5)}` : '';
      return { txt: `${v.motivo_saida || 'Encerrada'}${volta}`, nivel: 'dim' };
    }
    if (v.nio_venda_valida === false) return { txt: 'Nio marcou a venda como inválida', nivel: 'bad', acao: true, resolver: 'invalida' };
    if ((v.nio_pendencia_cod || v.nio_pendencia_desc) && ATIVAS_INST.includes(v.status)) {
      return { txt: `Pendência Nio · ${[v.nio_pendencia_cod, v.nio_pendencia_desc].filter(Boolean).join(' · ')}`.slice(0, 70), nivel: 'bad', acao: true, resolver: 'reagendar' };
    }
    // 0064 (08/11): pendência com terceiro ("Em espera"). A venda fica na etapa; enquanto a data de revisão não chega o selo é
    // neutro e a venda SAI de "Precisam de ação"; na data (ou depois) vira vermelho e volta a contar — para todos.
    const pe = pendencia(v);
    if (pe) {
      const adiada = pe.revisoes >= 2 ? ` · ⚠️ adiada ${pe.revisoes}×` : '';
      if (pe.vencida) {
        const era = pe.revisar_em < hoje ? ` (era ${pe.diaTxt})` : '';
        return { txt: `⏰ Revisar hoje: ${pe.nome} · ${pe.quemTxt}${era}${adiada}`, nivel: 'bad', acao: true, espera: true, vencida: true, resolver: 'pendencia' };
      }
      return { txt: `⏸ Aguardando ${pe.quemTxt} · ${pe.nome} · revisar ${pe.diaTxt}${adiada}`, nivel: 'espera', espera: true, resolver: 'pendencia' };
    }
    // Venda de parceiro (prompt 25): a conferência de qualidade vem antes de qualquer outro passo. Enquanto não estiver aprovada o
    // banco não deixa passar de Qualificado (trigger vendas_antes_conferencia); aqui só dizemos o que fazer e até quando.
    if (v.origem === 'parceiro_pap' && v.status === '0_qualificado' && v.conferencia_status && v.conferencia_status !== 'aprovada') {
      if (v.conferencia_status === 'pendente') {
        const prazo = v.conferencia_prazo_ate ? new Date(v.conferencia_prazo_ate) : null;
        if (!prazo) return { txt: 'Conferir a venda do parceiro', nivel: 'warn', acao: true, resolver: 'conferencia' };
        if (prazo.getTime() < Date.now()) return { txt: `Conferência atrasada · era até ${diaSP(prazo) === hoje ? fmtHora(prazo) : fmtDataHora(prazo)}`, nivel: 'bad', acao: true, resolver: 'conferencia' };
        return { txt: `Conferir até ${diaSP(prazo) === hoje ? fmtHora(prazo) : fmtDataHora(prazo)}`, nivel: diaSP(prazo) === hoje ? 'warn' : 'ok', acao: true, resolver: 'conferencia' };
      }
      if (v.conferencia_status === 'devolvida') return { txt: `Devolvida ao parceiro · ${MOTIVOS_CONFERENCIA[v.conferencia_motivo] || 'motivo'}`.slice(0, 70), nivel: 'dim' };
      if (v.conferencia_status === 'reprovada') return { txt: `Reprovada na conferência · ${MOTIVOS_CONFERENCIA[v.conferencia_motivo] || 'motivo'}`.slice(0, 70), nivel: 'dim' };
    }
    switch (v.status) {
      case '0_qualificado': {
        // 0089: etapa 2 LEAD QUALIFICADO (sem pedido) → viabilidade → pedido. Etapa 3 PEDIDO · BIOMETRIA (com pedido) → biometria
        // validada → abrir a OS (é ela que faz a venda contar, 0096); agendar é o passo seguinte. Mesmos textos da v_jornada.
        if (!naBiometria(v)) {
          if (v.credito_resultado === 'negado') return { txt: 'Crédito negado · pedir outro CPF (pendência) ou encerrar', nivel: 'bad', acao: true, resolver: 'saida' };
          if (!portalViavel(v)) {
            if (['sem_viabilidade', 'nao_encontrado', 'posse'].includes(v.nio_viab_resultado)) {
              return { txt: `Portal: ${VIAB_NIO[v.nio_viab_resultado].toLowerCase()} · conferir no DFV: endereço viável a até 200 m → formulário da Nio + pendência`, nivel: 'warn', acao: true, resolver: 'viab' };
            }
            return { txt: 'Consultar a viabilidade no portal', nivel: 'warn', acao: true, resolver: 'viab' };
          }
          if (v.credito_resultado === 'pendente') return { txt: 'Crédito pendente na Nio · conferir no portal e gravar o resultado', nivel: 'warn', acao: true, resolver: 'credito' };
          return { txt: 'Viável · rodar o crédito no portal e gravar o resultado', nivel: 'warn', acao: true, resolver: 'credito' };
        }
        const desdeLink = v.biometria_link_enviado_em || v.nio_pedido_em || v.credito_em;
        const hBio = desdeLink ? (Date.now() - new Date(desdeLink)) / 3600000 : null;
        if (v.biometria_status === 'validada') {
          const h = v.biometria_validada_em ? (Date.now() - new Date(v.biometria_validada_em)) / 3600000 : null;
          return { txt: `Biometria validada · abrir a OS no portal (prazo ${Number(v.prazo_agendar_horas ?? 4)} h)${h != null ? ` · há ${fmtHoras(h)}` : ''}`, nivel: 'bad', acao: true, resolver: 'os' };
        }
        if (v.credito_resultado === 'negado') return { txt: 'Crédito negado · pedir outro CPF (pendência) ou encerrar', nivel: 'bad', acao: true, resolver: 'bio_status' };
        if (v.biometria_status === 'com_risco') return { txt: 'Biometria com risco · conferir no portal', nivel: 'warn', acao: true, resolver: 'bio_status' };
        if (hBio != null && hBio > 72) return { txt: `Link da biometria há ${fmtHoras(hBio)} · ligar para o cliente`, nivel: 'bad', acao: true, resolver: 'bio_status' };
        if (hBio != null && hBio > 24) return { txt: `Link da biometria há ${fmtHoras(hBio)} · lembrar o cliente pela conversa`, nivel: 'warn', acao: true, resolver: 'bio_status' };
        return { txt: `Esperando a biometria do cliente${hBio != null ? ` · link da Nio há ${fmtHoras(hBio)}` : ''}`, nivel: 'espera', espera: true, resolver: 'bio_status' };
      }
      case '1_vendido':
      case '2_aguardando_instalacao': {
        // 0096: etapa 4 ATIVAÇÃO/AGENDA. OS aberta sem data → agendar (4 h da biometria). Depois só volta com a data passada sem baixa.
        const q = v.instalacao_agendada_para;
        if (!q) {
          const b = v.biometria_validada_em || v.vendido_em;
          const h = b ? (Date.now() - new Date(b)) / 3600000 : null;
          return { txt: `OS aberta · agendar a instalação (prazo ${Number(v.prazo_agendar_horas ?? 4)} h)${h != null ? ` · há ${fmtHoras(h)}` : ''}`, nivel: 'bad', acao: true, resolver: 'agendar' };
        }
        const d = diaSP(q), j = janela(q);
        if (d < hoje) return { txt: `Instalação era ${dd(q)} e a Nio não deu baixa · conferir no portal`, nivel: 'warn', acao: true, resolver: 'reagendar' };
        if (d === hoje) return { txt: `Instalação hoje · ${j} · com a Nio`, nivel: 'ok', resolver: 'reagendar' };
        if (d === somaDias(hoje, 1)) return { txt: `Instalação amanhã · ${j} · com a Nio`, nivel: 'ok', resolver: 'reagendar' };
        return { txt: `Instalação ${dd(q)} · ${j} · com a Nio`, nivel: 'ok', resolver: 'reagendar' };
      }
      case '3_instalado': {
        if (!v.docs_entregues_em && v.docs_prazo_em) {
          const dias = (new Date(v.docs_prazo_em) - Date.now()) / 86400000;
          if (dias < 0) return { txt: `Documentos à Nio atrasados · prazo era ${dd(v.docs_prazo_em)}`, nivel: 'bad', acao: true, resolver: 'docs' };
          return { txt: `Documentos à Nio · prazo ${dd(v.docs_prazo_em)} (15 dias)`, nivel: 'warn', acao: true, resolver: 'docs' };
        }
        return { txt: 'Instalada · conta na meta', nivel: 'ok' };
      }
      case '4_ativo_provisorio':
      case '5_comissao_firme': {
        if (v.status === '4_ativo_provisorio' && !v.docs_entregues_em && v.docs_prazo_em) {   // 0153: o OSAB leva direto ao 4 — o prazo dos documentos não pode sumir
          const dias = (new Date(v.docs_prazo_em) - Date.now()) / 86400000;
          if (dias < 0) return { txt: `Documentos à Nio atrasados · prazo era ${dd(v.docs_prazo_em)}`, nivel: 'bad', acao: true, resolver: 'docs' };
          return { txt: `Documentos à Nio · prazo ${dd(v.docs_prazo_em)} (15 dias)`, nivel: 'warn', acao: true, resolver: 'docs' };
        }
        const b = v.ativado_em || v.instalado_em;
        return { txt: b ? `Instalada · ativa desde ${dd(b)}` : 'Instalada · ativa', nivel: 'ok' };
      }
      default: return { txt: '', nivel: 'dim' };
    }
  }
  // ---------- faixa "primeira venda" (onda 2.1, 09/11) ----------
  // Em que passo a venda está parada, desde quando e se passou do prazo do contrato. Prazos vêm de config_regras
  // (prazo_agendar_horas, prazo_docs_dias); os números abaixo são só o padrão se a config não carregar.
  const PARADAS = [
    { id: 'qualificado', nome: 'Lead qualificado', dica: 'Etapa 2 · ainda NÃO é venda: falta a viabilidade do portal e o crédito aprovado' },
    { id: 'agendamento', nome: 'OS e agenda', dica: 'Etapa 3 · crédito aprovado: no portal forma de pagamento, agenda e OS — gravar a OS e a data (a venda conta)' },
    { id: 'biometria', nome: 'Biometria', dica: 'Etapa 4 · OS aberta (venda): esperando o cliente fazer a biometria (link automático da Nio)' },
    { id: 'agendar', nome: 'Agendar', dica: 'Etapa 4 · OS gravada sem data: gravar a agenda do portal' },
    { id: 'instalacao', nome: 'Ativação/Agenda', dica: 'Etapa 4 · instalação agendada: esperando o técnico / a baixa da Nio no OSAB' },
    { id: 'instalada', nome: 'Instalada · docs', dica: 'Etapa 5 · instalada, documentos à Nio pendentes — contrato: 15 dias' },
  ];
  function paradaDe(v, regras = {}) {
    if (!v || v.status === 'saida') return null;
    const hAg = Number(regras.prazo_agendar_horas ?? 4);
    const dDocs = Number(regras.prazo_docs_dias ?? 15);
    const horas = (desde) => (desde ? (Date.now() - new Date(desde)) / 3600000 : null);
    switch (v.status) {
      case '0_qualificado': {
        if (!naBiometria(v)) return { id: 'qualificado', desde: v.criado_em };
        // 0247: crédito aprovado → biometria (link da Nio) → aprovada → OS. Biometria pendente conta do link (72 h).
        if (['pendente', 'com_risco'].includes(v.biometria_status)) {
          const dBio = v.biometria_link_enviado_em || v.credito_em || v.criado_em;
          return { id: 'biometria', desde: dBio, atrasada: horas(dBio) > 72, prazo: '72 h' };
        }
        const desde = v.biometria_validada_em || v.credito_em || v.nio_pedido_em || v.criado_em;
        return { id: 'agendamento', desde, atrasada: horas(desde) > 2, prazo: '2 h' };
      }
      case '1_vendido':
      case '2_aguardando_instalacao': {
        if (['pendente', 'com_risco'].includes(v.biometria_status)) {
          const desde = v.biometria_link_enviado_em || v.nio_os_em || v.vendido_em || v.criado_em;
          return { id: 'biometria', desde, atrasada: horas(desde) > 72, prazo: '72 h' };
        }
        if (!v.instalacao_agendada_para) {
          const desde = v.biometria_validada_em || v.vendido_em || v.criado_em;
          return { id: 'agendar', desde, atrasada: horas(desde) > hAg, prazo: `${hAg} h` };
        }
        return { id: 'instalacao', desde: v.agendamento_registrado_em || v.vendido_em || v.criado_em };
      }
      case '3_instalado': {
        if (v.docs_entregues_em || !v.instalado_em) return null;
        return { id: 'instalada', desde: v.instalado_em, atrasada: horas(v.instalado_em) > dDocs * 24, prazo: `${dDocs} dias` };
      }
      default: return null;
    }
  }
  // ---------- ficha única · fase 1 (onda 3.1, 0076): selos de aviso, nada bloqueia ----------
  // r = retorno de ficha_avisos() ({bloquear, selos:[{tipo, nivel, texto, venda_id?, conversa_id?}]}). ignorar = id da venda aberta.
  const ICONE_SELO = { duplicado: '⚠️', saida: '↩️', dfv: '🏠', telefone: '📱' };
  function selosFicha(r, { ignorar } = {}) {
    const selos = ((r && r.selos) || []).filter((s) => !ignorar || s.venda_id !== ignorar);
    if (!selos.length) return '';
    return `<div class="selos-ficha" role="note" aria-label="Avisos de ficha única">${selos.map((s) => {
      const alvo = s.venda_id ? `#venda=${esc(s.venda_id)}` : s.conversa_id ? `mari.html?conversa=${esc(s.conversa_id)}` : '';
      const corpo = `${ICONE_SELO[s.tipo] || '⚠️'} ${esc(s.texto)}`;
      return alvo ? `<a class="selo-ficha ${esc(s.nivel || 'warn')}" href="${alvo}" title="Abrir">${corpo}</a>`
        : `<span class="selo-ficha ${esc(s.nivel || 'warn')}">${corpo}</span>`;
    }).join('')}<span class="selo-ficha-nota">Só aviso — nada foi bloqueado. Confira antes do pedido (recompra = multa R$ 500; cliente/endereço já Nio = estorno 100 %).</span></div>`;
  }
  // "há 3h05" / "há 2 dias" (para "a mais antiga está parada há …").
  // 13/11 (Ricardo): atalho do operador nas telas. Leva CEP, número e CPF do lead para a Consulta de cobertura SEM pôr dado
  // pessoal na URL: vai por uma chave de uso único no navegador (lida e apagada pela tela Cobertura, vale 2 min).
  async function consultarOperador({ vendaId, conversaId }) {
    const aba = window.open('about:blank', '_blank');   // abre já, dentro do clique (senão o navegador bloqueia)
    let lead = null;
    try {
      if (vendaId) {
        const { data } = await sb.from('vendas').select('cliente_nome, cep, numero, complemento, cliente_cpf_cnpj').eq('id', vendaId).maybeSingle();
        if (data) lead = { nome: data.cliente_nome, cep: data.cep, numero: data.numero, complemento: data.complemento, cpf: data.cliente_cpf_cnpj, vendaId };
      }
      if (!lead && conversaId) {
        const { data } = await sb.from('mari_conversas').select('nome_contato, cep, numero, complemento, dados').eq('id', conversaId).maybeSingle();
        if (data) lead = { nome: (data.dados && data.dados.nome) || data.nome_contato, cep: data.cep, numero: data.numero, complemento: data.complemento, cpf: data.dados && data.dados.cpf, conversaId };
      }
    } catch (e) { /* abre a tela vazia */ }
    try { localStorage.setItem('niogen.cobertura.lead', JSON.stringify({ ...(lead || {}), em: Date.now() })); } catch (e) { /* */ }
    if (aba) aba.location.href = 'cobertura.html#lead'; else location.href = 'cobertura.html#lead';
    if (!lead || !soDigitos(lead.cep)) toast('Este lead ainda não tem CEP: a consulta abriu vazia.', 'bad');
  }
  document.addEventListener('click', (ev) => {
    const b = ev.target.closest && ev.target.closest('[data-operador]');
    if (!b) return;
    ev.preventDefault(); ev.stopPropagation();
    consultarOperador({ vendaId: b.dataset.venda || null, conversaId: b.dataset.conversa || null });
  }, true);
  const botaoOperador = ({ vendaId, conversaId }, rotulo = '⌖ Consultar') => ((vendaId || conversaId)
    ? `<button type="button" class="btn btn-sm btn-ghost" data-operador ${vendaId ? `data-venda="${esc(vendaId)}"` : `data-conversa="${esc(conversaId)}"`} title="${esc(ajuda.op_consultar)}">${rotulo}</button>` : '');

  const haQuanto = (desde) => {
    if (!desde) return '—';
    const h = Math.max(0, (Date.now() - new Date(desde)) / 3600000);
    return h < 48 ? fmtHoras(h) : `${Math.floor(h / 24)} dias`;
  };
  // Último contato por venda (contatos_cliente ordenado do mais novo para o mais velho) → {venda_id: em}.
  function ultimosContatos(linhas) {
    const m = {};
    (linhas || []).forEach((c) => { if (!m[c.venda_id]) m[c.venda_id] = c.em; });
    return m;
  }
  // Abre a ficha da venda em gaveta (se a tela carregou o ficha.js) ou cai na página cheia.
  function abrirVenda(id, novaAba) {
    if (!id) return;
    if (novaAba) { window.open(`${location.pathname}${location.search}#venda=${id}`, '_blank'); return; }
    if (window.NGFicha) window.NGFicha.abrir(id);
    else location.href = `venda.html?id=${id}`;
  }

  // Entrou: hoje / ontem / DD/MM.
  function quando(v) {
    if (!v) return '—';
    const d = diaSP(v), h = diaSP();
    return d === h ? 'hoje' : d === somaDias(h, -1) ? 'ontem' : fmtData(v);
  }

  // Gaveta lateral (direita, até 560 px; tela cheia no celular). Fecha com ×/[data-fechar], Esc ou clique fora.
  const gaveta = (() => {
    let atual = null, veu = null, antesFoco = null, aoFechar = null;
    function abrir(alvo, opts = {}) {
      const el = typeof alvo === 'string' ? document.getElementById(alvo) : alvo;
      if (!el) return;
      if (atual && atual !== el) fechar();
      if (!veu) {
        veu = document.createElement('div');
        veu.className = 'gaveta-veu';
        veu.addEventListener('click', () => fechar());
        document.body.appendChild(veu);
      }
      antesFoco = document.activeElement;
      atual = el;
      aoFechar = opts.aoFechar || null;
      el.querySelectorAll('[data-fechar]').forEach((b) => { b.onclick = () => fechar(); });
      el.setAttribute('role', 'dialog');
      el.setAttribute('aria-modal', 'true');
      el.removeAttribute('aria-hidden');
      el.classList.add('aberta');
      veu.classList.add('aberto');
      document.body.classList.add('gaveta-on');
      if (opts.foco !== false) setTimeout(() => { const f = el.querySelector('[autofocus]') || el.querySelector('.g-corpo input, .g-corpo select'); if (f) f.focus({ preventScroll: true }); }, 280);
    }
    function fechar() {
      if (!atual) return;
      const el = atual, cb = aoFechar;
      atual = null;
      aoFechar = null;
      el.classList.remove('aberta');
      el.setAttribute('aria-hidden', 'true');
      if (veu) veu.classList.remove('aberto');
      document.body.classList.remove('gaveta-on');
      if (antesFoco && antesFoco.focus) antesFoco.focus({ preventScroll: true });
      if (cb) cb();
    }
    document.addEventListener('keydown', (ev) => {
      if (ev.key === 'Escape' && atual && !document.querySelector('dialog[open]') && !document.querySelector('.dica-pop')) fechar();
    });
    return { abrir, fechar, get aberta() { return !!atual; } };
  })();

  // ---------- bolinhas da cadência (prompt 28, 07/11) ----------
  // Acesa = enviada (data) · piscando = próxima (dia e hora) · apagada = futura. Ao passar o mouse, o TEXTO exato:
  // enviada = mari_turnos com tags.cadencia · próxima = v_mari_cadencia.texto (0050) · futura = corpo do template.
  let tplCache = null;
  async function tplCadencia() {
    if (tplCache) return tplCache;
    const { data, error } = await sb.from('config_templates_waba').select('nome, corpo');
    if (error) return {};
    tplCache = Object.fromEntries((data || []).map((t) => [t.nome, t.corpo || '']));
    return tplCache;
  }
  const renderTpl = (corpo, params) => (corpo ? String(corpo).replace(/\{\{(\d+)\}\}/g, (m, n) => {
    const p = (params || [])[Number(n) - 1];
    return p == null || p === '' ? '…' : String(p);
  }) : '');
  // {{1}} igual ao banco (mari_cadencia_nome): 1º nome só se confiável; senão "tudo bem".
  const nomeCadencia = (nome) => {
    const p = String(nome || '').trim().split(/\s+/)[0];
    return p ? p.charAt(0).toUpperCase() + p.slice(1).toLowerCase() : 'tudo bem';
  };
  // turnos da Mari com tags.cadencia → { passo: { em, texto } } (o último de cada passo)
  const cadEnviados = (turnos) => Object.fromEntries((turnos || [])
    .filter((t) => t.tags && t.tags.cadencia)
    .map((t) => [t.tags.cadencia, { em: t.created_at, texto: t.texto, simulado: !!t.tags.simulado }]));
  // passos: [{ cod, rot }] · proximo: { cod, em, texto, bloqueio } · futuros: { cod: texto }
  function cadBolinhas(passos, { enviados = {}, proximo = null, futuros = {} } = {}) {
    const itens = passos.map(({ cod, rot }) => {
      const env = enviados[cod];
      let cls; let tit;
      if (env) {
        cls = 'on';
        tit = `${rot} · enviada ${fmtDataHora(env.em)}${env.simulado ? ' (simulado)' : ''}\n\n${env.texto || '(sem texto gravado)'}`;
      } else if (proximo && proximo.cod === cod) {
        cls = 'prox';
        const quando = proximo.em ? ` · ${fmtDiaSemana(proximo.em)} ${fmtDataHora(proximo.em)}` : '';
        const bloq = proximo.bloqueio && proximo.bloqueio !== 'aguardando' ? `\n(${proximo.bloqueio})` : '';
        tit = `${rot} · próxima${quando}${bloq}\n\n${proximo.texto || futuros[cod] || 'O texto exato aparece quando o banco tiver a migration 0050.'}`;
      } else {
        cls = 'off';
        tit = `${rot} · futura\n\n${futuros[cod] || 'O texto depende da etapa da conversa na hora do envio.'}`;
      }
      return `<span class="cad-b ${cls}" title="${esc(tit)}" tabindex="0">${esc(cod)}</span>`;
    });
    return `<span class="cad-bolas com-ajuda" aria-label="Cadência da Mari">${itens.join('')}</span>`;
  }

  // ---------- 10 bolinhas das faturas do M-10 (10/11: uma regra só — Adimplência e ficha) ----------
  // Fatura: {nr, vencimento, pagamento, valor, situacao: paga | aberta | sem_cobranca}. Bolinha:
  // paga (verde) · ate15 (amarela, em aberto 1–15 d) · mais15 (vermelha, em aberto > 15 d) · avencer (cinza) · futura (não emitida).
  // Contrato: inadimplente = fatura em aberto > 15 d do vencimento → perde o M-10.
  const LIMITE_M10 = 15;
  const N_FATURAS = 10;
  function faturaEstado(f, hoje = diaSP()) {
    if (!f) return { cls: 'futura', atraso: 0 };
    const venc = String(f.vencimento).slice(0, 10);
    if (f.situacao === 'paga' || f.situacao === 'sem_cobranca' || f.pagamento) {
      const pg = f.pagamento ? String(f.pagamento).slice(0, 10) : null;
      return { cls: 'paga', atraso: 0, pagoCom: pg ? Math.max(0, diasEntre(`${venc}T12:00:00-03:00`, `${pg}T12:00:00-03:00`)) : 0 };
    }
    const atraso = diasEntre(`${venc}T12:00:00-03:00`, `${hoje}T12:00:00-03:00`);
    if (atraso <= 0) return { cls: 'avencer', atraso: 0, faltam: -atraso };
    return { cls: atraso > LIMITE_M10 ? 'mais15' : 'ate15', atraso };
  }
  // faturas (jsonb da v_adimplencia) → [{ n, f, e }] das faturas 1–10
  function faturasBolas(faturas, hoje = diaSP()) {
    const porNr = Object.fromEntries((faturas || []).map((f) => [f.nr, f]));
    const bolas = [];
    for (let n = 1; n <= N_FATURAS; n++) bolas.push({ n, f: porNr[n], e: faturaEstado(porNr[n], hoje) });
    return bolas;
  }
  function faturaDica(b) {
    if (!b.f) return `Fatura ${b.n} · ainda não emitida`;
    const venc = fmtDiaISO(String(b.f.vencimento).slice(0, 10));
    if (b.e.cls === 'paga') return `Fatura ${b.n} · venc. ${venc} · ${b.f.situacao === 'sem_cobranca' ? 'sem cobrança' : `paga${b.f.pagamento ? ' ' + fmtDiaISO(String(b.f.pagamento).slice(0, 10)) : ''}`}${b.e.pagoCom ? ` (${b.e.pagoCom} d depois do vencimento)` : ''}`;
    if (b.e.cls === 'avencer') return `Fatura ${b.n} · vence ${venc}${b.e.faltam != null ? ` (em ${b.e.faltam} d)` : ''}`;
    return `Fatura ${b.n} · venc. ${venc} · em aberto há ${b.e.atraso} d`;
  }
  const faturasBolinhas = (bolas, rotulo) => `<span class="fat10" aria-label="${esc(rotulo || `${bolas.filter((b) => b.e.cls === 'paga').length} de ${N_FATURAS} faturas pagas`)}">${bolas.map((b) =>
    `<i class="${b.e.cls}${b.e.pagoCom > LIMITE_M10 ? ' tarde' : ''}" title="${esc(faturaDica(b))}"></i>`).join('')}</span>`;

  // ---------- 0117: 🔥 oportunidades do canal parceiro (Parceiros PAP e Live) ----------
  // P1 perto do degrau · P2 parado · P3 garantia em risco · P4 conferência atrasada · P5 cadastro esperando. Não é obrigação
  // (fora do contador): "Mandar mensagem" abre o wa.me do parceiro com o texto sugerido e registra "enviada"; "Agora não"
  // some por config_regras.parceiro_oportunidades.dispensa_horas. Nada é enviado sozinho.
  async function oportunidadesCanal() {
    const { data, error } = await memo('op_canal', () => compartilhado('op_canal', () => sb.rpc('parceiro_oportunidades_abertas')));
    return error ? { erro: msgErro(error), lista: [] } : { lista: data || [] };
  }
  function opCanalLinha(o, base = '') {
    const zap = o.whatsapp ? `https://wa.me/${soDigitos(o.whatsapp)}${o.texto_sugerido ? `?text=${encodeURIComponent(o.texto_sugerido)}` : ''}` : null;
    const dados = `data-opc-p="${esc(o.parceiro_pap_id)}" data-opc-c="${esc(o.codigo)}"${o.venda_id ? ` data-opc-v="${esc(o.venda_id)}"` : ''}`;
    const bt = o.acao === 'whatsapp' && zap
      ? `<a class="btn btn-sm btn-acc" href="${esc(zap)}" target="_blank" rel="noopener" data-opc-zap ${dados}>Mandar mensagem</a>`
      : o.acao === 'venda' ? `<a class="btn btn-sm btn-acc" href="${base}#venda=${esc(o.venda_id)}" data-opc-ir ${dados}>Abrir a venda</a>`
        : `<a class="btn btn-sm btn-acc" href="${base}parceiros.html#parceiro=${esc(o.parceiro_pap_id)}" data-opc-ir ${dados}>Abrir o cadastro</a>`;
    return `<div class="opc-linha" title="${esc(o.codigo)} · ${esc(String(o.pontos))} pontos">
      <span class="opc-selo"><span aria-hidden="true">🔥</span> Canal parceiro</span>
      <span class="opc-quem"><b>${esc(o.parceiro_nome || '—')}</b><small>${esc(o.nome || '')}</small></span>
      <span class="opc-oque">${esc(o.motivo || '')}${o.texto_sugerido ? `<small class="apagado">Sugestão: “${esc(o.texto_sugerido)}”</small>` : ''}</span>
      <span class="opc-valor">${o.valor != null ? `<b>${esc(fmtMoeda(o.valor))}</b><small>em jogo</small>` : ''}</span>
      <span class="opc-bt">${bt}<button type="button" class="btn btn-sm btn-ghost" data-opc-nao ${dados} title="Some por um tempo (config)">Agora não</button></span>
    </div>`;
  }
  // Liga os botões dentro de `el`. aoMudar() recarrega a lista depois de registrar.
  function ligarOpCanal(el, aoMudar) {
    el.addEventListener('click', async (ev) => {
      const b = ev.target.closest('[data-opc-zap], [data-opc-nao], [data-opc-ir]');
      if (!b) return;
      const tipo = b.hasAttribute('data-opc-nao') ? 'dispensada' : 'enviada';
      if (b.hasAttribute('data-opc-ir')) return;   // só navega (a ação é na venda ou no cadastro)
      if (tipo === 'dispensada') b.disabled = true;
      const { error } = await sb.rpc('parceiro_oportunidade_registrar', { p_parceiro: b.dataset.opcP, p_codigo: b.dataset.opcC, p_tipo: tipo, p_venda: b.dataset.opcV || null, p_motivo: null });
      if (error) { toast(msgErro(error), 'bad'); if (b.disabled) b.disabled = false; return; }
      if (tipo === 'dispensada') toast('Some por agora; volta se continuar valendo.');
      if (aoMudar) setTimeout(aoMudar, tipo === 'enviada' ? 800 : 0);
    });
  }

  // ---------- service worker ----------
  if ('serviceWorker' in navigator && location.protocol === 'https:') {
    navigator.serviceWorker.register('sw.js').catch(() => {});
  }

  // 18/11 (0296, ponderação 7): "L-142" na busca abre a ficha do lead (conversa ou venda sem conversa). Devolve true se achou.
  // ---------- busca: uma regra só para todas as telas (04/12, Ricardo: "as buscas que faço pelo Niogen, em qualquer tela,
  // não me parecem funcionar muito bem" — caso L-641, digitado "641"). Só leitura.
  //   "641" ou "L-641" (até 5 dígitos)  → o lead pelo número (se não existe lead com esse número, vale como dígitos)
  //   6+ dígitos                         → telefone (com ou sem 55 e DDD: compara os últimos 8), CPF/CNPJ, OS, pedido, CEP
  //   texto                              → cada palavra, sem acento e sem maiúscula, em qualquer ordem
  // Com busca, a tela deixa de esconder por aba, período ou etapa (cada tela faz isso no seu filtro).
  // O número do lead não está nas views das telas: buscaLeadAlvo() lê a conversa e a venda daquele número (1 rodada, guardada).
  const semAcento = (s) => String(s == null ? '' : s).normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
  const RE_LEAD = /^\s*(?:L\s*-?\s*(\d{1,9})|#?(\d{1,5}))\s*$/i;
  const leadAlvos = new Map();   // n → {n, existe, conversa_id, venda_id, nome} ou a Promise em andamento
  function buscaLeadAlvo(n, aoChegar) {
    const v = leadAlvos.get(n);
    if (v && !(v instanceof Promise)) return v;
    const p = v || (async () => {
      const [rc, rv] = await Promise.all([
        sb.from('mari_conversas').select('id, venda_id, nome_contato, dnome:dados->>nome').eq('lead_numero', n).limit(1),
        sb.from('vendas').select('id, cliente_nome').eq('lead_numero', n).limit(1),
      ]);
      if (rc.error && rv.error) throw rc.error;
      const c = (rc.data || [])[0], vd = (rv.data || [])[0];
      const r = { n, existe: !!(c || vd), conversa_id: c ? c.id : null, venda_id: (c && c.venda_id) || (vd && vd.id) || null,
        nome: nomeLegivel((vd && vd.cliente_nome) || (c && (c.dnome || c.nome_contato)) || '', '') };
      leadAlvos.set(n, r);
      return r;
    })();
    if (!v) {
      leadAlvos.set(n, p);
      p.avisar = new Set();   // cada tela re-desenha uma vez só quando chegar (a busca é montada linha a linha em algumas telas)
      p.then(() => p.avisar.forEach((fn) => fn()), () => leadAlvos.delete(n));
    }
    if (aoChegar) p.avisar.add(aoChegar);
    return undefined;
  }
  // Nome do cliente na venda, para as telas cuja linha só traz o nome da conversa (Conversas, Mari) — 04/12, Ricardo: "Faz a
  // Conversas buscar pelo nome da venda também". Lido uma vez, só na 1ª busca por texto (a abertura da tela não muda).
  let nomesVendaMapa = null, nomesVendaP = null;
  function nomesVenda(aoChegar) {
    if (nomesVendaMapa) return nomesVendaMapa;
    if (!nomesVendaP) {
      const p = Promise.resolve(sb.from('vendas').select('id, cliente_nome').not('cliente_nome', 'is', null).limit(5000))
        .then((r) => { if (r.error) throw r.error; nomesVendaMapa = Object.fromEntries((r.data || []).map((v) => [v.id, v.cliente_nome])); });
      p.avisar = new Set();
      p.then(() => p.avisar.forEach((fn) => fn()), () => { nomesVendaP = null; });
      nomesVendaP = p;
    }
    if (aoChegar) nomesVendaP.avisar.add(aoChegar);
    return null;
  }
  // O contrário, para a Leads (que mostra o nome da venda): o nome da conversa (dados.nome e o do contato) — 04/12, Ricardo:
  // "Faz a Leads buscar pelo nome da conversa também". Mesmo jeito: lido uma vez, só na 1ª busca por texto.
  // 04/12 (Ricardo: "Faz o mesmo com todas as telas"): o mesmo mapa também por venda — Vendas, Operações, Adimplência e
  // Conciliação (linha de venda) — e pronto() para a Consulta e a Cobertura, que buscam no banco.
  let nomesConvMapa = null, nomesConvVenda = null, nomesConvP = null;
  // 07/12 (varredura): a API devolve no máximo 1.000 linhas por leitura (medido no site: limit(5000) → 1.000). Leads e conversas
  // já passam de 600 e chegam a 1.000 em ~2 semanas. todas() lê em páginas de 1.000; fabrica() devolve a consulta nova, sem limit.
  async function todas(fabrica, teto = 20000) {
    const out = [];
    for (let de = 0; de < teto; de += 1000) {
      const r = await fabrica().range(de, de + 999);
      if (r.error) return r;
      out.push(...(r.data || []));
      if ((r.data || []).length < 1000) break;
    }
    return { data: out, error: null };
  }
  function nomesConversa(aoChegar, porVenda) {
    if (nomesConvMapa) return porVenda ? nomesConvVenda : nomesConvMapa;
    if (!nomesConvP) {
      const p = Promise.resolve(todas(() => sb.from('mari_conversas').select('id, venda_id, nome_contato, dnome:dados->>nome').order('created_at')))
        .then((r) => {
          if (r.error) throw r.error;
          const m = {}, mv = {};
          (r.data || []).forEach((c) => { const n = [c.dnome, c.nome_contato].filter(Boolean).join(' '); m[c.id] = n; if (c.venda_id) mv[c.venda_id] = [mv[c.venda_id], n].filter(Boolean).join(' '); });
          nomesConvVenda = mv; nomesConvMapa = m;
        });
      p.avisar = new Set();
      p.then(() => p.avisar.forEach((fn) => fn()), () => { nomesConvP = null; });
      nomesConvP = p;
    }
    if (aoChegar) nomesConvP.avisar.add(aoChegar);
    return null;
  }
  const nomesConversaVenda = (aoChegar) => nomesConversa(aoChegar, true);
  // Consulta e Cobertura: v_leads.nome é o nome da venda quando há venda — o nome da conversa entra por aqui (os ids das
  // conversas cujo nome casa, sem acento; ≤ 50) numa 2ª leitura do v_leads, em paralelo com a do nome.
  async function buscaOutroNome(t, cols) {
    nomesConversa();
    try { await nomesConvP; } catch (e) { return []; }
    const pal = semAcento(t).split(/\s+/).filter(Boolean);
    if (!pal.length || !nomesConvMapa) return [];
    const cs = Object.keys(nomesConvMapa).filter((id) => { const h = semAcento(nomesConvMapa[id]); return pal.every((p) => h.includes(p)); }).slice(0, 50);
    if (!cs.length) return [];
    const r = await sb.from('v_leads').select(cols).in('conversa_id', cs).order('ultima_em', { ascending: false, nullsFirst: false }).limit(8);
    return (r && !r.error && r.data) || [];
  }
  // junta as duas leituras: sem repetir o lead, mais recente primeiro, até n
  function juntaLeads(a, b, n) {
    const vistos = new Set(), out = [];
    a.concat(b).forEach((x) => { const k = x.venda_id || x.conversa_id; if (!vistos.has(k)) { vistos.add(k); out.push(x); } });
    return out.sort((x, y) => String(y.ultima_em || '').localeCompare(String(x.ultima_em || ''))).slice(0, n);
  }
  // texto → a busca preparada (null = vazia). aoChegar: re-render da tela quando o lead pedido pelo número chegar do banco.
  function busca(texto, aoChegar) {
    const t = String(texto || '').trim();
    if (!t) return null;
    const m = t.match(RE_LEAD);
    if (m) {
      const n = Number(m[1] || m[2]);
      return { t, lead: n, alvo: buscaLeadAlvo(n, aoChegar), dig: soDigitos(t) };
    }
    if (/^[\d\s().+\-/]+$/.test(t)) {
      const d = soDigitos(t).replace(/^55(?=\d{10,11}$)/, '');
      return { t, dig: d.length >= 10 ? d.slice(-8) : d };
    }
    return { t, palavras: semAcento(t).split(/\s+/).filter(Boolean) };
  }
  // b = busca(...); c = { conversa, venda, textos: [...], digitos: [...] } — os campos que a linha da tela tem.
  function buscaCasa(b, c) {
    if (!b) return true;
    if (b.lead != null) {
      if (b.alvo === undefined) return false;                       // ainda chegando do banco
      if (b.alvo.existe) return !!((c.conversa && c.conversa === b.alvo.conversa_id) || (c.venda && c.venda === b.alvo.venda_id));
      // não existe lead com esse número: vale como dígitos (OS, pedido, telefone…), só com 3+
      if (b.dig.length < 3) return false;
    }
    if (b.dig != null) return (c.digitos || []).some((x) => { const d = soDigitos(x); return !!d && (d.includes(b.dig) || d.replace(/^55(?=\d{10,11}$)/, '').includes(b.dig)); });
    const h = semAcento((c.textos || []).filter((x) => x != null && x !== '').join(' '));
    return b.palavras.every((p) => h.includes(p));
  }
  // Lista vazia com busca: diz o que houve. Pelo número, diz se o lead existe e abre a ficha dele.
  function buscaVazio(b, padrao) {
    if (!b || b.lead == null) return esc(padrao);
    if (b.alvo === undefined) return `Procurando o L-${b.lead}…`;
    if (!b.alvo.existe) return b.dig.length >= 3 ? esc(padrao) : `Não existe lead L-${b.lead}.`;
    const hash = b.alvo.venda_id ? `#venda=${b.alvo.venda_id}` : `#conversa=${b.alvo.conversa_id}`;
    return `L-${b.lead}${b.alvo.nome ? ` · ${esc(b.alvo.nome)}` : ''} não aparece nesta lista. <a href="${esc(hash)}">Abrir a ficha</a> (ou Enter).`;
  }
  // Consulta e Cobertura buscam o nome no banco (v_leads): para valer sem acento, o ilike troca cada letra que pode ter acento
  // (a e i o u c) por "_" (uma letra qualquer) e a tela confere de novo, sem acento — por isso pede 100 linhas e corta depois.
  function buscaNomeBanco(q, t) {
    const pal = semAcento(t).replace(/[%_,()*\\]/g, ' ').split(/\s+/).filter(Boolean);
    pal.forEach((p) => { q = q.ilike('nome', `%${p.replace(/[aeiouc]/g, '_')}%`); });
    return { q: q.limit(100), confere: (nome) => { const h = semAcento(nome); return pal.every((p) => h.includes(p)); } };
  }
  // Enter na busca: número de lead abre a ficha, de qualquer tela.
  function ligarBusca(input) {
    if (input) input.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') abrirLeadNumero(ev.target.value); });
  }

  async function abrirLeadNumero(texto) {
    const m = String(texto || '').match(RE_LEAD);
    if (!m) return false;
    const n = Number(m[1] || m[2]);
    const rc = await sb.from('mari_conversas').select('id, venda_id').eq('lead_numero', n).maybeSingle();
    let alvo = rc && !rc.error && rc.data ? (rc.data.venda_id ? `#venda=${rc.data.venda_id}` : `#conversa=${rc.data.id}`) : null;
    if (!alvo) {
      const rv = await sb.from('vendas').select('id').eq('lead_numero', n).limit(1).maybeSingle();
      if (rv && !rv.error && rv.data) alvo = `#venda=${rv.data.id}`;
    }
    if (!alvo) { if (m[2]) return false; toast(`Não achei o lead L-${n}.`, 'bad'); return true; }   // só dígitos: pode ser OS ou pedido
    location.hash = alvo;
    return true;
  }

  // ---------- 06/12 (Ricardo: "Depois de lido, precisa ter um botão para fechar. Não só essas, mas todas as notificações") ----------
  // Aviso fechável: o × guarda (neste navegador) a "assinatura" do que foi lido; o aviso só volta quando o conteúdo muda
  // (outro alarme, outro cliente, outra venda). Uso: NG.fechado(chave, assin) antes de desenhar; NG.fecharBt(chave, assin) no aviso;
  // o aviso leva data-ng-aviso para sumir na hora do clique.
  const FECHADO_K = 'ng_fechado:';
  const assinTxt = (a) => String(a == null ? '' : a).slice(0, 400);
  function fechado(chave, assin) { try { return localStorage.getItem(FECHADO_K + chave) === assinTxt(assin); } catch (e) { return false; } }
  function fecharBt(chave, assin, titulo) {
    return `<button type="button" class="ng-x" data-ng-fechar="${esc(chave)}" data-ng-assin="${esc(assinTxt(assin))}" title="${esc(titulo || 'Fechar este aviso. Ele volta só se mudar.')}" aria-label="Fechar o aviso">×</button>`;
  }
  document.addEventListener('click', (ev) => {
    const b = ev.target.closest && ev.target.closest('[data-ng-fechar]');
    if (!b) return;
    ev.preventDefault(); ev.stopPropagation();
    try { localStorage.setItem(FECHADO_K + b.dataset.ngFechar, b.dataset.ngAssin || ''); } catch (e) { /* bloqueado */ }
    const av = b.closest('[data-ng-aviso]');
    if (av) av.hidden = true;
    document.dispatchEvent(new CustomEvent('ng:fechou', { detail: { chave: b.dataset.ngFechar } }));
  }, true);

  window.NG = {
    fechado, fecharBt, origemTxt, origemAgencias, origemAgenciaDe, comAgencia, origemChave, origemBate, origemOpcoes, PARCEIRO_STATUS, PARCEIRO_FORMA, MOTIVOS_CONFERENCIA, CONFERENCIA_STATUS, PAGAMENTO_TIPO, PAGAMENTO_STATUS,
    sb, TZ, STATUS, STATUS_MAP, ETAPAS, etapaDe, naBiometria, ORIGENS, FORMAS, SEGMENTOS, BIOMETRIA, CREDITO, VIAB_NIO, PORTAL_PAP_NOVO_PEDIDO, opcoes, PERFIS, MOTIVOS_SAIDA, SAIDA_SUBS, pedirSaida, osMorreDe, AVISO_OS_MORRE, SAIDA_SO_VENDA, saidaLista, saidaCampos, funilNomes, FUNIL_ALERTA,
    VIAB_PORTAL_REGISTRO, portalViavel, fmtCep, ajuda,
    esc, fmtData, fmtDataAno, fmtHora, fmtDataHora, fmtDiaSemana, fmtMoeda, fmtDiaISO, fmtNum, fmtHoras, diaSP, diasEntre, janela, primeiroNome, nomeLegivel, fmtFone,
    documentoValido, soDigitos, msgErro, toast, botaoAtualizar, consultarOperador, botaoOperador, momento, MOMENTOS, JORNADA, BOTAO_PASSO, jornada, jornadaSnap, jornadaLinha, jornadaEspia, limparCache, rpcOportunidades, fila2, fila2Menu, oportunidades, oportunidadesCanal, opCanalLinha, ligarOpCanal, furosJornada, tetoContato, noTetoContato, contatosTxt, passoJornada, ordemJornada, NIVEL_COR, TEXTOS_COMISSAO, textoComissao, dica, dicaTxt, rotulo, avisoDowngrade,
    PERIODOS, periodo, noPeriodo, somaDias, filtroPeriodo, kpi, abasPilulas, ligarOrdenacao, ordenar, pilulaEtapa, proxPasso, quando, gaveta,
    proximoPasso, ultimosContatos, abrirVenda, PARADAS, paradaDe, haQuanto,   // onda 2.1: faixa do Painel
    selosFicha, ICONE_SELO,   // onda 3.1: ficha única (só aviso)
    CHATWOOT_NIO_ACCOUNT, linkChatwoot, carregarCaixas, carregarCaixasConversas, numeroConversa, chipNumero, chipNumeroConversa,   // 0467: número da conversa (1265 / 0150)
    QUEM_DESTRAVA, RESULTADO_PENDENCIA, pendencia, diaCurto,   // 0064: "Em espera"
    DFV_OPCOES, DFV_OK, TEXTOS_DFV, DFV_MAPA, DFV_RESULTADO, DFV_ROTULO, dadosDfv, dfvValido, seloDfv, dfvCampos, dfvLer, ligarLinkDfv,
    dfvConsultar, dfvAoVivo, dfvVeredito, formsNioUrl, urlRespostaNio, coordBloco, semViabDecisao, regraCobertura, manchaConsultar, manchaMapa, manchaRotulo, manchaCelula, manchaSelo, manchaOrigem, cepGeral, regraExtra, geoCep, OCUP_URL, creditoIniciar, creditoStatus, viabIniciar, portalPrint, osConsultar, osResumo, osModal, bioModal, ehMeu, linkConfig, dfvPreencher, ligarDfvAuto, exigirLogin, sair, modal,
    aoVoltarAba, guardado, aCada,   // 13/11: aliviar a carga do Supabase
    mudou,   // 14/11 (0190): timer só refaz a leitura pesada se o banco foi gravado
    abrirLeadNumero,   // 0296: busca por L-n
    todas, busca, buscaCasa, buscaVazio, ligarBusca, semAcento, buscaNomeBanco, RE_LEAD, nomesVenda, nomesConversa, nomesConversaVenda, buscaOutroNome, juntaLeads,   // 04/12: uma regra de busca para todas as telas
    moverStatus,   // arrastar no Quadro (modais); na ficha, os mesmos campos em formulário dentro dela
    carregarUsuarios, preencherSelect,
    tplCadencia, renderTpl, nomeCadencia, cadEnviados, cadBolinhas,   // prompt 28: bolinhas da cadência
    LIMITE_M10, N_FATURAS, faturaEstado, faturasBolas, faturaDica, faturasBolinhas,   // 10/11: faturas do M-10 (Adimplência + ficha)
    gradeComissao,   // 19/11: comissão do parceiro em grade (Fibra/Essencial/Super/Ultra × Regular/BTU)
    get usuario() { return usuarioAtual; },
  };

  // 19/11 (Ricardo: "separe em duas colunas Regular e BTU" · "empresarial pode ser o mesmo valor de pessoa física"):
  // cada célula junta os planos da mesma família e do mesmo cluster — Varejo e Empresas (a venda sem fidelidade já paga o do
  // irmão com fidelidade, 0317). O campo grava o MESMO valor em todos os ids da célula. Planos já sem as variantes nfid.
  function gradeComissao(planos) {
    return ['Fibra', 'Essencial', 'Super', 'Ultra'].map((f) => {
      const cel = (cl) => {
        const ps = (planos || []).filter((p) => p.familia === f && p.cluster === cl);
        if (!ps.length) return null;
        const pf = ps.find((p) => p.portfolio !== 'empresas') || ps[0];
        return { ids: ps.map((p) => p.id), pf, emp: ps.filter((p) => p.portfolio === 'empresas' && p.id !== pf.id) };
      };
      const regular = cel('regular'), btu = cel('btu');
      const ref = (regular && regular.pf) || (btu && btu.pf);
      return ref ? { familia: f, velocidade: ref.velocidade || '', regular, btu } : null;
    }).filter(Boolean);
  }
})();
