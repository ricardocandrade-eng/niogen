// NIOGEN | docs/assets/feedback_agencia.js | 14/12/2026 — Claude Code (Opus 5.5)
// Comentário da agência sobre o atendimento de uma conversa e a réplica do admin (migration 0541). Ricardo, 14/12: "na tela
// Conversas e Canais (Conversa por conversa), cria um campo para feedback da agência sobre o atendimento" · "Coloca um campo pra
// eu dar a réplica pra ele". Usado pela metaads.html (Canais) e pela conversas_agencia.html.
// Quem escreve: a agência (como Agência) e o admin (como Dharma); o backoffice só lê. Na prévia "Ver como a agência" o admin
// escreve como Dharma (quem decide é o banco, pelo login). O nome de quem escreveu nunca aparece: só Agência ou Dharma.
// Dados: agencia_feedback_lista() — um objeto { "L-1312": [{ id, de, texto, em }] } — e agencia_feedback_gravar(). 1 chamada ao
// carregar; o envio devolve o item e a tela redesenha o botão.
// 16/12 (0554, Ricardo: "Preciso receber notificação quando a agência faz algum comentário" · "o Pedro precisa receber notificação
// também quando eu respondo"): o aviso do celular abre a tela com ?fb=L-1312 e a janela já aberta. Na tela da agência, no topo: a
// resposta que ela ainda não leu e o convite para ligar os avisos (a permissão só é pedida no toque em Ativar). O "já li" e o
// "agora não" ficam neste aparelho (localStorage).
(function () {
  const F = {};
  let dados = {}, cfg = { perfil: '', ag: null, previa: false, aoMudar: null }, dlg = null, atual = null;
  const esc = (s) => NG.esc(s);
  const hora = (iso) => new Intl.DateTimeFormat('pt-BR', { timeZone: NG.TZ || 'America/Sao_Paulo', day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }).format(new Date(iso));
  const escreve = () => cfg.perfil === 'agencia' || cfg.perfil === 'admin';
  const comoDharma = () => cfg.perfil === 'admin' || cfg.previa;

  // lido antes de o app.js/movel.js limparem o endereço
  let doAviso = new URLSearchParams(location.search).get('fb');
  if (!/^(L-\d+|C-[0-9a-f]+)$/.test(doAviso || '')) doAviso = null;
  const ls = {
    ler: (k) => { try { return localStorage.getItem(k); } catch (e) { return null; } },
    gravar: (k, v) => { try { localStorage.setItem(k, v); } catch (e) { /* sem storage: segue */ } },
  };
  const ehAgencia = () => cfg.perfil === 'agencia' && !cfg.previa;
  const lidos = () => { try { return JSON.parse(ls.ler('niogen.fb.lidos') || '{}') || {}; } catch (e) { return {}; } };
  const ultimo = (lead) => { const l = F.itens(lead); return l[l.length - 1]; };
  const naoLidas = () => { const v = lidos(); return Object.keys(dados).filter((k) => { const u = ultimo(k); return u && u.de === 'dharma' && u.id > (v[k] || 0); }).sort((a, b) => ultimo(b).id - ultimo(a).id); };
  function marcarLido(lead) {
    const u = ultimo(lead);
    if (!ehAgencia() || !u) return;
    const v = lidos(); v[lead] = u.id;
    ls.gravar('niogen.fb.lidos', JSON.stringify(v));
    topo();
  }
  // movel.js entra depois (sidebar.js): espera um pouco por ele
  async function movel() { for (let i = 0; i < 25 && !window.NGMovel; i++) await new Promise((r) => setTimeout(r, 200)); return window.NGMovel || null; }
  const semApp = (m) => !m.temPush() && /iphone|ipad/i.test(navigator.userAgent) && !m.instalado();

  F.iniciar = (o) => { cfg = { ...cfg, ...o }; };
  F.carregar = async () => {
    const { data, error } = await NG.sb.rpc('agencia_feedback_lista', cfg.ag ? { p_agencia_id: cfg.ag } : {});
    if (!error && data) {
      dados = data;
      topo();
      if (doAviso) { const lead = doAviso; doAviso = null; limparEndereco(); F.abrir(lead); }
    }
    return !error;
  };
  function limparEndereco() {
    const q = new URLSearchParams(location.search); q.delete('fb');
    const s = q.toString();
    history.replaceState(history.state, '', `${location.pathname}${s ? `?${s}` : ''}${location.hash}`);
  }

  // topo da tela da agência: resposta não lida e o convite para ligar os avisos
  async function topo() {
    if (!ehAgencia()) return;
    const main = document.querySelector('main.main');
    if (!main) return;
    let el = document.getElementById('fb-topo');
    if (!el) { el = document.createElement('div'); el.id = 'fb-topo'; el.setAttribute('role', 'status'); main.prepend(el); }
    const n = naoLidas();
    const resp = n.length ? `<div class="fb-faixa"><div><b>A Dharma respondeu seu comentário</b> ${n.length === 1 ? `no ${esc(n[0])}.` : `em ${n.length} conversas: ${esc(n.slice(0, 5).join(', '))}${n.length > 5 ? '…' : ''}.`}</div>
      <button type="button" class="btn btn-sm btn-acc" data-fb="${esc(n[0])}">Ler a resposta</button></div>` : '';
    const pintarTopo = (convite) => { const h = resp + convite; if (el.dataset.h !== h) { el.dataset.h = h; el.innerHTML = h; } };
    const antes = el.querySelector('[data-fb-convite]');
    pintarTopo(antes ? antes.outerHTML : '');
    const m = await movel();
    if (!m || naoLidas().length !== n.length) return;
    let convite = '';
    if (ls.ler('niogen.fb.convite') !== 'feito') {
      const est = await m.estadoAvisos();
      if (semApp(m)) convite = '<div class="fb-faixa" data-fb-convite><div><b>Quer um aviso quando a Dharma responder?</b> No iPhone: Compartilhar › Adicionar à Tela de Início, e abra o NIOGEN por lá.</div><button type="button" class="btn btn-sm btn-ghost" data-fb-nao>Entendi</button></div>';
      else if (m.temPush() && !est.negado && !est.ligado) convite = '<div class="fb-faixa" data-fb-convite><div><b>Quer um aviso quando a Dharma responder?</b> Chega neste aparelho mesmo com o NIOGEN fechado.</div><div class="fb-botoes"><button type="button" class="btn btn-sm btn-ghost" data-fb-nao>Agora não</button><button type="button" class="btn btn-sm btn-acc" data-fb-ligar>Ativar</button></div></div>';
    }
    pintarTopo(convite);
  }

  // no pé da janela da agência: liga e desliga os avisos a qualquer hora
  async function peAvisos() {
    const p = dlg.querySelector('#fb-avisos');
    p.hidden = true;
    if (!ehAgencia()) return;
    const m = await movel();
    if (!m || (!m.temPush() && !semApp(m))) return;
    const est = await m.estadoAvisos();
    p.innerHTML = semApp(m) ? 'Para receber aviso das respostas no iPhone: Compartilhar › Adicionar à Tela de Início, e abra por lá.'
      : est.negado ? 'Os avisos foram bloqueados neste navegador. Libere as notificações do site para receber as respostas.'
      : est.ligado ? 'Avisos das respostas: ligados neste aparelho. <button type="button" class="fb-lk" data-fb-testar>Testar</button> · <button type="button" class="fb-lk" data-fb-desligar>Desligar</button>'
      : 'Avisos das respostas: desligados neste aparelho. <button type="button" class="fb-lk" data-fb-ligar>Ativar</button>';
    p.hidden = false;
  }

  // a conversa por trás do comentário (no celular, o aviso abre só a janela)
  async function linkConversa() {
    const a = dlg.querySelector('#fb-conversa'), lead = atual.lead;
    a.hidden = true;
    if (cfg.perfil === 'agencia') {
      if (/conversas_agencia/.test(location.pathname)) return;
      a.href = `conversas_agencia.html#${encodeURIComponent(lead)}`; a.hidden = false;
      return;
    }
    let id = atual.id;
    if (!id && /^L-\d+$/.test(lead)) {
      const { data } = await NG.sb.from('mari_conversas').select('id').eq('lead_numero', Number(lead.slice(2))).limit(1).maybeSingle();
      id = data && data.id;
    }
    if (!id || !atual || atual.lead !== lead) return;
    a.href = `conversas.html#c=${encodeURIComponent(id)}`; a.hidden = false;
  }

  F.itens = (lead) => dados[lead] || [];
  // a vez é da Dharma: a última fala é da agência
  F.pendente = (lead) => { const l = F.itens(lead); return !!l.length && l[l.length - 1].de === 'agencia'; };
  F.pendentes = () => Object.keys(dados).filter(F.pendente);

  F.botao = (lead, id) => {
    const l = F.itens(lead), n = l.length, pend = F.pendente(lead);
    if (!n && !escreve()) return '';
    let txt, cls = 'fb-bt';
    if (cfg.perfil === 'agencia' && !cfg.previa) {
      txt = !n ? '💬 Comentar o atendimento' : pend ? `💬 Seu comentário (${n}) · aguardando a Dharma` : `💬 Comentários (${n}) · a Dharma respondeu`;
    } else {
      txt = !n ? '💬 Comentar' : pend ? `💬 A agência comentou · responder` : `💬 Comentários (${n})`;
      if (pend) cls += ' fb-pend';
    }
    return `<button type="button" class="${cls}" data-fb="${esc(lead)}"${id ? ` data-fb-id="${esc(id)}"` : ''}>${esc(txt)}</button>`;
  };

  // o estilo entra ao carregar (o botão aparece na lista antes de a janela abrir)
  (function estilo() {
    const st = document.createElement('style');
    st.textContent = `
      .fb-bt, .cv-tab td .fb-bt { display: block; width: auto; height: auto; min-height: 0; margin-top: 4px; padding: 2px 0; border: 0; border-radius: 0; background: none; box-shadow: none; color: var(--link); font: inherit; font-size: 12px; text-align: left; cursor: pointer; }
      .fb-bt:hover { text-decoration: underline; } .fb-bt:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
      .fb-bt.fb-pend, .cv-tab td .fb-bt.fb-pend { padding: 2px 8px; border-radius: 6px; background: var(--warn-bg); color: var(--text); font-weight: 600; }
      dialog.fb-modal { width: min(560px, calc(100vw - 32px)); }
      .fb-modal form { max-height: calc(100dvh - 64px); }
      .fb-lista { display: flex; flex-direction: column; gap: 8px; max-height: 46dvh; overflow-y: auto; }
      .fb-it { padding: 8px 12px; border-radius: 10px; font-size: 14px; line-height: 1.45; white-space: pre-wrap; overflow-wrap: anywhere; }
      .fb-it.agencia { align-self: flex-start; max-width: 88%; background: var(--surface-2); border: 1px solid var(--border); }
      .fb-it.dharma { align-self: flex-end; max-width: 88%; background: rgba(60, 120, 200, .28); }
      .fb-it small { display: block; font-size: 11.5px; color: var(--muted); white-space: normal; }
      .fb-vazio { font-size: 13px; color: var(--muted); }
      .fb-modal textarea { width: 100%; min-height: 86px; padding: 8px 10px; border-radius: 8px; border: 1px solid var(--border); background: var(--surface-2); color: var(--text); resize: vertical; }
      #fb-topo:empty { display: none; } #fb-topo { display: flex; flex-direction: column; gap: 8px; margin-bottom: 12px; }
      .fb-faixa { display: flex; flex-wrap: wrap; gap: 8px 12px; align-items: center; justify-content: space-between; padding: 10px 14px; border-radius: 10px; background: var(--surface-2); border: 1px solid var(--border-strong); font-size: 14px; line-height: 1.45; }
      .fb-faixa > div:first-child { flex: 1 1 260px; }
      .fb-pe { margin: 0; font-size: 12.5px; color: var(--muted); } .fb-lk { padding: 0; border: 0; background: none; color: var(--link); font: inherit; text-decoration: underline; cursor: pointer; }
      .fb-botoes { display: flex; gap: 8px; justify-content: flex-end; flex-wrap: wrap; }`;
    document.head.appendChild(st);
  })();

  function montar() {
    if (dlg) return;
    dlg = document.createElement('dialog');
    dlg.className = 'modal fb-modal';
    dlg.setAttribute('aria-labelledby', 'fb-tit');
    dlg.innerHTML = `<form method="dialog"><h3 id="fb-tit"></h3><p id="fb-sub"></p><a id="fb-conversa" style="font-size:13px;color:var(--link)" hidden>Ler a conversa</a><div class="fb-lista" id="fb-lista" aria-live="polite"></div>
      <div id="fb-escrever"><label for="fb-txt" id="fb-rot" style="display:block;font-size:13px;margin-bottom:4px"></label><textarea id="fb-txt" maxlength="1500"></textarea></div>
      <p class="fb-pe" id="fb-avisos" hidden></p>
      <div class="fb-botoes"><button class="btn btn-ghost" value="fechar">Fechar</button><button type="button" class="btn btn-acc" id="fb-enviar">Enviar</button></div></form>`;
    document.body.appendChild(dlg);
    dlg.querySelector('#fb-enviar').addEventListener('click', enviar);
  }

  function pintar() {
    const l = F.itens(atual.lead);
    const quem = (de) => (de === 'agencia' ? 'Agência' : 'Dharma');
    dlg.querySelector('#fb-lista').innerHTML = l.length
      ? l.map((x) => `<div class="fb-it ${esc(x.de)}"><small>${quem(x.de)} · ${esc(hora(x.em))}</small>${esc(x.texto)}</div>`).join('')
      : '<div class="fb-vazio">Ainda não há comentário nesta conversa.</div>';
    const box = dlg.querySelector('#fb-lista'); box.scrollTop = box.scrollHeight;
  }

  F.abrir = (lead, id) => {
    montar();
    atual = { lead, id: id || null };
    const ag = cfg.perfil === 'agencia' && !cfg.previa;
    dlg.querySelector('#fb-tit').textContent = `Atendimento · ${lead}`;
    dlg.querySelector('#fb-sub').textContent = ag
      ? 'Conte o que viu no atendimento desta conversa. A Dharma lê e responde aqui.'
      : cfg.previa ? 'Prévia: o que você escrever aqui sai como Dharma, não como a agência.'
      : 'O que a agência disse sobre o atendimento desta conversa, e a sua réplica.';
    dlg.querySelector('#fb-escrever').hidden = !escreve();
    dlg.querySelector('#fb-enviar').hidden = !escreve();
    dlg.querySelector('#fb-rot').textContent = comoDharma() ? (F.pendente(lead) ? 'Sua réplica (sai como Dharma)' : 'Seu comentário (sai como Dharma)') : 'Seu comentário';
    dlg.querySelector('#fb-txt').value = '';
    pintar();
    if (!dlg.open) dlg.showModal();
    marcarLido(lead); peAvisos(); linkConversa();
    if (escreve()) dlg.querySelector('#fb-txt').focus();
  };

  async function enviar() {
    const txt = dlg.querySelector('#fb-txt').value.trim(), bt = dlg.querySelector('#fb-enviar');
    if (txt.length < 2) { NG.toast('Escreva o comentário.', 'bad'); return; }
    bt.disabled = true;
    const p = { p_conversa: atual.id, p_texto: txt, p_lead: atual.lead };
    if (cfg.ag) p.p_agencia_id = cfg.ag;
    const { data, error } = await NG.sb.rpc('agencia_feedback_gravar', p);
    bt.disabled = false;
    if (error || !data) { NG.toast(error ? NG.msgErro(error) : 'Não gravou. Tente de novo.', 'bad'); return; }
    (dados[atual.lead] = dados[atual.lead] || []).push(data);
    dlg.querySelector('#fb-txt').value = '';
    pintar();
    NG.toast(data.de === 'dharma' ? 'Réplica gravada' : 'Comentário enviado à Dharma', 'ok');
    if (cfg.aoMudar) cfg.aoMudar(atual.lead);
  }

  document.addEventListener('click', async (ev) => {
    const t = ev.target.closest && ev.target.closest('[data-fb-ligar],[data-fb-nao],[data-fb-desligar],[data-fb-testar]');
    if (!t) return;
    t.disabled = true;
    const m = await movel();
    if (t.hasAttribute('data-fb-nao')) { ls.gravar('niogen.fb.convite', 'feito'); NG.toast('Dá para ligar depois, em qualquer comentário.', 'info'); }
    else if (m && t.hasAttribute('data-fb-ligar')) { if (await m.ligarAvisos()) ls.gravar('niogen.fb.convite', 'feito'); }
    else if (m && t.hasAttribute('data-fb-desligar')) { ls.gravar('niogen.fb.convite', 'feito'); await m.desligarAvisos(); }
    else if (t.hasAttribute('data-fb-testar')) { const { data, error } = await NG.sb.rpc('push_testar'); NG.toast(error ? NG.msgErro(error) : (data && data.resumo) || 'Teste na fila', error ? 'bad' : 'ok'); }
    t.disabled = false;
    const el = document.getElementById('fb-topo');
    if (el && !t.hasAttribute('data-fb-testar')) { const c = el.querySelector('[data-fb-convite]'); if (c) c.remove(); delete el.dataset.h; topo(); }
    if (dlg && dlg.open) peAvisos();
  });
  document.addEventListener('click', (ev) => {
    const b = ev.target.closest && ev.target.closest('[data-fb]');
    if (b) { ev.preventDefault(); ev.stopPropagation(); F.abrir(b.dataset.fb, b.dataset.fbId); }
  });
  window.NGFeedback = F;
})();
