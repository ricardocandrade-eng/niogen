/* NIOGEN | docs/parceiro/pocket.js | 10/11/2026 — Claude Code (docs/Prompt_pocket_parceiro_101126_2025.md)
 * Pocket do Parceiro. Rotas por hash: #entrar · #seja · #inicio · #vendas · #planos (0498) · #enviar · #consulta (botão fixo) · #pagamentos · #eu.
 * Login (05/12/2026, 0497) = LINK FIXO do parceiro (?c=<chave>) que o admin manda pelo WhatsApp: a cada abertura sem sessão, a edge
 * function parceiro-acesso confere a chave e devolve um token de uso único que este arquivo troca pela sessão (verifyOtp).
 * A chave fica guardada no aparelho (localStorage niogen-pocket-chave) para reentrar sozinho se a sessão cair; "Sair" apaga.
 * O link antigo de uso único (?acesso=<token_hash>) continua aceito. A sessão fica guardada e se renova sozinha (refresh token).
 * Sessão própria (storageKey niogen-pocket): não mistura com o NIOGEN.
 * Dados: só RPCs SECURITY DEFINER do parceiro (parceiro_resumo, parceiro_minhas_vendas, parceiro_meus_pagamentos,
 * parceiro_consultar_endereco, parceiro_planos, parceiro_enviar_venda, parceiro_reenviar_venda, parceiro_termo_vigente,
 * parceiro_aceitar_termo, parceiro_material, parceiro_cadastrar). Texto: frases curtas, número grande, nada de sigla.
 * MODO FORMULÁRIO (14/12, 0535): venda.html carrega este mesmo arquivo com <body data-modo="formulario">. É o link que o parceiro
 * manda para os vendedores dele (?f=<chave>): só os 3 passos do Enviar venda, sem login, sem comissão e sem menu. Os dados vão pela
 * edge function parceiro-formulario, que nem devolve a comissão. O parceiro gera e troca esse link em Eu › Link para vendedores.
 */
