// NIOGEN | docs/assets/resumo_agencia.js | 16/12/2026 — Claude Code (Opus 5.5)
// Resumo do período para a agência (migration 0555). Ricardo, 16/12: "criar um insight, que apareceria para o Pedro na tela dele (…)
// a tela abrir automaticamente (um modal) quando ele abrir o Niogen. Ele marcaria como 'Ciente'".
//   · Agência (Canais e Conversas): o resumo liberado abre sozinho até ela marcar Ciente; "Ler depois" fecha só nesta sessão. Depois
//     de Ciente, o link "Último resumo" no topo reabre o texto. 1 chamada ao abrir a tela (agencia_resumo_ver).
//   · Admin (Canais): botão "Resumo da agência" com o rascunho da semana — ajustar, ver como a agência verá, liberar ou descartar — e o
//     histórico com o Ciente. 1 chamada ao abrir a tela, para o botão dizer se há rascunho esperando (agencia_resumos_lista).
//   · Na prévia "Ver como a agência" nada abre sozinho.
// O texto é gravado como texto puro; *entre asteriscos* vira negrito na tela.
(function () {
  const R = {};
  let cfg = { perfil: '', previa: false }, dlg = null, ags = [], sel = null;
  const esc = (s) => NG.esc(s);
  const dm = (d) => String(d).slice(0, 10).split('-').reverse().slice(0, 2).join('/');
  const quando = (iso) => new Intl.DateTimeFormat('pt-BR', { timeZone: NG.TZ || 'America/Sao_Paulo', day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }).format(new Date(iso));
  const html = (t) => esc(t).replace(/\*([^*\n]+)\*/g, '<b>$1</b>');
  const SIT = { rascunho: 'Falta liberar', liberado: 'Esperando o Ciente', ciente: 'Ciente', descartado: 'Descartado' };

  (function estilo() {
    const st = document.createElement('style');
    st.textContent = `
      dialog.rs-modal { width: min(640px, calc(100vw - 32px)); }
      .rs-modal form { max-height: calc(100dvh - 48px); overflow-y: auto; }
      .rs-txt { white-space: pre-wrap; overflow-wrap: anywhere; font-size: 15px; line-height: 1.55; }
      .rs-cx { padding: 12px 14px; border: 1px solid var(--border); border-radius: 10px; background: var(--surface-2); }
      .rs-modal textarea { width: 100%; min-height: 300px; padding: 10px 12px; border-radius: 8px; border: 1px solid var(--border); background: var(--surface-2); color: var(--text); font: inherit; font-size: 14px; line-height: 1.5; resize: vertical; }
      .rs-modal select { height: 36px; padding: 0 10px; border-radius: 8px; border: 1px solid var(--border); background: var(--surface-2); color: var(--text); font: inherit; font-size: 14px; }
      .rs-bts { display: flex; gap: 8px; justify-content: flex-end; flex-wrap: wrap; } .rs-bts .esq { margin-right: auto; }
      .rs-h4 { margin: 4px 0 0; font-size: 13px; font-weight: 600; }
      .rs-hist details { padding: 8px 0; border-top: 1px solid var(--border); font-size: 13.5px; } .rs-hist summary { cursor: pointer; } .rs-hist .rs-txt { margin-top: 8px; font-size: 14px; }
      .rs-link { display: inline-block; align-self: flex-start; margin: 0 0 10px; padding: 0; border: 0; background: none; color: var(--link); font: inherit; font-size: 13.5px; text-decoration: underline; cursor: pointer; }
      .rs-link:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }`;
    document.head.appendChild(st);
  })();

  function janela() {
    if (dlg) return dlg;
    dlg = document.createElement('dialog');
    dlg.className = 'modal rs-modal';
    dlg.setAttribute('aria-labelledby', 'rs-tit');
    dlg.innerHTML = '<form method="dialog"></form>';
    document.body.appendChild(dlg);
    dlg.addEventListener('click', acao);
    return dlg;
  }
  const corpo = (h) => { janela().querySelector('form').innerHTML = h; if (!dlg.open) dlg.showModal(); };

  // ───────── agência ─────────
  let meu = null;
  function abrirMeu() {
    corpo(`<h3 id="rs-tit">Resumo da campanha · ${dm(meu.de)} a ${dm(meu.ate)}</h3>
      <div class="rs-txt">${html(meu.texto)}</div>
      ${meu.ciente_em ? `<p>Ciente em ${esc(quando(meu.ciente_em))}.</p>` : ''}
      <div class="rs-bts">${meu.ciente_em ? '<button class="btn btn-ghost" value="fechar">Fechar</button>'
        : '<button type="button" class="btn btn-ghost" data-rs="depois">Ler depois</button><button type="button" class="btn btn-acc" data-rs="ciente">Ciente</button>'}</div>`);
  }
  function linkMeu() {
    const main = document.querySelector('main.main'), cab = main && main.querySelector('header.cab');
    if (!cab || !meu) return;
    let b = document.getElementById('rs-link');
    if (!b) { b = document.createElement('button'); b.type = 'button'; b.id = 'rs-link'; b.className = 'rs-link'; b.addEventListener('click', abrirMeu); cab.after(b); }
    b.textContent = meu.ciente_em ? `Último resumo da campanha (${dm(meu.de)} a ${dm(meu.ate)})` : `Resumo da campanha para ler (${dm(meu.de)} a ${dm(meu.ate)})`;
  }
  const depois = { ler: () => { try { return sessionStorage.getItem('niogen.resumo.depois'); } catch (e) { return null; } }, gravar: (v) => { try { sessionStorage.setItem('niogen.resumo.depois', v); } catch (e) { /* segue */ } } };
  async function iniciarAgencia() {
    const { data, error } = await NG.sb.rpc('agencia_resumo_ver');
    if (error || !data) return;
    meu = data;
    linkMeu();
    // outra janela já aberta (o comentário que veio do aviso do celular): o resumo fica no link do topo
    if (!meu.ciente_em && depois.ler() !== String(meu.id) && !document.querySelector('dialog[open]')) abrirMeu();
  }

  // ───────── admin ─────────
  const atual = () => ags.find((a) => a.id === sel) || ags[0];
  const rascunho = (a) => a && a.resumos.find((r) => r.situacao === 'rascunho');
  async function lerAdmin() {
    const { data, error } = await NG.sb.rpc('agencia_resumos_lista');
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
    ags = data || [];
    const bt = document.getElementById('rs-abrir'), n = ags.filter(rascunho).length;
    if (bt) { bt.hidden = !ags.length; bt.textContent = n ? `📋 Resumo da agência · ${n} para liberar` : '📋 Resumo da agência'; bt.classList.toggle('btn-acc', !!n); bt.classList.toggle('btn-ghost', !n); }
    return true;
  }
  function pintarAdmin() {
    const a = atual();
    if (!a) return;
    sel = a.id;
    const d = rascunho(a), hist = a.resumos.filter((r) => r !== d);
    corpo(`<h3 id="rs-tit">Resumo da agência</h3>
      ${ags.length > 1 ? `<select id="rs-ag" aria-label="Agência">${ags.map((x) => `<option value="${esc(x.id)}"${x.id === sel ? ' selected' : ''}>${esc(x.nome)}${rascunho(x) ? ' · para liberar' : ''}</option>`).join('')}</select>` : ''}
      ${d ? `<p>${esc(a.nome)} · ${dm(d.de)} a ${dm(d.ate)}. A agência só vê depois que você liberar. Para negrito, *asteriscos*.</p>
        <textarea id="rs-txt" maxlength="4000" aria-label="Texto do resumo">${esc(d.texto)}</textarea>
        <div class="rs-cx rs-txt" id="rs-previa" hidden></div>
        <div class="rs-bts"><button type="button" class="btn btn-ghost esq" data-rs="descartar" data-id="${d.id}">Descartar</button>
          <button type="button" class="btn btn-ghost" data-rs="previa">Ver como a agência verá</button>
          <button type="button" class="btn btn-ghost" data-rs="salvar" data-id="${d.id}">Salvar</button>
          <button type="button" class="btn btn-acc" data-rs="liberar" data-id="${d.id}">Liberar para ${esc(a.nome)}</button></div>`
      : `<p>Nenhum rascunho para ${esc(a.nome)}. O próximo nasce na segunda, às 8h, com a semana anterior.</p>
        <div class="rs-bts"><button type="button" class="btn" data-rs="fazer">Fazer um agora, com os últimos 7 dias</button></div>`}
      ${hist.length ? `<h4 class="rs-h4">Anteriores</h4><div class="rs-hist">${hist.map((r) => `<details><summary>${dm(r.de)} a ${dm(r.ate)} · ${SIT[r.situacao] || ''}${r.ciente_em ? ` em ${esc(quando(r.ciente_em))}${r.ciente_por ? ` (${esc(r.ciente_por)})` : ''}` : r.situacao === 'liberado' ? ` desde ${esc(quando(r.liberado_em))}` : ''}</summary>
        <div class="rs-txt">${html(r.texto)}</div>${r.situacao === 'liberado' ? `<div class="rs-bts"><button type="button" class="btn btn-sm btn-ghost" data-rs="descartar" data-id="${r.id}">Tirar da tela da agência</button></div>` : ''}</details>`).join('')}</div>` : ''}
      <div class="rs-bts"><button class="btn btn-ghost" value="fechar">Fechar</button></div>`);
    const s = dlg.querySelector('#rs-ag');
    if (s) s.addEventListener('change', () => { sel = s.value; pintarAdmin(); });
  }
  R.abrirAdmin = async () => { if (await lerAdmin()) { if (!rascunho(atual())) { const c = ags.find(rascunho); if (c) sel = c.id; } pintarAdmin(); } };

  async function acao(ev) {
    const b = ev.target.closest('[data-rs]');
    if (!b) return;
    const q = b.dataset.rs, id = Number(b.dataset.id) || null;
    if (q === 'depois') { depois.gravar(String(meu.id)); dlg.close(); return; }
    if (q === 'previa') {
      const t = dlg.querySelector('#rs-txt'), p = dlg.querySelector('#rs-previa'), ver = p.hidden;
      p.innerHTML = html(t.value); p.hidden = !ver; t.hidden = ver; b.textContent = ver ? 'Voltar a editar' : 'Ver como a agência verá';
      return;
    }
    b.disabled = true;
    let r, ok;
    if (q === 'ciente') { r = await NG.sb.rpc('agencia_resumo_ciente', { p_id: meu.id }); ok = 'Ciente registrado. Obrigado!'; }
    else if (q === 'fazer') { r = await NG.sb.rpc('agencia_resumo_fazer', { p_agencia_id: sel }); ok = 'Rascunho pronto'; }
    else {
      const p = { p_id: id, p_acao: q };
      if (q !== 'descartar') p.p_texto = dlg.querySelector('#rs-txt').value;
      r = await NG.sb.rpc('agencia_resumo_mudar', p);
      ok = { salvar: 'Salvo', liberar: 'Liberado: abre sozinho quando a agência entrar', descartar: 'Descartado' }[q];
    }
    b.disabled = false;
    if (r.error) { NG.toast(NG.msgErro(r.error), 'bad'); return; }
    NG.toast(ok, 'ok');
    if (q === 'ciente') { meu.ciente_em = r.data.ciente_em; linkMeu(); dlg.close(); return; }
    if (q === 'salvar') { await lerAdmin(); return; }
    if (await lerAdmin()) pintarAdmin();
  }

  R.iniciar = (o) => {
    cfg = { ...cfg, ...o };
    if (cfg.perfil === 'agencia' && !cfg.previa) { iniciarAgencia(); return; }
    if (cfg.perfil !== 'admin') return;
    const bt = document.getElementById('rs-abrir');
    if (!bt) return;
    bt.addEventListener('click', R.abrirAdmin);
    const q = new URLSearchParams(location.search);
    if (q.get('resumo')) {   // veio do aviso do celular
      q.delete('resumo');
      const s = q.toString();
      history.replaceState(history.state, '', `${location.pathname}${s ? `?${s}` : ''}${location.hash}`);
      R.abrirAdmin();
    } else lerAdmin();
  };
  window.NGResumo = R;
})();
