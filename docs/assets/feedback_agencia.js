// NIOGEN | docs/assets/feedback_agencia.js | 14/12/2026 — Claude Code (Opus 5.5)
// Comentário da agência sobre o atendimento de uma conversa e a réplica do admin (migration 0541). Ricardo, 14/12: "na tela
// Conversas e Canais (Conversa por conversa), cria um campo para feedback da agência sobre o atendimento" · "Coloca um campo pra
// eu dar a réplica pra ele". Usado pela metaads.html (Canais) e pela conversas_agencia.html.
// Quem escreve: a agência (como Agência) e o admin (como Dharma); o backoffice só lê. Na prévia "Ver como a agência" o admin
// escreve como Dharma (quem decide é o banco, pelo login). O nome de quem escreveu nunca aparece: só Agência ou Dharma.
// Dados: agencia_feedback_lista() — um objeto { "L-1312": [{ id, de, texto, em }] } — e agencia_feedback_gravar(). 1 chamada ao
// carregar; o envio devolve o item e a tela redesenha o botão.
(function () {
  const F = {};
  let dados = {}, cfg = { perfil: '', ag: null, previa: false, aoMudar: null }, dlg = null, atual = null;
  const esc = (s) => NG.esc(s);
  const hora = (iso) => new Intl.DateTimeFormat('pt-BR', { timeZone: NG.TZ || 'America/Sao_Paulo', day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }).format(new Date(iso));
  const escreve = () => cfg.perfil === 'agencia' || cfg.perfil === 'admin';
  const comoDharma = () => cfg.perfil === 'admin' || cfg.previa;

  F.iniciar = (o) => { cfg = { ...cfg, ...o }; };
  F.carregar = async () => {
    const { data, error } = await NG.sb.rpc('agencia_feedback_lista', cfg.ag ? { p_agencia_id: cfg.ag } : {});
    if (!error && data) dados = data;
    return !error;
  };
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
      .fb-botoes { display: flex; gap: 8px; justify-content: flex-end; flex-wrap: wrap; }`;
    document.head.appendChild(st);
  })();

  function montar() {
    if (dlg) return;
    dlg = document.createElement('dialog');
    dlg.className = 'modal fb-modal';
    dlg.setAttribute('aria-labelledby', 'fb-tit');
    dlg.innerHTML = `<form method="dialog"><h3 id="fb-tit"></h3><p id="fb-sub"></p><div class="fb-lista" id="fb-lista" aria-live="polite"></div>
      <div id="fb-escrever"><label for="fb-txt" id="fb-rot" style="display:block;font-size:13px;margin-bottom:4px"></label><textarea id="fb-txt" maxlength="1500"></textarea></div>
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
    dlg.showModal();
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

  document.addEventListener('click', (ev) => {
    const b = ev.target.closest && ev.target.closest('[data-fb]');
    if (b) { ev.preventDefault(); ev.stopPropagation(); F.abrir(b.dataset.fb, b.dataset.fbId); }
  });
  window.NGFeedback = F;
})();