(function () {
  'use strict';
  const cfg = window.NIOGEN_CONFIG || {};
  const FORM = document.body.dataset.modo === 'formulario';
  const sb = window.supabase.createClient(cfg.supabaseUrl, cfg.supabaseAnonKey, {
    // o formulário nunca lê nem grava a sessão do Pocket (o parceiro pode abrir os dois links no mesmo celular)
    auth: FORM ? { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false, storageKey: 'niogen-form' } : { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false, storageKey: 'niogen-pocket' },
  });
  const TZ = 'America/Sao_Paulo';
  const $tela = document.getElementById('tela');
  const $menu = document.getElementById('menu');
  const $fab = document.getElementById('fab');   // botão fixo "Ver se tem Nio" (05/12)
  const $app = document.querySelector('.app');

  // ---------- utilidades ----------
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const dig = (s) => String(s ?? '').replace(/\D/g, '');
  const moeda = (v) => Number(v || 0).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL', minimumFractionDigits: Number(v) % 1 ? 2 : 0, maximumFractionDigits: 2 });
  const numero = (v) => Number(v || 0).toLocaleString('pt-BR', { maximumFractionDigits: 0 });
  const dataISO = (iso) => (iso ? new Date(`${String(iso).slice(0, 10)}T12:00:00-03:00`) : null);
  const ddmm = (iso) => (iso ? String(iso).slice(0, 10).split('-').reverse().slice(0, 2).join('/') : '');
  const diaSemana = (iso) => new Intl.DateTimeFormat('pt-BR', { timeZone: TZ, weekday: 'long' }).format(dataISO(iso));
  const nomeMes = (iso) => { const s = new Intl.DateTimeFormat('pt-BR', { timeZone: TZ, month: 'long' }).format(dataISO(iso)); return s.charAt(0).toUpperCase() + s.slice(1); };
  const hojeSP = () => new Intl.DateTimeFormat('en-CA', { timeZone: TZ }).format(new Date());
  const fmtTel = (t) => { let s = dig(t); if (s.startsWith('55') && s.length > 11) s = s.slice(2); return s.length === 11 ? `(${s.slice(0, 2)}) ${s.slice(2, 7)}-${s.slice(7)}` : s.length === 10 ? `(${s.slice(0, 2)}) ${s.slice(2, 6)}-${s.slice(6)}` : s; };
  const erroTxt = (e) => {
    const m = (e && (e.message || e.error_description || e.msg)) || String(e || 'Algo deu errado.');
    if (/Failed to fetch|NetworkError|network/i.test(m)) return 'Sem internet agora. Tente de novo.';
    return m.replace(/^.*?ERROR:\s*/, '');
  };
  let toastT = null;
  function toast(msg, tipo) {
    const t = document.getElementById('toast');
    t.textContent = msg; t.className = `toast${tipo === 'bad' ? ' bad' : ''}`; t.hidden = false;
    clearTimeout(toastT); toastT = setTimeout(() => { t.hidden = true; }, 4200);
  }
  async function rpc(nome, args) {
    const { data, error } = await sb.rpc(nome, args || {});
    if (error) throw error;
    return data;
  }
  // modo formulário: tudo passa pela edge function, com a chave do link
  const chaveForm = FORM ? (new URLSearchParams(location.search).get('f') || '').trim().toLowerCase() : null;
  async function form(acao, dados) {
    const { data, error } = await sb.functions.invoke('parceiro-formulario', { body: { ...dados, chave: chaveForm, acao } });
    if (!error && data && !data.error) return data;
    let j = data;
    if (error && error.context && typeof error.context.json === 'function') { try { j = await error.context.json(); } catch (e) { /* sem corpo */ } }
    if (j && j.codigo === 'link_invalido') telaFormFechado();
    throw new Error((j && j.error) || (error && error.name === 'FunctionsFetchError' ? 'Failed to fetch' : 'Algo deu errado. Tente de novo.'));
  }
  const buscarPlanos = async (e) => (FORM ? (await form('planos', { cidade: e.cidade, uf: e.uf, bairro: e.bairro || null })).planos
    : rpc('parceiro_planos', { p_cidade: e.cidade, p_uf: e.uf, p_bairro: e.bairro || null }));
  const mandarVenda = (p) => (FORM ? form('enviar', { p }) : rpc('parceiro_enviar_venda', { p }));
  const ICO = {
    ok: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M5 12l5 5 9-10"/></svg>',
    alerta: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M12 8v5M12 17h.01"/><circle cx="12" cy="12" r="9"/></svg>',
    x: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M6 6l12 12M18 6L6 18"/></svg>',
    mais: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></svg>',
    voltar: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M15 6l-6 6 6 6"/></svg>',
    copiar: '<svg aria-hidden="true" viewBox="0 0 24 24"><rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h9"/></svg>',
    zap: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M4 20l1.3-3.9A8 8 0 1 1 8 19z"/></svg>',
  };
  const faixa = (cor, titulo, texto) => `<div class="faixa ${cor}">${cor === 'verde' ? ICO.ok : cor === 'vermelho' ? ICO.x : ICO.alerta}<div>${titulo ? `<b>${esc(titulo)}</b>` : ''}${texto ? `<span>${esc(texto)}</span>` : ''}</div></div>`;
  const voltar = (titulo, para) => `<div class="voltar"><a href="#${para}" aria-label="Voltar">${ICO.voltar}</a><h1>${esc(titulo)}</h1></div>`;
  const linkZap = (num, texto) => (num ? `https://wa.me/${dig(num)}${texto ? `?text=${encodeURIComponent(texto)}` : ''}` : null);

  // ---------- estado ----------
  let RES = null;        // parceiro_resumo()
  let CONTATO = null;    // parceiro_contato(): o WhatsApp do programa (config_regras.parceiro_contato_whatsapp)
  let contatoP = null;
  const carregarContato = async () => { if (CONTATO) return CONTATO; contatoP = contatoP || rpc('parceiro_contato').catch(() => null); CONTATO = await contatoP; return CONTATO; };
  let VENDAS = null;     // parceiro_minhas_vendas()
  let PAGS = null;       // parceiro_meus_pagamentos()
  let filtroVendas = null;
  const envio = { passo: 1, inicio: null, end: {}, cons: null, cli: {}, planos: null, plano: null, forma: 'boleto', obs: '', pref: '', enviando: false, ok: null };

  function menu(aba) {
    if (FORM) { $app.classList.add('sem-menu'); return; }
    const logado = !!RES && RES.status === 'ativo';
    $menu.hidden = !logado || !aba;
    $app.classList.toggle('sem-menu', $menu.hidden);
    if ($fab) $fab.hidden = $menu.hidden || aba === 'consulta';
    $menu.querySelectorAll('a').forEach((a) => a.classList.toggle('ativo', a.dataset.tab === aba));
  }
  function render(html, aba) { $tela.innerHTML = html; menu(aba); window.scrollTo(0, 0); }

  async function carregarResumo() { RES = await rpc('parceiro_resumo'); return RES; }
  async function carregarVendas() { VENDAS = await rpc('parceiro_minhas_vendas'); return VENDAS; }
  async function carregarPags() { PAGS = await rpc('parceiro_meus_pagamentos'); return PAGS; }

  // ================================================================ telas públicas
  async function telaEntrar(msg) {
    await carregarContato();
    render(`<div style="padding-top:24px"><div class="rot">Parceiro PAP</div><h1 style="margin-top:6px">Venda Nio Internet e ganhe por cada cliente instalado.</h1><p class="sub" style="margin-top:6px">Você indica quem quer internet boa. A gente cuida do resto.</p></div>
      ${msg ? faixa('amarelo', msg.titulo, msg.texto) : ''}
      <div class="cartao"><b>Já é parceiro?</b><p class="sub">O seu acesso chega pelo nosso WhatsApp${CONTATO ? `, <b>${esc(fmtTel(CONTATO))}</b>` : ''}. Toque no link da mensagem para entrar. Ele é só seu: guarde a mensagem e use o mesmo link sempre que precisar entrar.</p></div>
      <div class="acoes"><a class="bt" href="#seja">Quero ser parceiro</a></div>`, null);
  }

  // Apresentação da Nio para quem chega pelo link de cadastro. Fatos só da base aprovada da Mari (prompt v7, Bloco 4b);
  // sem as palavras proibidas pela Nio ("grátis", "combo", "pacote", "Nio 5G", "chip da Nio"…) e sem preço (muda por cidade).
  const ICO_NIO = {
    cadeado: '<svg aria-hidden="true" viewBox="0 0 24 24"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/></svg>',
    fibra: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M3 12c4-6 14-6 18 0M6 15c3-4 9-4 12 0"/><circle cx="12" cy="18" r="1.6"/></svg>',
    raio: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M13 2L4 14h7l-1 8 9-12h-7z"/></svg>',
    cel: '<svg aria-hidden="true" viewBox="0 0 24 24"><rect x="7" y="2" width="10" height="20" rx="2"/><path d="M11 18h2"/></svg>',
    fone: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M4 13a8 8 0 0 1 16 0v4a2 2 0 0 1-2 2h-1v-6h3M4 13v4a2 2 0 0 0 2 2h1v-6H4"/></svg>',
    casa: '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="M3 11l9-7 9 7v9H3z"/><path d="M10 20v-5h4v5"/></svg>',
  };
  function blocoNio(prog) {
    const vant = [
      ['cadeado', 'Preço fixo até janeiro de 2030', 'Sem reajuste todo ano. É o argumento que mais fecha venda.'],
      ['fibra', '100% fibra óptica', 'A fibra chega até dentro da casa do cliente.'],
      ['raio', 'De 600 Mega a 1 Giga', 'Wi-Fi 6 a partir do Essencial. O Ultra ainda traz um ponto extra Mesh.'],
      ['cel', 'Internet 5G com chamadas ilimitadas', 'Já vem nos planos Essencial, Super e Ultra.'],
      ['fone', 'Suporte técnico 24 horas', 'E tudo pelo App Nio: fatura, chip e suporte.'],
      ['casa', 'Sem sair de casa', 'O pedido é feito pelo WhatsApp e a biometria pelo celular. O técnico da Nio vai só para instalar.'],
    ];
    return `<div class="cartao heroi" style="gap:10px">
        <div class="rot">Programa Parceiro · revenda autorizada Nio</div>
        <h1 style="font-size:30px">Venda Nio Internet e ganhe por cada cliente instalado.</h1>
        <p style="color:var(--suave);font-size:16px">Você indica quem quer internet boa. A gente cuida do resto.</p>
        <a class="bt" href="#cadastro" data-ir-cadastro style="margin-top:6px">Quero ser parceiro</a></div>
      <div class="cartao" style="gap:10px">
        <div class="rot">Quem é a Nio</div>
        <p style="font-size:16px;line-height:1.5">A <b>Nio Internet</b> é uma empresa nova de internet por fibra óptica que já nasceu com <b style="color:var(--verde)">mais de 3 milhões de clientes</b>, em quase 300 cidades.
          Rede 100% fibra, suporte 24 horas e tudo resolvido pelo App Nio.</p></div>
      <div class="lista"><div class="rot">Por que o cliente fecha com a Nio</div>
        <div class="vant">${vant.map(([i, t, d]) => `<div class="vant-item"><span class="vant-ico">${ICO_NIO[i]}</span><div><b>${t}</b><p>${d}</p></div></div>`).join('')}</div></div>
      <div class="cartao" style="gap:12px">
        <div class="rot">Como funciona para você</div>
        <ol class="passos-nio">
          <li><span><b>Você indica.</b> Manda pelo app o nome, o endereço e o WhatsApp do cliente.</span></li>
          <li><span><b>A gente liga para o cliente,</b> faz o pedido na Nio e agenda a instalação.</span></li>
          ${prog && prog.parte_na_instalacao ? '<li><span><b>Instalou, você já recebe uma parte</b> na sexta seguinte. O restante sai quando a Nio paga. Tudo direto no seu Pix.</span></li>' : '<li><span><b>Instalou, você recebe no pagamento da quinzena,</b> sempre numa sexta, direto no seu Pix.</span></li>'}</ol>
        <p class="sub">Depois que o cadastro for aprovado, o app mostra quanto você ganha em cada plano.</p></div>`;
  }

  // Regras de ganho (0319): parceiro_programa() é pública. Incentivos desligados (ou a função ainda não existe) = só comissão.
  async function carregarPrograma() { try { return (await rpc('parceiro_programa')) || { incentivos: false }; } catch (e) { return { incentivos: false }; } }
  function comoGanha(prog, noApp) {
    const inc = prog && prog.incentivos === true;
    const itens = [`<div class="ganha-item"><b>Comissão por cliente instalado</b><p>Um valor fixo por plano${prog && prog.parte_na_instalacao ? ': uma parte na sexta seguinte à instalação confirmada, o restante quando a Nio paga' : ', pago quando a instalação é confirmada'}. ${noApp ? 'Veja os valores em "Quanto você ganha por plano", aqui embaixo.' : 'Os valores de cada plano aparecem no app assim que o seu cadastro for aprovado.'}</p></div>`];
    if (inc && (prog.degraus || []).length) {
      itens.push(`<div class="ganha-item"><b>Ajuda de custo por pontos no mês</b><p>Cada R$ 1 de plano instalado vale 1 ponto. Quanto mais pontos no mês, maior a ajuda (vale o maior degrau):</p>
        <div class="degraus-lista">${prog.degraus.map((d) => `<div><span>${esc(d.nome || 'Degrau')}</span><span>${numero(d.pontos)} pontos</span><b>${moeda(d.premio)}</b></div>`).join('')}</div></div>`);
    }
    if (inc && prog.garantia) {
      const g = prog.garantia;
      itens.push(`<div class="ganha-item"><b>Garantia Bronze</b><p>Fez ${numero(g.gatilho)} pontos num mês? Nos ${numero(g.meses)} meses seguintes você recebe pelo menos <b>${moeda(g.piso)}</b> de ajuda, fazendo no mínimo ${numero(g.minimo)} pontos no mês.</p></div>`);
    }
    if (inc && prog.largada) {
      itens.push(`<div class="ganha-item"><b>Largada</b><p>Para começar, a gente pode adiantar até <b>${moeda(prog.largada.valor)}</b>. Ela é abatida em ${moeda(prog.largada.abatimento)} por venda instalada.</p></div>`);
    }
    return `<div class="cartao" style="gap:12px"><div class="rot">Como você ganha</div>${itens.join('')}</div>`;
  }

  async function telaSeja() {
    render('<div class="carregando">Carregando…</div>', null);
    let termo = null;
    const [t, prog] = await Promise.all([rpc('parceiro_termo_vigente').catch(() => null), carregarPrograma()]);
    termo = t;
    const md = termo && termo.texto && window.NGMarkdown ? window.NGMarkdown.render(termo.texto).html : esc((termo && termo.texto) || '');
    render(`${voltar('Seja parceiro', 'entrar')}
      ${blocoNio(prog)}
      ${comoGanha(prog, false)}
      <h2 id="cadastro" style="margin-top:8px">Faça o seu cadastro</h2>
      <form id="f-seja" class="lista" novalidate style="gap:14px">
        <div class="campo"><label for="s-nome">Nome completo</label><input id="s-nome" name="nome" autocomplete="name" required></div>
        <div class="campo"><label for="s-cpf">CPF</label><input id="s-cpf" name="cpf" inputmode="numeric" autocomplete="off" placeholder="000.000.000-00" required></div>
        <div class="campo"><label for="s-zap">WhatsApp</label><input id="s-zap" name="zap" type="tel" inputmode="tel" autocomplete="tel" placeholder="(32) 90000-0000" required></div>
        <div class="campo"><label for="s-pix">Chave Pix <small>(tem que estar no seu CPF)</small></label><input id="s-pix" name="pix" autocomplete="off" required></div>
        <div class="campo"><label for="s-cid">Cidade onde você mora</label><input id="s-cid" name="cidade" autocomplete="address-level2" required></div>
        ${termo ? `<div class="campo"><span>Termo do programa</span><div class="termo">${md}</div>
          <label class="check"><input type="checkbox" name="aceite" required> <span>Li e aceito o termo (versão ${esc(termo.versao)}).</span></label></div>` : ''}
        <div class="erro" id="s-erro" role="alert"></div>
        <button type="submit" class="bt">Quero ser parceiro</button>
      </form>`, null);
    const irCad = $tela.querySelector('[data-ir-cadastro]');
    if (irCad) irCad.addEventListener('click', (ev) => { ev.preventDefault(); document.getElementById('cadastro').scrollIntoView({ behavior: 'smooth', block: 'start' }); setTimeout(() => document.getElementById('s-nome').focus({ preventScroll: true }), 400); });
    const f = document.getElementById('f-seja');
    f.cpf.addEventListener('input', () => { const s = dig(f.cpf.value).slice(0, 11); f.cpf.value = s.length > 9 ? `${s.slice(0, 3)}.${s.slice(3, 6)}.${s.slice(6, 9)}-${s.slice(9)}` : s.length > 6 ? `${s.slice(0, 3)}.${s.slice(3, 6)}.${s.slice(6)}` : s.length > 3 ? `${s.slice(0, 3)}.${s.slice(3)}` : s; });
    f.addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const err = document.getElementById('s-erro');
      err.textContent = '';
      if (termo && !f.aceite.checked) { err.textContent = 'Marque que leu e aceita o termo.'; return; }
      const bt = f.querySelector('button[type=submit]');
      bt.disabled = true; bt.textContent = 'Enviando…';
      try {
        const r = await rpc('parceiro_cadastrar', { p_nome: f.nome.value, p_cpf: f.cpf.value, p_whatsapp: f.zap.value, p_pix: f.pix.value,
          p_cidade: f.cidade.value, p_termo_versao: termo ? termo.versao : null });
        await carregarContato();
        render(`<div style="padding-top:40px" class="lista">${faixa('verde', r.mensagem || 'Recebemos.', '')}
          <p class="sub">Salve o nosso WhatsApp${CONTATO ? `: <b>${esc(fmtTel(CONTATO))}</b>` : ''}. É dele que vem o seu link de acesso.</p></div>`, null);
      } catch (e) {
        err.textContent = erroTxt(e);
        bt.disabled = false; bt.textContent = 'Quero ser parceiro';
      }
    });
  }

  async function telaTermo() {
    let termo = null;
    try { termo = await rpc('parceiro_termo_vigente'); } catch (e) { termo = null; }
    if (!termo) { location.hash = '#inicio'; return; }
    const md = window.NGMarkdown ? window.NGMarkdown.render(termo.texto).html : esc(termo.texto);
    render(`<h1>Termo do programa</h1><p class="sub">Versão ${esc(termo.versao)}. Leia e aceite para continuar.</p>
      <div class="termo" style="max-height:60vh">${md}</div>
      <label class="check"><input type="checkbox" id="t-ok"> <span>Li e aceito o termo.</span></label>
      <div class="acoes"><button type="button" class="bt" id="t-bt" disabled>Aceitar e continuar</button></div>`, null);
    const ck = document.getElementById('t-ok'), bt = document.getElementById('t-bt');
    ck.addEventListener('change', () => { bt.disabled = !ck.checked; });
    bt.addEventListener('click', async () => {
      bt.disabled = true;
      try { await rpc('parceiro_aceitar_termo', { p_versao: termo.versao }); await carregarResumo(); location.hash = '#inicio'; rota(); }
      catch (e) { toast(erroTxt(e), 'bad'); bt.disabled = false; }
    });
  }

  function telaStatus() {
    const msg = RES.status === 'aguardando'
      ? ['Cadastro em análise', 'A gente vai te chamar no WhatsApp. Depois de aprovado, é por aqui que você envia as vendas.']
      : RES.status === 'suspenso' ? ['Cadastro pausado', 'Agora você não pode enviar venda nova. O que já instalou continua sendo pago. Fale com a gente.']
        : ['Cadastro encerrado', 'Você não envia mais vendas. O que já instalou continua sendo pago. Fale com a gente.'];
    const zap = linkZap(RES.contato_whatsapp, `Oi, sou ${RES.nome}, parceiro PAP.`);
    render(`<div class="topo"><div><div class="ola">Olá,</div><div class="nome">${esc(RES.primeiro_nome)}</div></div></div>
      ${faixa('amarelo', msg[0], msg[1])}
      ${zap ? `<div class="acoes"><a class="bt zap" href="${esc(zap)}" target="_blank" rel="noopener">${ICO.zap}Falar com a gente</a></div>` : ''}`, null);
  }

  // ================================================================ Início
  function termometro(pts) {
    const deg = (RES.degraus || []);
    if (!pts || !deg.length) return '';
    const max = Number(deg[deg.length - 1].pontos);
    const p = Number(pts.pontos || 0);
    const larg = Math.max(2, Math.min(100, (p / max) * 100));
    const prox = pts.proximo_degrau;
    const frase = prox
      ? `<b>Faltam ${numero(pts.faltam_pontos)} pontos</b>${pts.exemplo_plano ? ` (${esc(pts.exemplo_plano)})` : ''} para ganhar <b style="color:var(--verde)">${moeda(prox.premio)}</b> de ajuda este mês.`
      : `<b>Você chegou ao topo.</b> Ajuda de <b style="color:var(--verde)">${moeda(pts.degrau_atual && pts.degrau_atual.premio)}</b> este mês.`;
    return `<div class="cartao" style="gap:12px">
      <div class="linha"><div class="rot">Pontos de ${esc(nomeMes(pts.competencia))}</div><div class="num" style="font-size:22px">${numero(p)}</div></div>
      <div class="barra" role="img" aria-label="${numero(p)} de ${numero(max)} pontos"><i style="width:${larg}%"></i></div>
      <div class="marcas">${deg.map((d) => `<span class="${p >= Number(d.pontos) ? 'ok' : ''}">${numero(d.pontos)} · ${moeda(d.premio)}</span>`).join('')}</div>
      <div style="font-size:16px;line-height:1.4">${frase}</div>
      ${pts.indevida ? '<div class="erro">Este mês teve venda fora das regras: sem ajuda de custo no mês.</div>' : ''}
      <div class="sub">1 real do plano = 1 ponto. Conta só venda instalada.</div></div>`;
  }

  async function telaInicio() {
    render('<div class="carregando">Carregando…</div>', 'inicio');
    try { await Promise.all([carregarResumo(), carregarVendas(), carregarPags().catch(() => { PAGS = []; })]); } catch (e) { return erroCarga(e); }
    if (RES.status !== 'ativo') return telaStatus();
    if (RES.termo && RES.termo.precisa_aceitar) return telaTermo();
    const pts = RES.pontos;
    const pr = RES.proximo;
    const nivel = pts && pts.degrau_atual ? pts.degrau_atual.nome : 'Começando';
    const receber = pr
      ? `<div class="cartao heroi"><div class="rot">${esc(diaSemana(pr.recebe_em))}, ${ddmm(pr.recebe_em)} você recebe</div>
          <div class="grande">${moeda(pr.valor)}</div>
          <div style="font-size:14px;color:var(--suave)">${numero(pr.vendas)} ${Number(pr.vendas) === 1 ? 'venda instalada' : 'vendas instaladas'}${pr.tem_parte ? ' · inclui 1ª parte' : ''}${pr.instalacoes_de ? ` de ${ddmm(pr.instalacoes_de)} a ${ddmm(pr.instalacoes_ate)}` : ''}</div></div>`
      : Number(RES.a_confirmar && RES.a_confirmar.valor) > 0
        ? `<div class="cartao heroi"><div class="rot">Você vai receber</div><div class="grande">${moeda(RES.a_confirmar.valor)}</div><div class="sub">Data a confirmar. A gente avisa a sexta.</div></div>`
        : `<div class="cartao heroi"><div class="rot">${Number(RES.parte_instalacao) > 0 ? 'Você recebe em duas partes' : 'Você recebe a cada 15 dias'}</div><div style="font-size:16px">Quando a sua venda for instalada, o valor e a sexta do pagamento aparecem aqui.</div></div>`;
    const mesAtual = hojeSP().slice(0, 7);
    const inc = RES.incentivos === true;   // 0319: desligado (ou ainda sem a chave) = só comissão
    const garantia = inc && pts && pts.garantia_ate && String(pts.garantia_ate).slice(0, 7) >= mesAtual
      ? `<div class="faixa verde" style="font-size:14px"><div>Garantia ativa: ${moeda(pts.garantia_piso)} por mês até ${esc(nomeMes(pts.garantia_ate).toLowerCase())}, fazendo ${numero(pts.garantia_min_pontos)} pontos.</div></div>` : '';
    const largada = inc && RES.largada && RES.largada.paga_em && Number(RES.largada.saldo) > 0
      ? `<div class="faixa cinza" style="font-size:14px"><div>Largada: faltam ${moeda(RES.largada.saldo)} para abater (${moeda(RES.largada.por_venda)} por venda instalada).</div></div>` : '';
    const precisa = (VENDAS || []).filter((v) => v.precisa_de_voce);
    render(`<div class="topo"><div><div class="ola">Olá,</div><div class="nome">${esc(RES.primeiro_nome)}</div></div>${inc ? `<div class="selo">${esc(nivel)}</div>` : ''}</div>
      ${receber}
      <a class="bt" href="#enviar">${ICO.mais}Enviar venda</a>
      ${cartaoGanhos(true)}${inc ? termometro(pts) : ''}${garantia}${largada}
      ${precisa.length ? `<div class="lista"><div class="rot">Precisa de você</div>${precisa.map((v) => `<a class="aviso-link" href="#vendas"><span><b>${esc(v.primeiro_nome)}</b>${v.bairro ? ` · ${esc(v.bairro)}` : ''} — ${esc(v.detalhe || v.status_texto)}</span><span>Ver</span></a>`).join('')}</div>` : ''}`, 'inicio');
    desenharGanhos();
  }

  // ================================================================ gráfico de ganhos (graficos.js)
  // Os números vêm de parceiro_meus_pagamentos (PAGS) e parceiro_minhas_vendas (VENDAS): nada é calculado fora do que o banco já devolve.
  function cartaoGanhos(noInicio) {
    if (!window.PG || !(PAGS || []).length) return '';
    const meses = window.PG.ganhosPorMes(PAGS, hojeSP(), 6);
    const atual = meses.find((m) => m.atual) || { pago: 0, previsto: 0 };
    const recebido = (PAGS || []).filter((g) => g.status === 'pago' && Number(g.valor) > 0).reduce((s, g) => s + Number(g.valor), 0);
    const aReceber = (PAGS || []).filter((g) => g.status === 'previsto' && Number(g.valor) > 0).reduce((s, g) => s + Number(g.valor), 0);
    const instaladas = (VENDAS || []).filter((v) => ['instalada', 'paga'].includes(v.situacao)).length;
    const nums = noInicio
      ? `<div><b>${moeda(atual.pago + atual.previsto)}</b><span>este mês</span></div><div><b>${moeda(recebido)}</b><span>já recebido</span></div><div><b>${numero(instaladas)}</b><span>${instaladas === 1 ? 'instalada' : 'instaladas'}</span></div>`
      : `<div><b>${moeda(recebido)}</b><span>já recebido</span></div><div><b>${moeda(aReceber)}</b><span>a receber</span></div><div><b>${moeda(atual.pago + atual.previsto)}</b><span>este mês</span></div>`;
    return `<div class="cartao grafico">
      <div class="linha"><div class="rot">${noInicio ? 'Seus ganhos' : 'Recebido e a receber'} · 6 meses</div>${noInicio ? '<a href="#pagamentos">Ver tudo</a>' : ''}</div>
      <div class="resumo-num">${nums}</div>
      <div data-grafico></div>
      <div class="sub">Toque na barra para ver o valor do mês. Abatimento da largada não entra.</div></div>`;
  }
  function desenharGanhos() {
    const el = $tela.querySelector('[data-grafico]');
    if (el && window.PG) window.PG.barras(el, window.PG.ganhosPorMes(PAGS, hojeSP(), 6), { titulo: 'Ganhos por mês, últimos 6 meses' });
  }

  // ================================================================ Minhas vendas
  const COR = { nao_aprovada: 'vermelho', sem_viabilidade: 'vermelho', negado: 'vermelho', aprovado: 'verde', cancelada: 'cinza', precisa: 'amarelo', enviada: 'azul', ligando: 'azul', biometria: 'azul', agendando: 'azul', instalacao: 'azul', instalada: 'verde', paga: 'verde',
    agendada: 'azul', campo: 'azul', pendencia: 'vermelho', pagamento: 'amarelo', semdata: 'amarelo' };   // 0538: os status da tela Instalações
  // 0538: com OS na Nio, o selo e os totais usam o status da tela Instalações (v.os); sem OS, o do Pocket
  const sitDe = (v) => (v.os && v.os.pilula ? v.os.situacao : v.situacao);
  const ddmmaaaa = (d) => String(d || '').slice(0, 10).split('-').reverse().join('/');
  function linhasOS(v) {
    const o = v.os;
    if (!o) return '';
    const viva = !['instalada', 'cancelada'].includes(o.situacao);
    return `<div class="os-info">
            ${viva ? `<div><span>Agendamento</span> <b>${o.data ? esc([ddmmaaaa(o.data), o.janela].filter(Boolean).join(' · ')) : 'sem data'}</b></div>` : ''}
            <div><span>OS</span> <b>${esc(o.os)}</b></div>
            ${o.sa ? `<div><span>Código SA</span> <b>${esc(o.sa)}</b></div>` : viva ? '<div><span>Código SA</span> aguardando a Nio</div>' : ''}
            ${o.status_nio && o.situacao !== 'instalada' ? `<div><span>Status na Nio</span> <b>${esc(o.status_nio)}</b></div>` : ''}
            ${o.pendencia ? `<div class="os-pend"><span>Pendência</span> <b>${esc(o.pendencia)}</b></div>` : ''}
          </div>`;
  }
  async function copiarTexto(txt, bt, aviso, feito) {
    let ok = false;
    try { await navigator.clipboard.writeText(txt); ok = true; } catch (e) {
      const ta = document.createElement('textarea');
      ta.value = txt; ta.setAttribute('readonly', ''); ta.style.position = 'fixed'; ta.style.opacity = '0';
      document.body.appendChild(ta); ta.select();
      try { ok = document.execCommand('copy'); } catch (e2) { ok = false; }
      ta.remove();
    }
    if (!ok) { toast('Não deu para copiar neste celular.', 'bad'); return; }
    toast(aviso);
    const antes = bt.innerHTML;
    bt.innerHTML = `${ICO.ok}${feito}`;
    setTimeout(() => { if (bt.isConnected) bt.innerHTML = antes; }, 2000);
  }
  // 17/12 (Ricardo: "um botão de copiar no Pocket"): os mesmos campos do Copiar da tela Instalações, com o texto da Nio
  function textoVenda(v) {
    const o = v.os;
    return [
      `Data agendamento: ${o.data ? [ddmmaaaa(o.data), o.janela].filter(Boolean).join(' · ') : 'sem data'}`,
      `Cliente: ${v.cliente_nome || v.primeiro_nome || '—'}`,
      `OS: ${o.os}`,
      `SA: ${o.sa || 'aguardando a Nio'}`,
      `Status: ${o.status_nio || o.nome}`,
      `Pendência: ${o.pendencia || 'nenhuma'}`,
    ].join('\n');
  }
  async function telaVendas() {
    render('<div class="carregando">Carregando…</div>', 'vendas');
    try { if (!RES) await carregarResumo(); await carregarVendas(); } catch (e) { return erroCarga(e); }
    if (RES.status !== 'ativo') return telaStatus();
    const lista = VENDAS || [];
    const meses = [...new Set(lista.map((v) => String(v.mes).slice(0, 7)))].sort().reverse();
    const nPrec = lista.filter((v) => v.precisa_de_voce).length;
    if (!filtroVendas || (!['precisa', 'pendencia'].includes(filtroVendas) && !meses.includes(filtroVendas))) filtroVendas = nPrec ? 'precisa' : (meses[0] || null);
    const nPend = lista.filter((v) => sitDe(v) === 'pendencia').length;
    const vis = lista.filter((v) => (filtroVendas === 'precisa' ? v.precisa_de_voce : filtroVendas === 'pendencia' ? sitDe(v) === 'pendencia' : String(v.mes).slice(0, 7) === filtroVendas));
    const chips = [...meses.map((m) => `<button type="button" class="chip${filtroVendas === m ? ' ativo' : ''}" data-f="${m}">${esc(nomeMes(m + '-01'))} · ${lista.filter((v) => String(v.mes).slice(0, 7) === m).length}</button>`),
      `<button type="button" class="chip${filtroVendas === 'precisa' ? ' ativo' : ''}" data-f="precisa">Precisa de você · ${nPrec}</button>`,
      nPend || filtroVendas === 'pendencia' ? `<button type="button" class="chip${filtroVendas === 'pendencia' ? ' ativo' : ''}" data-f="pendencia">Pendência · ${nPend}</button>` : ''].join('');
    // 0512: totais do topo — do mês escolhido (ou de tudo, nos filtros "Precisa de você" e "Pendência"), contados sobre a mesma lista
    const mesFiltro = meses.includes(filtroVendas);
    const base = !mesFiltro ? lista : lista.filter((v) => String(v.mes).slice(0, 7) === filtroVendas);
    const conta = (sits) => base.filter((v) => sits.includes(sitDe(v))).length;
    // comissão em jogo de cada total: soma do valor das vendas do grupo (venda que não seguiu não tem valor)
    const soma = (sits) => base.filter((v) => (!sits || sits.includes(sitDe(v))) && v.valor != null).reduce((s, v) => s + Number(v.valor), 0);
    const reais = (n) => `R$ ${numero(n)}`;
    const totais = [[base.length, base.length === 1 ? 'realizada' : 'realizadas', reais(soma(null))], [conta(['instalada', 'paga']), 'instaladas', reais(soma(['instalada', 'paga']))], [conta(['instalacao', 'agendada', 'campo']), 'agendadas', reais(soma(['instalacao', 'agendada', 'campo']))],
      [conta(['cancelada', 'negado', 'sem_viabilidade', 'nao_aprovada']), 'canceladas', '']];
    const datas = (v) => [`Venda ${ddmm(v.venda_em || v.enviada_em)}`, v.instalada_em ? `Instalada ${ddmm(v.instalada_em)}` : v.agendada_para && !v.os ? `Instalação ${ddmm(v.agendada_para)}` : '']
      .filter(Boolean).join(' · ');
    render(`<h1>Minhas vendas</h1>
      ${lista.length ? `<div class="chips" role="group" aria-label="Filtro">${chips}</div>` : ''}
      ${lista.length ? `<div class="resumo-num quatro" aria-label="Totais${mesFiltro ? ' de ' + esc(nomeMes(filtroVendas + '-01')) : ''}">${totais.map(([n, r, c]) => `<div><b>${numero(n)}</b><span>${r}</span><em>${c || '—'}</em></div>`).join('')}</div>` : ''}
      <div class="lista">${vis.length ? vis.map((v) => `<div class="cartao pequeno venda${v.precisa_de_voce ? ' precisa' : ''}">
          <div class="linha"><b style="font-size:16px">${esc(v.cliente_nome || v.primeiro_nome)}</b>
            <span class="num" style="font-size:16px${v.valor == null ? ';color:var(--mudo)' : ''}">${v.valor == null ? '—' : moeda(v.valor)}</span></div>
          <div class="linha centro"><span class="plano-nome">${esc(v.plano || '')}</span><span class="pill ${COR[sitDe(v)] || 'cinza'}">${esc(v.os && v.os.pilula ? v.os.nome : v.status_texto)}</span></div>
          <div class="datas">${esc(datas(v))}</div>
          ${linhasOS(v)}
          ${v.detalhe ? `<div class="obs">${v.situacao === 'nao_aprovada' ? 'Motivo: ' : ''}${esc(v.detalhe)}</div>` : ''}
          ${v.os ? `<button type="button" class="bt sec peq" data-copiar-venda="${esc(v.venda_id)}">${ICO.copiar}Copiar os dados</button>` : ''}
          ${v.pode_reenviar ? `<button type="button" class="bt peq" data-reenviar="${esc(v.venda_id)}">Já falei com o cliente — pode ligar de novo</button>` : ''}
        </div>`).join('') : `<div class="vazio">${lista.length ? 'Nada neste filtro.' : 'Você ainda não enviou vendas.'}</div>`}</div>
      ${!lista.length ? `<a class="bt" href="#enviar">${ICO.mais}Enviar a primeira venda</a>` : ''}`, 'vendas');
    $tela.querySelectorAll('[data-f]').forEach((b) => b.addEventListener('click', () => { filtroVendas = b.dataset.f; telaVendas(); }));
    $tela.querySelectorAll('[data-copiar-venda]').forEach((b) => b.addEventListener('click', () => {
      const v = lista.find((x) => x.venda_id === b.dataset.copiarVenda);
      if (v) copiarTexto(textoVenda(v), b, 'Copiado. É só colar no WhatsApp.', 'Copiado');
    }));
    $tela.querySelectorAll('[data-reenviar]').forEach((b) => b.addEventListener('click', async () => {
      b.disabled = true;
      try { const r = await rpc('parceiro_reenviar_venda', { p_venda: b.dataset.reenviar, p_obs: null }); toast(r.mensagem || 'Pronto.'); telaVendas(); }
      catch (e) { toast(erroTxt(e), 'bad'); b.disabled = false; }
    }));
  }

  // ================================================================ Planos e cidades (0498)
  // Uma chamada (parceiro_tabela): cidades da área [uf, cidade, cluster] e planos vigentes com a comissão do parceiro.
  // A tabela de preço depende do cluster da cidade; a tela nunca mostra "cluster" nem "BTU" — só a cidade e os preços.
  let TAB = null;
  const pl = { cid: null, port: 'varejo', filtro: '' };
  const semAcento = (s) => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().trim();
  const reais = (v) => (v == null ? '' : moeda(v));
  async function telaPlanos() {
    render('<div class="carregando">Carregando…</div>', 'planos');
    try { if (!RES) await carregarResumo(); if (RES.status !== 'ativo') return telaStatus(); if (!TAB) TAB = await rpc('parceiro_tabela'); }
    catch (e) { return erroCarga(e); }
    const cidades = TAB.cidades || [];
    if (!pl.cid && TAB.cidade_parceiro) {
      const alvo = semAcento(String(TAB.cidade_parceiro).replace(/\s*[-/]\s*[A-Za-z]{2}$/, '').replace(/\s+[A-Z]{2}$/, ''));
      pl.cid = cidades.find((c) => semAcento(c[1]) === alvo) || null;
    }
    const ufs = [...new Set(cidades.map((c) => c[0]))];
    render(`<div id="pl-raiz" class="pl-raiz"><h1>Planos da Nio</h1>
      <label class="campo"><span>Cidade do cliente</span>
        <input type="search" id="pl-busca" placeholder="Digite a cidade" autocomplete="off" autocapitalize="words" enterkeyhint="search" value="${pl.cid ? esc(pl.cid[1]) : ''}"></label>
      <div class="lista" id="pl-sugest" hidden></div>
      <div id="pl-corpo" class="lista" style="gap:12px">${corpoPlanos()}</div>
      <div style="margin-top:8px"><h2 style="margin:0">Cidades atendidas</h2>
        <p class="sub">${numero(cidades.length)} cidades em ${ufs.length} estados. Toque numa cidade para ver os preços dela.</p></div>
      <label class="campo"><span class="sr">Procurar</span><input type="search" id="cid-filtro" placeholder="Procurar cidade ou estado (ex.: MG)" autocomplete="off" value="${esc(pl.filtro)}"></label>
      <div class="lista" id="cid-lista">${listaCidades()}</div></div>`, 'planos');
    const $busca = document.getElementById('pl-busca');
    const $sug = document.getElementById('pl-sugest');
    $busca.addEventListener('input', () => {
      const q = semAcento($busca.value);
      if (q.length < 2) { $sug.hidden = true; $sug.innerHTML = ''; return; }
      const achou = cidades.filter((c) => semAcento(c[1]).includes(q)).sort((a, b) => (semAcento(a[1]).startsWith(q) ? 0 : 1) - (semAcento(b[1]).startsWith(q) ? 0 : 1)).slice(0, 8);
      $sug.hidden = false;
      $sug.innerHTML = achou.length ? achou.map((c) => `<button type="button" class="opcao sug" data-cid="${cidades.indexOf(c)}"><span class="o-txt"><span class="o-nome">${esc(c[1])}</span><span class="o-det">${esc(c[0])}</span></span></button>`).join('')
        : '<div class="faixa amarelo"><div><b>Cidade fora da lista</b><span>A Nio não vende nesta cidade, ou o nome está diferente. Confira em Cidades atendidas, abaixo.</span></div></div>';
    });
    $busca.addEventListener('focus', () => $busca.select());
    const escolher = (i) => { pl.cid = cidades[i]; $sug.hidden = true; telaPlanos().then(() => window.scrollTo(0, 0)); };
    // o clique fica no invólucro desta tela (nasce de novo a cada desenho): nada acumula em $tela
    document.getElementById('pl-raiz').addEventListener('click', (ev) => {
      const c = ev.target.closest('[data-cid]');
      if (c) { escolher(Number(c.dataset.cid)); return; }
      const s = ev.target.closest('[data-port]');
      if (s) { pl.port = s.dataset.port; document.getElementById('pl-corpo').innerHTML = corpoPlanos(); return; }
      const cp = ev.target.closest('[data-copiar]');
      if (cp) {
        const plano = (TAB.planos || []).find((x) => String(x.id) === cp.dataset.copiar);
        if (plano) copiarTexto(textoCliente(plano), cp, 'Oferta copiada. Cole no WhatsApp do cliente.', 'Copiada');
      }
    });
    const $f = document.getElementById('cid-filtro');
    $f.addEventListener('input', () => { pl.filtro = $f.value; document.getElementById('cid-lista').innerHTML = listaCidades(); });

    function habTxt(p) {
      if (p.habilitacao == null) return '';
      return p.taxa_a_vista ? `Habilitação de ${reais(p.habilitacao)} à vista na 1ª fatura.`
        : `Habilitação de ${reais(p.habilitacao)} isenta ficando ${p.isencao_meses} meses (cancelou antes, paga o proporcional aos meses restantes).`;
    }
    // Oferta pronta para colar no WhatsApp do cliente (*negrito* do WhatsApp). Nunca leva "você ganha".
    function textoCliente(p) {
      const [uf, nome] = pl.cid;
      const cartao = p.preco_cartao != null && Number(p.preco_cartao) !== Number(p.preco);
      return [
        `*Nio Internet · ${p.nome}*${p.portfolio === 'empresas' ? ' (para empresas)' : ''}`,
        `🚀 ${p.velocidade} de velocidade na fibra`,
        cartao ? `💰 *${moeda(p.preco)}/mês* no boleto ou débito automático` : `💰 *${moeda(p.preco)}/mês* (mesmo preço no boleto, débito ou cartão)`,
        cartao ? `💳 *${moeda(p.preco_cartao)}/mês* no cartão de crédito` : null,
        p.wifi ? `📶 ${p.wifi}` : null,
        p.chip ? `📱 Chip de celular: ${p.chip}` : null,
        ...(p.inclusos || []).map((i) => `🎁 ${i}`),
        p.portfolio === 'empresas' ? '🏢 Para MEI e empresas (CNPJ)' : null,
        '',
        `Oferta para ${nome}/${uf}, sujeita à cobertura no seu endereço (confiro pelo CEP e número).`,
      ].filter((l) => l !== null).join('\n');
    }
    function corpoPlanos() {
      if (!pl.cid) return '<div class="vazio">Escolha a cidade do cliente para ver os planos e quanto você ganha em cada um.</div>';
      const [uf, nome, cluster] = pl.cid;
      const doCluster = (TAB.planos || []).filter((p) => p.cluster === cluster);
      const temEmp = doCluster.some((p) => p.portfolio === 'empresas');
      if (pl.port === 'empresas' && !temEmp) pl.port = 'varejo';
      const lista = doCluster.filter((p) => p.portfolio === pl.port);
      const hab = lista[0] ? habTxt(lista[0]) : '';
      return `<div class="linha centro"><b style="font-size:18px">${esc(nome)} · ${esc(uf)}</b></div>
        ${temEmp ? `<div class="seg" role="group" aria-label="Tipo de cliente">
          <button type="button" class="seg-bt${pl.port === 'varejo' ? ' ativo' : ''}" data-port="varejo" aria-pressed="${pl.port === 'varejo'}">Para casa</button>
          <button type="button" class="seg-bt${pl.port === 'empresas' ? ' ativo' : ''}" data-port="empresas" aria-pressed="${pl.port === 'empresas'}">Para empresa</button></div>` : ''}
        ${lista.length ? lista.map((p) => {
          const itens = [p.wifi, p.chip ? `Chip de celular: ${p.chip}` : null, ...(p.inclusos || [])].filter(Boolean);
          return `<div class="cartao plano">
            <div class="linha"><span class="pl-vel">${esc(p.velocidade || '')}</span>${p.comissao != null ? `<span class="pl-ganha">você ganha<b>${esc(moeda(p.comissao))}</b></span>` : ''}</div>
            <div class="pl-nome">${esc(p.nome)}</div>
            <div class="pl-preco"><b>${esc(moeda(p.preco))}</b><span>/mês</span></div>
            <div class="sub">${p.preco_cartao != null && Number(p.preco_cartao) !== Number(p.preco) ? `Boleto ou débito. No cartão: <b style="color:var(--texto)">${esc(moeda(p.preco_cartao))}</b>/mês` : 'Mesmo preço no boleto, débito ou cartão'}</div>
            ${itens.length ? `<ul class="pl-itens">${itens.map((i) => `<li>${esc(i)}</li>`).join('')}</ul>` : ''}
            <button type="button" class="bt sec peq pl-copiar" data-copiar="${esc(String(p.id))}">${ICO.copiar}Copiar para o cliente</button>
          </div>`;
        }).join('') : '<div class="vazio">Sem plano vigente para esta cidade agora.</div>'}
        ${hab ? `<p class="sub">${esc(hab)}${pl.port === 'empresas' ? ' Planos para MEI e empresas (CNPJ).' : ''}</p>` : ''}
        <div class="faixa amarelo">${ICO.alerta}<div><b>A cidade na lista não garante a rua</b><span>Quem confirma a cobertura é o CEP e o número, no Enviar venda.</span></div></div>
        <a class="bt" href="#enviar">${ICO.mais}Enviar uma venda</a>`;
    }
    function listaCidades() {
      const q = semAcento(pl.filtro);
      const porUf = {};
      cidades.forEach((c, i) => {
        if (q && !(semAcento(c[1]).includes(q) || semAcento(c[0]) === q)) return;
        (porUf[c[0]] = porUf[c[0]] || []).push(i);
      });
      const chaves = Object.keys(porUf);
      if (!chaves.length) return '<div class="vazio">Nenhuma cidade com esse nome.</div>';
      const abrir = !!q || chaves.length === 1;
      return chaves.map((uf) => `<details class="gaveta"${abrir ? ' open' : ''}><summary><span>${esc(uf)} <span class="sub">· ${porUf[uf].length} ${porUf[uf].length === 1 ? 'cidade' : 'cidades'}</span></span></summary>
        <div><div class="chips">${porUf[uf].map((i) => `<button type="button" class="chip${pl.cid === cidades[i] ? ' ativo' : ''}" data-cid="${i}">${esc(cidades[i][1])}</button>`).join('')}</div></div></details>`).join('');
    }
  }

  // ================================================================ Enviar venda
  function limparEnvio() {
    Object.assign(envio, { passo: 1, inicio: null, end: {}, cons: null, cli: {}, planos: null, plano: null, forma: 'boleto', obs: '', pref: '', enviando: false, ok: null, colada: null });
  }

  // 09/12: colar a ficha que veio corrida no WhatsApp (../assets/colar.js). Só preenche os 3 passos; o envio é o de sempre.
  // A lista fica fora do "envio" para sobreviver ao "Enviar outra venda" (várias fichas coladas de uma vez).
  const colagem = { fichas: [] };
  const TIPOS_CZ = [['PF', 'Pessoa'], ['MEI', 'MEI'], ['NMEI', 'Empresa']];
  function blocoColar() {
    const lista = colagem.fichas.map((f, i) => {
      const tipos = TIPOS_CZ.filter(([v]) => (v === 'PF' ? !!f.cpf : !!f.cnpj));
      const det = [f.cep, f.numero && `nº ${f.numero}`, f.plano_texto].filter(Boolean).join(' · ');
      return `<div class="cartao pequeno"${f.feita ? ' style="opacity:.5"' : ''}><div class="linha"><b>${esc(f.nome || '(sem nome)')}</b>${f.feita ? '<span class="sub">enviada</span>' : ''}</div>
        <div class="sub">${esc(det)}</div>
        ${f.avisos.length ? `<div class="nota" style="color:var(--vermelho)">Corrigir: ${f.avisos.map(esc).join(' · ')}</div>` : ''}
        ${f.feita ? '' : f.cnpj ? `<div class="sub">${f.cpf ? 'Veio CPF e CNPJ. ' : ''}Quem vai contratar?</div><div class="chips">${tipos.map(([v, t]) => `<button type="button" class="chip" data-cz="${i}" data-seg="${v}">${t}</button>`).join('')}</div>`
          : `<div class="chips"><button type="button" class="chip" data-cz="${i}" data-seg="PF">Usar esta ficha</button></div>`}</div>`;
    }).join('');
    return `<details class="gaveta"${colagem.fichas.length ? ' open' : ''} id="cz"><summary><span>Colar do WhatsApp <span class="sub">· a ficha que o cliente passou</span></span></summary>
      <div class="lista" style="gap:10px"><div class="campo"><label for="cz-txt">Cole a mensagem inteira (pode ter várias fichas)</label><textarea id="cz-txt" rows="5" placeholder="NOME : …&#10;CPF : …&#10;WHATSAPP : …&#10;CEP : …"></textarea></div>
        <button type="button" class="bt sec" id="cz-ler">Ler a mensagem</button>${lista}</div></details>`;
  }
  function ligarColar() {
    const box = document.getElementById('cz');
    if (!box) return;
    document.getElementById('cz-ler').addEventListener('click', () => {
      if (!window.NGColar) return toast('Atualize o app e tente de novo.', 'bad');
      const fichas = NGColar.ler(document.getElementById('cz-txt').value);
      if (!fichas.length) return toast('Não achei nome nem CPF na mensagem.', 'bad');
      colagem.fichas = fichas;
      if (fichas.length === 1 && !fichas[0].cnpj) return usarFicha(0, 'PF');
      telaEnviar();
    });
    box.addEventListener('click', (ev) => { const b = ev.target.closest('[data-cz]'); if (b) usarFicha(Number(b.dataset.cz), b.dataset.seg); });
  }
  function usarFicha(i, seg) {
    const f = colagem.fichas[i];
    if (!f) return;
    limparEnvio();
    Object.assign(envio, {
      inicio: Date.now(), colada: { i, ficha: f },
      end: { numero: f.numero || '', complemento: f.complemento || '', referencia: f.referencia || '' },
      cli: { segmento: seg, nome: f.nome || '', doc: (seg === 'PF' ? f.cpf : f.cnpj) || '', socio: (seg === 'PF' ? '' : f.cpf) || '', zap: f.whatsapp || '', email: f.email || '' },
      forma: f.forma || 'boleto', pref: f.horario || '', obs: NGColar.extras(f, seg).slice(0, 400),
    });
    telaEnviar();
    // o CEP entra pelo mesmo caminho da digitação (ViaCEP); a consulta da Nio continua no botão "Ver se tem Nio"
    const cep = document.getElementById('e-cep');
    if (cep && f.cep) { cep.value = f.cep; cep.dispatchEvent(new Event('input', { bubbles: true })); }
    const falta = [...f.avisos, !f.forma && 'confira a forma de pagamento'].filter(Boolean);
    toast(`Dados de ${String(f.nome || 'cliente').split(' ')[0]} preenchidos. Toque em "Ver se tem Nio".${falta.length ? ` Atenção: ${falta.join(', ')}.` : ''}`, falta.length ? 'bad' : 'ok');
  }
  const barraPassos = (n) => `<div class="passos" aria-hidden="true">${[1, 2, 3].map((i) => `<i class="${i <= n ? 'feito' : ''}"></i>`).join('')}</div>`;

  async function telaEnviar() {
    if (FORM) {
      if (envio.ok) return telaEnviada();
      if (!envio.inicio) envio.inicio = Date.now();
      return envio.passo === 1 ? passoEndereco() : envio.passo === 2 ? passoCliente() : passoPlano();
    }
    if (!RES) { try { await carregarResumo(); } catch (e) { return erroCarga(e); } }
    if (RES.status !== 'ativo') return telaStatus();
    if (RES.termo && RES.termo.precisa_aceitar) return telaTermo();
    if (envio.ok) return telaEnviada();
    if (!envio.inicio) envio.inicio = Date.now();
    if (envio.passo === 1) return passoEndereco();
    if (envio.passo === 2) return passoCliente();
    return passoPlano();
  }

  // Consulta avulsa (botão fixo "Ver se tem Nio", 05/12): o mesmo formulário do passo 1, com estado próprio
  const consulta = { end: {}, cons: null };
  async function telaConsulta() {
    if (!RES) { try { await carregarResumo(); } catch (e) { return erroCarga(e); } }
    if (RES.status !== 'ativo') return telaStatus();
    return passoEndereco(consulta, 'consulta');
  }
  function passoEndereco(st = envio, modo = 'enviar') {
    const avulsa = modo === 'consulta';
    const e = st.end;
    render(`${avulsa ? `${voltar('Ver se tem Nio', 'inicio')}<div class="sub" style="font-size:15px">Confira a cobertura da Nio no endereço do cliente antes de oferecer.</div>`
      : `${FORM ? '<h1>Enviar venda</h1>' : voltar('Enviar venda', 'inicio')}${barraPassos(1)}<div class="sub" style="font-size:15px">Passo 1 de 3 · Endereço do cliente</div>${blocoColar()}`}
      <form id="f-end" class="lista" novalidate style="gap:14px">
        <div class="campo"><label for="e-cep">CEP</label><input id="e-cep" inputmode="numeric" autocomplete="postal-code" maxlength="9" placeholder="00000-000" value="${esc(e.cep || '')}"></div>
        <div class="grade2">
          <div class="campo"><label for="e-num">Número</label><input id="e-num" inputmode="numeric" autocomplete="off" value="${esc(e.numero || '')}"></div>
          <div class="campo"><label for="e-comp">Complemento</label><input id="e-comp" autocomplete="off" placeholder="apto, casa" value="${esc(e.complemento || '')}"></div>
        </div>
        <div id="e-rua" class="sub">${e.cidade ? esc([e.logradouro, e.bairro, e.cidade].filter(Boolean).join(' · ')) : 'Digite o CEP: a rua e o bairro aparecem aqui.'}</div>
        <div class="campo" id="e-bairro-c" ${e.cidade ? '' : 'hidden'}><label for="e-bairro">Bairro</label><input id="e-bairro" autocomplete="off" value="${esc(e.bairro || '')}"></div>
        ${avulsa ? '' : `<div class="campo"><label for="e-ref">Ponto de referência <small>(se tiver)</small></label><input id="e-ref" autocomplete="off" maxlength="200" placeholder="ex.: perto da padaria" value="${esc(e.referencia || '')}"></div>`}
        <div id="e-res">${st.cons ? resEndereco(st.cons, e) : ''}</div>
      </form>
      <div class="acoes"><div class="nota">${avulsa ? 'Tem Nio? Você já pode enviar a venda deste endereço.' : 'Depois: dados do cliente e plano. A gente liga para ele, faz o pedido e a biometria.'}</div>
        <button type="button" class="bt sec" id="e-ver">Ver se tem Nio</button>
        <button type="button" class="bt" id="e-seguir" ${st.cons && st.cons.pode_seguir && !st.cons.limite_excedido ? '' : 'hidden'}>${avulsa ? `${ICO.mais}Enviar venda deste endereço` : 'Continuar'}</button></div>`, avulsa ? 'consulta' : null);
    const cep = document.getElementById('e-cep'), num = document.getElementById('e-num'), comp = document.getElementById('e-comp'), bairro = document.getElementById('e-bairro');
    if (!avulsa) ligarColar();
    const ref = document.getElementById('e-ref');
    if (ref) ref.addEventListener('input', () => { st.end.referencia = ref.value.trim(); });
    const invalida = () => { st.cons = null; document.getElementById('e-res').innerHTML = ''; document.getElementById('e-seguir').hidden = true; };
    cep.addEventListener('input', async () => {
      const s = dig(cep.value).slice(0, 8);
      cep.value = s.length > 5 ? `${s.slice(0, 5)}-${s.slice(5)}` : s;
      invalida();
      if (s.length !== 8) return;
      document.getElementById('e-rua').textContent = 'Buscando o CEP…';
      try {
        const j = await fetch(`https://viacep.com.br/ws/${s}/json/`).then((r) => r.json());
        if (j.erro) throw new Error('CEP não encontrado');
        Object.assign(st.end, { cep: s, logradouro: j.logradouro || '', bairro: j.bairro || '', cidade: j.localidade || '', uf: j.uf || 'MG' });
        document.getElementById('e-rua').textContent = [j.logradouro, j.bairro, `${j.localidade}/${j.uf}`].filter(Boolean).join(' · ');
        document.getElementById('e-bairro-c').hidden = false;
        bairro.value = j.bairro || '';
        if (!num.value) num.focus();
      } catch (err) {
        st.end.cidade = '';
        document.getElementById('e-rua').textContent = 'Não achamos este CEP. Confira os números.';
      }
    });
    [num, comp, bairro].forEach((el) => el.addEventListener('input', invalida));
    document.getElementById('e-ver').addEventListener('click', async (ev) => {
      const b = ev.currentTarget;
      st.end.numero = num.value.trim(); st.end.complemento = comp.value.trim(); st.end.bairro = bairro.value.trim();
      if (dig(cep.value).length !== 8 || !st.end.cidade) { toast('Digite um CEP válido.', 'bad'); cep.focus(); return; }
      if (!st.end.numero) { toast('Falta o número da casa.', 'bad'); num.focus(); return; }
      b.disabled = true; b.textContent = 'Conferindo…';
      try {
        st.cons = await consultarNio(st.end);
        document.getElementById('e-res').innerHTML = resEndereco(st.cons, st.end);
        document.getElementById('e-seguir').hidden = !st.cons.pode_seguir || !!st.cons.limite_excedido;
      } catch (e) { toast(erroTxt(e), 'bad'); }
      b.disabled = false; b.textContent = 'Ver se tem Nio';
    });
    document.getElementById('e-seguir').addEventListener('click', () => {
      if (!avulsa) { envio.passo = 2; envio.planos = null; telaEnviar(); return; }
      // da consulta avulsa para o Enviar venda: leva o endereço e a consulta, começa no passo 2 (cliente)
      limparEnvio();
      Object.assign(envio, { end: { ...st.end }, cons: st.cons, passo: 2, inicio: Date.now() });
      st.end = {}; st.cons = null;
      location.hash = '#enviar';
    });
    if (!e.cep) setTimeout(() => cep.focus(), 50);
  }
  // 0499: DFV ao vivo + mancha da Nio pela edge function parceiro-viabilidade; se ela falhar, a consulta do banco (fica "confirmar")
  async function consultarNio(e = envio.end) {
    if (FORM) return form('consultar', { cep: e.cep, numero: e.numero, complemento: e.complemento || null, cidade: e.cidade, uf: e.uf, bairro: e.bairro || null });
    try {
      const { data, error } = await sb.functions.invoke('parceiro-viabilidade', { body: {
        cep: e.cep, numero: e.numero, complemento: e.complemento || null, cidade: e.cidade, uf: e.uf, bairro: e.bairro || null } });
      if (!error && data && (typeof data.pode_seguir === 'boolean' || data.limite_excedido)) return data;
    } catch (err) { /* segue para a consulta de reserva */ }
    return rpc('parceiro_consultar_endereco', { p_cep: e.cep, p_numero: e.numero, p_complemento: e.complemento || null,
      p_cidade: e.cidade, p_uf: e.uf, p_bairro: e.bairro || null });
  }
  function resEndereco(c, e = envio.end) {
    const lugar = [e.logradouro, e.bairro, e.cidade].filter(Boolean).join(' · ');
    // 0500: quantas consultas do dia já foram (endereços diferentes; repetir o mesmo não gasta)
    const cota = c.cota && c.cota.limite ? `<div class="nota" style="margin-top:6px">Consultas hoje: ${esc(String(c.cota.usadas))} de ${esc(String(c.cota.limite))}. Use só para clientes de verdade.</div>` : '';
    if (c.limite_excedido) return faixa('vermelho', 'Limite de consultas do dia', c.mensagem);
    if (c.pode_seguir && c.cobertura === 'tem') return faixa('verde', 'Tem Nio neste endereço', `${lugar}. Ninguém está atendendo este endereço. Pode seguir.`) + cota;
    if (c.pode_seguir) return faixa('amarelo', 'Pode enviar: o backoffice confirma a cobertura', c.mensagem) + cota;
    return faixa('vermelho', 'Não dá para enviar', c.mensagem) + cota;
  }

  function passoCliente() {
    const c = envio.cli;
    const seg = c.segmento || 'PF';
    render(`${voltar('Enviar venda', 'enviar')}${barraPassos(2)}<div class="sub" style="font-size:15px">Passo 2 de 3 · Cliente</div>
      <form id="f-cli" class="lista" novalidate style="gap:14px">
        <div class="campo"><span>Quem vai contratar</span><div class="seg" role="radiogroup" aria-label="Tipo de cliente">
          <label><input type="radio" name="seg" value="PF" ${seg === 'PF' ? 'checked' : ''}>Pessoa</label>
          <label><input type="radio" name="seg" value="MEI" ${seg === 'MEI' ? 'checked' : ''}>MEI</label>
          <label><input type="radio" name="seg" value="NMEI" ${seg === 'NMEI' ? 'checked' : ''}>Empresa</label></div></div>
        <div class="campo"><label for="c-nome">Nome completo do cliente</label><input id="c-nome" autocomplete="off" value="${esc(c.nome || '')}"></div>
        <div class="campo"><label for="c-doc" id="c-doc-rot">${seg === 'PF' ? 'CPF do cliente' : 'CNPJ da empresa'}</label><input id="c-doc" inputmode="numeric" autocomplete="off" value="${esc(c.doc || '')}"></div>
        <div class="campo" id="c-socio-campo"${seg === 'PF' ? ' hidden' : ''}><label for="c-socio">CPF do sócio <small>(a Nio pede junto com o CNPJ)</small></label><input id="c-socio" inputmode="numeric" autocomplete="off" placeholder="000.000.000-00" value="${esc(c.socio || '')}"></div>
        <div class="campo"><label for="c-zap">WhatsApp do cliente <small>(a gente liga neste número)</small></label><input id="c-zap" type="tel" inputmode="tel" autocomplete="off" placeholder="(32) 90000-0000" value="${esc(c.zap || '')}"></div>
        <div class="campo"><label for="c-mail">E-mail do cliente <small>(se tiver)</small></label><input id="c-mail" type="email" inputmode="email" autocomplete="off" value="${esc(c.email || '')}"></div>
      </form>
      <div class="acoes"><div class="nota">${FORM ? 'Envie só com a autorização do cliente. ' : ''}O cliente precisa atender a nossa ligação para a venda seguir.</div>
        <button type="button" class="bt sec" id="c-volta">Voltar ao endereço</button><button type="button" class="bt" id="c-seguir">Continuar</button></div>`, null);
    const f = document.getElementById('f-cli');
    $tela.querySelector('.voltar a').addEventListener('click', (ev) => { ev.preventDefault(); guardarCli(); envio.passo = 1; telaEnviar(); });
    f.addEventListener('change', (ev) => { if (ev.target.name === 'seg') { document.getElementById('c-doc-rot').textContent = ev.target.value === 'PF' ? 'CPF do cliente' : 'CNPJ da empresa'; document.getElementById('c-socio-campo').hidden = ev.target.value === 'PF'; } });
    // 11/12 (0525): CPF do sócio com a máscara 000.000.000-00, como o CPF do cadastro do parceiro
    document.getElementById('c-socio').addEventListener('input', (ev) => { const s = dig(ev.target.value).slice(0, 11); ev.target.value = s.length > 9 ? `${s.slice(0, 3)}.${s.slice(3, 6)}.${s.slice(6, 9)}-${s.slice(9)}` : s.length > 6 ? `${s.slice(0, 3)}.${s.slice(3, 6)}.${s.slice(6)}` : s.length > 3 ? `${s.slice(0, 3)}.${s.slice(3)}` : s; });
    document.getElementById('c-volta').addEventListener('click', () => { guardarCli(); envio.passo = 1; telaEnviar(); });
    document.getElementById('c-seguir').addEventListener('click', () => {
      guardarCli();
      const d = dig(envio.cli.doc), z = dig(envio.cli.zap);
      if (!/\S+\s+\S+/.test(envio.cli.nome || '')) return toast('Escreva o nome completo do cliente.', 'bad');
      if (envio.cli.segmento === 'PF' ? d.length !== 11 : d.length !== 14) return toast(envio.cli.segmento === 'PF' ? 'O CPF tem 11 números.' : 'O CNPJ tem 14 números.', 'bad');
      if (z.length < 10) return toast('WhatsApp do cliente: DDD + número.', 'bad');
      if (envio.cli.segmento !== 'PF') {
        const s = dig(envio.cli.socio);
        if (s.length !== 11 || (window.NGColar && !NGColar.cpfValido(s))) return toast('Escreva o CPF do sócio da empresa (11 números). Confira os números.', 'bad');
      }
      envio.passo = 3; telaEnviar();
    });
    function guardarCli() {
      Object.assign(envio.cli, { segmento: (f.querySelector('input[name=seg]:checked') || {}).value || 'PF', nome: document.getElementById('c-nome').value.trim(),
        doc: document.getElementById('c-doc').value.trim(), socio: document.getElementById('c-socio').value.trim(), zap: document.getElementById('c-zap').value.trim(), email: document.getElementById('c-mail').value.trim() });
    }
  }

  async function passoPlano() {
    render(`${voltar('Enviar venda', 'enviar')}${barraPassos(3)}<div class="carregando">Buscando os planos da cidade…</div>`, null);
    if (!envio.planos) {
      try { envio.planos = await buscarPlanos(envio.end); }
      catch (e) { if (formFechado) return; toast(erroTxt(e), 'bad'); envio.passo = 2; return telaEnviar(); }
    }
    const seg = envio.cli.segmento || 'PF';
    const lista = (envio.planos || []).filter((p) => (p.segmentos || []).includes(seg));
    const preco = (p) => (envio.forma === 'cartao' && p.preco_cartao != null ? p.preco_cartao : p.preco);
    if (envio.colada && !envio.plano && window.NGColar) {
      const pl = NGColar.planoPorTexto(lista.filter((p) => (p.formas || []).includes(envio.forma)), envio.colada.ficha, { nome: (p) => p.nome_curto, preco });
      if (pl) envio.plano = pl.plano_id;
      if (pl && envio.colada.ficha.plano_preco && Math.abs(Number(preco(pl)) - envio.colada.ficha.plano_preco) >= 0.5) {
        toast(`Atenção: na mensagem o plano era ${moeda(envio.colada.ficha.plano_preco)}; na tabela ele custa ${moeda(preco(pl))}. Confirme com o cliente.`, 'bad');
      }
    }
    const FORMA = { boleto: 'Boleto', cartao: 'Cartão', dacc: 'Débito na conta' };
    const html = () => `${voltar('Enviar venda', 'enviar')}${barraPassos(3)}<div class="sub" style="font-size:15px">Passo 3 de 3 · Plano e pagamento</div>
      <div class="campo"><span>Como o cliente vai pagar</span><div class="seg" role="radiogroup" aria-label="Forma de pagamento">
        ${Object.entries(FORMA).map(([k, t]) => `<label><input type="radio" name="forma" value="${k}" ${envio.forma === k ? 'checked' : ''}>${t}</label>`).join('')}</div></div>
      <div class="lista" role="radiogroup" aria-label="Plano">${lista.length ? lista.map((p) => {
        const pode = (p.formas || []).includes(envio.forma);
        return `<label class="opcao"${pode ? '' : ' style="opacity:.45"'}><input type="radio" name="plano" value="${p.plano_id}" ${String(envio.plano) === String(p.plano_id) && pode ? 'checked' : ''} ${pode ? '' : 'disabled'}>
          <span class="o-txt"><span class="o-nome">${esc(p.nome_curto)}</span><span class="o-det">${moeda(preco(p))} por mês${pode ? '' : ` · não aceita ${FORMA[envio.forma].toLowerCase()}`}</span></span>
          ${FORM ? '' : `<span class="o-ganha">você ganha<b>${p.comissao == null ? '—' : moeda(p.comissao)}</b></span>`}</label>`;
      }).join('') : '<div class="vazio">Nenhum plano para este tipo de cliente nesta cidade.</div>'}</div>
      <div class="campo"><span>Melhor período para a instalação <small>(a gente não promete data)</small></span><div class="seg" role="radiogroup" aria-label="Período">
        <label><input type="radio" name="pref" value="" ${!envio.pref ? 'checked' : ''}>Tanto faz</label>
        <label><input type="radio" name="pref" value="manhã" ${envio.pref === 'manhã' ? 'checked' : ''}>Manhã</label>
        <label><input type="radio" name="pref" value="tarde" ${envio.pref === 'tarde' ? 'checked' : ''}>Tarde</label></div></div>
      <div class="campo"><label for="p-obs">Observação <small>(se precisar)</small></label><textarea id="p-obs" maxlength="400">${esc(envio.obs)}</textarea></div>
      <div id="p-ganha"></div>
      <div class="acoes"><button type="button" class="bt sec" id="p-volta">Voltar ao cliente</button><button type="button" class="bt" id="p-enviar">Enviar venda</button></div>`;
    const montar = () => {
      $tela.innerHTML = html();
      const sel = lista.find((p) => String(p.plano_id) === String(envio.plano) && (p.formas || []).includes(envio.forma));
      document.getElementById('p-ganha').innerHTML = sel && sel.comissao != null ? faixa('verde', `Você ganha ${moeda(sel.comissao)} nesta venda`, textoRecebe(sel.comissao)) : '';
      document.getElementById('p-enviar').disabled = !sel || envio.enviando;
      $tela.querySelectorAll('input[name=forma]').forEach((i) => i.addEventListener('change', () => { envio.forma = i.value; guardar(); montar(); }));
      $tela.querySelectorAll('input[name=plano]').forEach((i) => i.addEventListener('change', () => { envio.plano = i.value; guardar(); montar(); }));
      $tela.querySelectorAll('input[name=pref]').forEach((i) => i.addEventListener('change', () => { envio.pref = i.value; }));
      document.getElementById('p-obs').addEventListener('input', (ev) => { envio.obs = ev.target.value; });
      document.getElementById('p-volta').addEventListener('click', () => { guardar(); envio.passo = 2; telaEnviar(); });
      $tela.querySelector('.voltar a').addEventListener('click', (e) => { e.preventDefault(); guardar(); envio.passo = 2; telaEnviar(); });
      document.getElementById('p-enviar').addEventListener('click', enviar);
    };
    const guardar = () => { const o = document.getElementById('p-obs'); if (o) envio.obs = o.value; };
    async function enviar(ev) {
      const b = ev.currentTarget;
      guardar();
      b.disabled = true; b.textContent = 'Enviando…'; envio.enviando = true;
      try {
        envio.ok = await mandarVenda({
          cliente_nome: envio.cli.nome, cliente_doc: envio.cli.doc, cliente_whatsapp: envio.cli.zap, cliente_email: envio.cli.email || null,
          cliente_cpf_socio: envio.cli.segmento !== 'PF' ? dig(envio.cli.socio) || null : null,   // 0525
          segmento: envio.cli.segmento, cep: envio.end.cep, logradouro: envio.end.logradouro, numero: envio.end.numero, complemento: envio.end.complemento || null,
          bairro: envio.end.bairro, cidade: envio.end.cidade, uf: envio.end.uf, ponto_referencia: envio.end.referencia || null, plano_id: Number(envio.plano), forma_pagamento: envio.forma,
          instalacao_preferencia: envio.pref || null, observacao: envio.obs || null,
          tempo_s: envio.inicio ? Math.round((Date.now() - envio.inicio) / 1000) : null });
        VENDAS = null;
        if (envio.colada && colagem.fichas[envio.colada.i]) colagem.fichas[envio.colada.i].feita = true;
        telaEnviada();
      } catch (e) {
        envio.enviando = false;
        if (formFechado) return;
        const m = erroTxt(e);
        if (FORM && /muitas vendas hoje/.test(m)) toast('O limite de vendas de hoje acabou. Avise quem te mandou este link.', 'bad');
        else if (FORM && /Sem internet/.test(m)) toast('A conexão caiu. Envie de novo: se a venda já tiver entrado, o aviso diz que o cliente está em atendimento.', 'bad');
        else toast(/Sem internet/.test(m) ? 'A conexão caiu. Veja em Minhas vendas se ela entrou antes de enviar de novo.' : m, 'bad');
        b.disabled = false; b.textContent = 'Enviar venda';
      }
    }
    menu(null);
    montar();
  }

  // 0563: quando o dinheiro da venda cai, na regra vigente (RES não existe no link de formulário, que não mostra valor)
  function textoRecebe(comissao) {
    const parte = Math.min(Number((RES || {}).parte_instalacao) || 0, Number(comissao) || 0);
    if (!parte) return 'Quando a instalação for feita. Recebe no pagamento da quinzena, numa sexta.';
    const resto = Number(comissao) - parte;
    return `Instalou: ${moeda(parte)} na sexta seguinte.${resto > 0 ? ` Mais ${moeda(resto)} quando a Nio pagar.` : ''}`;
  }

  function telaEnviada() {
    const r = envio.ok || {};
    render(`<div style="padding-top:32px" class="lista">${faixa('verde', 'Enviada.', r.mensagem ? r.mensagem.replace(/^Enviada\.\s*/, '') : 'A gente liga para o cliente.')}
      ${r.comissao != null ? `<div class="cartao"><div class="rot">Esta venda vale</div><div class="grande">${moeda(r.comissao)}</div><div class="sub">${esc(textoRecebe(r.comissao))} Acompanhe em Minhas vendas.</div></div>` : ''}</div>
      <div class="acoes"><button type="button" class="bt" id="n-outra">${ICO.mais}Enviar outra venda</button>${FORM ? '' : '<a class="bt sec" href="#vendas">Ver minhas vendas</a>'}</div>`, 'inicio');
    document.getElementById('n-outra').addEventListener('click', () => { limparEnvio(); telaEnviar(); });
    if (!FORM) $tela.querySelector('a[href="#vendas"]').addEventListener('click', () => limparEnvio());
  }

  // ---------- modo formulário: o link dos vendedores do parceiro (0535)
  let formFechado = false;
  function telaFormFechado() {
    formFechado = true;
    render(`<div style="padding-top:32px">${faixa('amarelo', 'Este link não vale mais', 'Peça o link novo a quem te mandou este.')}</div>`, null);
  }
  async function iniciarForm() {
    render('<div class="carregando">Abrindo…</div>', null);
    try { await form('abrir'); } catch (e) {
      if (formFechado) return;
      render(`${faixa('amarelo', 'Não abriu', erroTxt(e))}<div class="acoes"><button type="button" class="bt" id="de-novo">Tentar de novo</button></div>`, null);
      document.getElementById('de-novo').addEventListener('click', iniciarForm);
      return;
    }
    telaEnviar();
  }

  // ---------- Eu › Link para vendedores (0535): o parceiro gera, copia e troca o link do formulário
  const urlForm = (l) => new URL(`venda.html?f=${l.chave}`, location.href).href;
  function blocoForm(l, trocando) {
    const ex = '<p class="sub">Um link só com o formulário de venda, para você mandar à sua equipe. Quem abre envia a venda e não vê mais nada: nem a sua comissão, nem as suas vendas. Tudo o que enviarem cai em Minhas vendas.</p>';
    if (!l) return `${ex}<button type="button" class="bt sec" data-form="gerar">Gerar o link</button>`;
    if (trocando) return `${faixa('amarelo', 'Trocar o link?', 'O link atual para de funcionar na hora. Você vai precisar mandar o novo para todos.')}
      <button type="button" class="bt" data-form="trocar-sim">Trocar agora</button><button type="button" class="bt sec" data-form="trocar-nao">Deixar como está</button>`;
    return `${ex}<div class="campo"><label for="form-url">Link para vendedores</label><input id="form-url" readonly value="${esc(urlForm(l))}"></div>
      <div class="sub">${numero(l.vendas)} ${Number(l.vendas) === 1 ? 'venda recebida' : 'vendas recebidas'} por este link.</div>
      <button type="button" class="bt" data-form="copiar">${ICO.copiar}Copiar o link</button>
      <button type="button" class="link-bt" data-form="trocar">Trocar o link (se caiu em mão errada)</button>`;
  }
  function ligarForm() {
    const box = document.getElementById('form-link');
    if (!box) return;
    let l = null;
    const mostrar = (trocando) => { box.innerHTML = blocoForm(l, trocando); };
    const ler = () => rpc('parceiro_form_link').then((r) => { l = r; mostrar(); }).catch((e) => { box.innerHTML = `<div class="sub">${esc(erroTxt(e))}</div>`; });
    ler();
    box.addEventListener('click', async (ev) => {
      const b = ev.target.closest('[data-form]');
      if (!b) return;
      const a = b.dataset.form;
      if (a === 'trocar' || a === 'trocar-nao') return mostrar(a === 'trocar');
      if (a === 'copiar') {
        try { await navigator.clipboard.writeText(urlForm(l)); toast('Link copiado. Cole no WhatsApp da sua equipe.'); }
        catch (e) { document.getElementById('form-url').select(); toast('Segure o dedo no link para copiar.', 'bad'); }
        return;
      }
      b.disabled = true;
      try { l = await (a === 'gerar' ? rpc('parceiro_form_link', { p_criar: true }) : rpc('parceiro_form_link_trocar')); mostrar(); if (a !== 'gerar') toast('Link trocado. O antigo já não funciona.'); }
      catch (e) { b.disabled = false; toast(erroTxt(e), 'bad'); }
    });
  }

  // ================================================================ Pagamentos
  async function telaPagamentos() {
    render('<div class="carregando">Carregando…</div>', 'pagamentos');
    try { await Promise.all([carregarResumo(), carregarPags()]); } catch (e) { return erroCarga(e); }
    if (RES.status !== 'ativo' && !(PAGS || []).length) return telaStatus();
    const hoje = hojeSP();
    const porDia = {};
    (PAGS || []).forEach((g) => { if (g.tipo === 'largada') return; const k = g.vence_em || 'confirmar'; (porDia[k] = porDia[k] || []).push(g); });
    const soma = (l) => l.reduce((s, g) => s + Number(g.valor || 0), 0);
    const cal = (RES.calendario || []).filter((c) => c.recebe_em >= hoje);
    // 0563: a 1ª parte cai numa sexta que pode não ser de fechamento de quinzena: entra como dia próprio
    Object.keys(porDia).filter((k) => k !== 'confirmar' && k >= hoje && !cal.some((c) => c.recebe_em === k) && porDia[k].some((g) => g.status === 'previsto'))
      .forEach((k) => cal.push({ recebe_em: k }));
    cal.sort((a, b) => (a.recebe_em < b.recebe_em ? -1 : 1));
    const prox = cal.map((c) => {
      const l = (porDia[c.recebe_em] || []).filter((g) => g.status === 'previsto');
      return `<div class="cartao pequeno"><div class="linha"><b>${esc(diaSemana(c.recebe_em))}, ${ddmm(c.recebe_em)}</b><span class="num" style="font-size:18px;color:${l.length ? 'var(--verde)' : 'var(--mudo)'}">${l.length ? moeda(soma(l)) : '—'}</span></div>
        <div class="sub">${c.de ? `Instaladas de ${ddmm(c.de)} a ${ddmm(c.ate)}${c.confirmado ? '' : ' · data prevista'}` : `1ª parte de ${numero(l.length)} ${l.length === 1 ? 'venda' : 'vendas'}`}</div></div>`;
    }).join('');
    const aConf = (porDia.confirmar || []).filter((g) => g.status === 'previsto');
    const pagos = Object.entries(porDia).filter(([k, l]) => k !== 'confirmar' && l.some((g) => g.status === 'pago')).sort((a, b) => (a[0] < b[0] ? 1 : -1));
    const ext = (PAGS || []).slice(0, 60).map((g) => `<div class="d-l"><span>${esc(g.tipo_texto)}${g.venda_primeiro_nome ? ` · ${esc(g.venda_primeiro_nome)}` : ''}<br><small>${g.status === 'pago' ? `pago ${ddmm(g.pago_em || g.vence_em)}` : g.vence_em ? `${esc(diaSemana(g.vence_em).toLowerCase())} ${ddmm(g.vence_em)}` : 'data a confirmar'}</small></span>
        <b class="${Number(g.valor) < 0 ? 'neg' : ''}">${moeda(g.valor)}${g.tem_comprovante && g.comprovante_path ? `<br><button type="button" class="link-bt" data-comp="${esc(g.comprovante_path)}">Comprovante</button>` : ''}</b></div>`).join('');
    if (!VENDAS) { try { await carregarVendas(); } catch (e) { VENDAS = []; } }
    render(`<h1>Pagamentos</h1><p class="sub">${Number(RES.parte_instalacao) > 0 ? `Cada venda instalada paga ${moeda(RES.parte_instalacao)} na sexta seguinte à confirmação. O restante sai na sexta depois que a Nio paga a quinzena.` : 'O pagamento é a cada 15 dias, sempre numa sexta: na sexta seguinte ao dia em que a Nio paga as instalações da quinzena.'}</p>
      ${cartaoGanhos(false)}
      <div class="lista"><div class="rot">Próximas sextas</div>${prox || '<div class="vazio">O calendário das próximas sextas ainda não saiu.</div>'}
        ${aConf.length ? `<div class="cartao pequeno"><div class="linha"><b>Data a confirmar</b><span class="num" style="font-size:18px">${moeda(soma(aConf))}</span></div><div class="sub">A gente avisa a sexta assim que a Nio divulgar o ciclo.</div></div>` : ''}</div>
      ${pagos.length ? `<div class="lista"><div class="rot">Já pagas</div>${pagos.map(([k, l]) => `<div class="cartao pequeno"><div class="linha"><b>${ddmm(k)}</b><span class="num" style="font-size:18px">${moeda(soma(l.filter((g) => g.status === 'pago')))}</span></div></div>`).join('')}</div>` : ''}
      <details class="gaveta extrato"${ext ? '' : ' hidden'}><summary>Extrato</summary><div>${ext}</div></details>`, 'pagamentos');
    desenharGanhos();
    $tela.querySelectorAll('[data-comp]').forEach((b) => b.addEventListener('click', async () => {
      b.disabled = true;
      const { data, error } = await sb.storage.from('comprovantes_parceiros').createSignedUrl(b.dataset.comp, 60);
      b.disabled = false;
      if (error || !data) return toast('Não deu para abrir o comprovante agora.', 'bad');
      window.open(data.signedUrl, '_blank', 'noopener');
    }));
  }

  // ================================================================ Eu
  async function telaEu() {
    render('<div class="carregando">Carregando…</div>', 'eu');
    try { await carregarResumo(); } catch (e) { return erroCarga(e); }
    let planos = [], material = [], prog = { incentivos: false };
    try {
      [planos, material, prog] = await Promise.all([
        RES.status === 'ativo' && RES.cidade ? rpc('parceiro_planos', { p_cidade: RES.cidade, p_uf: 'MG', p_bairro: null }) : Promise.resolve([]),
        rpc('parceiro_material'),
        carregarPrograma(),
      ]);
    } catch (e) { /* mostra o resto */ }
    const zap = linkZap(RES.contato_whatsapp, `Oi, sou ${RES.nome}, parceiro PAP.`);
    const zapPix = linkZap(RES.contato_whatsapp, `Oi, sou ${RES.nome}, parceiro PAP. Quero trocar a minha chave Pix.`);
    const t = RES.termo || {};
    const md = (s) => (window.NGMarkdown ? window.NGMarkdown.render(s || '').html : esc(s));
    render(`<h1>Eu</h1>
      <details class="gaveta" open><summary>Meus dados</summary><div>
        <div class="d-l"><span>Nome</span><b>${esc(RES.nome)}</b></div>
        <div class="d-l"><span>WhatsApp</span><b>${esc(fmtTel(RES.whatsapp))}</b></div>
        <div class="d-l"><span>Cidade</span><b>${esc(RES.cidade || '—')}</b></div>
        <div class="d-l"><span>Chave Pix</span><b>${esc(RES.pix_chave || '—')}${RES.pix_conferido ? '<br><small style="color:var(--verde)">conferida ✓</small>' : '<br><small style="color:var(--amarelo)">ainda vamos conferir</small>'}</b></div>
        ${zapPix ? `<a class="link-bt" href="${esc(zapPix)}" target="_blank" rel="noopener">Trocar a chave Pix (a gente confere o titular)</a>` : ''}
        <div class="d-l"><span>Termo aceito</span><b>${t.aceito ? `versão ${esc(t.aceito)} · ${ddmm(t.aceito_em)}` : '—'}</b></div>
      </div></details>
      ${RES.status === 'ativo' ? '<details class="gaveta" id="g-form"><summary>Link para vendedores</summary><div id="form-link"><div class="carregando">Carregando…</div></div></details>' : ''}
      <details class="gaveta"><summary>Como você ganha</summary><div>${comoGanha(prog, true).replace('<div class="cartao" style="gap:12px"><div class="rot">Como você ganha</div>', '<div class="ganha-gaveta">')}</div></details>
      ${planos.length ? `<details class="gaveta"><summary>Quanto você ganha por plano</summary><div>
        ${planos.map((p) => `<div class="d-l"><span>${esc(p.nome_curto)}<br><small>${moeda(p.preco)} por mês</small></span><b style="color:var(--verde)">${p.comissao == null ? '—' : moeda(p.comissao)}</b></div>`).join('')}
        <div class="sub">Tabela de ${esc(RES.cidade)}. Em outra cidade o valor pode mudar: o app mostra antes de enviar.</div></div></details>` : ''}
      <details class="gaveta"><summary>Regras que você tem que falar</summary><div class="md">
        <ul><li>Fale só os preços da tabela. Nada de desconto, brinde ou prazo diferente.</li>
        <li>Não prometa data de instalação. A gente agenda com o cliente.</li>
        <li>O link da biometria chega pela Nio, no WhatsApp e no e-mail do cliente. Ele precisa fazer.</li>
        <li>Quem já é cliente Nio, ou cancelou há pouco, não pode.</li>
        <li>O cliente precisa atender a nossa ligação. Sem isso a venda não segue.</li>
        <li>Venda fora das regras não paga e tira a ajuda de custo do mês.</li></ul></div></details>
      ${(material || []).map((m) => `<details class="gaveta"><summary>${esc(m.titulo || m.chave)}</summary><div class="md">${md(m.markdown)}</div></details>`).join('')}
      <div class="acoes">${zap ? `<a class="bt zap" href="${esc(zap)}" target="_blank" rel="noopener">${ICO.zap}Falar com a gente</a>` : ''}
        <button type="button" class="bt sec peq" id="sair">Sair deste celular</button></div>`, 'eu');
    ligarForm();
    document.getElementById('sair').addEventListener('click', async () => { chaveGuardada(null); await sb.auth.signOut(); RES = null; VENDAS = null; PAGS = null; location.hash = '#entrar'; rota(); });
  }

  function erroCarga(e) {
    const m = erroTxt(e);
    if (e && (e.code === '42501' || /Acesso só para parceiros/.test(m))) {
      sb.auth.signOut();
      RES = null;
      return telaEntrar({ titulo: 'Este acesso não é de parceiro', texto: 'Peça um novo link pelo nosso WhatsApp.' });
    }
    render(`${faixa('amarelo', 'Não carregou', m)}<div class="acoes"><button type="button" class="bt" id="de-novo">Tentar de novo</button></div>`, null);
    document.getElementById('de-novo').addEventListener('click', rota);
  }

  // ================================================================ rotas e login
  let sessao = null;
  async function rota() {
    const h = (location.hash || '').replace('#', '') || (sessao ? 'inicio' : 'entrar');
    if (h === 'seja') return telaSeja();
    if (!sessao) return telaEntrar();
    if (h === 'vendas') return telaVendas();
    if (h === 'planos') return telaPlanos();
    if (h === 'enviar') return telaEnviar();
    if (h === 'consulta') return telaConsulta();
    if (h === 'pagamentos') return telaPagamentos();
    if (h === 'eu') return telaEu();
    if (h === 'entrar') { location.hash = '#inicio'; return; }
    return telaInicio();
  }

  // link fixo (0497): a chave do parceiro, guardada no aparelho
  const LS_CHAVE = 'niogen-pocket-chave';
  function chaveGuardada(valor) {
    try {
      if (valor === undefined) return localStorage.getItem(LS_CHAVE);
      if (valor) localStorage.setItem(LS_CHAVE, valor); else localStorage.removeItem(LS_CHAVE);
    } catch (e) { /* navegador sem armazenamento: segue só com o link */ }
    return null;
  }
  // troca a chave do link fixo por uma sessão nova. Devolve null (entrou) ou a mensagem para a tela Entrar.
  async function entrarPelaChave(chave) {
    render('<div class="carregando">Entrando…</div>', null);
    const { data, error } = await sb.functions.invoke('parceiro-acesso', { body: { chave } });
    let codigo = data && data.codigo;
    if (error && error.context && typeof error.context.json === 'function') { try { codigo = (await error.context.json()).codigo || codigo; } catch (e) { /* sem corpo */ } }
    if (codigo === 'link_invalido') {
      chaveGuardada(null);
      return { titulo: 'Este link não vale mais', texto: 'Ele foi trocado ou desativado. Peça o seu link novo pelo nosso WhatsApp.' };
    }
    if (error || !data || !data.token_hash) return { titulo: 'Não deu para entrar agora', texto: 'Confira a internet e toque no link de novo.' };
    await sb.auth.signOut({ scope: 'local' }).catch(() => {});
    const r = await sb.auth.verifyOtp({ token_hash: data.token_hash, type: 'magiclink' });
    if (r.error || !r.data || !r.data.session) return { titulo: 'Não deu para entrar agora', texto: 'Toque no link de novo.' };
    sessao = r.data.session;
    chaveGuardada(chave);
    return null;
  }

  async function iniciar() {
    const qs = new URLSearchParams(location.search);
    const token = qs.get('acesso');
    const chaveUrl = (qs.get('c') || '').trim().toLowerCase() || null;
    if (!token) {
      const { data } = await sb.auth.getSession();
      sessao = data ? data.session : null;
      // sem sessão, ou link de outra chave (outro parceiro, link trocado): entra pela chave. O ?c= fica na barra de endereço,
      // para o atalho da tela inicial (iPhone) também levar a chave.
      const chave = chaveUrl || chaveGuardada();
      if (chave && (!sessao || (chaveUrl && chaveUrl !== chaveGuardada()))) {
        const msg = await entrarPelaChave(chave);
        if (msg) { sessao = null; await telaEntrar(msg); return ligarRotas(false); }
      }
      return ligarRotas(true);
    }
    if (token) {
      history.replaceState(null, '', location.pathname + '#inicio');
      render('<div class="carregando">Entrando…</div>', null);
      await sb.auth.signOut({ scope: 'local' }).catch(() => {});
      const { data, error } = await sb.auth.verifyOtp({ token_hash: token, type: 'magiclink' });
      if (error || !data || !data.session) {
        sessao = null;
        await telaEntrar({ titulo: 'Este link não vale mais', texto: 'Era um link antigo, de uso único. Peça o seu link fixo pelo nosso WhatsApp.' });
        return ligarRotas(false);
      }
      sessao = data.session;
    }
    return ligarRotas(true);
  }

  function ligarRotas(abrir) {
    sb.auth.onAuthStateChange((_ev, s) => { sessao = s; });
    window.addEventListener('hashchange', () => {
      const h = location.hash.replace('#', '');
      if (h !== 'enviar' && (envio.ok || envio.passo === 1)) { if (envio.ok) limparEnvio(); }
      rota();
    });
    if (abrir) rota();
  }

  if (FORM) { iniciarForm(); return; }   // sem login, sem rotas e sem instalar o app
  if ('serviceWorker' in navigator) {
    window.addEventListener('load', () => { navigator.serviceWorker.register('sw.js', { scope: './' }).catch(() => {}); });
  }
  iniciar();
})();
