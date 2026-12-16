/* NIOGEN | extensao/panel.js | 06/11/2026 — Claude Code (prompt 28) · rev. 08/11/2026 (rolagem + conversas da Mari)
 * rev. 03/12 (0.13.1): viabilidade e crédito gravam sozinhos também com o pedido preenchido à mão (leitura do aviso do portal);
 *   os botões viram "Corrigir"; sai o cadeado do teste da trava.
 * rev. 03/12 (0.13.0): Etapa 7 = fechamento do pedido numa tela só (plano, forma, OS, data, período — do portal ou da ficha;
 *   um botão grava tudo; a leitura do portal não grava mais pela metade); etapas 1–6 só com o que se digita ou confere.
 * rev. 30/11 (0.12.2 — caso L-82): venda aberta mostra o titular gravado no banco (antes ficava o nome de quem conversa); na lista
 *   de conversas, titular diferente de quem fala aparece em "titular da venda: …" e entra na busca.
 * rev. 22/11 (0356, 0.11.0): o que está no portal completa também a VENDA aberta no painel (venda_dados_do_portal: só o que está
 *   vazio, só antes da OS) — a venda agora nasce sozinha no crédito aprovado, sem plano e com nome provisório.
 * rev. 22/11 (0353, 0.10.0 — caso L-219): lead SEM venda aberto no painel — (1) o que o humano digita/escolhe no pedido do portal
 *   completa a ficha do lead sozinho (lead_dados_do_portal: só o que está vazio); (2) a Etapa 7 grava a OS e a agenda à mão também
 *   para o lead: o botão vira a venda e grava de uma vez; a OS lida do modal só PREENCHE o formulário (quem grava é o clique).
 * rev. 14/11 (0194, 0.7.0): ordem real do portal — forma de pagamento → agenda → nº da OS → link da biometria. Etapa 7 · Abrir OS ganha
 *   o registro "Gravar OS e agenda" (nº da OS, dia, período, forma de pagamento; momento os_agendar). Crédito aprovado não avisa mais a biometria.
 * rev. 08/11: (1) "Preencher esta etapa" rola o painel até a etapa seguinte quando a etapa fechou; (2) orelha "Conversas da Mari":
 * consulta o portal a partir de uma conversa ainda sem venda (mari_conversas, RLS admin/backoffice) e orelha "Conversa" com a
 * negociação (mari_turnos = o que passou pelo Chatwoot). Só leitura no banco; nada novo é gravado.
 * Painel lateral "NIOGEN no Portal". Fala com o Supabase Nio por REST com a anon key + o login do usuário do NIOGEN (o RLS vale).
 * NUNCA service role. Dado de cliente só em memória (variável S) enquanto o painel está aberto; sessão (só tokens) em chrome.storage.local por até 30 dias (0.4.0).
 * rev. 10/11 (0111, 0.4.1): o nº do pedido só existe na OS (OS = pedido). O painel não pede mais número: "Aprovado" no crédito
 *   (etapa 3) leva a venda para Biometria no NIOGEN (etiqueta + aviso do link), com "Já avisei" e a conferência de recompra.
 * rev. 09/11 (0082): "Gravar no NIOGEN" chama backoffice_momento('pedido') — etiqueta, nota e aviso ao cliente saem sozinhos.
 * rev. 09/11 (0087, 0.3.1): venda = OS aberta (etapa 7) — o painel pede o nº do pedido E o nº da OS.
 * rev. 09/11 (0092, 0.3.3): na etapa 2 o resultado da viabilidade e na etapa 3 o do crédito vão para o NIOGEN com um toque
 *   (backoffice_momento 'viabilidade' / 'credito'); "Já avisei o cliente" no Gravar pedido (sem o aviso automático).
 * rev. 09/11 (0089, 0.3.2): ordem nova — o painel grava SÓ o nº do pedido (etapa 3). A OS se abre depois da biometria validada,
 * já com o dia e o período, pela ficha do NIOGEN ("Gravar OS e agendamento") — é isso que faz a venda contar.
 * rev. 10/11 (0105, 0.4.0): no Histórico de Pedidos, botão "Atualizar status no NIOGEN" — o content.js lê os 7 status (lista branca
 *   de cliques) e o painel manda o lote em UMA chamada portal_status_registrar(p_lote).
 * rev. 10/11 (0.5.0): jornada das 7 etapas fixa e sem rolagem (a etapa aberta no portal acende; as feitas ficam acesas até Concluir;
 *   estado em chrome.storage.session, só etapas/resultados — nunca dado de cliente); área só da etapa em foco; botão "📋 Todos os dados"
 *   (copiar). Pedido (OS) e agendamento: só na ficha do NIOGEN (link "Abrir a ficha"). Nada escrito no portal por este botão.
 * Este arquivo não usa console.* e não grava dado de cliente em storage (em storage.local só a sessão). Quem escreve no portal é o content.js.
 */
'use strict';
(() => {
  const CFG = window.NIOGEN_CONFIG || {};
  const ETAPAS = ['Identificação PDV', 'Consulta de viabilidade', 'Cadastro do cliente', 'Contato', 'Pagamento e ofertas', 'Resumo', 'Fechar o pedido'];
  const PREENCHE = [1, 2, 3, 4];     // etapas que a extensão preenche; 5 só destaca; 6 e 7 só checklist
  // Matrícula do vendedor da Etapa 1: uma só para todo pedido (não há escolha no painel). 26/11 (Ricardo): o pedido sai no login de
  // VENDEDOR — "login de vendedor precisa ter venda, se não é excluído" —, não no do backoffice (decisão de 06/11 revista). A matrícula
  // fica no config.js LOCAL (fora do git: o repositório é público): MATRICULA_PAP e MATRICULA_NOME. Sem ela, a Etapa 1 não preenche.
  const MATRICULA_PAP = String(CFG.MATRICULA_PAP || '').trim();
  const MATRICULA_NOME = String(CFG.MATRICULA_NOME || '').trim() || 'vendedor';
  const CHECKLIST = ['Velocidade e o que vem incluso', 'Forma de pagamento', 'Valor mensal fixo até jan/2030', 'Regra da taxa de habilitação',
    'Regra de vencimento', 'Informações técnicas obrigatórias', 'Data da instalação', 'App Nio', 'Sumário/Regulamento'];
  const TXT_ESTADO = {
    ok: ['preenchido', 'ok'], ja: ['já estava assim', 'ok'], destacado: ['destacado no portal', 'ok'],
    nao_achado: ['o campo ainda não apareceu — avance você e preencha de novo', 'warn'],
    sem_valor: ['falta no NIOGEN', 'bad'], bloqueado: ['campo bloqueado pelo portal', 'warn'],
    nao_aceito: ['o portal não aceitou o valor — digite você', 'bad'], sem_opcao: ['não achei a opção na lista — escolha você', 'warn'],
    ambiguo: ['mais de uma opção parecida — escolha você', 'warn'], recusado: ['recusado pela trava de segurança', 'bad'],
  };

  // Conta "Nio Atendimento" do Chatwoot (a mesma do docs/assets/app.js) — só para o link "Abrir no Chatwoot".
  const CHATWOOT_NIO_ACCOUNT = '195428';
  // PDV de todo pedido (o mesmo que dados_portal devolve) — usado quando o ponto de partida é uma conversa, sem venda.
  const PDV = { uf: 'MG', codigo: '1069521', nome: 'DHARMA TELECOM LTDA' };
  const ETAPA_MARI = { abertura: 'abertura', endereco: 'endereço', elegibilidade: 'elegibilidade', planos: 'planos', coleta: 'coletando dados',
    resumo: 'resumo', handoff: 'handoff', retomada: 'retomada' };
  const COLS_CONV = 'id,telefone,nome_contato,status,etapa,segmento,mei,cep,numero,complemento,endereco_cep,cidade,uf,cluster,plano_escolhido,forma_pagamento,'
    + 'visita_preferencia,instalacao_preferencia,dados,venda_id,chatwoot_conversation_id,chatwoot_status,handoff_motivo,updated_at,ultima_msg_lead_at,'
    + 'venda:vendas(status,nio_pedido,cliente_nome)';

  // 0.5.0 — endereço do NIOGEN para "Abrir a ficha" (config.js pode sobrescrever com NIOGEN_URL; regra 15: nada fixo só no código)
  const NIOGEN_URL = String(CFG.NIOGEN_URL || 'https://niogen.dharmatelecom.com.br').replace(/\/+$/, '');
  const ROT_REG = { viavel: 'Viável', sem_viabilidade: 'Sem viabilidade', nao_encontrado: 'Endereço não encontrado', aprovado: 'Aprovado', so_cartao: 'Só cartão', pendente: 'Pendente', negado: 'Negado' };

  const S = {
    feitas: {}, todos: false,   // 0.5.0: etapas acesas (n → true) e camada "Todos os dados"
    sess: null, nome: '', perfil: '', fila: null, filaErro: '', carregando: false,
    venda: null, dados: null, etapaAuto: null, etapaManual: null, avisos: [], resultados: {},
    matricula: '', pedido: '', msg: null, tabId: null, ocupado: false,
    // rev. 08/11 — conversas da Mari
    aba: 'vendas', convs: null, convsErro: '', convsCarregando: false, busca: '',
    conversa: null,            // conversa aberta (ponto de partida sem venda) ou a conversa ligada à venda aberta
    turnos: null, turnosErro: '', turnosCarregando: false, orelha: 'portal',
    atualizando: false,        // botão "Atualizar" do topo (rev. 08/11 tarde)
    // 0.4.0 (10/11) — Histórico de Pedidos: status do portal → NIOGEN
    naHistorico: false, hist: null,   // hist = { rodando, progresso: [], resumo, detalhes, erro, parou_em }
    fech: null,                // 0.13.0 — fechamento do pedido (etapa 7): planos da faixa da cidade, plano da venda, plano lido do portal
  };

  // ------------------------------------------------------------------ DOM
  function h(tag, attrs, ...kids) {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (k === 'class') el.className = v;
      else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
      else if (v === true) el.setAttribute(k, '');
      else if (v !== false && v != null) el.setAttribute(k, v);
    }
    for (const kid of kids.flat(Infinity)) {
      if (kid == null || kid === false) continue;
      el.append(kid.nodeType ? kid : document.createTextNode(String(kid)));
    }
    return el;
  }
  const raiz = document.getElementById('raiz');

  // ------------------------------------------------------------------ Supabase (REST, sem biblioteca)
  async function lerErro(res) {
    let j = null;
    try { j = await res.json(); } catch (e) { /* sem corpo */ }
    const m = j && (j.message || j.msg || j.error_description || j.error);
    return new Error(m || `Erro ${res.status}`);
  }
  async function renovar() {
    if (!S.sess || !S.sess.refresh) return false;
    try {
      const res = await fetch(`${CFG.supabaseUrl}/auth/v1/token?grant_type=refresh_token`, {
        method: 'POST', headers: { apikey: CFG.supabaseAnonKey, 'Content-Type': 'application/json' },
        body: JSON.stringify({ refresh_token: S.sess.refresh }),
      });
      if (!res.ok) return false;
      await guardaSessao(await res.json());
      return true;
    } catch (e) { return null; }   // 0.4.0: sem rede não é sessão vencida — não desloga
  }
  // 0.4.0 (Ricardo, 10/11: "logar toda hora"): a sessão do NIOGEN fica em chrome.storage.local por até 30 dias contados do
  // login (antes era storage.session, que o Chrome apaga ao fechar). Só os tokens do Supabase + uid + data do login — nunca
  // dado de cliente. Passou de 30 dias, o painel pede o login de novo. "Sair" apaga na hora.
  const SESSAO_DIAS = 30;
  async function guardaSessao(j) {
    const desde = (S.sess && S.sess.desde) || Date.now();
    S.sess = { access: j.access_token, refresh: j.refresh_token, uid: (j.user && j.user.id) || (S.sess && S.sess.uid) || '', desde };
    await chrome.storage.local.set({ niogen_sess: S.sess });
  }
  async function lerSessaoGuardada() {
    const g = await chrome.storage.local.get('niogen_sess');
    let x = g && g.niogen_sess;
    if (!x) {   // migração da 0.3: a sessão antiga em storage.session vira a nova (conta 30 dias a partir de agora)
      const v = await chrome.storage.session.get('niogen_sess');
      x = v && v.niogen_sess ? { ...v.niogen_sess, desde: Date.now() } : null;
      try { await chrome.storage.session.remove('niogen_sess'); } catch (e) { /* ignora */ }
    }
    if (x && (!x.desde || Date.now() - x.desde > SESSAO_DIAS * 86400000)) return null;
    return x;
  }
  async function api(caminho, opcoes = {}, tentar = true) {
    const res = await fetch(CFG.supabaseUrl + caminho, {
      method: opcoes.method || 'GET',
      headers: {
        apikey: CFG.supabaseAnonKey, 'Content-Type': 'application/json',
        Authorization: `Bearer ${S.sess ? S.sess.access : CFG.supabaseAnonKey}`, ...(opcoes.headers || {}),
      },
      body: opcoes.body === undefined ? undefined : JSON.stringify(opcoes.body),
    });
    if (res.status === 401 && tentar && S.sess) {
      if (await renovar()) return api(caminho, opcoes, false);
      await sairLocal();
      throw new Error('Sessão expirada — entre de novo.');
    }
    if (!res.ok) throw await lerErro(res);
    if (res.status === 204) return null;
    const txt = await res.text();
    return txt ? JSON.parse(txt) : null;
  }
  const rpc = (nome, args) => api(`/rest/v1/rpc/${nome}`, { method: 'POST', body: args || {} });
  // 0.8.0 (passo 6, 0269 — regra de ouro 8: extensão = ficha): os botões que gravam no NIOGEN só aparecem se a porta do banco
  // aceita o evento na situação do lead, e dizem antes do clique o que vai acontecer. Sem resposta da porta: desenha como antes.
  async function carregaPorta() {
    const args = S.dados && S.dados.venda_id ? { p_venda: S.dados.venda_id } : S.conversa && S.conversa.id ? { p_conversa: S.conversa.id } : null;
    S.porta = null;
    if (!args) return;
    try { S.porta = await rpc('porta_botoes', args); } catch (e) { S.porta = null; }
  }
  function porta(ev) {
    const E = S.porta && S.porta.eventos;
    if (!E || !ev) return null;
    if (E[ev]) return E[ev];
    const p = ev.split(':');
    for (let k = p.length - 1; k >= 1; k -= 1) { const f = `${p.slice(0, k).join(':')}:*`; if (E[f]) return E[f]; }
    return null;
  }

  async function entrar(email, senha) {
    const res = await fetch(`${CFG.supabaseUrl}/auth/v1/token?grant_type=password`, {
      method: 'POST', headers: { apikey: CFG.supabaseAnonKey, 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password: senha }),
    });
    if (!res.ok) {
      const e = await lerErro(res);
      throw new Error(/invalid/i.test(e.message) ? 'E-mail ou senha não conferem.' : e.message);
    }
    await guardaSessao(await res.json());
    await carregaPerfil();
  }
  async function carregaPerfil() {
    try {
      const r = await api(`/rest/v1/usuarios?select=nome,perfil&id=eq.${encodeURIComponent(S.sess.uid)}`);
      S.nome = (r && r[0] && r[0].nome) || ''; S.perfil = (r && r[0] && r[0].perfil) || '';
    } catch (e) { S.nome = ''; }
  }
  async function sairLocal() {
    S.sess = null; S.nome = ''; S.perfil = ''; S.fila = null; S.venda = null; S.dados = null;
    S.resultados = {}; S.msg = null; S.matricula = ''; S.pedido = ''; S.os = '';
    S.convs = null; S.conversa = null; S.turnos = null; S.busca = ''; S.aba = 'vendas'; S.orelha = 'portal';
    S.feitas = {}; S.todos = false; S.registro = null; S.osForm = null; S.etapaManual = null;
    try { await chrome.storage.local.remove('niogen_sess'); await chrome.storage.session.remove('niogen_sess'); } catch (e) { /* ignora */ }
    try { await mandar({ tipo: 'limpar' }); } catch (e) { /* aba sem content script */ }
  }

  // ------------------------------------------------------------------ conversa com a aba do portal
  async function abaAtiva() {
    const [t] = await chrome.tabs.query({ active: true, currentWindow: true });
    S.tabId = t ? t.id : null;
    return S.tabId;
  }
  async function mandar(msg) {
    const id = S.tabId || await abaAtiva();
    if (id == null) throw new Error('Não achei a aba do portal.');
    try { return await chrome.tabs.sendMessage(id, msg); }
    catch (e) { throw new Error('A aba do portal ainda não carregou a extensão — recarregue a página do portal (F5) e tente de novo.'); }
  }
  chrome.runtime.onMessage.addListener((msg, sender) => {
    if (!msg || msg.tipo !== 'estado' || !sender.tab) return;
    if (S.tabId != null && sender.tab.id !== S.tabId) return;
    S.etapaAuto = msg.etapa || null; S.avisos = msg.avisos || []; S.naHistorico = !!msg.historico;
    if (S.dados) acendeAnteriores();
    desenha();
    if (podeSincronizar()) sincronizaLidos();   // 0.10.0/0.11.0: a etapa mudou no portal → o que foi digitado completa a ficha (lead ou venda)
  });
  // 0.10.0 (22/11, migration 0353 — Ricardo: "Esses dados não deveriam ter sido escritos pelo Portal enquanto o pedido é realizado?")
  // Lead SEM venda aberto no painel: o content.js lê o que está nos campos do Novo Pedido (só leitura) e o banco grava na ficha do
  // lead SÓ o que está vazio, com autor (lead_dados_do_portal). CPF da tela diferente do lead → o banco recusa tudo e o painel avisa.
  const ehLeadSemVenda = () => !S.venda && !!S.conversa && !S.conversa.venda_id && ['admin', 'backoffice'].includes(S.perfil);
  // 0.11.0 (0356): a venda nasce sozinha no crédito aprovado, às vezes sem plano e com nome provisório → o portal completa a venda também
  const ehVendaAntesDaOS = () => !!S.venda && !!S.dados && !!S.dados.venda_id && S.dados.status === '0_qualificado' && ['admin', 'backoffice'].includes(S.perfil);
  const podeSincronizar = () => ehLeadSemVenda() || ehVendaAntesDaOS();
  let planosCache = null, lidoOcupado = false, lidoUltimo = '';
  // 0.14.0: o portal está com um CNPJ e a ficha (de empresa) ainda com CPF → o número lido entra no campo do CNPJ, à espera do clique
  function cnpjDoPortal(L) {
    const x = so(L && L.documento);
    if (x.length !== 14 || !faltaCnpj()) return false;
    const f = formEmpresa();
    if (!f.cnpj) { f.cnpj = fmtDoc(x); f.doPortal = true; desenha(); }
    return true;
  }
  async function sincronizaVenda() {
    const d = S.dados, vid = d.venda_id;
    const r = await mandar({ tipo: 'lidos?' });
    const L = (r && r.lidos) || {};
    if (cnpjDoPortal(L)) return null;   // 0.14.0: grava depois que o CNPJ entrar na ficha
    const vazio = (x) => !String(x == null ? '' : x).trim();
    const v = d.viabilidade || {}, k = d.contato || {}, o = d.oferta || {};
    const campos = {};
    if (L.nome) campos.nome = L.nome;   // o banco só troca o nome provisório (venda nascida sem o nome do titular)
    if (L.email && vazio(k.email)) campos.email = L.email;
    if (L.numero && vazio(v.numero)) campos.numero = L.numero;
    if (L.complemento && vazio(v.complemento)) campos.complemento = L.complemento;
    if (L.rua && vazio(v.logradouro)) campos.rua = L.rua;
    // 0511: "Nenhum" é o vazio que o banco grava — a referência que o portal mostrar entra por cima dele
    if (L.referencia && (vazio(v.referencia) || /^nenhum$/i.test(String(v.referencia).trim()))) campos.referencia = L.referencia;
    // 0.11.1 (L-248, 23/11): a forma NÃO vem da leitura dos campos — o rádio que o portal deixa marcado (boleto) foi gravado antes
    // de o cliente escolher cartão, e como só grava o vazio nunca mais corrigiu. A forma vai com a OS (a do pedido gravado).
    if (L.oferta && vazio(o.plano)) { const pl = await planoDoPortal(L.oferta); if (pl) campos.plano = pl; }
    if (!Object.keys(campos).length) return null;
    if (L.documento) campos.cpf = L.documento;   // o banco confere se o pedido da tela é desta venda
    const chave = JSON.stringify([vid, campos]);
    if (chave === lidoUltimo) return null;
    lidoUltimo = chave;
    const g = await rpc('venda_dados_do_portal', { p_venda: vid, p_campos: campos });
    if (g && (g.mudou || []).length && S.venda && S.dados && S.dados.venda_id === vid) {
      const nd = await rpc('dados_portal', { p_venda_id: vid }).catch(() => null);
      if (nd && S.venda && S.dados && S.dados.venda_id === vid) { S.dados = nd; S.venda = { ...S.venda, cliente_nome: (nd.cliente && nd.cliente.nome) || S.venda.cliente_nome }; }
      aviso(`${g.resumo}${(g.fora || []).length ? ` · não gravei: ${g.fora.join(', ')}` : ''}`, 'ok'); desenha();
    }
    return g;
  }
  async function planoDoPortal(of) {
    if (!of || of.megas == null || of.preco == null) return null;
    if (!planosCache) planosCache = await api('/rest/v1/config_planos?select=codigo,velocidade_mb,preco,preco_cartao&ativo=eq.true').catch(() => null);
    const perto = (x) => x != null && Math.abs(Number(x) - Number(of.preco)) < 0.005;
    const casam = (planosCache || []).filter((pl) => Number(pl.velocidade_mb) === Number(of.megas) && (perto(pl.preco) || perto(pl.preco_cartao)));
    return casam.length === 1 ? casam[0].codigo : null;   // nenhuma ou mais de uma: não chuta — o plano fica para a ficha
  }
  async function sincronizaLidos() {
    if (lidoOcupado || !podeSincronizar()) return null;
    lidoOcupado = true;
    try {
      if (ehVendaAntesDaOS()) return await sincronizaVenda();
      const c = S.conversa, d = c.dados || {};
      const r = await mandar({ tipo: 'lidos?' });
      const L = (r && r.lidos) || {};
      if (cnpjDoPortal(L)) return null;
      const vazio = (x) => !String(x == null ? '' : x).trim();
      const campos = {};
      if (L.nome && vazio(d.nome)) campos.nome = L.nome;
      if (L.email && vazio(d.email)) campos.email = L.email;
      if (L.numero && vazio(c.numero)) campos.numero = L.numero;
      if (L.complemento && vazio(c.complemento)) campos.complemento = L.complemento;
      if (L.rua && vazio(d.rua_confirmada) && vazio((c.endereco_cep || {}).logradouro)) campos.rua = L.rua;
      if (L.referencia && vazio(d.referencia)) campos.referencia = L.referencia;
      // 0.11.1: forma de pagamento fora da leitura (ver sincronizaVenda) — vai com a OS.
      if (L.oferta && vazio(c.plano_escolhido)) { const pl = await planoDoPortal(L.oferta); if (pl) campos.plano = pl; }
      if (L.documento && vazio(d.cpf)) campos.cpf = L.documento;
      if (!Object.keys(campos).length) return null;
      if (L.documento) campos.cpf = L.documento;   // sempre vai junto: o banco confere se o pedido da tela é deste lead
      const chave = JSON.stringify([c.id, campos]);
      if (chave === lidoUltimo) return null;   // já mandei exatamente isto
      lidoUltimo = chave;
      const g = await rpc('lead_dados_do_portal', { p_conversa: c.id, p_campos: campos });
      if (g && (g.mudou || []).length && S.conversa && S.conversa.id === c.id && !S.venda) {
        const q = await api(`/rest/v1/mari_conversas?select=${encodeURIComponent(COLS_CONV)}&id=eq.${encodeURIComponent(c.id)}`).catch(() => null);
        if (q && q[0] && S.conversa && S.conversa.id === c.id && !S.venda) { S.conversa = q[0]; S.dados = dadosDaConversa(q[0], await planoDaConversa(q[0])); }
        aviso(`${g.resumo}${(g.fora || []).length ? ` · não gravei: ${g.fora.join(', ')}` : ''}`, 'ok'); desenha();
      }
      return g;
    } catch (e) { aviso(`Dados do portal não gravados na ficha: ${e.message}`, 'bad'); desenha(); return null; }
    finally { lidoOcupado = false; }
  }
  // 20/11 (etapa C): o portal mostrou o nº da OS (modal do fim do pedido) → grava sozinho na venda aberta no painel: OS + dia +
  // período + forma quando o humano tocou no calendário (os_agendar); só a OS quando não (momento 'os' — a agenda chega pela Consulta
  // OS). Uma vez por OS (storage da sessão). A porta recusa o que não vale (biometria pendente, cartão sem forma cartão…) e o aviso diz.
  chrome.runtime.onMessage.addListener((msg, sender) => {
    if (!msg || msg.tipo !== 'portal_os_lida' || !sender.tab) return;
    if (S.tabId != null && sender.tab.id !== S.tabId) return;
    gravarOsLida(msg);
  });
  async function gravarOsLida(msg) {
    const os = String(msg.os || '').replace(/\D/g, '');
    if (os.length < 6) return;
    if (!['admin', 'backoffice'].includes(S.perfil)) return;
    // 0.13.0: o que o portal mostrou entra no fechamento (etapa 7), com a origem marcada em cada campo.
    const doPortal = () => {
      const f = formFech();
      f.os = os; f.de.os = 'portal';
      if (/^\d{4}-\d{2}-\d{2}$/.test(msg.dia || '')) { f.dia = msg.dia; f.de.dia = 'portal'; }
      if (['08:00', '13:00'].includes(msg.periodo)) { f.periodo = msg.periodo; f.de.periodo = 'portal'; }
      if (msg.forma && FORMAS[msg.forma]) { f.forma = msg.forma; f.de.forma = 'portal'; }
      S.etapaManual = 7; salvaJornada();
      return f;
    };
    if (ehLeadSemVenda()) {   // 0.10.0: lead sem venda — a leitura só preenche o fechamento; quem grava é o clique
      doPortal();
      aviso(`O portal mostrou a OS ${os}. Confira os campos e clique em "Virar venda e gravar".`, 'bad'); desenha(); return;
    }
    if (!S.dados || !S.dados.venda_id) { aviso(`O portal mostrou a OS ${os}. Abra a venda no painel para ela ser gravada sozinha (ou grave na ficha).`, 'bad'); desenha(); return; }
    const chave = `os_lida:${S.dados.venda_id}:${os}`;
    try { const j = await chrome.storage.session.get(chave); if (j && j[chave]) return; } catch (e) { /* segue */ }
    const vendaId = S.dados.venda_id;
    // a venda já tem OS? a mesma → nada a fazer; outra → NÃO grava sozinho (seria "reemitir pedido", que troca a OS e apaga a agenda:
    // decisão do admin, na ficha). Também protege de a venda aberta no painel não ser a do portal.
    try {
      const atual = await api(`/rest/v1/vendas?id=eq.${encodeURIComponent(vendaId)}&select=nio_os,status`);
      const osAtual = String(((atual || [])[0] || {}).nio_os || '').trim();
      if (osAtual === os) { try { await chrome.storage.session.set({ [chave]: Date.now() }); } catch (e) { /* ok */ } return; }
      if (osAtual) { aviso(`O portal mostrou a OS ${os}, mas esta venda já tem a OS ${osAtual}. Confira se a venda aberta é a do portal; reemitir pedido é na ficha (admin).`, 'bad'); desenha(); return; }
    } catch (e) { aviso(`O portal mostrou a OS ${os}, mas não consegui conferir a venda: grave na ficha.`, 'bad'); desenha(); return; }
    // 0.13.0 (03/12 — Ricardo: "abrir todos os campos numa aba única para concluir o pedido e gravar (...) Assim não preciso
    // voltar ao Niogen"): antes, sem o dia ou o período lidos, a extensão gravava SÓ a OS e o resto ficava para a ficha. Agora a
    // leitura preenche o fechamento; com os cinco campos lidos grava sozinho (como já fazia), senão mostra o que falta e espera o clique.
    const f = doPortal();
    await carregaFechamento();
    if (!S.dados || S.dados.venda_id !== vendaId) return;
    const fe = S.fech || {};
    const falta = [];
    if (!(fe.vendaPlano || f.plano)) falta.push('o plano');
    if (!f.forma) falta.push('a forma de pagamento');
    if (f.de.dia !== 'portal') falta.push('a data');
    if (f.de.periodo !== 'portal') falta.push('o período');
    if (falta.length) { aviso(`O portal mostrou a OS ${os}. Falta ${falta.join(', ')}: confira e clique em Gravar.`, 'bad'); desenha(); return; }
    if (await gravaFechamento({ auto: true })) { try { await chrome.storage.session.set({ [chave]: Date.now() }); } catch (e) { /* ok */ } }
  }
  // 0.12.3 (01/12, L-641 — Ricardo: "o sistema poderia enviar a mensagem da biometria automaticamente pra ela quando chega a essa
  // tela"): o portal mostrou "Biometria pendente" (a Nio já mandou o link) → o painel pede ao NIOGEN a leitura do GED360 da venda
  // aberta, a mesma do botão "Consultar no GED360 agora" da ficha. É essa leitura que manda o aviso ao cliente, uma vez por venda
  // (o banco não repete). O GED360 pode levar alguns segundos para mostrar o envio: tenta 3 vezes, a cada 45 s.
  chrome.runtime.onMessage.addListener((msg, sender) => {
    if (!msg || msg.tipo !== 'portal_bio_pendente' || !sender.tab) return;
    if (S.tabId != null && sender.tab.id !== S.tabId) return;
    pedirLeituraBio(1);
  });
  async function pedirLeituraBio(tentativa, alvoFixo) {
    if (!['admin', 'backoffice'].includes(S.perfil)) return;
    const vendaId = alvoFixo ? alvoFixo.vendaId : (S.dados && S.dados.venda_id) || null;
    const convId = alvoFixo ? alvoFixo.convId : (!vendaId && ehLeadSemVenda() && S.conversa ? S.conversa.id : null);
    if (!vendaId && !convId) {
      aviso('O portal mostra a biometria pendente. Abra a venda no painel para o NIOGEN avisar o cliente sozinho (ou use "Consultar no GED360 agora" na ficha).', 'bad'); desenha(); return;
    }
    const chave = `bio_pedida:${vendaId || convId}`;
    if (tentativa === 1) {
      try { const j = await chrome.storage.session.get(chave); if (j && j[chave]) return; await chrome.storage.session.set({ [chave]: Date.now() }); } catch (e) { /* segue */ }
    }
    const denovo = () => setTimeout(() => pedirLeituraBio(tentativa + 1, { vendaId, convId }), 45000);
    try {
      const r = await api('/functions/v1/credito-consulta', { method: 'POST', body: vendaId ? { acao: 'bio', venda_id: vendaId } : { acao: 'bio', conversa_id: convId } });
      if (r && Array.isArray(r.biometrias) && r.biometrias.length && !r.erro) {
        aviso('Biometria pendente no portal: o NIOGEN leu o GED360 e o aviso do link vai ao cliente sozinho.', 'ok'); desenha(); return;
      }
      if (tentativa < 3) { if (tentativa === 1) { aviso('Biometria pendente no portal: o GED360 ainda não mostra o envio — tento de novo em instantes.', 'ok'); desenha(); } denovo(); return; }
      aviso(`Biometria pendente no portal, mas o GED360 ainda não mostra o envio${r && r.erro ? ` (${r.erro})` : ''}. Use "Consultar no GED360 agora" na ficha em alguns minutos.`, 'bad'); desenha();
    } catch (e) {
      if (tentativa < 3) { denovo(); return; }
      aviso(`Biometria pendente no portal, mas o NIOGEN não conseguiu ler o GED360: ${e.message}. Use "Consultar no GED360 agora" na ficha.`, 'bad'); desenha();
    }
  }
  // 0.13.1 (03/12 — Ricardo: "Por que o próprio portal já não diz o resultado?"): o portal mostrou o resultado da viabilidade ou
  // do crédito com o pedido sendo preenchido à mão → o painel grava na venda aberta, pelo mesmo caminho dos botões (mesmas travas:
  // com aviso de possível duplicado, o "aprovado" espera a caixa "Conferi"). Com a condução rodando, quem grava é ela.
  chrome.runtime.onMessage.addListener((msg, sender) => {
    if (!msg || msg.tipo !== 'portal_resultado_lido' || !sender.tab) return;
    if (S.tabId != null && sender.tab.id !== S.tabId) return;
    if (S.cond && S.cond.rodando) return;
    if (!['admin', 'backoffice'].includes(S.perfil)) return;
    if (!S.venda || !S.dados || !S.dados.venda_id) return;   // lead sem venda: o resultado segue pelo caminho de hoje
    if ((S.registro || {})[msg.qual] === msg.resultado) return;
    const vendaId = S.dados.venda_id;
    registra(msg.qual, msg.resultado, null, msg.motivo || null).then((ok) => {
      if (ok && S.dados && S.dados.venda_id === vendaId) { S.lidoPortal = { ...(S.lidoPortal || {}), [msg.qual]: msg.resultado }; desenha(); }
    });
  });
  chrome.runtime.onMessage.addListener((msg, sender) => {
    if (!msg || msg.tipo !== 'historico_progresso' || !S.hist) return;
    S.hist.progresso = [...(S.hist.progresso || []).slice(-11), msg.texto];
    desenha();
  });
  chrome.tabs.onActivated.addListener(async () => { await abaAtiva(); try { await mandar({ tipo: 'estado?' }); } catch (e) { /* ok */ } });

  // ------------------------------------------------------------------ formatação
  const so = (s) => String(s == null ? '' : s).replace(/\D/g, '');
  const fmtCep = (c) => { const d = so(c); return d.length === 8 ? `${d.slice(0, 5)}-${d.slice(5)}` : (c || ''); };
  const fmtDoc = (d) => { const x = so(d); if (x.length === 11) return `${x.slice(0, 3)}.${x.slice(3, 6)}.${x.slice(6, 9)}-${x.slice(9)}`; return x.length === 14 ? `${x.slice(0, 2)}.${x.slice(2, 5)}.${x.slice(5, 8)}/${x.slice(8, 12)}-${x.slice(12)}` : (d || ''); };
  const celular = (t) => { let d = so(t); if ((d.length === 12 || d.length === 13) && d.startsWith('55')) d = d.slice(2); return d; };
  const fmtCel = (t) => { const d = celular(t); return d.length === 11 ? `(${d.slice(0, 2)}) ${d.slice(2, 7)}-${d.slice(7)}` : d.length === 10 ? `(${d.slice(0, 2)}) ${d.slice(2, 6)}-${d.slice(6)}` : (t || ''); };
  const fmtQuando = (iso) => { try { return new Date(iso).toLocaleString('pt-BR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }); } catch (e) { return ''; } };
  const ha = (iso) => {
    if (!iso) return '';
    const min = Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000));
    if (min < 60) return `há ${min} min`;
    const hrs = Math.round(min / 60);
    return hrs < 48 ? `há ${hrs} h` : `há ${Math.round(hrs / 24)} dias`;
  };
  const semAcento = (s) => String(s == null ? '' : s).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  // mesmo filtro do mari.html: tira o bloco [HANDOFF] e os marcadores internos da Mari
  const limpa = (t) => String(t || '').replace(/\[HANDOFF\][\s\S]*?(\[\/HANDOFF\]|$)/gi, '').replace(/\[[A-Z_]{3,}(?::[^\]]*)?\]/g, '').trim();
  const nomeConversa = (c) => (c.dados && c.dados.nome) || c.nome_contato || fmtCel(c.telefone) || '—';
  // 0.12.2 (L-82, 30/11): o titular da venda pode ser outra pessoa (parente) — a conversa segue no nome de quem fala, a venda no do titular.
  const titularDiferente = (c) => { const t = String((c && c.venda && c.venda.cliente_nome) || '').trim();
    return t && semAcento(t).toLowerCase() !== semAcento(nomeConversa(c)).toLowerCase() ? t : null; };
  const FORMAS = { boleto: ['Boleto', ['boleto', 'boleto bancario']], cartao: ['Cartão', ['cartao de credito', 'cartao', 'credito']], dacc: ['DACC (débito em conta)', ['debito em conta', 'debito automatico', 'dacc']] };

  // ------------------------------------------------------------------ o que cada etapa mostra e o que a extensão escreve
  const matriculaDaVenda = () => MATRICULA_PAP;
  const faltaDe = (d) => ({ falta: true, rot: d });

  // 0.14.0 (0548, Ricardo 15/12, L-1376): venda de empresa = CNPJ, plano da linha Empresas ou segmento MEI/NMEI (quem decide é o banco)
  const ehEmpresa = () => !!(S.dados && S.dados.cliente && (S.dados.cliente.empresa || S.dados.cliente.tipo === 'CNPJ'));
  const faltaCnpj = () => ehEmpresa() && so(S.dados.cliente.documento).length !== 14;
  // linhas de exibição: [rótulo, valor, obrigatório, só conferência]
  function linhasEtapa(n) {
    const d = S.dados; if (!d) return [];
    const v = d.viabilidade, c = d.cliente, k = d.contato, o = d.oferta;
    switch (n) {
      // 0.13.0 (03/12 — Ricardo: "mais simples e com menos informação (...) os dados e alertas necessários apenas para inputar a
      // venda"): saem as linhas que só diziam "não coletamos", a fidelidade fixa e os opcionais vazios; rua, bairro e cidade
      // viram uma linha de conferência. A etapa 7 é a tela de fechamento (sem linhas).
      case 1: return [['PDV', `${d.pdv.uf} · ${d.pdv.codigo}`, true], (MATRICULA_PAP ? ['Vendedor', `${MATRICULA_PAP} · ${MATRICULA_NOME}`, true, true] : ['Vendedor', 'falta MATRICULA_PAP no config.js — escolha à mão', false, true])];
      case 2: { const end = [v.logradouro, v.bairro, [v.cidade, v.uf].filter(Boolean).join('/')].filter(Boolean).join(' · ');
        return [['CEP', fmtCep(v.cep), true], ['Número', v.numero || '', true], ...(v.complemento ? [['Complemento', v.complemento, false]] : []),
          ['Referência', v.referencia || '', true], ...(end ? [['Conferir', end, false, true]] : [])]; }
      // 0.14.0 (0548, L-1376): empresa pede CNPJ e o CPF do sócio; o CPF de quem falou não serve no lugar do CNPJ
      case 3: return [faltaCnpj() ? ['CNPJ', '', true] : [c.tipo, c.documento ? fmtDoc(c.documento) : '', true],
        ...(ehEmpresa() ? [['CPF do sócio', c.cpf_socio ? fmtDoc(c.cpf_socio) : faltaCnpj() && c.documento ? fmtDoc(c.documento) : '', true]] : []),
        ['Nome (Receita)', c.nome || '', true, true]];
      case 4: return [['Celular', k.celular ? fmtCel(k.celular) : '', true], ['E-mail', k.email || '', true]];
      case 5: case 6: { const ad = (o.adicionais || []).map((a) => `${a.nome} × ${a.qtd}`).join(', ');
        return [['Plano', o.plano || '', true], ...(ad ? [['Adicionais', ad, false]] : []),
          ['Forma de pagamento', o.forma_pagamento ? FORMAS[o.forma_pagamento][0] : '', true],
          ...(n === 6 && d.agendamento.preferencia ? [['Período preferido', d.agendamento.preferencia, false, true]] : [])]; }
      default: return [];
    }
  }
  const faltasDaEtapa = (n) => linhasEtapa(n).filter(([, val, obrig]) => obrig && !val).length;

  // campos que o content.js escreve (n = 1..4) ou destaca (n = 5)
  function camposDaEtapa(n) {
    const d = S.dados; if (!d) return [];
    const v = d.viabilidade, c = d.cliente, k = d.contato, o = d.oferta;
    if (n === 1) {
      const mat = matriculaDaVenda();
      return [
        { id: 'uf', modo: 'lista', ph: ['Informe a UF'], busca: d.pdv.uf, match: [d.pdv.uf], exato: true, valor: d.pdv.uf },
        { id: 'pdv', modo: 'lista', ph: ['Insira o código ou nome do seu PDV'], busca: d.pdv.codigo, match: [d.pdv.codigo], valor: d.pdv.codigo },
        ...(mat ? [{ id: 'mat', modo: 'lista', ph: ['Informe a matrícula do vendedor'], busca: mat, match: [mat], valor: mat }] : []),   // sem config: não chuta
      ];
    }
    if (n === 2) {
      const semNum = v.numero && /^(s\/?n|sem numero|sem número)$/i.test(String(v.numero).trim());
      const lista = [
        { id: 'cep', ph: ['Endereço ou CEP'], valor: fmtCep(v.cep), numerico: true },
        semNum ? { id: 'numero', modo: 'opcao', textos: ['Sem número'] } : { id: 'numero', ph: ['Número'], valor: v.numero || '' },
        { id: 'ref', ph: ['Referência'], valor: v.referencia || '' },
      ];
      if (v.complemento) {
        lista.push({ id: 'compl_op', modo: 'opcao', textos: ['Inserir complemento manual'] });
        lista.push({ id: 'compl', ph: ['Complemento 1'], valor: v.complemento });
      } else lista.push({ id: 'compl_op', modo: 'opcao', textos: ['Sem complemento'] });
      return lista;
    }
    if (n === 3) return [{ id: 'doc', ph: ['CPF', 'CPF/CNPJ', 'CNPJ'], valor: faltaCnpj() ? '' : c.documento || '', numerico: true }];
    if (n === 4) {
      const cel = celular(k.celular);
      return [
        { id: 'cel', ph: ['Celular Principal'], valor: cel, numerico: true },
        { id: 'cel2', ph: ['Confirme o celular principal'], valor: cel, numerico: true },
        { id: 'email', ph: ['E-mail'], valor: k.email || '' },
        { id: 'email2', ph: ['Confirme o e-mail'], valor: k.email || '' },
      ];
    }
    if (n === 5) {
      const lista = [];
      if (o.plano) lista.push({ id: 'plano', modo: 'destacar', textos: [o.plano] });
      lista.push({ id: 'fid', modo: 'destacar', textos: ['Com fidelidade'], contem: false });
      (o.adicionais || []).forEach((a, i) => lista.push({ id: `ad${i}`, modo: 'destacar', textos: [a.nome] }));
      if (o.forma_pagamento) lista.push({ id: 'forma', modo: 'destacar', textos: FORMAS[o.forma_pagamento][1] });
      return lista;
    }
    return [];
  }
  const ROTULO_CAMPO = {
    uf: 'UF', pdv: 'PDV', mat: 'Matrícula', cep: 'CEP', numero: 'Número', ref: 'Referência', compl_op: 'Complemento (opção)', compl: 'Complemento',
    doc: 'CPF/CNPJ', cel: 'Celular', cel2: 'Confirme o celular', email: 'E-mail', email2: 'Confirme o e-mail', plano: 'Plano', fid: 'Fidelidade', forma: 'Forma de pagamento',
  };
  const rotuloCampo = (id) => ROTULO_CAMPO[id] || (id.startsWith('ad') ? 'Adicional' : id);

  // ------------------------------------------------------------------ ações
  let tAviso = null;
  function aviso(texto, tipo) {
    S.msg = texto ? { texto, tipo: tipo || 'ok' } : null;
    clearTimeout(tAviso);
    if (S.msg && S.msg.tipo !== 'bad') { const m = S.msg; tAviso = setTimeout(() => { if (S.msg === m) { S.msg = null; desenha(); } }, 9000); }
  }

  async function carregaFila() {
    S.carregando = true; S.filaErro = ''; desenha();
    try { S.fila = (await rpc('portal_prontas')) || []; }
    catch (e) { S.filaErro = e.message; S.fila = S.fila || []; }
    S.carregando = false; desenha();
  }
  // ---- conversas da Mari em andamento (rev. 08/11): abertas, Chatwoot não resolvido, sem pedido aberto e fora de Saída.
  const podeVerConversas = () => ['admin', 'backoffice'].includes(S.perfil);
  async function carregaConversas() {
    if (!podeVerConversas()) { S.convs = []; desenha(); return; }
    S.convsCarregando = true; S.convsErro = ''; desenha();
    try {
      // 0.6.3 (Ricardo, 12/11): TODAS as conversas da Mari — qualquer status, resolvida no Chatwoot ou não, com pedido ou não.
      // Só o canal de teste fica fora. O estado de cada uma aparece num selo (statusConversa).
      const q = `/rest/v1/mari_conversas?select=${encodeURIComponent(COLS_CONV)}&or=(canal.is.null,canal.neq.teste)`
        + '&order=updated_at.desc&limit=1000';
      S.convs = (await api(q)) || [];
    } catch (e) { S.convsErro = e.message; S.convs = S.convs || []; }
    S.convsCarregando = false; desenha();
  }
  async function carregaTurnos() {
    const c = S.conversa; if (!c) return;
    S.turnosCarregando = true; S.turnosErro = ''; desenha();
    try {
      const r = (await api(`/rest/v1/mari_turnos?select=id,papel,texto,created_at&conversa_id=eq.${encodeURIComponent(c.id)}`
        + '&papel=in.(lead,mari,humano)&order=created_at.desc,id.desc&limit=400')) || [];
      if (S.conversa && S.conversa.id === c.id) S.turnos = r.reverse();
    } catch (e) { S.turnosErro = e.message; }
    S.turnosCarregando = false; desenha();
  }
  // O bloco "Dados para o portal" montado a partir do que a Mari já coletou (mesmo formato do dados_portal).
  function dadosDaConversa(c, plano) {
    const d = c.dados || {}, ec = c.endereco_cep || {};
    const doc = so(d.cpf);
    const vazio = (x) => { const t = String(x == null ? '' : x).trim(); return t || null; };
    return {
      venda_id: c.venda_id || null, conversa_id: c.id, status: null, pedido: null,
      pdv: { ...PDV, matricula: MATRICULA_PAP, vendedor: MATRICULA_NOME },
      viabilidade: { cep: vazio(c.cep), numero: vazio(c.numero), complemento: vazio(c.complemento), referencia: vazio(d.referencia),
        logradouro: ec.logradouro || null, bairro: ec.bairro || null, cidade: c.cidade || ec.localidade || null, uf: c.uf || ec.uf || null },
      cliente: { tipo: doc.length === 14 ? 'CNPJ' : 'CPF', documento: doc || null, nome: d.nome || c.nome_contato || null,
        empresa: doc.length === 14 || c.segmento === 'empresas' || /^E-/.test(c.plano_escolhido || ''), cpf_socio: so(d.cpf_socio) || null,
        segmento: c.mei === true ? 'MEI' : c.segmento === 'empresas' ? 'NMEI' : 'PF' },
      contato: { celular: so(d.telefone || c.telefone) || null, email: vazio(d.email) },
      oferta: { plano: plano || null, adicionais: [], forma_pagamento: c.forma_pagamento || null },
      agendamento: { preferencia: vazio(c.instalacao_preferencia || c.visita_preferencia) },
    };
  }
  // Botão "Atualizar" do topo: recarrega do NIOGEN o que está aberto (o cliente pode ter respondido e a Mari coletado mais dado).
  // Mantém a etapa escolhida, os resultados do preenchimento e o nº do pedido digitado.
  async function planoDaConversa(c) {
    if (!c.plano_escolhido) return null;
    const p = await api(`/rest/v1/config_planos?select=nome&codigo=eq.${encodeURIComponent(c.plano_escolhido)}`).catch(() => null);
    return (p && p[0] && p[0].nome) || c.plano_escolhido;
  }
  async function atualizarTudo() {
    if (S.atualizando) return;
    S.atualizando = true; desenha();
    try {
      if (S.dados) {
        const convId = S.conversa && S.conversa.id;
        let conv = null;
        if (convId && podeVerConversas()) {
          const r = await api(`/rest/v1/mari_conversas?select=${encodeURIComponent(COLS_CONV)}&id=eq.${encodeURIComponent(convId)}`);
          conv = (r && r[0]) || null;
        }
        if (S.venda) {
          const d = await rpc('dados_portal', { p_venda_id: S.venda.venda_id });
          if (!d) throw new Error('Não achei mais essa venda (ou você perdeu o acesso).');
          S.dados = d; S.venda = { ...S.venda, cliente_nome: (d.cliente && d.cliente.nome) || S.venda.cliente_nome };
          if (conv) S.conversa = conv;
        } else if (conv) {
          S.conversa = conv; S.dados = dadosDaConversa(conv, await planoDaConversa(conv));
        } else if (convId) {
          throw new Error('Essa conversa não está mais disponível.');
        }
        if (S.conversa && (S.orelha === 'conversa' || S.turnos != null)) await carregaTurnos();
        await carregaPorta();
        aviso('Dados atualizados.', 'ok');
      } else {
        await Promise.all([carregaFila(), carregaConversas()]);
        aviso('Listas atualizadas.', 'ok');
      }
    } catch (e) { aviso(e.message, 'bad'); }
    S.atualizando = false; desenha();
  }

  async function abreConversa(c, orelha) {
    S.ocupado = true; aviso(''); desenha();
    try {
      const plano = await planoDaConversa(c);
      S.venda = null; S.conversa = c; S.dados = dadosDaConversa(c, plano);
      S.matricula = ''; S.pedido = ''; S.os = ''; S.orelha = orelha || 'portal'; S.turnos = null; S.turnosErro = '';
      await Promise.all([carregaJornada(), carregaPorta()]);
      window.scrollTo(0, 0);
      if (S.orelha === 'conversa') carregaTurnos();
      try { await mandar({ tipo: 'estado?' }); } catch (e) { /* aviso aparece ao preencher */ }
    } catch (e) { aviso(e.message, 'bad'); }
    S.ocupado = false; desenha();
  }
  // 0.7.3 (16/11, migration 0236): lead conduzido pelo time sem venda → cria a venda (lead_virar_venda, admin/backoffice) e abre.
  // Só grava no NIOGEN; não clica nem lê nada no portal.
  async function virarVenda(c) {
    if (!c || c.venda_id) return;
    if (!window.confirm('Abrir a venda deste lead?\n\nUse quando o pedido foi (ou vai ser) aberto no portal. A venda nasce em Qualificado e aí você grava a OS e a agenda (etapa 7).')) return;
    S.ocupado = true; aviso(''); desenha();
    try {
      await sincronizaLidos();   // 0.10.0: o que está no portal completa a ficha antes de virar venda
      const r = await rpc('lead_virar_venda', { p_conversa: c.id });
      const vid = r && r.venda_id;
      if (!vid) throw new Error('A venda não foi criada.');
      c.venda_id = vid;
      S.ocupado = false;
      await abreVenda({ venda_id: vid, cliente_nome: nomeConversa(c) });
      aviso(r.repetido ? 'Este lead já tinha venda: abri a venda.' : 'Venda aberta no NIOGEN. Feche o pedido na etapa 7.', 'ok');
    } catch (e) { aviso(e.message, 'bad'); }
    S.ocupado = false; desenha();
  }
  async function abreVenda(item) {
    S.ocupado = true; aviso(''); desenha();
    try {
      const d = await rpc('dados_portal', { p_venda_id: item.venda_id });
      if (!d) throw new Error('Não achei essa venda (ou você não tem acesso).');
      S.venda = { ...item, cliente_nome: (d.cliente && d.cliente.nome) || item.cliente_nome }; S.dados = d; S.matricula = ''; S.pedido = ''; S.os = '';
      await Promise.all([carregaJornada(), carregaPorta()]);
      // 0102 (trava B1): avisos de possível duplicado (⚠️ ↩️ 🏠 📱) da ficha única — com aviso, o Gravar pede a conferência.
      S.selos = []; S.conferiRecompra = false;
      try { const av = await rpc('ficha_avisos', { p_venda: item.venda_id }); S.selos = ((av && av.selos) || []).filter((x) => x.venda_id !== item.venda_id); } catch (e) { S.selos = []; }
      S.orelha = 'portal'; S.turnos = null; S.turnosErro = ''; S.conversa = null;
      // a conversa da Mari que gerou a venda (se houver e se o perfil enxerga) — alimenta a orelha "Conversa"
      if (podeVerConversas()) {
        const r = await api(`/rest/v1/mari_conversas?select=${encodeURIComponent(COLS_CONV)}&venda_id=eq.${encodeURIComponent(item.venda_id)}`
          + '&order=created_at.desc&limit=1').catch(() => null);
        S.conversa = (r && r[0]) || null;
      }
      window.scrollTo(0, 0);
      try { await mandar({ tipo: 'estado?' }); } catch (e) { /* aviso aparece ao preencher */ }
    } catch (e) { aviso(e.message, 'bad'); }
    S.ocupado = false; desenha();
  }
  async function voltar() {
    S.venda = null; S.dados = null; S.resultados = {}; S.matricula = ''; S.pedido = ''; S.os = ''; aviso('');
    S.feitas = {}; S.registro = null; S.osForm = null; S.etapaManual = null; S.todos = false;   // ficam guardados em storage.session; reabrir acende de novo
    S.conversa = null; S.turnos = null; S.orelha = 'portal';
    try { await mandar({ tipo: 'limpar' }); } catch (e) { /* ok */ }
    desenha();
    if (S.aba === 'conversas') carregaConversas(); else carregaFila();
  }
  function trocaOrelha(o) {
    S.orelha = o; desenha();
    if (o === 'conversa' && S.conversa && S.turnos == null && !S.turnosCarregando) carregaTurnos();
  }
  function trocaAba(a) {
    S.aba = a; desenha();
    if (a === 'conversas' && S.convs == null) carregaConversas();
  }
  // ---- 0.5.0 — jornada: etapas acesas até "Concluir". Guarda só números de etapa, resultados do preenchimento e do registro
  //      (nada de dado de cliente) em chrome.storage.session, por venda/conversa.
  const chaveJornada = () => (S.dados ? `jornada:${S.dados.venda_id || S.dados.conversa_id || ''}` : null);
  async function salvaJornada() {
    const k = chaveJornada(); if (!k) return;
    try { await chrome.storage.session.set({ [k]: { feitas: S.feitas, resultados: S.resultados, registro: S.registro || null, manual: S.etapaManual || null } }); } catch (e) { /* ok */ }
  }
  async function carregaJornada() {
    S.feitas = {}; S.resultados = {}; S.registro = null; S.osForm = null; S.etapaManual = null; S.todos = false; S.fech = null; S.lidoPortal = null; S.corrige = null;
    const k = chaveJornada(); if (!k) return;
    try {
      const g = (await chrome.storage.session.get(k))[k];
      if (g) { S.feitas = g.feitas || {}; S.resultados = g.resultados || {}; S.registro = g.registro || null; S.etapaManual = g.manual || null; }
    } catch (e) { /* ok */ }
  }
  async function limpaJornada() {
    const k = chaveJornada();
    S.feitas = {}; S.resultados = {}; S.registro = null; S.osForm = null; S.etapaManual = null; S.todos = false;
    if (k) { try { await chrome.storage.session.remove(k); } catch (e) { /* ok */ } }
  }
  const acende = (n) => { if (!S.feitas[n]) { S.feitas[n] = true; salvaJornada(); } };
  function acendeAnteriores() {   // o portal mostrou uma etapa maior → as anteriores estão feitas
    let mudou = false;
    for (let i = 1; i < (S.etapaAuto || 0); i++) if (!S.feitas[i]) { S.feitas[i] = true; mudou = true; }
    if (mudou) salvaJornada();
  }
  // etapa em foco: escolha manual > a aberta no portal > a primeira ainda não feita
  const etapaFoco = () => S.etapaManual || S.etapaAuto || ([1, 2, 3, 4, 5, 6, 7].find((i) => !S.feitas[i]) || 1);
  const etapaAtual = () => S.etapaManual || S.etapaAuto;

  async function preencherEtapa(n) {
    const campos = camposDaEtapa(n);
    let fechou = false;
    S.ocupado = true; aviso(''); desenha();
    try {
      const r = await mandar({ tipo: 'preencher', campos });
      const mapa = {}; (r.resultados || []).forEach((x) => { mapa[x.id] = x.estado; });
      S.resultados[n] = campos.map((c) => ({ id: c.id, estado: mapa[c.id] || 'nao_achado' }));
      const ok = S.resultados[n].filter((x) => ['ok', 'ja', 'destacado'].includes(x.estado)).length;
      // Etapa fechada (tudo escrito/destacado, ou o que falta é dado que não temos) → o painel desce para a próxima.
      // Se algum campo pede você (não apareceu ainda, opção ambígua, portal recusou), fica nesta etapa mostrando o resultado.
      fechou = n < 7 && S.resultados[n].every((x) => ['ok', 'ja', 'destacado', 'sem_valor'].includes(x.estado));
      if (fechou) S.feitas[n] = true;
      salvaJornada();
      if (ok && S.dados.venda_id) { api('/rest/v1/eventos_venda', { method: 'POST', headers: { Prefer: 'return=minimal' },
        body: { venda_id: S.dados.venda_id, tipo: n === 5 ? 'portal_extensao_destacado' : 'portal_extensao_preenchido', detalhe: { etapa: n, campos: ok } } }).catch(() => {}); }
      aviso(n === 5 ? 'Destaquei no portal o que a venda tem. Confira e clique você.' : 'Pronto — confira os campos no portal e clique você mesmo em Buscar/Avançar.', 'ok');
    } catch (e) { aviso(e.message, 'bad'); }
    S.ocupado = false; desenha();
  }
  // 0092: registra no NIOGEN o que o portal respondeu (viabilidade na etapa 2, crédito na etapa 3) — o mesmo botão da ficha.
  // 0111 (Ricardo, 10/11): o nº do pedido só existe na OS. Crédito aprovado aqui = etapa Biometria no NIOGEN (etiqueta + aviso do link).
  const aprovou = (qual, resultado) => qual === 'credito' && ['aprovado', 'so_cartao'].includes(resultado);
  // 20/11 (revisão da extensão): grava na venda que estava aberta quando a condução começou (vendaFixa) — antes usava a do momento
  // da mensagem, e trocar de venda no meio gravava o crédito na outra. Devolve true/false (a condução mostra se não gravou).
  async function registra(qual, resultado, vendaFixa, motivo) {
    const vendaId = vendaFixa || (S.dados && S.dados.venda_id);
    if (!vendaId) { aviso('Abra uma venda para registrar.', 'bad'); desenha(); return false; }
    const mesma = S.dados && S.dados.venda_id === vendaId;
    if (aprovou(qual, resultado) && (!mesma || ((S.selos || []).length && !S.conferiRecompra))) {
      aviso(mesma ? 'Marque "Conferi: não é cliente nem endereço Nio" — há aviso de possível duplicado nesta venda.'
        : 'A venda aberta no painel mudou durante a condução: grave o crédito na ficha da venda certa.', 'bad'); desenha(); return false;
    }
    S.ocupado = true; aviso(''); desenha();
    let ok = false;
    try {
      if (aprovou(qual, resultado) && (S.selos || []).length) {
        try { await rpc('venda_conferencia_recompra', { p_venda: vendaId, p_selos: S.selos.map((x) => x.tipo), p_origem: 'extensao' }); } catch (e) { /* não segura a venda */ }
      }
      // 0.13.5 (0513, L-1297): motivo 'debito_nio' = negado por débito na Nio (sem oferta do parente ao cliente; pendência de negociação)
      const r = await rpc('backoffice_momento', { p_venda: vendaId, p_momento: qual, p_dados: { resultado, origem: 'extensao', ...(motivo ? { motivo } : {}) } });
      if (mesma) {
        S.registro = { ...(S.registro || {}), [qual]: resultado };
        S.feitas[qual === 'viabilidade' ? 2 : 3] = true; salvaJornada();
        S.fech = null;   // 0.14.0: o fechamento relê crédito e biometria
        await carregaPorta();
      }
      aviso(`${(r && r.resumo) || 'Registrado no NIOGEN'}${r && r.aviso ? ` · ${r.aviso}` : ''}`, r && r.aviso ? 'bad' : 'ok');
      ok = true;
    } catch (e) { aviso(e.message, 'bad'); }
    S.ocupado = false; desenha();
    return ok;
  }
  // ================================================================== 0.6.0 — Conduzir até o Resumo (12/11/2026)
  // O painel liga as travas de rede SÓ na aba do portal (regras de sessão do declarativeNetRequest com tabIds) enquanto o content.js
  // conduz; desliga ao parar ou chegar ao Resumo. Passo a passo: cada botão do portal passa por aqui (Seguir / Parar).
  // Dado de cliente só em memória (S); o evento portal_extensao_conduzido guarda só etapa, motivo, modo, duração e popup redigido.
  const TR = window.NIOGEN_TRAVAS;
  const CHAVE_MODO = 'niogen_modo_conduzir';
  S.cond = null;   // { rodando, modo, log: [], pergunta, pausa, fim, posEtapa2, trava }
  S.modoConduzir = 'passo';
  chrome.storage.local.get(CHAVE_MODO).then((g) => { if (g && g[CHAVE_MODO] === 'direto') S.modoConduzir = 'direto'; }).catch(() => {});
  const podeConduzir = () => ['admin', 'backoffice'].includes(S.perfil) && !!S.venda;
  function faltasConduzir() {
    const d = S.dados; if (!d) return ['venda'];
    const v = d.viabilidade, f = [];
    if (!v.cep) f.push('CEP');
    if (!v.numero) f.push('número (ou "sem número")');
    if (faltaCnpj()) f.push('CNPJ (etapa 3)'); else if (!d.cliente.documento) f.push('CPF');
    if (!d.contato.celular) f.push('celular');
    if (!d.contato.email) f.push('e-mail');
    if (!d.oferta.plano) f.push('plano');
    if (!d.oferta.forma_pagamento) f.push('forma de pagamento');
    if ((S.selos || []).length && !S.conferiRecompra) f.push('a conferência de recompra (etapa 3)');
    return f;
  }
  async function redeLigar(posEtapa2) {
    if (S.tabId == null) return;
    // Confere cada regex no próprio Chrome antes de ligar: se uma for recusada, a mensagem diz qual (e a condução não começa).
    for (const r of TR.regrasRede(S.tabId, !!posEtapa2)) {
      const ok = await chrome.declarativeNetRequest.isRegexSupported({ regex: r.condition.regexFilter, isCaseSensitive: false });
      if (!ok.isSupported) throw new Error(`trava de rede ${r.id} recusada pelo Chrome (${ok.reason}) — avise o Claude Code`);
    }
    await chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: TR.idsRegras(), addRules: TR.regrasRede(S.tabId, !!posEtapa2) });
  }
  async function redeDesligar() {
    try { await chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: TR.idsRegras() }); } catch (e) { /* ok */ }
  }
  // trava de rede disparou (extensão sem compactação: onRuleMatchedDebug) → para a condução e mostra só o caminho, sem query
  try {
    chrome.declarativeNetRequest.onRuleMatchedDebug.addListener((info) => {
      if (!S.cond || !S.cond.rodando || !info || !info.rule || !TR.idsRegras().includes(info.rule.ruleId)) return;
      const req = info.request || {};
      if (req.tabId !== S.tabId) return;
      let caminho = '';
      try { caminho = new URL(req.url).pathname; } catch (e) { caminho = '?'; }
      if (info.rule.ruleId - 7300 >= 100) return;   // regra de liberação (portabilidade consulta, leitura do carrinho)
      S.cond.trava = `${(req.method || '').toUpperCase()} ${caminho}`;
      condLog(`Trava de rede: o portal tentou ${S.cond.trava} — barrei e parei.`);
      mandar({ tipo: 'conduzir_parar' }).catch(() => {});
      desenha();
    });
  } catch (e) { /* sem a permissão de feedback: a trava continua barrando, só não avisa */ }
  function condLog(t) { if (!S.cond) return; S.cond.log = [...S.cond.log.slice(-7), t]; }
  async function planoPortal() {
    const o = S.dados.oferta;
    const r = await api(`/rest/v1/config_planos?select=nome,nome_curto,velocidade_mb,preco,preco_cartao&ativo=eq.true&nome=eq.${encodeURIComponent(o.plano)}`).catch(() => []);
    const cartao = o.forma_pagamento === 'cartao';
    const megas = [...new Set((r || []).map((p) => p.velocidade_mb).filter(Boolean))];
    return {
      nomes: [o.plano, ...(r || []).map((p) => p.nome_curto).filter(Boolean)],
      megas: megas.length === 1 ? megas[0] : null,
      precos: [...new Set((r || []).map((p) => Number(cartao && p.preco_cartao != null ? p.preco_cartao : p.preco)).filter((x) => !Number.isNaN(x)))],
    };
  }
  // 16/11 (0233): unidade = a que o HUMANO tocou na lista do portal (confirmada com o cliente) — vale só para esta condução.
  async function conduzir(unidade) {
    if (!podeConduzir() || (S.cond && S.cond.rodando)) return;
    const falta = faltasConduzir();
    if (falta.length) { aviso(`Falta: ${falta.join(', ')}.`, 'bad'); desenha(); return; }
    await abaAtiva();
    S.cond = { rodando: true, modo: S.modoConduzir, log: [], pergunta: null, pausa: null, fim: null, posEtapa2: false, trava: null, t0: Date.now(),
      vendaId: S.dados && S.dados.venda_id };   // 20/11: a venda desta condução (o registro vai sempre para ela)
    aviso(''); desenha();
    let r = null;
    try {
      await redeLigar(false);
      condLog(`Travas de rede ligadas nesta aba. Modo: ${S.modoConduzir === 'passo' ? 'Passo a passo' : 'Direto'}.`);
      desenha();
      const d = S.dados;
      const viab = typeof unidade === 'string' && unidade ? { ...d.viabilidade, complemento: unidade } : d.viabilidade;
      if (viab !== d.viabilidade) condLog(`Unidade escolhida por você: ${unidade}.`);
      const venda = { modo: S.modoConduzir, pdv: d.pdv, matricula: MATRICULA_PAP, viabilidade: viab, cliente: d.cliente, contato: d.contato,
        oferta: d.oferta, planoPortal: await planoPortal() };
      r = await mandar({ tipo: 'conduzir', venda });
    } catch (e) { r = { ok: false, motivo: 'popup', texto: e.message, etapa: null }; }
    finally { await redeDesligar(); }
    if (S.cond.trava && r && r.motivo !== 'resumo') r = { ...r, motivo: 'trava', texto: `Trava de rede: ${S.cond.trava}` };
    const regras = await chrome.declarativeNetRequest.getSessionRules().catch(() => []);
    S.cond = { ...S.cond, rodando: false, pergunta: null, pausa: null, fim: r || { ok: false, motivo: 'popup', texto: 'sem resposta da aba' },
      regrasAtivas: (regras || []).filter((x) => TR.idsRegras().includes(x.id)).length };
    if (r && r.motivo === 'resumo') { [1, 2, 3, 4, 5].forEach((n) => { S.feitas[n] = true; }); salvaJornada(); }
    // evento (regra 18: medir em 7 dias) — sem CPF/telefone/e-mail
    const vendaEv = (S.cond && S.cond.vendaId) || (S.dados && S.dados.venda_id);
    if (vendaEv) {
      const motivoEv = { resumo: 'resumo', recompra: 'recompra', credito: 'credito', oferta: 'oferta', dacc: 'dacc', timeout: 'timeout', humano: 'humano', parou: 'parou', painel: 'parou', trava: 'trava' }[r && r.motivo] || 'popup';
      api('/rest/v1/eventos_venda', { method: 'POST', headers: { Prefer: 'return=minimal' }, body: { venda_id: vendaEv, tipo: 'portal_extensao_conduzido',
        detalhe: { etapa_parada: (r && r.etapa) || null, motivo: motivoEv, modo: S.cond.modo, duracao_s: (r && r.duracao_s) || Math.round((Date.now() - S.cond.t0) / 1000),
          popup: r && r.extra && r.extra.popup ? TR.redigir(r.extra.popup) : null, texto: r && r.texto ? TR.redigir(r.texto) : null } } }).catch(() => {});
    }
    desenha();
  }
  // 0383: Saída "Já tem pedido Nio no CPF/endereço" pela mesma função da ficha (lead_sair) — nunca grava status direto
  async function saidaPedidoNio(classe) {
    const vendaId = (S.cond && S.cond.vendaId) || (S.dados && S.dados.venda_id);
    const motivo = classe === 'pedido_endereco' ? 'pedido_nio_endereco' : 'pedido_nio_cpf';
    const nome = classe === 'pedido_endereco' ? 'Já tem pedido Nio no endereço' : 'Já tem pedido Nio no CPF';
    if (!vendaId || !window.confirm(`Registrar a Saída "${nome}" nesta venda? O lead sai da Live; volta quando o pedido de lá cair (Reabrir).`)) return;
    S.ocupado = true; aviso(''); desenha();
    try {
      const r = await rpc('lead_sair', { p_conversa: null, p_venda: vendaId, p_motivo: motivo, p_sub: null, p_volta: null,
        p_obs: 'o portal mostrou o pedido em andamento (extensão)', p_cancelou_portal: null });
      aviso((r && r.resumo) || `Saída "${nome}" registrada no NIOGEN.`, 'ok');
      condLog(`✓ Saída "${nome}" registrada no NIOGEN.`);
    } catch (e) { aviso(`${e.message} — registre a Saída pela ficha.`, 'bad'); }
    S.ocupado = false; desenha();
  }
  async function pararConducao() {
    try { await mandar({ tipo: 'conduzir_parar' }); } catch (e) { /* ok */ }
    await redeDesligar();
    if (S.cond && S.cond.pergunta) { S.cond.pergunta.responde({ seguir: false }); S.cond.pergunta = null; }
    condLog('Parado por você — a tela do portal é sua.');
    desenha();
  }
  chrome.runtime.onMessage.addListener((msg, sender, responde) => {
    if (!msg || !String(msg.tipo || '').startsWith('conduzir_') || !sender.tab || (S.tabId != null && sender.tab.id !== S.tabId)) return false;
    if (!S.cond || !S.cond.rodando) { if (msg.tipo === 'conduzir_pergunta') responde({ seguir: false }); return false; }
    if (msg.tipo === 'conduzir_progresso') {
      condLog(msg.texto);
      if (msg.pausa !== undefined) S.cond.pausa = msg.pausa ? { motivo: msg.pausa, texto: msg.texto } : null;
      if (msg.etapa >= 3 && !S.cond.posEtapa2) { S.cond.posEtapa2 = true; redeLigar(true).catch(() => {}); condLog('Etapa 3: trava de "interesse" ligada.'); }
      desenha(); return false;
    }
    if (msg.tipo === 'conduzir_pergunta') {
      if (msg.etapa >= 3 && !S.cond.posEtapa2) { S.cond.posEtapa2 = true; redeLigar(true).catch(() => {}); }
      S.cond.pergunta = { texto: msg.texto, responde };
      desenha(); return true;   // responde depois (Seguir / Parar)
    }
    if (msg.tipo === 'conduzir_registro') {
      const rot = { viavel: 'Viável', aprovado: 'aprovado', so_cartao: 'só cartão', negado: 'negado', pendente: 'pendente' }[msg.resultado] || msg.resultado;
      condLog(msg.qual === 'viabilidade' ? `${rot} — registrando no NIOGEN.` : `Crédito ${rot} — registrando no NIOGEN.`);
      // 20/11: espera a gravação e diz no registro da condução se não gravou (antes o erro sumia num aviso coberto pelos seguintes)
      registra(msg.qual, msg.resultado, S.cond.vendaId, msg.motivo || null).then((ok) => { condLog(ok ? `✓ ${rot} gravado no NIOGEN.` : `⚠ ${rot} NÃO foi gravado no NIOGEN — grave na ficha.`); desenha(); });
      responde({ ok: true }); return false;
    }
    return false;
  });
  function responderPergunta(seguir) {
    const p = S.cond && S.cond.pergunta; if (!p) return;
    S.cond.pergunta = null;
    condLog(seguir ? `✓ ${p.texto}` : 'Parado por você.');
    p.responde({ seguir });
    if (!seguir) redeDesligar();
    desenha();
  }
  async function seguirPausa() { try { await mandar({ tipo: 'conduzir_seguir' }); } catch (e) { aviso(e.message, 'bad'); } }
  async function testarTravaConducao() {
    const res = [];
    for (const t of ['Seguir fora da área', 'Salvar interesse', 'Finalizar pedido', 'Abrir OS']) {
      try { const r = await mandar({ tipo: 'conduzir_teste_trava', texto: t }); res.push(`${r.ok ? '✓' : '✗'} ${r.msg}`); } catch (e) { res.push(e.message); }
    }
    aviso(res.join(' · '), res.every((x) => x.startsWith('✓')) ? 'ok' : 'bad'); desenha();
  }
  const ROT_MOTIVO = { resumo: 'Chegou ao Resumo', recompra: 'Recompra (pedido já existe)', credito: 'Crédito', oferta: 'Oferta', dacc: 'Pagamento é com você',
    timeout: 'O portal demorou', humano: 'Você mexeu no portal', parou: 'Parado', painel: 'Parado por você', trava: 'Trava de segurança', popup: 'Aviso do portal' };
  function blocoConduzir() {
    if (!podeConduzir()) return null;
    const c = S.cond;
    const B = (rot, fn, forte, dis) => h('button', { class: `btn btn-sm ${forte ? 'btn-acc' : ''}`, type: 'button', disabled: !!dis, onclick: fn }, rot);
    // 0.6.2: só status no meio (curto); Seguir/Parar/Conduzir ficam no rodapé fixo (acoesRodape)
    if (c && c.rodando) {
      return h('section', { class: 'conduzir rodando' },
        h('div', { class: 'cond-tit' }, h('b', {}, 'Conduzindo até o Resumo'), h('span', { class: 'chip acc' }, c.modo === 'passo' ? 'Passo a passo' : 'Direto')),
        h('ul', { class: 'cond-log' }, c.log.slice(-3).map((x) => h('li', {}, x))),
        c.pergunta ? h('div', { class: 'cond-pergunta' }, h('span', {}, c.pergunta.texto)) : null,
        c.pausa ? h('div', { class: 'aviso bad' }, h('b', {}, 'Sua vez: '), c.pausa.texto) : null);
    }
    const falta = faltasConduzir();
    const fim = c && c.fim;
    const resumo = fim && fim.motivo === 'resumo' ? fim.resumo : null;
    const finais = resumo ? resumo.botoes.filter((b) => !['voltar', 'avancar', 'cancelar'].includes(TR.textoBotao(b))) : [];
    const o = S.dados.oferta, v = S.dados.viabilidade;
    return h('section', { class: 'conduzir' },
      h('div', { class: 'cond-tit', title: 'Eu preencho e avanço as Etapas 1–5 e paro no Resumo, sem salvar. O clique que grava o pedido, a biometria e o pagamento são seus.'
          + ' Passo a passo: antes de cada botão eu pergunto.' },
        h('b', {}, 'Conduzir'), h('span', { class: 'grow' }),
        h('div', { class: 'seg' }, ['passo', 'direto'].map((m) => h('button', { type: 'button', class: S.modoConduzir === m ? 'on' : '',
          onclick: () => { S.modoConduzir = m; chrome.storage.local.set({ [CHAVE_MODO]: m }).catch(() => {}); desenha(); } }, m === 'passo' ? 'Passo a passo' : 'Direto')))),
      falta.length ? h('div', { class: 'sub bad' }, `Falta: ${falta.join(', ')}.`) : null,
      fim ? h('div', { class: `aviso ${fim.motivo === 'resumo' ? 'ok' : 'bad'}` },
        h('b', {}, `${ROT_MOTIVO[fim.motivo] || fim.motivo}${fim.etapa && fim.motivo !== 'resumo' ? ` · Etapa ${fim.etapa}` : ''}${fim.duracao_s ? ` · ${fim.duracao_s} s` : ''}`),
        fim.motivo === 'resumo'
          ? h('div', {}, `Confira e clique você${finais.length ? ` em "${finais[finais.length - 1]}"` : ' no botão final'}. Eu não clico em nada no Resumo.`)
          : h('div', {}, fim.texto || ''),
        // 0.6.2: o texto do portal fica recolhido; "travas desligadas" só aparece se NÃO estiverem (é o normal)
        // 16/11 (0233): unidade fora da lista → as unidades do portal em botões; o toque refaz a condução com a escolhida
        fim.extra && fim.extra.tipo === 'unidade' && (fim.extra.lista || []).length ? h('div', { class: 'sub' },
          h('div', {}, h('b', {}, 'Qual é a unidade do cliente?'), ' Confirme com ele — nunca escolha outra para o pedido passar. Não é nenhuma? Peça o cadastro à Nio e marque na Live.'),
          h('div', { class: 'seg' }, fim.extra.lista.slice(0, 24).map((u) => h('button', { type: 'button', class: 'btn btn-sm', disabled: S.ocupado,
            onclick: () => conduzir(u) }, u)))) : null,
        // 0383 (L-82, Ricardo 24/11): o portal disse que já existe pedido Nio no CPF ou no endereço → a Saída certa a 1 clique (do humano)
        fim.extra && ['pedido_endereco', 'pedido_em_andamento'].includes(fim.extra.classe) && ((S.cond && S.cond.vendaId) || (S.dados && S.dados.venda_id))
          ? h('div', { class: 'sub' }, h('button', { type: 'button', class: 'btn btn-sm', disabled: S.ocupado, onclick: () => saidaPedidoNio(fim.extra.classe) },
              `Registrar Saída · Já tem pedido Nio no ${fim.extra.classe === 'pedido_endereco' ? 'endereço' : 'CPF'}`),
            h('span', {}, ' Só se o cliente não for cancelar o pedido de lá. Cancelou? Espere a Nio baixar e conduza de novo.')) : null,
        fim.extra && (fim.extra.popup || fim.extra.lista) ? h('details', { class: 'sub cond-det' }, h('summary', {}, 'O que o portal disse'),
          fim.extra.popup ? h('div', {}, fim.extra.popup) : null,
          fim.extra.lista ? h('div', {}, `Opções: ${fim.extra.lista.join(' · ')}`) : null) : null,
        c.regrasAtivas ? h('div', { class: 'sub bad' }, `Atenção: ${c.regrasAtivas} trava(s) de rede ainda ativa(s).`) : null) : null,
      resumo ? h('div', { class: 'cond-resumo' },
        h('div', { class: 'etapa-tit' }, 'A venda × o Resumo do portal'),
        h('div', { class: 'linha' }, h('span', { class: 'rot' }, 'Plano'), h('span', { class: 'val' }, o.plano || '—'), h('span')),
        h('div', { class: 'linha' }, h('span', { class: 'rot' }, 'Pagamento'), h('span', { class: 'val' }, o.forma_pagamento ? FORMAS[o.forma_pagamento][0] : '—'), h('span')),
        h('div', { class: 'linha' }, h('span', { class: 'rot' }, 'Endereço'), h('span', { class: 'val' }, [v.logradouro, v.numero, v.complemento].filter(Boolean).join(', ')), h('span')),
        h('details', { class: 'sub cond-det' }, h('summary', {}, 'Texto do Resumo do portal'), h('pre', { class: 'cond-pre' }, resumo.texto))) : null);
  }

  async function concluiVenda() {
    S.fila = (S.fila || []).filter((x) => x.venda_id !== (S.venda || {}).venda_id);
    await limpaJornada();   // "Concluir" apaga as luzes guardadas desta venda
    S.venda = null; S.dados = null; S.resultados = {}; S.pedido = ''; S.os = ''; S.matricula = ''; S.semAviso = false; S.registro = null; S.osForm = null;
    S.conversa = null; S.turnos = null; S.orelha = 'portal'; S.aba = 'vendas';
    try { await mandar({ tipo: 'limpar' }); } catch (e) { /* ok */ }
    aviso('');
    desenha();
  }
  async function gravaPedido() {   // legado (antes de 0111); sem botão desde 10/11
    const ped = S.pedido.trim();
    if (!ped) { aviso('Digite o número do pedido que o portal mostrou.', 'bad'); desenha(); return; }
    if ((S.selos || []).length && !S.conferiRecompra) {
      aviso('Marque "Conferi: não é cliente nem endereço Nio" — há aviso de possível duplicado nesta venda.', 'bad'); desenha(); return;
    }
    S.ocupado = true; aviso(''); desenha();
    try {
      if ((S.selos || []).length) {
        try { await rpc('venda_conferencia_recompra', { p_venda: S.dados.venda_id, p_selos: S.selos.map((x) => x.tipo), p_origem: 'extensao' }); } catch (e) { /* não segura a venda */ }
      }
      // 0082 (fluxo único do backoffice): o momento "pedido" grava o nº e, sozinho, põe a etiqueta biometria-pendente, deixa a
      // nota e avisa o cliente na conversa (janela de 24 h; sem teto de contatos desde 10/11).
      const r = await rpc('backoffice_momento', { p_venda: S.dados.venda_id, p_momento: 'pedido', p_dados: { pedido: ped, origem: 'extensao', sem_aviso: !!S.semAviso } });
      const nome = S.venda.cliente_nome;
      S.fila = (S.fila || []).filter((x) => x.venda_id !== S.venda.venda_id);
      S.venda = null; S.dados = null; S.resultados = {}; S.pedido = ''; S.os = ''; S.matricula = ''; S.semAviso = false; S.registro = null; S.osForm = null;
      S.conversa = null; S.turnos = null; S.orelha = 'portal'; S.aba = 'vendas';
      try { await mandar({ tipo: 'limpar' }); } catch (e) { /* ok */ }
      aviso(`Pedido gravado no NIOGEN (${nome}). ${(r && r.resumo) || ''}${r && r.aviso ? ` · ${r.aviso}` : ' · o cliente é avisado pelo sistema.'}`, r && r.aviso ? 'bad' : 'ok');
    } catch (e) {
      aviso(/duplicate|unique|23505/i.test(e.message) ? 'Esse número de pedido já está em outra venda do NIOGEN.' : e.message, 'bad');
    }
    S.ocupado = false; desenha();
  }

  // ------------------------------------------------------------------ telas
  function telaLogin() {
    const erro = h('div', { class: 'erro', id: 'login-erro' });
    const form = h('form', { class: 'card', onsubmit: async (ev) => {
      ev.preventDefault();
      const fd = new FormData(form);
      erro.textContent = ''; btn.disabled = true;
      try { await entrar(String(fd.get('email') || '').trim(), String(fd.get('senha') || '')); await abaAtiva(); try { await mandar({ tipo: 'estado?' }); } catch (e) { /* ok */ } desenha(); carregaFila(); carregaConversas(); }
      catch (e) { erro.textContent = e.message; btn.disabled = false; }
    } },
      h('h2', {}, 'Entrar com o seu login do NIOGEN'),
      h('label', { class: 'campo' }, 'E-mail', h('input', { type: 'email', name: 'email', autocomplete: 'username', required: true })),
      h('label', { class: 'campo' }, 'Senha', h('input', { type: 'password', name: 'senha', autocomplete: 'current-password', required: true })),
      erro);
    const btn = h('button', { class: 'btn btn-acc btn-bloco', type: 'submit' }, 'Entrar');
    form.append(btn);
    return [form, h('p', { class: 'sub' }, 'A extensão só escreve nos campos do Novo Pedido. Quem clica em Buscar, Avançar e em tudo mais é você.')];
  }

  function orelhas(lista, ativa, onTroca, cls) {
    return h('div', { class: `orelhas ${cls || ''}`, role: 'tablist' }, lista.map(([id, rot]) =>
      h('button', { class: `orelha${ativa === id ? ' ativa' : ''}`, type: 'button', role: 'tab', 'aria-selected': ativa === id ? 'true' : 'false',
        onclick: () => onTroca(id) }, rot)));
  }
  // ------------------------------------------------------------------ 0.4.0 — Histórico de Pedidos → NIOGEN (status do portal)
  // A leitura roda no content.js (só cliques da lista branca: filtros, Filtrar, paginação). Aqui: um lote, UMA chamada
  // portal_status_registrar(p_lote) e o resumo. Dado de cliente só em memória; nada em storage, nada em console.
  async function atualizarStatusPortal() {
    if (S.hist && S.hist.rodando) return;
    S.hist = { rodando: true, progresso: ['Começando… não mexa no portal até terminar (~1 min).'] };
    desenha();
    let r;
    try { r = await mandar({ tipo: 'historico_ler' }); }
    catch (e) { S.hist = { erro: e.message }; desenha(); return; }
    if (!r) { S.hist = { erro: 'O portal não respondeu. Recarregue a página do Histórico (F5) e tente de novo.' }; desenha(); return; }
    const pedidos = r.pedidos || [];
    try {
      const res = await rpc('portal_status_registrar', { p_lote: { pedidos, completa: !!r.ok, parou_em: r.ok ? null : (r.parou_em || null), periodo: r.periodo || null } });
      S.hist = { resumo: res.resumo, detalhes: (res.detalhes || []).filter((d) => d.alerta || d.feito || !d.venda),
        erro: r.ok ? null : `Parou em "${r.parou_em}": ${r.erro}. O que já tinha sido lido foi gravado.`, feitas: r.feitas || [], periodo: r.periodo };
    } catch (e) {
      S.hist = { erro: `A leitura terminou, mas o NIOGEN recusou o lote: ${e.message}` };
    }
    desenha();
  }
  async function testarListaBranca() {
    try { const r = await mandar({ tipo: 'historico_teste_lista_branca' }); aviso(r.ok ? `Lista branca OK — ${r.msg}` : r.msg, r.ok ? 'ok' : 'bad'); }
    catch (e) { aviso(e.message, 'bad'); }
    desenha();
  }
  function telaHistorico() {
    if (!S.naHistorico || !podeVerConversas()) return null;
    const H = S.hist || {};
    return h('div', { class: 'card' },
      h('h2', {}, 'Status do portal → NIOGEN'),
      h('span', { class: 'sub' }, 'Lê o Histórico de Pedidos (Venda: os 7 status; Pré-Venda e Interesse) dos últimos 30 dias e atualiza o andamento das vendas no NIOGEN. Só clica nos filtros, em Filtrar e na paginação.'),
      h('button', { class: 'btn btn-acc btn-bloco', type: 'button', onclick: atualizarStatusPortal, disabled: !!H.rodando },
        H.rodando ? 'Lendo o portal…' : 'Atualizar status no NIOGEN'),
      H.rodando && H.progresso ? h('ul', { class: 'lista sub' }, H.progresso.map((t) => h('li', {}, t))) : null,
      H.resumo ? h('div', { class: 'resultado ok' }, `✓ ${H.resumo}`) : null,
      H.periodo ? h('span', { class: 'sub' }, `Período lido: ${H.periodo}`) : null,
      H.erro ? h('div', { class: 'erro' }, H.erro) : null,
      H.detalhes && H.detalhes.length ? h('ul', { class: 'lista' }, H.detalhes.map((d) => h('li', {},
        h('b', {}, d.pedido), ` · ${d.status}`, d.feito ? ` · ${d.feito}` : '', !d.venda ? ' · sem venda no NIOGEN (casar na Minha vez)' : '',
        d.alerta ? h('div', { class: 'resultado bad' }, d.alerta) : null))) : null,
      h('button', { class: 'btn btn-sm', type: 'button', onclick: testarListaBranca, title: 'Tenta clicar "Detalhar" pelo código: tem que ser recusado' }, 'Testar a trava de cliques'));
  }

  function telaInicio() {
    const nV = S.fila ? ` (${S.fila.length})` : '', nC = S.convs && podeVerConversas() ? ` (${S.convs.length})` : '';
    // 09/12: "Colar do WhatsApp" abre a Nova venda do NIOGEN com a caixa de colar (assets/colar.js): a venda nasce pela mesma
    // porta da tela (regra de ouro 8, extensão = ficha) e depois aparece aqui em "Prontas para o portal". O texto não passa pela URL.
    const colar = podeVerConversas() ? h('a', { class: 'btn btn-sm', target: '_blank', rel: 'noopener', href: `${NIOGEN_URL}/leads.html#colar`,
      title: 'Abre a Nova venda do NIOGEN com a caixa para colar a ficha que o vendedor mandou no WhatsApp' }, '📋 Colar ficha do WhatsApp') : null;
    return [colar ? h('div', { style: 'display:flex;justify-content:flex-end;margin-bottom:6px' }, colar) : null,
      orelhas([['vendas', `Prontas para o portal${nV}`], ['conversas', `Conversas da Mari${nC}`]], S.aba, trocaAba),
      S.aba === 'conversas' ? telaConversas() : telaFila()];
  }

  // Selo do estado da conversa (a lista agora traz todas): pedido aberto, saída, encerrada, resolvida no Chatwoot.
  function statusConversa(c) {
    const v = c.venda || {};
    if (v.nio_pedido) return h('span', { class: 'chip ok' }, 'pedido aberto');
    if (v.status === 'saida') return h('span', { class: 'chip bad' }, 'saída');
    if (c.status && !['ativo', 'handoff_realizado'].includes(c.status)) return h('span', { class: 'chip' }, 'encerrada');
    if (c.chatwoot_status === 'resolved') return h('span', { class: 'chip' }, 'resolvida no Chatwoot');
    if (c.chatwoot_status === 'snoozed') return h('span', { class: 'chip' }, 'adiada');
    return null;
  }
  function telaConversas() {
    if (!podeVerConversas()) return h('p', { class: 'sub' }, 'As conversas da Mari aparecem só para admin e backoffice.');
    const b = semAcento(S.busca).trim(), bDig = so(S.busca);
    const lista = (S.convs || []).filter((c) => !b || semAcento([nomeConversa(c), titularDiferente(c), c.cidade, c.endereco_cep && c.endereco_cep.bairro].join(' ')).includes(b)
      || (bDig.length >= 3 && so(c.telefone).includes(bDig)));
    const itens = lista.map((c) => {
      const d = c.dados || {}, ec = c.endereco_cep || {};
      const temEnd = !!(c.cep && c.numero), temDoc = !!so(d.cpf);
      return h('div', { class: 'item item-duplo' },
        h('button', { class: 'item-corpo', type: 'button', onclick: () => abreConversa(c) },
        h('b', {}, nomeConversa(c)),
        titularDiferente(c) ? h('span', { class: 'meta' }, `titular da venda: ${titularDiferente(c)}`) : null,
        h('span', { class: 'meta' }, [ec.bairro, c.cidade].filter(Boolean).join(' · ') || 'sem endereço ainda'),
        h('span', { class: 'meta' }, `Mari: ${ETAPA_MARI[c.etapa] || c.etapa}${c.status === 'handoff_realizado' ? ' · com o time' : ''} · ${ha(c.ultima_msg_lead_at || c.updated_at)}`),
        h('span', {},
          h('span', { class: `chip ${temEnd ? 'ok' : 'bad'}` }, temEnd ? 'CEP e número' : 'sem CEP/número'), ' ',
          h('span', { class: `chip ${temDoc ? 'ok' : ''}` }, temDoc ? 'CPF' : 'sem CPF'), ' ',
          c.venda_id ? h('span', { class: 'chip acc' }, 'já é venda') : null, ' ',
          statusConversa(c))),
        h('button', { class: 'btn btn-sm item-ler', type: 'button', title: 'Ler a conversa do Chatwoot', onclick: () => abreConversa(c, 'conversa') }, '💬 Ler conversa'));
    });
    return [
      h('div', { class: 'card' },
        h('div', { style: 'display:flex;align-items:center;gap:8px' }, h('h2', { style: 'flex:1' }, 'Todas as conversas da Mari'),
          h('button', { class: 'btn btn-sm', type: 'button', onclick: carregaConversas, disabled: S.convsCarregando }, S.convsCarregando ? 'Atualizando…' : 'Atualizar')),
        h('span', { class: 'sub' }, 'Para consultar o portal antes de a venda ser qualificada. A extensão usa o que a Mari já coletou; o que faltar, pergunte na conversa.'),
        h('input', { type: 'text', id: 'in-busca', placeholder: 'Buscar por nome, telefone, bairro ou cidade', autocomplete: 'off', value: S.busca,
          oninput: (ev) => { S.busca = ev.target.value; desenha(); } }),
        S.convsErro ? h('div', { class: 'erro' }, S.convsErro) : null),
      S.convs && !lista.length && !S.convsErro && !S.convsCarregando ? h('p', { class: 'sub' }, S.busca ? 'Nenhuma conversa com essa busca.' : 'Nenhuma conversa da Mari ainda.') : null,
      h('div', { class: 'fila' }, itens),
    ];
  }

  function telaConversa() {
    const c = S.conversa;
    if (!c) return h('p', { class: 'sub' }, podeVerConversas() ? 'Esta venda não tem conversa da Mari ligada a ela.' : 'A conversa aparece só para admin e backoffice.');
    const cw = c.chatwoot_conversation_id
      ? h('a', { class: 'btn btn-sm', target: '_blank', rel: 'noopener', href: `https://app.chatwoot.com/app/accounts/${CHATWOOT_NIO_ACCOUNT}/conversations/${encodeURIComponent(c.chatwoot_conversation_id)}` }, 'Abrir no Chatwoot')
      : null;
    const quem = { lead: nomeConversa(c), mari: 'Mari', humano: 'Time' };
    const baloes = (S.turnos || []).map((t) => {
      const txt = limpa(t.texto);
      if (!txt) return null;
      return h('div', { class: `balao ${t.papel}` }, h('div', { class: 'b-quem' }, `${quem[t.papel] || t.papel} · ${fmtQuando(t.created_at)}`), h('div', { class: 'b-txt' }, txt));
    }).filter(Boolean);
    return h('section', { class: 'card' },
      h('div', { style: 'display:flex;align-items:center;gap:8px' }, h('h2', { style: 'flex:1' }, 'Negociação'),
        h('button', { class: 'btn btn-sm', type: 'button', onclick: carregaTurnos, disabled: S.turnosCarregando }, S.turnosCarregando ? 'Atualizando…' : 'Atualizar'), cw),
      h('span', { class: 'sub' }, `Mari: ${ETAPA_MARI[c.etapa] || c.etapa}${c.status === 'handoff_realizado' ? ' · com o time' : ''} · última mensagem do cliente ${ha(c.ultima_msg_lead_at) || '—'}. Só leitura — responda pelo Chatwoot.`),
      S.turnosErro ? h('div', { class: 'erro' }, S.turnosErro) : null,
      S.turnos == null && !S.turnosErro ? h('p', { class: 'sub' }, 'Carregando a conversa…')
        : h('div', { class: 'conversa', id: 'conv-box' }, baloes.length ? baloes : h('p', { class: 'sub' }, 'Sem mensagens.')));
  }

  function telaFila() {
    // A matrícula é sempre a TT837725: o "falta a matrícula do vendedor" que a RPC ainda devolve (0050) não vale.
    const faltasDe = (x) => (x.faltas || []).filter((f) => f !== 'a matrícula do vendedor');
    // 0.13.3 (0508): o banco separa 'ativar' (dá para trabalhar no portal agora) de 'aguardando' (biometria ou pendência do cliente).
    const item = (x) => h('button', { class: 'item', type: 'button', onclick: () => abreVenda(x) },
      h('b', {}, x.cliente_nome || '—'),
      h('span', { class: 'meta' }, [x.bairro, x.cidade].filter(Boolean).join(' · ') || 'sem endereço'),
      h('span', { class: 'meta' }, x.plano_nome || 'sem plano'),
      faltasDe(x).length ? h('span', { class: 'chip bad' }, `falta ${faltasDe(x).join(', ')}`) : h('span', { class: 'chip ok' }, 'dados completos'));
    const itens = (S.fila || []).filter((x) => x.grupo !== 'aguardando').map(item);
    const espera = (S.fila || []).filter((x) => x.grupo === 'aguardando').map(item);
    return [
      h('div', { class: 'card' },
        h('div', { style: 'display:flex;align-items:center;gap:8px' }, h('h2', { style: 'flex:1' }, 'Prontas para o portal'),
          h('button', { class: 'btn btn-sm', type: 'button', onclick: carregaFila, disabled: S.carregando }, S.carregando ? 'Atualizando…' : 'Atualizar')),
        h('span', { class: 'sub' }, 'Vendas Qualificadas, ainda sem número de pedido. Escolha uma para ver os dados.'),
        S.filaErro ? h('div', { class: 'erro' }, S.filaErro) : null),
      S.fila && !itens.length && !S.filaErro ? h('p', { class: 'sub' }, 'Nenhuma venda pronta agora.') : null,
      h('div', { class: 'fila' }, itens),
      espera.length ? h('div', { class: 'card' }, h('h2', {}, `Aguardando o cliente · ${espera.length}`),
        h('span', { class: 'sub' }, 'Já foram ao portal: falta a biometria ou uma resposta do cliente. Voltam para cima quando ele resolver.')) : null,
      espera.length ? h('div', { class: 'fila' }, espera) : null,
    ];
  }

  // ---- 0.5.0 — etapa em foco (a única área que pode rolar por dentro) e jornada fixa
  function blocoFoco(n) {
    const atual = S.etapaAuto === n;
    const linhas = linhasEtapa(n);
    const corpo = linhas.map(([rot, val, obrig, conf, nota]) => {
      const sem = !val && obrig;
      const vEl = val ? h('span', { class: `val${conf ? ' conf' : ''}` }, val) : sem ? h('span', { class: 'val falta' }, 'falta') : h('span', { class: 'val conf' }, nota || '—');
      return h('div', { class: 'linha' }, h('span', { class: 'rot' }, rot), h('span', {}, vEl), h('span'));
    });
    const resultados = (S.resultados[n] || []).map((r) => {
      const [t, cls] = TXT_ESTADO[r.estado] || [r.estado, 'warn'];
      return h('div', { class: `resultado ${cls}` }, `${rotuloCampo(r.id)}: ${t}`);
    });
    const acao = null;   // 0.6.2: "Preencher esta etapa" / "Destacar" foram para o rodapé fixo (acoesRodape)
    // 0.6.2: dicas curtas (a condução faz esses cliques; a dica serve para quem preenche à mão)
    const extraTxt = n === 5 ? 'Banco, agência e conta: só você digita.' : '';
    const idVenda = S.dados && S.dados.venda_id;
    return h('section', { class: 'foco' },
      h('div', { class: `etapa-tit${atual ? ' atual' : ''}` }, `Etapa ${n} · ${ETAPAS[n - 1]}${atual ? ' — aberta no portal' : ''}`),
      corpo, extraTxt ? h('span', { class: 'sub' }, extraTxt) : null,
      n === 6 ? h('details', { class: 'sub cond-det' }, h('summary', {}, 'O que o cliente precisa ter ouvido'),
        h('ul', { class: 'lista' }, CHECKLIST.map((x) => h('li', {}, x)))) : null,
      // 0.13.0: a etapa 7 é a tela única de fechamento — plano, forma, OS, data e período, já preenchidos com o que a ficha e o
      // portal têm. Nada é clicado no portal por este bloco.
      n === 3 || (n === 7 && faltaCnpj()) ? blocoEmpresa() : null,
      n === 7 ? fechamento(idVenda) : null,
      acao, resultados, registroNiogen(n));
  }
  // 0.14.0 (0548, Ricardo 15/12, L-1376: "ao ativar pela extensão, também não existe campo para o CNPJ"): CNPJ, CPF do sócio e tipo,
  // gravados no NIOGEN (venda: venda_empresa_gravar, antes ou depois da OS; lead: lead_corrigir). Nada é escrito no portal por aqui.
  function formEmpresa() {
    const c = (S.dados && S.dados.cliente) || {}, chave = (S.dados && (S.dados.venda_id || S.dados.conversa_id)) || '';
    if (!S.empForm || S.empForm.chave !== chave) {
      const doc = so(c.documento);
      S.empForm = { chave, aberto: false, cnpj: doc.length === 14 ? fmtDoc(doc) : '', socio: fmtDoc(c.cpf_socio || (doc.length === 11 ? doc : '')),
        tipo: c.segmento === 'MEI' ? 'MEI' : c.segmento === 'NMEI' && doc.length === 14 ? 'NMEI' : '' };
    }
    return S.empForm;
  }
  function blocoEmpresa() {
    if (!S.dados || !(S.dados.venda_id || ehLeadSemVenda()) || !['admin', 'backoffice'].includes(S.perfil)) return null;
    const f = formEmpresa(), completa = ehEmpresa() && !faltaCnpj() && S.dados.cliente.cpf_socio;
    if (!f.aberto && (completa || !ehEmpresa())) {
      return h('div', { class: 'registro' }, h('button', { class: 'btn btn-sm', type: 'button', onclick: () => { f.aberto = true; desenha(); } }, completa ? 'Corrigir dados da empresa' : 'É empresa: gravar CNPJ'));
    }
    const campo = (rot, el, chip) => h('label', { class: 'fech-campo' }, h('span', { class: 'fech-rot' }, rot, ' ', chip || null), el);
    return h('div', { class: 'registro fech' },
      campo('CNPJ', h('input', { id: 'em-cnpj', type: 'text', inputmode: 'numeric', autocomplete: 'off', placeholder: '14 números', value: f.cnpj, oninput: (ev) => { f.cnpj = ev.target.value; f.doPortal = false; } }),
        f.doPortal ? h('span', { class: 'chip ok' }, 'do portal') : null),
      campo('CPF do sócio', h('input', { id: 'em-socio', type: 'text', inputmode: 'numeric', autocomplete: 'off', placeholder: '11 números', value: f.socio, oninput: (ev) => { f.socio = ev.target.value; } })),
      campo('Tipo', h('select', { id: 'em-tipo', onchange: (ev) => { f.tipo = ev.target.value; } },
        [['', 'Escolher…'], ['MEI', 'MEI'], ['NMEI', 'Empresa (ME, LTDA e outras)']].map(([v, t]) => h('option', { value: v, selected: f.tipo === v }, t)))),
      h('span', { class: 'sub' }, 'Empresa não faz biometria: o NIOGEN pula essa etapa.'),
      h('div', { class: 'acoes' }, h('button', { class: 'btn btn-acc grow', type: 'button', disabled: S.ocupado, onclick: gravaEmpresa }, 'Gravar CNPJ no NIOGEN')));
  }
  async function gravaEmpresa() {
    const f = formEmpresa(), cnpj = so(f.cnpj), socio = so(f.socio);
    const para = (t) => { aviso(t, 'bad'); desenha(); };
    if (cnpj.length !== 14) return para('Informe o CNPJ com 14 números.');
    if (socio && socio.length !== 11) return para('O CPF do sócio tem 11 números.');
    if (!f.tipo) return para('Escolha o tipo: MEI ou Empresa.');
    const vendaId = S.dados.venda_id, c = S.conversa;
    S.ocupado = true; aviso(''); desenha();
    try {
      let r;
      if (vendaId) {
        r = await rpc('venda_empresa_gravar', { p_venda: vendaId, p_cnpj: cnpj, p_cpf_socio: socio || null, p_mei: f.tipo === 'MEI' });
        const nd = await rpc('dados_portal', { p_venda_id: vendaId });
        if (nd && S.dados && S.dados.venda_id === vendaId) S.dados = nd;
      } else {
        r = await rpc('lead_corrigir', { p_conversa: c.id, p_campos: { cpf: cnpj, mei: f.tipo === 'MEI', ...(socio ? { cpf_socio: socio } : {}) } });
        const q = await api(`/rest/v1/mari_conversas?select=${encodeURIComponent(COLS_CONV)}&id=eq.${encodeURIComponent(c.id)}`);
        if (q && q[0] && S.conversa && S.conversa.id === c.id && !S.venda) { S.conversa = q[0]; S.dados = dadosDaConversa(q[0], await planoDaConversa(q[0])); }
      }
      S.empForm = null; lidoUltimo = '';
      await carregaPorta();
      aviso(`${(r && r.resumo) || 'CNPJ gravado'}${r && r.aviso ? ` · ${r.aviso}` : ''}`, r && r.aviso ? 'bad' : 'ok');
    } catch (e) { aviso(`O NIOGEN não gravou o CNPJ: ${e.message}`, 'bad'); }
    S.ocupado = false; desenha();
  }
  // 0092: botões "registrar no NIOGEN" das etapas 2 (viabilidade) e 3 (crédito). Só com venda aberta no painel.
  function registroNiogen(n) {
    if (!S.venda || !S.dados || !S.dados.venda_id || (n !== 2 && n !== 3)) return null;
    const feito = (S.registro || {})[n === 2 ? 'viabilidade' : 'credito'];
    const fora = [];
    let efeito = '';
    const B = (qual, res, rot, forte) => {
      const p = porta(`momento:${qual}:${res}`);
      if (p && !p.ok) { fora.push(`${rot} — ${p.frase || 'não vale nesta situação'}`); return null; }
      if (p && p.efeito && !efeito) efeito = `${rot}: ${p.efeito}`;
      return h('button', { class: `btn btn-sm ${forte ? 'btn-acc' : ''}`, type: 'button', disabled: S.ocupado, title: p && p.efeito ? `Vai acontecer: ${p.efeito}` : null, onclick: () => registra(qual, res) }, rot);
    };
    const bts = n === 2 ? [B('viabilidade', 'viavel', 'Viável', true), B('viabilidade', 'sem_viabilidade', 'Sem viabilidade'), B('viabilidade', 'nao_encontrado', 'Não encontrado')]
      : [B('credito', 'aprovado', 'Aprovado', true), B('credito', 'so_cartao', 'Só cartão'), B('credito', 'pendente', 'Pendente'), B('credito', 'negado', 'Negado')];
    // 0.13.1: o resultado vem do portal (condução ou leitura do aviso). Os botões ficam para quando o portal não mostrou, e
    // recolhidos em "Corrigir" depois de registrado.
    const qual = n === 2 ? 'viabilidade' : 'credito', nome = n === 2 ? 'Viabilidade' : 'Crédito';
    const abrir = !feito || !!(S.corrige || {})[n];
    return h('div', { class: 'registro' },
      feito ? h('span', { class: 'sub ok' }, `✓ ${nome}: ${ROT_REG[feito] || feito}${(S.lidoPortal || {})[qual] === feito ? ' · lido do portal' : ''} `,
          h('button', { class: 'btn btn-sm', type: 'button', onclick: () => { S.corrige = { ...(S.corrige || {}), [n]: !abrir }; desenha(); } }, abrir ? 'Fechar' : 'Corrigir'))
        : h('span', { class: 'sub' }, `${nome}: gravo sozinho quando o portal mostrar. Se não mostrar, marque:`),
      abrir && bts.some(Boolean) ? h('div', { class: 'acoes' }, ...bts.filter(Boolean)) : null,
      abrir && fora.length ? h('span', { class: 'sub' }, `Não vale agora: ${fora.join(' · ')}`) : null,
      n === 3 && (S.selos || []).length ? h('div', { class: 'aviso bad' },
        h('span', {}, `${S.selos.map((x) => ({ duplicado: '⚠️', saida: '↩️', dfv: '🏠', telefone: '📱' })[x.tipo] || '⚠️').join(' ')} ${S.selos.map((x) => x.texto).join(' · ')}`),
        h('label', { class: 'check' }, h('input', { type: 'checkbox', checked: !!S.conferiRecompra, onchange: (ev) => { S.conferiRecompra = ev.target.checked; desenha(); } }),
          ' Conferi: não é cliente nem endereço Nio (recompra = multa R$ 500; já Nio = estorno 100 %)')) : null);
  }

  // 0.13.0 (03/12 — Ricardo: "a extensão, no final do pedido, abrir todos os campos numa aba única para concluir o pedido e gravar:
  // Plano do cliente, Forma de Pagamento, OS, Data da Instalação, Período. Os dados podem vir pré-preenchidos de acordo com o que
  // foi pedido pelo portal ou manualmente. Assim não preciso voltar ao Niogen"). Etapa 7 = fechamento. Cada campo mostra de onde
  // veio ("do portal" / "da ficha"); o que faltar, o atendente preenche ali. Um clique grava tudo (momento os_agendar; o plano,
  // quando a venda ainda não tem, vai antes por venda_dados_do_portal). Nada é lido nem clicado no portal por este bloco.
  const PERIODOS = [['08:00', 'Manhã · 8–12h'], ['13:00', 'Tarde · 13–17h']];
  const brl = (x) => (x == null ? '' : Number(x).toFixed(2).replace('.', ',').replace(',00', ''));
  function formFech() {
    if (!S.osForm) {
      const o = (S.dados && S.dados.oferta) || {};
      const pref = semAcento((S.dados && S.dados.agendamento && S.dados.agendamento.preferencia) || '');
      S.osForm = { os: '', dia: '', periodo: /tarde/.test(pref) ? '13:00' : '08:00', forma: o.forma_pagamento || '', plano: '', semAviso: false,
        de: { forma: o.forma_pagamento ? 'ficha' : '', periodo: /manha|tarde/.test(pref) ? 'ficha' : '' } };
    }
    if (!S.osForm.de) S.osForm.de = {};
    return S.osForm;
  }
  // Planos da faixa de preço da cidade, o plano que a venda já tem e o plano que está escolhido no portal (uma vez por venda/lead).
  function carregaFechamento() {
    const chave = (S.dados && (S.dados.venda_id || S.dados.conversa_id)) || '';
    if (!chave) return Promise.resolve();
    if (S.fech && S.fech.chave === chave) return S.fech.p;
    const fe = S.fech = { chave, planos: [], vendaPlano: null, lido: null, pronto: false, p: null };
    fe.p = (async () => {
      try {
        const planos = (await api('/rest/v1/config_planos?select=id,codigo,nome,preco,preco_cartao,cluster&ativo=eq.true&order=preco.asc').catch(() => null)) || [];
        let vendaPlano = null;
        if (S.dados && S.dados.venda_id) {
          const v = await api(`/rest/v1/vendas?id=eq.${encodeURIComponent(S.dados.venda_id)}&select=plano_id,status,nio_os,instalacao_agendada_para,instalacao_turno,forma_pagamento,credito_resultado,biometria_status`).catch(() => null);
          fe.venda = (v && v[0]) || null;
          const pid = v && v[0] && v[0].plano_id;
          vendaPlano = (planos.find((p) => p.id === pid) || {}).codigo || null;
        }
        let lido = null;
        try { const r = await mandar({ tipo: 'lidos?' }); lido = await planoDoPortal(((r && r.lidos) || {}).oferta); } catch (e) { /* sem portal aberto */ }
        if (S.fech !== fe) return;
        const daConversa = (S.conversa && S.conversa.plano_escolhido) || null;
        const atual = vendaPlano || daConversa;
        const cluster = (S.conversa && S.conversa.cluster) || (planos.find((p) => p.codigo === (atual || lido)) || {}).cluster || null;
        fe.planos = cluster ? planos.filter((p) => p.cluster === cluster) : planos;
        fe.todos = planos; fe.vendaPlano = vendaPlano; fe.lido = lido;
        const f = formFech();
        if (!f.plano) { f.plano = atual || lido || ''; f.de.plano = atual ? 'ficha' : lido ? 'portal' : ''; }
        // 0.14.0: o que a venda já tem gravado aparece nos campos (antes a tela escondia tudo)
        const vg = fe.venda || {};
        if (vg.nio_os && !f.os) { f.os = String(vg.nio_os); f.de.os = 'ficha'; }
        if (vg.forma_pagamento && !f.forma) { f.forma = vg.forma_pagamento; f.de.forma = 'ficha'; }
        if (vg.instalacao_agendada_para && !f.dia) {
          f.dia = new Date(vg.instalacao_agendada_para).toLocaleDateString('en-CA', { timeZone: 'America/Sao_Paulo' }); f.de.dia = 'ficha';
          f.periodo = vg.instalacao_turno === 'tarde' ? '13:00' : '08:00'; f.de.periodo = 'ficha';
        }
      } catch (e) { /* a tela abre mesmo sem a lista: o plano fica para escolher */ }
      if (S.fech === fe) { fe.pronto = true; desenha(); }
    })();
    return fe.p;
  }
  const nomePlano = (cod) => { const p = ((S.fech && S.fech.todos) || []).find((x) => x.codigo === cod); return p ? p.nome : (cod || ''); };
  function fechamento(idVenda) {
    const linkFicha = idVenda ? h('a', { class: 'btn btn-sm', target: '_blank', rel: 'noopener', href: `${NIOGEN_URL}/vendas.html#venda=${encodeURIComponent(idVenda)}` }, 'Abrir a ficha') : null;
    const lead = ehLeadSemVenda();   // 0.10.0: lead sem venda — o botão vira a venda e grava tudo de uma vez
    if ((!S.venda || !idVenda) && !lead) return h('div', { class: 'dica' }, h('div', {}, 'Abra a venda no painel para fechar o pedido aqui.'), linkFicha);
    // 0.14.0 (Ricardo, 15/12: "a extensão deve sempre abrir os campos para gravar a OS, Forma de Pagamento e agendamento"): os campos
    // ficam sempre abertos. O que falta no NIOGEN vira nota com o botão que resolve; quem aceita ou recusa é o banco, no clique.
    const feito = (S.registro || {}).os_agendar;
    carregaFechamento();
    const f = formFech(), fe = S.fech || {}, vg = fe.venda || {};
    const temOs = !lead && !!vg.nio_os;   // já tem OS: aqui só a data e o período mudam (Reagendar)
    const pOs = lead ? null : porta(temOs ? 'momento:agendar' : 'momento:os_agendar');   // lead: quem responde é o banco, no clique
    const nota = pOs && !pOs.ok ? h('div', { class: 'aviso bad' }, `Falta no NIOGEN: ${pOs.frase || 'não vale nesta situação'}`) : null;
    const semCredito = !!nota && !temOs && fe.pronto && !['aprovado', 'so_cartao'].includes(vg.credito_resultado);
    const bio = (res, rot, dica) => { const p = porta(`momento:biometria:${res}`); return p && !p.ok ? null
      : h('button', { class: 'btn btn-sm', type: 'button', disabled: S.ocupado, title: dica, onclick: () => registraBio(res) }, S.bioConf === res ? 'Confirmar' : rot); };
    const faltaBio = !!nota && !temOs && !semCredito && fe.pronto && !ehEmpresa() && vg.biometria_status !== 'validada'
      ? h('div', { class: 'acoes' }, bio('validada', 'Biometria aprovada', 'O portal ou o GED360 mostra a biometria aprovada'), bio('dispensada', 'Nio liberou sem biometria', 'Sistema de biometria da Nio fora do ar')) : null;
    const de = (k) => (f.de[k] === 'portal' ? h('span', { class: 'chip ok' }, 'do portal') : f.de[k] === 'ficha' ? h('span', { class: 'chip' }, 'da ficha') : null);
    const mudou = (k) => (ev) => { f[k] = ev.target.value; f.de[k] = ''; };
    const campo = (rot, k, el) => h('label', { class: 'fech-campo' }, h('span', { class: 'fech-rot' }, rot, ' ', de(k)), el);
    const sel = (k, opts, id) => h('select', { id, onchange: mudou(k) }, opts.map(([v, t]) => h('option', { value: v, selected: f[k] === v }, t)));
    const travado = !!fe.vendaPlano;   // a venda já tem plano: trocar é correção, feita na ficha
    const planoEl = travado ? h('input', { type: 'text', value: nomePlano(fe.vendaPlano), disabled: true })
      : sel('plano', [['', fe.pronto ? 'Escolher…' : 'Carregando…'], ...(fe.planos || []).map((p) => [p.codigo, `${p.nome} — R$ ${brl(p.preco)}`])], 'fe-plano');
    return h('div', { class: 'registro fech' },
      feito ? h('span', { class: 'sub ok' }, `✓ ${feito}`) : temOs ? h('span', { class: 'sub ok' }, `✓ OS ${vg.nio_os} já gravada${vg.instalacao_agendada_para ? '' : ' · falta a data da instalação'}`) : null,
      nota, semCredito ? registroNiogen(3) : null, faltaBio,
      campo('Plano', travado ? '_' : 'plano', planoEl),
      travado && fe.lido && fe.lido !== fe.vendaPlano ? h('div', { class: 'aviso bad' }, `O portal está com ${nomePlano(fe.lido)}; a venda está com ${nomePlano(fe.vendaPlano)}. Confira antes de gravar — trocar o plano da venda é na ficha.`) : null,
      campo('Forma de pagamento', 'forma', temOs ? h('input', { type: 'text', value: (FORMAS[vg.forma_pagamento] || ['—'])[0], disabled: true })
        : sel('forma', [['', 'Escolher…'], ...Object.entries(FORMAS).map(([k, x]) => [k, x[0]])], 'fe-forma')),
      campo('Nº da OS', 'os', h('input', { id: 'fe-os', type: 'text', disabled: temOs, inputmode: 'numeric', autocomplete: 'off', placeholder: '8 dígitos', value: f.os || '', oninput: mudou('os') })),
      h('div', { class: 'fech-2' },
        campo('Data da instalação', 'dia', h('input', { id: 'fe-dia', type: 'date', value: f.dia || '', oninput: mudou('dia') })),
        campo('Período', 'periodo', sel('periodo', PERIODOS, 'fe-periodo'))),
      f.forma === 'cartao' ? h('span', { class: 'sub' }, 'Cartão: a instalação depende do cadastro do cartão (a Nio manda o link).') : null,
      h('label', { class: 'check' }, h('input', { type: 'checkbox', checked: !!f.semAviso, onchange: (ev) => { f.semAviso = ev.target.checked; } }),
        ' Já avisei o cliente (o NIOGEN não manda aviso)'),
      h('div', { class: 'acoes' },
        h('button', { class: 'btn btn-acc grow', type: 'button', disabled: S.ocupado, title: pOs && pOs.efeito ? `Vai acontecer: ${pOs.efeito}` : null, onclick: () => (temOs ? gravaAgenda() : gravaFechamento()) }, lead ? 'Virar venda e gravar' : temOs ? 'Gravar a data' : 'Gravar no NIOGEN'),
        lead || temOs ? null : h('button', { class: 'btn btn-sm', type: 'button', disabled: S.ocupado, title: 'Grava só o nº da OS; a data e o período entram depois', onclick: () => gravaFechamento({ soOS: true }) }, 'Só a OS'),
        linkFicha));
  }
  // 0.14.0: venda que já tem OS — grava só a data e o período (momento agendar, o mesmo Reagendar da ficha)
  async function gravaAgenda() {
    const f = formFech(), vendaId = S.dados.venda_id;
    if (!/^\d{4}-\d{2}-\d{2}$/.test(f.dia || '')) { aviso('Informe a data da instalação.', 'bad'); desenha(); return; }
    S.ocupado = true; aviso(''); desenha();
    try {
      const r = await rpc('backoffice_momento', { p_venda: vendaId, p_momento: 'agendar', p_dados: { dia: f.dia, periodo: f.periodo || '08:00', origem: 'extensao', sem_aviso: !!f.semAviso } });
      S.fech = null; await carregaPorta();
      aviso(`Gravado no NIOGEN${r && r.resumo ? ` · ${r.resumo}` : ''}${r && r.aviso ? ` · ${r.aviso}` : ''}`, r && r.aviso ? 'bad' : 'ok');
    } catch (e) { aviso(`O NIOGEN não gravou: ${e.message}`, 'bad'); }
    S.ocupado = false; desenha();
  }
  // 0.14.0: biometria pelo fechamento, em dois cliques (o mesmo momento da ficha)
  async function registraBio(res) {
    if (S.bioConf !== res) { S.bioConf = res; desenha(); return; }
    S.bioConf = null; S.ocupado = true; aviso(''); desenha();
    try {
      const r = await rpc('backoffice_momento', { p_venda: S.dados.venda_id, p_momento: 'biometria', p_dados: { resultado: res, origem: 'extensao' } });
      S.fech = null; await carregaPorta();
      aviso((r && r.resumo) || 'Biometria gravada no NIOGEN', 'ok');
    } catch (e) { aviso(`O NIOGEN não gravou: ${e.message}`, 'bad'); }
    S.ocupado = false; desenha();
  }
  // Devolve true quando gravou. opts.soOS: só o nº da OS (a agenda entra depois) · opts.auto: chamado pela leitura do portal.
  async function gravaFechamento(opts = {}) {
    const f = formFech(), fe = S.fech || {};
    const os = String(f.os || '').replace(/\D/g, '');
    const lead = ehLeadSemVenda();
    const comAgenda = !opts.soOS;
    const para = (t) => { aviso(t, 'bad'); desenha(); return false; };
    if (os.length < 3) return para('Informe o nº da OS que o portal mostrou.');
    if (!f.forma) return para('Escolha a forma de pagamento do pedido.');
    if (comAgenda && !/^\d{4}-\d{2}-\d{2}$/.test(f.dia || '')) return para(lead ? 'Informe a data da instalação agendada no portal.' : 'Informe a data da instalação (ou use "Só a OS" e grave a agenda depois).');
    if (lead && !comAgenda) return para('Para virar venda, informe também a data e o período.');
    if (!fe.vendaPlano && !f.plano) return para('Escolha o plano do pedido.');
    S.ocupado = true; aviso(''); desenha();
    let virou = false, ok = false;
    try {
      let vendaId = S.dados.venda_id;
      if (!vendaId && lead) {   // 0.10.0: lead sem venda → completa a ficha com o que está no portal, vira venda e segue
        await sincronizaLidos();
        const c = S.conversa;
        if (f.plano && f.plano !== c.plano_escolhido) await rpc('lead_corrigir', { p_conversa: c.id, p_campos: { plano: f.plano } });
        const v = await rpc('lead_virar_venda', { p_conversa: c.id });
        vendaId = v && v.venda_id;
        if (!vendaId) throw new Error('A venda não foi criada.');
        virou = true; c.venda_id = vendaId;
        await abreVenda({ venda_id: vendaId, cliente_nome: nomeConversa(c) });
        S.osForm = f; S.etapaManual = 7; S.ocupado = true; desenha();
      }
      if (!vendaId) throw new Error('Abra a venda no painel para fechar o pedido.');
      if (!virou) {
        await sincronizaLidos();   // 0.11.0: venda nascida sem dados — o que está no portal entra antes da OS
        // o plano escolhido aqui entra na venda que ainda não tem plano (o banco só grava o vazio)
        if (!fe.vendaPlano && f.plano) await rpc('venda_dados_do_portal', { p_venda: vendaId, p_campos: { plano: f.plano } });
      }
      const r = comAgenda
        ? await rpc('backoffice_momento', { p_venda: vendaId, p_momento: 'os_agendar',
          p_dados: { os, dia: f.dia, periodo: f.periodo || '08:00', forma: f.forma, origem: 'extensao', sem_aviso: !!f.semAviso } })
        : await rpc('backoffice_momento', { p_venda: vendaId, p_momento: 'os', p_dados: { os, forma: f.forma, origem: 'extensao' } });
      const quando = comAgenda ? `${f.dia.split('-').reverse().slice(0, 2).join('/')} ${f.periodo === '13:00' ? 'tarde' : 'manhã'}` : 'agenda pendente';
      S.registro = { ...(S.registro || {}), os_agendar: `Pedido gravado · OS ${os} · ${nomePlano(fe.vendaPlano || f.plano)} · ${FORMAS[f.forma][0]} · ${quando}` };
      S.feitas[7] = true; salvaJornada(); S.fech = null;   // relê a venda: a tela passa a mostrar a OS gravada
      await carregaPorta();
      // o que acabou de ser gravado volta do banco: as outras etapas deixam de acusar "falta"
      try { const nd = await rpc('dados_portal', { p_venda_id: vendaId }); if (nd && S.dados && S.dados.venda_id === vendaId) S.dados = nd; } catch (e) { /* fica como está */ }
      aviso(`${virou ? 'Venda aberta · ' : ''}${opts.auto ? 'Lido do portal e gravado' : 'Gravado'} no NIOGEN${r && r.resumo ? ` · ${r.resumo}` : ''}${r && r.aviso ? ` · ${r.aviso}` : ''}`, r && r.aviso ? 'bad' : 'ok');
      ok = true;
    } catch (e) { aviso(virou ? `A venda foi aberta, mas o pedido não gravou: ${e.message}` : `O NIOGEN não gravou: ${e.message}`, 'bad'); }
    S.ocupado = false; desenha();
    return ok;
  }

  // Jornada fixa: uma linha por etapa. atual (aberta no portal) · feita (✓ acesa até Concluir) · pendente (○) · "N faltam".
  function jornada(foco) {
    const reg = S.registro || {};
    const linhas = ETAPAS.map((nome, i) => {
      const n = i + 1, atual = S.etapaAuto === n, feita = !!S.feitas[n], falt = faltasDaEtapa(n);
      const estado = atual ? 'atual' : feita ? 'feita' : 'pendente';
      const resultado = n === 2 ? reg.viabilidade : n === 3 ? reg.credito : null;
      // 0.6.2: régua de 7 passos numa linha só (número/✓ + nome curto); resultado da 2/3 vira a cor do passo, falta vira bolinha vermelha
      const res = !resultado ? '' : ['viavel', 'aprovado', 'so_cartao'].includes(resultado) ? ' res-ok' : resultado === 'pendente' ? ' res-warn' : ' res-bad';
      return h('button', { class: `pas ${estado}${res}${foco === n ? ' foco' : ''}`, type: 'button', 'aria-current': foco === n ? 'step' : 'false',
        title: `${n} ${nome}${atual ? ' — aberta no portal' : ''}${resultado ? ` · ${ROT_REG[resultado] || resultado}` : ''}${falt && n <= 5 ? ` · ${falt} ${falt === 1 ? 'falta' : 'faltam'}` : ''}`,
        onclick: () => { S.etapaManual = n; salvaJornada(); desenha(); } },
        h('span', { class: 'pas-n' }, feita && !atual ? '✓' : String(n)),
        h('span', { class: 'pas-nome' }, ETAPA_CURTA[i]),
        falt && n <= 5 ? h('span', { class: 'pas-falta' }, String(falt)) : null);
    });
    return h('div', { class: 'jornada' }, linhas,
      S.etapaManual ? h('button', { class: 'pas pas-seguir', type: 'button', title: 'Voltar a seguir a etapa aberta no portal', onclick: () => { S.etapaManual = null; salvaJornada(); desenha(); } },
        h('span', { class: 'pas-n' }, '↺'), h('span', { class: 'pas-nome' }, 'portal')) : null);
  }

  // ---- botão "📋 Todos os dados": camada com os valores de todas as etapas, cada um copiável (formato que o portal aceita).
  // Nunca entram banco, agência, conta, cartão, senha nem matrícula de outro vendedor. Nada é escrito no portal.
  function itensCopia() {
    const d = S.dados; if (!d) return [];
    const v = d.viabilidade, c = d.cliente, k = d.contato, o = d.oferta;
    const L = (rot, valor, obrig) => ({ rot, valor: valor == null ? '' : String(valor), obrig: !!obrig });
    return [
      [1, [L('UF', d.pdv.uf, true), L('PDV', d.pdv.codigo, true), L('Matrícula do vendedor', MATRICULA_PAP, true)]],
      [2, [L('CEP', fmtCep(v.cep), true), L('Número', v.numero, true), L('Complemento', v.complemento, false), L('Referência', v.referencia, true),
        L('Rua', v.logradouro, false), L('Bairro', v.bairro, false), L('Cidade', [v.cidade, v.uf].filter(Boolean).join('/'), false)]],
      [3, [faltaCnpj() ? L('CNPJ', '', true) : L(c.tipo, so(c.documento), true), ...(ehEmpresa() ? [L('CPF do sócio', so(c.cpf_socio), true)] : []), L('Nome', c.nome, false)]],
      [4, [L('Celular', celular(k.celular), true), L('E-mail', k.email, true)]],
      [5, [L('Plano', o.plano, true), L('Adicionais', (o.adicionais || []).map((a) => `${a.nome} × ${a.qtd}`).join(', '), false),
        L('Forma de pagamento', o.forma_pagamento ? FORMAS[o.forma_pagamento][0] : '', true)]],
      [6, [L('Período preferido', d.agendamento.preferencia, false)]],
    ];
  }
  async function copiar(texto, rotulo) {
    try { await navigator.clipboard.writeText(texto); aviso(`Copiado: ${rotulo}`, 'ok'); }
    catch (e) { aviso('Não consegui copiar — o Chrome bloqueou a área de transferência.', 'bad'); }
    desenha();
  }
  function copiarTudo() {
    const txt = itensCopia().map(([n, itens]) => {
      const lin = itens.filter((i) => i.valor).map((i) => `${i.rot}: ${i.valor}`);
      return lin.length ? [`${n} · ${ETAPAS[n - 1]}`, ...lin].join('\n') : '';
    }).filter(Boolean).join('\n\n');
    copiar(txt, 'todos os dados');
  }
  function camadaTodos() {
    const grupos = itensCopia().map(([n, itens]) => h('div', { class: 'tg' },
      h('div', { class: 'etapa-tit' }, `${n} · ${ETAPAS[n - 1]}`),
      itens.map((i) => h('div', { class: 'linha' },
        h('span', { class: 'rot' }, i.rot),
        i.valor ? h('span', { class: 'val' }, i.valor) : i.obrig ? h('span', { class: 'val falta' }, 'falta') : h('span', { class: 'val conf' }, '—'),
        i.valor ? h('button', { class: 'btn btn-sm', type: 'button', onclick: () => copiar(i.valor, i.rot) }, 'Copiar') : h('span')))));
    return h('div', { class: 'camada', role: 'dialog', 'aria-label': 'Todos os dados' },
      h('div', { class: 'camada-topo' }, h('h2', { style: 'flex:1' }, 'Todos os dados'),
        h('button', { class: 'btn btn-sm btn-acc', type: 'button', onclick: copiarTudo }, 'Copiar tudo'),
        h('button', { class: 'btn btn-sm', type: 'button', 'aria-label': 'Fechar', onclick: () => { S.todos = false; desenha(); } }, '×')),
      h('div', { class: 'camada-corpo' }, grupos));
  }

  // 0.6.2 — todos os botões de ação da tela da venda ficam no rodapé fixo (nada de ação perdida na área que rola).
  const ETAPA_CURTA = ['PDV', 'Viab.', 'Cadastro', 'Contato', 'Pgto', 'Resumo', 'Fechar'];
  function acoesRodape() {
    if (S.orelha === 'conversa') return [];
    const c = S.cond, n = etapaFoco();
    const Bt = (rot, fn, cls, dis) => h('button', { class: `btn ${cls || ''}`, type: 'button', disabled: !!dis, onclick: fn }, rot);
    if (c && c.rodando) {
      if (c.pergunta) return [Bt('Seguir', () => responderPergunta(true), 'btn-acc grow'), Bt('■ Parar', () => responderPergunta(false))];
      if (c.pausa && c.pausa.motivo === 'oferta') return [Bt('Seguir', seguirPausa, 'btn-acc grow'), Bt('■ Parar', pararConducao)];
      return [Bt('■ Parar a condução', pararConducao, 'grow')];
    }
    const out = [];
    const conduz = podeConduzir();
    if (conduz && n !== 7) out.push(Bt(c && c.fim ? '▶ Conduzir de novo' : '▶ Conduzir até o Resumo', conduzir, 'btn-acc grow', faltasConduzir().length || S.ocupado));
    if (PREENCHE.includes(n) || n === 5) {
      out.push(Bt(n === 5 ? 'Destacar' : `Preencher ${n}`, () => preencherEtapa(n), conduz ? '' : `btn-acc grow`, S.ocupado));
    }
    return out;
  }

  // Rodapé fixo: recado (toast) · linha curta · [ações da etapa/condução] · [📋 Todos os dados] [Concluir]
  function rodape() {
    const c = S.conversa;
    let linha, fim;
    if (S.venda) {
      const vg = (S.fech && S.dados && S.fech.chave === S.dados.venda_id && S.fech.venda) || {};
      const ok = ['aprovado', 'so_cartao'].includes((S.registro || {}).credito || vg.credito_resultado);
      linha = (S.registro || {}).os_agendar || vg.nio_os ? 'Pedido gravado no NIOGEN.' : ok ? 'Crédito ok. Feche o pedido na etapa 7.' : 'Falta registrar o crédito (etapa 3).';
      fim = h('button', { class: 'btn', type: 'button', disabled: S.ocupado, onclick: concluiVenda }, 'Concluir');
    } else {
      const pV = porta('virar_venda');
      const virar = c && !c.venda_id && ['admin', 'backoffice'].includes(S.perfil) && !(pV && !pV.ok);
      linha = c && c.venda_id ? 'Já é venda: abra a venda para registrar.'
        : virar ? 'Ainda não é venda. Pedido aberto (ou indo abrir) no portal? Vire venda para gravar a OS.' : 'Ainda não é venda: só viabilidade.';
      fim = c && c.venda_id ? h('button', { class: 'btn', type: 'button', disabled: S.ocupado, onclick: () => abreVenda({ venda_id: c.venda_id, cliente_nome: nomeConversa(c) }) }, 'Abrir a venda')
        : virar ? h('button', { class: 'btn btn-acc', type: 'button', disabled: S.ocupado, title: pV && pV.efeito ? `Vai acontecer: ${pV.efeito}` : null, onclick: () => virarVenda(c) }, 'Virar venda') : null;
      if (c && !c.venda_id && pV && !pV.ok) linha = `Virar venda não vale agora: ${pV.frase || 'não vale nesta situação'}`;
    }
    const acoes = acoesRodape();
    return h('footer', { class: 'rodape' }, toast(), h('span', { class: 'sub rodape-linha' }, linha),
      acoes.length ? h('div', { class: 'rodape-bt' }, acoes) : null,
      h('div', { class: 'rodape-bt' }, h('button', { class: 'btn grow', type: 'button', onclick: () => { S.todos = !S.todos; desenha(); } }, '📋 Todos os dados'), fim));
  }
  function toast() {
    if (!S.msg) return null;
    return h('div', { class: `toast ${S.msg.tipo === 'bad' ? 'bad' : 'ok'}`, role: 'status' },
      h('span', { class: 'grow' }, S.msg.texto), h('button', { class: 'btn btn-sm', type: 'button', 'aria-label': 'Fechar', onclick: () => { aviso(''); desenha(); } }, '×'));
  }

  function telaVenda() {
    const d = S.dados, n = etapaFoco();
    const titulo = S.venda ? (S.venda.cliente_nome || '—') : nomeConversa(S.conversa || {});
    // 0.6.2: cabeçalho numa linha só — [←] nome · bairro/cidade (+ selo se for só conversa) · [Portal|💬]
    const local = [d.viabilidade.bairro, d.viabilidade.cidade].filter(Boolean).join(' · ');
    const cab = h('div', { class: 'cab' },
      h('button', { class: 'btn btn-sm', type: 'button', title: S.aba === 'conversas' ? 'Voltar às Conversas' : 'Voltar às Vendas', 'aria-label': 'Voltar', onclick: voltar }, '←'),
      h('div', { class: 'cab-nome', title: `${titulo}${local ? ` — ${local}` : ''}` }, h('b', {}, titulo),
        local ? h('span', { class: 'sub' }, ` · ${local}`) : null,
        !S.venda ? h('span', { class: 'chip acc' }, 'só conversa') : null),
      h('div', { class: 'seg cab-seg' }, [['portal', 'Portal'], ['conversa', '💬']].map(([o, rot]) => h('button', { type: 'button', class: S.orelha === o ? 'on' : '',
        title: o === 'portal' ? 'Preencher no portal' : 'Conversa', onclick: () => trocaOrelha(o) }, rot))));
    const avisosPortal = S.avisos.map((a) => h('div', { class: 'aviso' }, h('b', {}, 'O portal avisou: '), a.msg));
    const portal = S.orelha !== 'conversa';
    return h('div', { class: 'venda-wrap' },
      cab,
      portal ? jornada(n) : null,
      h('div', { class: 'area' },
        // 0.13.0: na etapa 7 (fechamento) o bloco de condução sai da tela — só volta se ela estiver rodando
        portal ? [avisosPortal, !S.etapaAuto ? h('div', { class: 'dica' }, 'Abra o Novo Pedido no portal (menu Novo Pedido) para eu identificar a etapa.') : null,
          n === 7 && !(S.cond && S.cond.rodando) ? null : blocoConduzir(), blocoFoco(n)] : telaConversa()),
      S.todos ? camadaTodos() : null,
      rodape());
  }

  function desenha() {
    const ativo = document.activeElement; const idAtivo = ativo && ativo.id; const ini = ativo && ativo.selectionStart; const fim = ativo && ativo.selectionEnd;
    const sair = document.getElementById('sair'), quem = document.getElementById('quem');
    sair.hidden = !S.sess; quem.hidden = !S.sess; quem.textContent = S.nome || '';
    const atu = document.getElementById('atualizar');
    atu.hidden = !S.sess; atu.disabled = S.atualizando || S.ocupado; atu.textContent = S.atualizando ? 'Atualizando…' : 'Atualizar';
    atu.onclick = atualizarTudo;
    sair.onclick = async () => { await sairLocal(); desenha(); };
    // a caixa da conversa guarda a posição (quem rolou para cima para ler não é jogado de volta ao fim a cada redesenho)
    const caixa = document.getElementById('conv-box');
    const posConv = caixa ? { top: caixa.scrollTop, noFim: caixa.scrollTop + caixa.clientHeight >= caixa.scrollHeight - 24 } : null;
    const partes = [];
    if (!S.sess) partes.push(telaLogin());
    else if (S.dados) partes.push(telaVenda());
    else {
      if (S.avisos.length) partes.push(S.avisos.map((a) => h('div', { class: 'aviso' }, h('b', {}, 'O portal avisou: '), a.msg)));
      partes.push(telaHistorico());
      partes.push(telaInicio());
    }
    // rev. 08/11: o recado vai num aviso fixo no rodapé — o painel rola até a próxima etapa e o recado continua à vista
    // 0.6.2: na venda o recado mora dentro do rodapé fixo (não cobre botão nenhum); nas listas continua flutuando
    if (S.msg && !(S.sess && S.dados)) partes.push(toast());
    raiz.className = S.sess && S.dados ? 'venda' : '';   // 0.5.0: na venda o corpo não rola; só a etapa em foco
    const area = raiz.querySelector('.area'), posArea = area ? area.scrollTop : 0;   // a etapa em foco guarda a rolagem entre redesenhos
    raiz.replaceChildren(...partes.flat(Infinity).filter(Boolean));
    const areaNova = raiz.querySelector('.area'); if (areaNova && posArea) areaNova.scrollTop = posArea;
    const nova = document.getElementById('conv-box');
    if (nova) nova.scrollTop = posConv && !posConv.noFim ? posConv.top : nova.scrollHeight;
    if (idAtivo) { const el = document.getElementById(idAtivo); if (el) { el.focus(); try { if (ini != null) el.setSelectionRange(ini, fim); } catch (e) { /* select/email */ } } }
  }

  document.addEventListener('keydown', (ev) => { if (ev.key === 'Escape' && S.todos) { S.todos = false; desenha(); } });

  // ------------------------------------------------------------------ início
  (async () => {
    try {
      const guardada = await lerSessaoGuardada();
      if (guardada) { S.sess = guardada; const rn = await renovar(); if (rn !== false) { await carregaPerfil(); } else { await sairLocal(); } }
    } catch (e) { S.sess = null; }
    await abaAtiva();
    desenha();
    if (S.sess) { try { await mandar({ tipo: 'estado?' }); } catch (e) { /* ok */ } carregaFila(); carregaConversas(); }
  })();
})();
