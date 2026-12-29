/* NIOGEN | docs/assets/ficha.js | 05/11/2026 00h30 — Claude Code, rodada noturna de layout
 * Ficha da venda: UM componente para a gaveta larga (Vendas, Instalações, Painel, Mari) e para a página cheia (venda.html?id=).
 * URL: #venda=<id> abre a ficha; o voltar do navegador fecha; link com o hash abre direto.
 * Ordem: cabeçalho fixo (nome, local, etapa, origem, vendedor, "Mover para…", menu ⋯) · faixa "Próximo passo" com o botão que
 * resolve o passo (o formulário abre DENTRO da ficha) · linha do tempo das etapas · blocos recolhíveis com resumo de uma linha.
 * Gravação: os mesmos updates de antes (vendas / contatos_cliente) com os mesmos campos; as travas são do banco (triggers)
 * e a mensagem do RAISE volta como toast. Nada de regra de negócio aqui.
 * 06/11 (prompt 25): cartão da CONFERÊNCIA DE QUALIDADE (só origem parceiro_pap), origem "Parceiro PAP · nome" e "Gerar lançamentos".
 * 10/11 (Pocket do Parceiro, 0115): no mesmo cartão, "Marcar venda indevida…" / "Desmarcar" (só admin; RPC parceiro_marcar_indevida).
 * 06/11 (prompt 27): cartão VIABILIDADE com o portal PAP na frente (Consultar no portal · Registrar resultado; DFV vira "pista")
 * e cartão DADOS PARA O PORTAL PAP (campos na ordem das etapas do Novo Pedido, copiar por campo e Copiar tudo; em
 * eventos_venda só o fato "dados copiados"). Os dois aparecem em Qualificado e em Saída.
 * 08/11 (0064): cartão PENDÊNCIA ("Em espera": abrir · adiar · encerrar por RPC, só admin/backoffice; atalho para a Saída sugerida;
 * histórico) logo abaixo do próximo passo; eventos tipo "pendencia" no histórico.
 * 09/11 (0082, fluxo único do backoffice): os botões do próximo passo chamam backoffice_momento — Assumir · Registrar viabilidade ·
 * Gravar o crédito (0111: sem número) · Biometria Validada/Risco/Negado · Agendar — e atalhos "Devolver para a Mari" e "Cliente pediu para parar".
 * O banco grava a venda e enfileira etiqueta/nota/mensagem/resolver no Chatwoot (n8n backoffice_chatwoot); a ficha mostra em uma
 * linha o que o sistema fez. Validada abre o agendamento na sequência.
 * 09/11 (0089/0090, prompt Prompt_ajustes_operacao_ficha_conversa_091126_1535 · ponto 3): de cima para baixo — nome · cidade ·
 * plano · origem · barra CONVERSA (abre a conversa: no espaço da lista no Live; à esquerda da ficha nas outras telas) ·
 * barra da JORNADA (5 etapas) · PRÓXIMO PASSO (um bloco, o botão e "o NIOGEN faz sozinho") · atalhos (Pendência, Devolver
 * para a Mari, Cliente pediu para parar, Saída) · 4 quadros de STATUS (NIOGEN · Nio · Chatwoot · Contrato) · LEMBRETES
 * automáticos · os blocos de antes recolhidos embaixo. A etapa só anda pelo botão: "Mover para…" ficou só para admin no "⋯".
 * Ordem: pedido → biometria → OS (é ela que faz a venda contar) → agendar (0096, "são etapas diferentes"). Texto e "precisa de ação" da v_jornada.
 * Ficha de CONVERSA (etapa 1, conversa sem venda): #conversa=<id> — NGFicha.abrirConversa(id).
 * Depende de app.js (NG) e conversa.js (NGConversa). Uso: NGFicha.abrir(id) · NGFicha.abrirConversa(id) · NGFicha.aoMudar(fn) ·
 * NGFicha.aoConversa(fn) (a tela abre a conversa no lugar dela) · NGFicha.lado(el) (ficha ao lado, sem gaveta) · NGFicha.pagina(el, id).
 */
(function () {
  'use strict';
  const { esc, STATUS_MAP, ORIGENS, FORMAS, SEGMENTOS } = NG;
  const HASH = /^#venda=([0-9a-f-]{36})$/i;
  const HASH_C = /^#conversa=([0-9a-f-]{36})$/i;

  let modo = 'gaveta';     // 'gaveta' | 'pagina'
  let gav = null;          // <aside class="gaveta larga">
  let raiz = null;         // onde a ficha é desenhada
  let d = null;            // dados da venda aberta
  let idAtual = null;
  const AGENDA_RETORNOS = true;   // 24/11: ligado — migration 0379 aplicada
  let notaVista = null;   // 24/11: "<id>|<texto>" do post-it já visto nesta abertura da ficha
  let abertos = null;      // blocos abertos (null = o padrão: só o do próximo passo)
  let edicao = null;       // bloco em edição
  let formAtivo = null;    // formulário aberto na faixa do próximo passo
  let parceirosAtivos = null;   // 0495: lista para "Trocar parceiro" (carrega no 1º clique)
  let empurrou = false;    // a ficha criou a entrada no histórico (fechar = voltar)
  let consultarDfv = null; // consulta da base DFV do bloco Endereço em edição
  let usuariosCache = null;
  let convAberta = false;  // orelha da conversa da Mari aberta (painel à esquerda da ficha)
  let conv = null;         // { id, turnos, erro } — carregada na 1ª abertura
  let convFim = false;     // rolar a conversa até a última mensagem no próximo desenho
  let saidaOsMorre = null; // 0404: status da OS que morre sozinha na Nio (a Saída não pergunta do cancelamento)
  let saidaPreset = null;  // 0064: motivo de Saída sugerido pela pendência (pré-seleciona o formulário de Saída)
  let motivosCache = null; // 0064: config_motivos_pendencia (ativos)
  let feitoUltimo = null;  // 0082: { resumo, aviso } do último momento (a linha "✓ …" embaixo do próximo passo)
  let detalhes = false;    // 0089: os blocos de antes, recolhidos embaixo
  let pendPreset = null;   // 0092: motivo pré-escolhido no "Abrir pendência" (ex.: viabilidade_confirmar)
  let convEsperaFechado = false;   // 0103: o operador fechou o ⏸ Aguardar sugerido — não reabrir sozinho
  let planosCache = null;  // 0092: config_planos ativos (trocar plano / upsell)
  let linksCache = null;   // 0092: config_links (DFV, formulário de análise da Nio)
  let cicloCache;          // 11/11: config_regras.comissao_ciclo_regra (lida uma vez por página)
  let cvComp = null;       // 0090: NGConversa montado no painel da ficha
  let hostConversa = null; // 0090: a tela abre a conversa no lugar dela (Live)
  let ladoEl = null;       // 0090: ficha ao lado (Live · Lista), sem gaveta
  let leadCfgCache = null; // 13/11 (4a): config_lead (degraus, status e motivos de saída), lida uma vez por página
  let globalEl = null;     // 13/11 (4a): a ficha única em tela cheia fora da Live (um elemento só, por cima da tela)
  let liveOpts = null;     // opções da tela cheia da Live (posição na fila, navegar, concluir)
  let paginaVolta = null;  // venda.html: para onde o "Voltar" leva
  // A chave: a ficha única vale para todas as telas; a gaveta antiga volta por Configurações ou ?ficha=antiga (por navegador).
  try { const q = new URLSearchParams(location.search).get('ficha'); if (q === 'antiga' || q === 'nova') localStorage.setItem('niogen.ficha', q); } catch (e) { /* sem armazenamento */ }
  const fichaAntiga = () => { try { return localStorage.getItem('niogen.ficha') === 'antiga'; } catch (e) { return false; } };   // 13/11: a ficha única é o padrão; a gaveta antiga só com niogen.ficha = 'antiga'
  const leadCfg = () => (leadCfgCache ? Promise.resolve(leadCfgCache)
    : Promise.resolve(NG.sb.from('config_lead').select('tipo, codigo, nome, ordem, ajuda, volta').order('ordem')).then((r) => { if (!r.error) leadCfgCache = r.data || []; return leadCfgCache || []; }, () => []));
  const opcL = (q) => Promise.resolve(q).then((x) => (x.error ? null : (x.data || [])[0] || null), () => null);
  const ouvintes = [];
  const temFixo = () => ((d && d.adics) || []).some((a) => /^telefone fixo/i.test((a.config_adicionais || {}).nome || ''));   // 0549
  const ehBO = () => ['admin', 'backoffice'].includes((NG.usuario || {}).perfil);
  // 0449 (L-82, 30/11): depois da OS, nome e CPF do titular só mudam por "Trocar o titular" (venda_trocar_titular: titular anterior,
  // contato, evento, biometria do CPF antigo solta). O "Editar" gravava direto e deixava a conversa e a extensão no nome antigo.
  // 0525/0526: empresa leva o CPF do sócio. Só vale se a leitura trouxe a coluna: sem ela, a tela não diz "falta" nem grava por cima.
  // 0548 (L-1376): empresa também pelo plano da linha Empresas ou pelo CNPJ — a venda do L-1376 nasceu "pessoa" e a ficha escondia os campos.
  const docTam = (v) => NG.soDigitos((v && v.cliente_cpf_cnpj) || '').length;
  const ehEmpresa = (v) => !!v && 'cliente_cpf_socio' in v && (v.segmento === 'MEI' || v.segmento === 'NMEI' || docTam(v) === 14 || /empresas/i.test(v.plano_nome || ''));
  const faltaCnpj = (v) => ehEmpresa(v) && docTam(v) !== 14;
  const btCnpj = (v) => (ehBO() && v && v.status !== 'saida' && ehEmpresa(v) ? `<button type="button" class="btn btn-sm${faltaCnpj(v) ? ' btn-acc' : ''}" data-f="gravar-cnpj">${faltaCnpj(v) ? 'Gravar CNPJ' : 'Corrigir empresa'}</button>` : '');
  const titularTravado = (v) => !!(v && String(v.nio_os || v.nio_pedido || '').trim());
  const MSG_TITULAR = 'Depois da OS, nome e CPF do titular mudam só pelo botão "Trocar o titular" (bloco Cliente e contato).';

  // ---------- formatação local ----------
  const fmtTel = (t) => {
    let s = NG.soDigitos(t);
    if (!s) return '—';
    if ((s.length === 12 || s.length === 13) && s.startsWith('55')) s = s.slice(2);
    if (s.length === 11) return `(${s.slice(0, 2)}) ${s.slice(2, 7)}-${s.slice(7)}`;
    if (s.length === 10) return `(${s.slice(0, 2)}) ${s.slice(2, 6)}-${s.slice(6)}`;
    return s;
  };
  const fmtDoc = (x) => {
    const s = NG.soDigitos(x);
    if (s.length === 11) return `${s.slice(0, 3)}.${s.slice(3, 6)}.${s.slice(6, 9)}-${s.slice(9)}`;
    if (s.length === 14) return `${s.slice(0, 2)}.${s.slice(2, 5)}.${s.slice(5, 8)}/${s.slice(8, 12)}-${s.slice(12)}`;
    return s || '—';
  };
  const linha = (rot, val) => `<div class="d-l"><span>${esc(rot)}</span><b>${val}</b></div>`;
  const diaSemanaData = (x) => `${NG.fmtDiaSemana(x)} ${NG.fmtData(x)}`;

  // ---------- histórico de eventos (o mesmo texto da venda.html até 04/11) ----------
  const TITULOS = {
    '0_qualificado': 'Lead qualificado', '1_vendido': 'VENDA · OS aberta', '2_aguardando_instalacao': 'Aguardando instalação',
    '3_instalado': 'Instalada', '4_ativo_provisorio': 'Ativa', '5_comissao_firme': 'Ativa', saida: 'Saída',
  };
  const CANAIS = { whatsapp: 'WhatsApp', ligacao: 'Ligação', presencial: 'Presencial' };

  function eventoHtml(e, v) {
    const dt = e.detalhe || {};
    const quem = e.autor ? ` · ${esc(e.autor)}` : '';
    let titulo = '', texto = '', cor = '';
    if (e.tipo === 'criada') {
      titulo = `Entrou como ${STATUS_MAP[dt.status]?.curto || dt.status}`;
      texto = `${NG.fmtDataHora(e.criado_em)}${quem} · origem ${esc(v && dt.origem === v.origem ? NG.origemTxt(v) : ORIGENS[dt.origem] || dt.origem || '')}`;
    } else if (e.tipo === 'status') {
      titulo = TITULOS[dt.para] || dt.para;
      cor = dt.para === 'saida' ? 'bad' : '';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem} · de ${esc(STATUS_MAP[dt.de]?.curto || dt.de)}`;
      if (dt.para === '1_vendido' && v.nio_pedido) texto += ` · pedido #${esc(v.nio_pedido)}`;
      if (dt.para === '2_aguardando_instalacao' && v.vendido_em && v.agendamento_registrado_em) {
        const lim = Number(v.prazo_agendar_horas ?? 4);   // 0180: o limite e o início do relógio vêm da v_vendas
        const h = (new Date(v.agendamento_registrado_em) - new Date(v.agendar_desde || v.vendido_em)) / 3600000;
        titulo = `Instalação agendada em ${NG.fmtHoras(h)}`;
        texto += h <= lim ? ` · dentro do limite de ${lim} h` : ` · fora do limite de ${lim} h`;
        if (h > lim) cor = 'warn';
      }
      if (dt.motivo) texto += ` · ${esc(dt.motivo)}`;
    } else if (e.tipo === 'agendamento') {
      titulo = dt.reagendamento ? 'Reagendada' : 'Data da instalação';
      cor = dt.reagendamento ? 'warn' : '';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem} · para ${diaSemanaData(dt.para)} ${NG.janela(dt.para)}`;
    } else if (e.tipo === 'contato') {
      titulo = `Contato · ${CANAIS[dt.canal] || dt.canal} · ${dt.direcao === 'entrada' ? 'recebido' : 'enviado'}`;
      texto = `${NG.fmtDataHora(e.criado_em)} · por ${esc(dt.por || '')}${dt.resumo ? ' · ' + esc(dt.resumo) : ''}`;
    } else if (e.tipo === 'osab') {
      titulo = `OSAB · ${dt.situacao || 'sem situação'}`;
      cor = dt.para === 'saida' ? 'bad' : dt.pendencia_cod ? 'warn' : '';
      const p = [dt.dt_ref ? `DT_REF ${dt.dt_ref.split('-').reverse().join('/')}` : '', dt.para ? `${STATUS_MAP[dt.de]?.curto || dt.de} → ${STATUS_MAP[dt.para]?.curto || dt.para}` : '',
        dt.pendencia_cod || dt.pendencia_desc ? `pendência ${[dt.pendencia_cod, dt.pendencia_desc].filter(Boolean).join(' · ')}` : '',
        dt.venda_valida === false ? 'venda inválida' : ''].filter(Boolean);
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}${p.length ? ' · ' + esc(p.join(' · ')) : ''}`;
    } else if (e.tipo === 'dfv_consulta') {
      const ok = ['viavel', 'viavel_predio'].includes(dt.viabilidade);
      titulo = `DFV · ${NG.DFV_OPCOES[dt.viabilidade] || dt.viabilidade}`;
      cor = ok ? '' : dt.viabilidade === 'nao_consultado' ? 'warn' : 'bad';
      const extra = [dt.faixa_credito ? `crédito ${dt.faixa_credito} %` : '', dt.classificacao ? dt.classificacao.toLowerCase() : '',
        dt.hp_livre != null ? `HP livre ${dt.hp_livre}` : '', dt.hcs != null ? `HCs ${dt.hcs}` : ''].filter(Boolean);
      if (dt.origem === 'auto') extra.unshift(`automático · base de ${dt.particao ? NG.fmtDiaISO(dt.particao).slice(0, 5) : '—'}`);
      else if (dt.origem === 'manual') extra.unshift('manual');
      texto = `${NG.fmtDataHora(dt.consultado_em || e.criado_em)}${quem}${extra.length ? ' · ' + esc(extra.join(' · ')) : ''}`;
    } else if (e.tipo === 'dfv_endereco_ocupado') {
      titulo = 'DFV: endereço já tem Nio';
      cor = 'bad';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem} · confirmar com o cliente e no portal (só é saída "Já é cliente Nio" se ele confirmar)`;
    } else if (e.tipo === 'alerta_recompra') {
      titulo = 'Possível recompra · multa de R$ 500 por pedido';
      cor = 'warn';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem} · endereço já teve ${dt.anteriores || 1} venda${dt.anteriores > 1 ? 's' : ''} que saiu ou foi cancelada · confirmar com o Ricardo`;
    } else if (e.tipo === 'dfv_dispensa') {
      titulo = 'DFV dispensado (admin)';
      cor = 'warn';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem} · ${esc(dt.motivo || '')}`;
    } else if (e.tipo === 'biometria_link') {
      // 0027: link do portal colado na conversa do Chatwoot (fallback desde a 0032: com pedido registrado, só referência).
      titulo = dt.so_referencia ? 'Link da biometria guardado (Chatwoot)' : dt.reenvio ? 'Link da biometria reenviado (Chatwoot)' : 'Link da biometria colado (Chatwoot)';
      texto = `${NG.fmtDataHora(e.criado_em)} · gravado automaticamente da conversa · ${dt.so_referencia ? 'só referência (a contagem é do pedido)' : 'biometria pendente (sem pedido registrado)'}`;
    } else if (e.tipo === 'conferencia') {
      // Conferência de qualidade da venda de parceiro (0038). A observação é INTERNA: nunca vai para o parceiro.
      titulo = `Conferência · ${NG.CONFERENCIA_STATUS[dt.para] || dt.para}`;
      cor = ['reprovada', 'devolvida'].includes(dt.para) ? 'bad' : dt.para === 'pendente' ? 'warn' : '';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}${dt.motivo ? ' · ' + esc(NG.MOTIVOS_CONFERENCIA[dt.motivo] || dt.motivo) : ''}${dt.obs ? ' · obs. interna: ' + esc(dt.obs) : ''}`;
    } else if (e.tipo === 'parceiro_sem_comissao') {
      titulo = 'Instalada sem comissão configurada para o parceiro';
      cor = 'warn';
      texto = `${NG.fmtDataHora(e.criado_em)} · configure o valor do plano em Configurações › Programa Parceiro e use "Gerar lançamentos"`;
    } else if (e.tipo === 'parceiro_liberado') {
      // 0550: liberação do pagamento do parceiro pelo extrato da Nio
      titulo = dt.liberado === false ? 'Pagamento do parceiro: liberação desfeita' : 'Pagamento do parceiro liberado pelo extrato';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}${dt.valor != null ? ' · ' + esc(NG.fmtMoeda(dt.valor)) : ''}`;
    } else if (e.tipo === 'parceiro_antecipado') {
      // 0556: parceiro pago antes de a venda ser liberada pelo extrato, com o motivo do admin
      titulo = 'Parceiro pago antes do extrato';
      cor = 'warn';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}${dt.valor != null ? ' · ' + esc(NG.fmtMoeda(dt.valor)) : ''} · ${esc(dt.motivo || '')}`;
    } else if (e.tipo === 'portal_dados_copiados') {
      // Prompt 27: só o fato (quem, quando) — o conteúdo copiado nunca é gravado.
      titulo = 'Dados copiados para o portal PAP';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}`;
    } else if (e.tipo === 'pendencia') {
      // 0064: pendência com terceiro ("Em espera").
      const nome = dt.nome || (((d && d.motivos) || []).find((m) => m.codigo === dt.motivo) || {}).nome || dt.motivo || '';
      if (dt.acao === 'aberta') {
        titulo = `Em espera · ${nome}`;
        cor = 'warn';
        texto = `${NG.fmtDataHora(e.criado_em)}${quem} · destrava: ${esc(NG.QUEM_DESTRAVA[dt.quem] || dt.quem || '—')} · revisar ${esc(NG.diaCurto(dt.revisar_em))}${dt.descricao ? ' · ' + esc(dt.descricao) : ''}`;
      } else if (dt.acao === 'adiada') {
        titulo = `Revisão adiada (${dt.revisoes}×)`;
        cor = dt.revisoes >= 2 ? 'bad' : 'warn';
        texto = `${NG.fmtDataHora(e.criado_em)}${quem} · ${esc(NG.diaCurto(dt.de))} → ${esc(NG.diaCurto(dt.para))}${dt.nota ? ' · ' + esc(dt.nota) : ''}`;
      } else {
        titulo = `Pendência encerrada · ${NG.RESULTADO_PENDENCIA[dt.resultado] || dt.resultado}`;
        cor = dt.resultado === 'saida' ? 'bad' : '';
        texto = `${NG.fmtDataHora(e.criado_em)}${quem}${dt.automatica ? ' · automática (a venda foi para Saída)' : ''}${dt.dias != null ? ` · ${dt.dias} dia${dt.dias === 1 ? '' : 's'} em espera` : ''}${dt.nota ? ' · ' + esc(dt.nota) : ''}`;
      }
    } else if (e.tipo === 'backoffice') {
      // 0082: um botão do fluxo único — o que o sistema fez (etiqueta, nota, mensagem…) numa linha.
      const BIO_R = { validada: 'validada', risco: 'com risco', negado: 'crédito negado' };
      titulo = `NIOGEN · ${NG.MOMENTOS[dt.momento] || dt.momento}${dt.momento === 'biometria' && dt.resultado ? ` ${BIO_R[dt.resultado] || dt.resultado}` : ''}`;
      cor = dt.mensagem === 'bloqueada' || dt.aviso ? 'warn' : '';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}${dt.resumo ? ' · ' + esc(dt.resumo) : ''}${dt.aviso ? ' · ' + esc(dt.aviso) : ''}`;
    } else if (e.tipo === 'pedido_aberto_portal') {
      titulo = `Pedido aberto no portal${dt.pedido ? ` · nº ${dt.pedido}` : ''}`;
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}${dt.origem === 'extensao' ? ' · pela extensão' : ''}`;
    } else if (e.tipo === 'portal_status') {
      // 0105: leitura do Histórico de Pedidos do portal (extensão 0.4).
      titulo = `Portal: ${dt.de ? `${dt.de} → ` : ''}${dt.para || ''}`;
      cor = dt.para === 'NÃO VENDA' ? 'bad' : dt.para === 'SEM CONTATO COM O CLIENTE' ? 'warn' : '';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem} · pedido ${esc(dt.pedido || '')}`;
    } else if (e.tipo === 'portal_pedido_casado') {
      titulo = `Pedido do portal casado com esta venda · nº ${dt.pedido || ''}`;
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}${dt.pedido_na_venda && dt.pedido_na_venda !== dt.pedido ? ` · nº na venda: ${esc(dt.pedido_na_venda)}` : ''}`;
    } else if (e.tipo === 'biometria_ged360') {
      titulo = `Biometria (GED360): ${dt.para || ''}`;
      cor = /RISCO|EXPIRADO|REPROVADO/.test(dt.para || '') ? 'bad' : /APTO|APROVADO/.test(dt.para || '') ? '' : 'warn';
      texto = `${NG.fmtDataHora(e.criado_em)} · protocolo ${esc(dt.protocolo || '')}`;
    } else if (e.tipo === 'biometria_validada') {
      titulo = `Biometria validada · ${dt.origem === 'ged360' ? 'GED360' : dt.origem === 'portal' ? 'status do portal' : dt.origem || ''}`;
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}`;
    } else if (e.tipo === 'instalada_portal') {
      titulo = 'Instalada · portal (Gross)';
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}`;
    } else if (e.tipo === 'osab_venda_invalida') {
      titulo = 'Nio: venda inválida / risco de multa ou estorno';
      cor = 'bad';
      texto = `${NG.fmtDataHora(e.criado_em)} · ${esc([dt.pendencia_desc, dt.motivo].filter(Boolean).join(' · ') || 'fg_venda_valida = 0')}`;
    } else {
      titulo = e.tipo;
      texto = `${NG.fmtDataHora(e.criado_em)}${quem}`;
    }
    return `<div class="tl-item"><span class="tl-dot ${cor}"></span><div class="tl-txt"><strong>${esc(titulo)}</strong><span>${texto}</span></div></div>`;
  }

  function proximosMarcos(v) {
    const m = [];
    if (v.status === '1_vendido' && (v.agendar_ate || v.vendido_em)) m.push(`agendar até ${NG.fmtDataHora(v.agendar_ate || new Date(new Date(v.agendar_desde || v.vendido_em).getTime() + Number(v.prazo_agendar_horas ?? 4) * 3600000))}`);
    if (v.instalacao_agendada_para && !v.instalado_em) m.push(`instalação ${diaSemanaData(v.instalacao_agendada_para)} ${NG.janela(v.instalacao_agendada_para)}`);
    if (v.docs_prazo_em && !v.docs_entregues_em) m.push(`docs à Nio até ${NG.fmtData(v.docs_prazo_em)}`);
    if (NG.avisoDowngrade(v)) m.push(NG.avisoDowngrade(v));
    if (v.interesse_futuro_em) m.push(`interesse futuro volta ${NG.fmtDiaISO(v.interesse_futuro_em)}`);
    if (!m.length) return '';
    return `<div class="tl-item"><span class="tl-dot futuro"></span><div class="tl-txt"><strong class="apagado">Próximos marcos</strong><span>${esc(m.join(' · '))}</span></div></div>`;
  }

  // ---------- dados ----------
  // 11/11 (Live lenta): eram ~8 esperas em fila (cada uma ~0,3 s de rede); agora são 2 rodadas em paralelo — a 1ª com tudo
  // o que só depende do id da venda, a 2ª com o que depende da conversa/da própria venda. A linha da jornada vem da carga
  // compartilhada (NG.jornadaLinha). fresco = depois de uma ação: descarta o cache antes.
  async function carregar(id, fresco) {
    if (fresco) NG.limparCache();
    const perfil = (NG.usuario || {}).perfil;
    const bo = ['admin', 'backoffice'].includes(perfil);
    const pedP = bo ? pedidoNioAberto('venda_id', id) : null;   // 0527
    const opc = (q) => Promise.resolve(q).then((x) => (x.error ? null : x.data), () => null);
    // O que depende da conversa (cadência, nº de mensagens, bloqueio, última fala). Se a jornada em memória já diz qual é a
    // conversa da venda, isso sai junto com a 1ª rodada; a 2ª só confere (e refaz se a conversa for outra).
    const daConversa = (cid) => Promise.all([
      // Prompt 28: avisos automáticos da Mari para a venda (BIO1 · BIO3 · INSTALACAO · VESPERA) — só admin/backoffice.
      Promise.all([
        NG.sb.rpc('mari_cadencia_avaliar', { p_conversa: cid }).maybeSingle(),   // 13/11: só esta conversa (60 ms; a view avalia todas)
        NG.sb.from('mari_turnos').select('texto, tags, created_at').eq('conversa_id', cid).eq('papel', 'mari')
          .or('tags->>cadencia.not.is.null,tags->>backoffice.eq.retomada').order('created_at'),   // 18/11: + Retomada (0274)
        NG.tplCadencia(),
      ]),
      NG.sb.from('mari_turnos').select('id', { count: 'exact', head: true }).eq('conversa_id', cid).in('papel', ['lead', 'mari', 'humano']),
      NG.sb.from('chatwoot_acoes').select('id, payload, erro, criada_em').eq('conversa_id', cid).eq('status', 'bloqueada').order('criada_em', { ascending: false }).limit(1),
      ultimaFalaTime(cid),   // 0103: sugestão do motivo quando o cliente só confirmou
      // 22/11 (Ricardo): os dados coletados pela Mari também na ficha de venda (linha abaixo da Jornada) — 1 leitura, em paralelo
      NG.sb.from('v_mari_quadro_jornada').select('itens, itens_total, itens_validados').eq('id', cid).maybeSingle().then((x) => x, () => null),   // 26/11: a v_mari_quadro avalia a cadência de TODAS as conversas (2,9 s); esta é a mesma sem a cadência (7–22 ms)
    ]);
    // 21/11 (fase 2, passo 4b (b) — ficha em até 1,0 s; medido no ar: a jornada_live leva 1,3–1,7 s e segurava a ficha inteira
    // quando não estava em memória — página da venda, 1ª ficha da aba). A ficha usa a linha em memória ou a última vista na aba
    // (até 10 min) e não espera a jornada: ela chega depois e a ficha se redesenha. Sem nenhuma das duas, a linha vem em seguida.
    const joMem = NG.jornadaEspia({ venda: id });
    const joSnap = joMem ? null : (((NG.jornadaSnap() || {}).porVenda || {})[id] || null);
    const pJorDepois = joMem ? null : NG.jornadaLinha({ venda: id }).catch(() => null);
    const convPrev = bo ? ((joMem || joSnap || {}).conversa_id || null) : null;
    const pPrev = convPrev ? daConversa(convPrev).catch(() => null) : null;
    // 4b (b): o painel da conversa e as indicações/pós-instalação começavam só depois de a ficha desenhar (+0,3–0,5 s): saem já
    // (só ao abrir: com o painel já montado ou as indicações já lidas, a recarga depois de uma ação não lê de novo)
    const adiantarConv = (cid) => {
      if (!cid || !(modo === 'cheia' || modo === 'pagina' || convAberta) || !window.NGConversa || !NGConversa.adiantar) return;
      if ((cvCheia && cvCheia.id === cid) || (cvComp && cvComp.id === cid)) return;
      NGConversa.adiantar(cid);
    };
    const adiantarInd = (cid) => { if (bo && fc.ind === undefined && idAtual === id) indAdiantar(id, cid); };
    adiantarConv(convPrev);
    if (convPrev) adiantarInd(convPrev);
    // 18/11 (0283, regra 19: ≤ 25 chamadas): as 13 leituras que só dependem da venda vêm numa chamada (ficha_venda). Sem a RPC
    // (não aplicada ou erro), cada parte cai na leitura de antes. Mesmo formato de resposta ({ data, error }).
    const agP = NG.origemAgenciaDe({ venda: id });   // 0528: "Meta Ads · <agência>"
    const fv = Promise.resolve(NG.sb.rpc('ficha_venda', { p_venda: id })).then((x) => (x.error || !x.data ? null : x.data), () => null);
    const daVenda = (k, velho) => fv.then((d) => (d ? { data: d[k] === undefined ? null : d[k], error: d[k + '_erro'] ? { message: String(d[k + '_erro']) } : null } : velho()));
    const daVendaLinha = (k, velho) => fv.then((d) => (d ? (d[k] === undefined ? null : d[k]) : velho()));
    // 18/11 (0296): o post-it vem na ficha_venda (sem chamada nova); sem a RPC, fica sem post-it nesta abertura
    const notaP = daVendaLinha('nota', () => null);
    const fatP = daVendaLinha('faturas', () => null);   // 0407: faturas em aberto da Nio, na mesma ficha_venda
    const [rv, re, rl, ra, rc, rk, ru, rx27, rph, rmot, rav, jo, rpl, rlk, andRow, cicloRow, teto, fnome, lead, din, lcfg, metaRow, osTri] = await Promise.all([
      daVenda('v', () => NG.sb.from('v_vendas').select('*').eq('id', id).maybeSingle()),
      daVenda('eventos', () => NG.sb.from('eventos_venda').select('*').eq('venda_id', id).order('criado_em')),
      daVenda('lim', () => NG.sb.from('v_contatos_limite').select('*').eq('venda_id', id).maybeSingle()),
      daVenda('adics', () => NG.sb.from('venda_adicionais').select('qtd, comissao_prevista, config_adicionais(nome, preco)').eq('venda_id', id).order('id')),
      // Conversa da Mari que gerou a venda (a tabela só abre para admin/backoffice; para os outros vem vazia).
      ['admin', 'backoffice'].includes(perfil)
        ? daVenda('conv', () => NG.sb.from('mari_conversas').select('id, lead_numero, chatwoot_conversation_id, chatwoot_agente, chatwoot_time, chatwoot_status, chatwoot_etiquetas, humano_atribuido, nao_contatar, ultima_msg_lead_at, handoff_briefing, handoff_em, handoff_motivo, cobertura_decisao, nio_viab_resultado, nio_viab_velocidade, credito_resultado, credito_em, credito_endereco, credito_formas, credito_consultas, forma_pagamento, nio_pedido_aberto, antifraude_situacao, antifraude_em, antifraude_hist, funil_etapa, funil_destino, funil_detalhe, funil_alerta, status, origem, created_at, cadencia_passo, cadencia_retorno_em, agendamento_retorno, chatwoot_resolvida, time_atribuido, venda_id, bio_lembrete_em, instalacao_avisada_para, instalacao_avisada_em, retomada_desde, retomada_passo, retomada_passo_em, retomada_fim_em, retomada_fim, retomada_ligacao_em, janela_acao, janela_acao_em').eq('venda_id', id).order('created_at', { ascending: false }).limit(1))
        : Promise.resolve({ data: [] }),
      daVenda('contatos', () => NG.sb.from('contatos_cliente').select('id, canal, direcao, por, em, resumo, toque').eq('venda_id', id).order('em', { ascending: false }).limit(30)),
      usuariosCache ? Promise.resolve(usuariosCache) : NG.carregarUsuarios(),
      // 0048 (prompt 27): v_funil congela v.* — quem registrou a viabilidade do portal e a referência vêm da tabela. Na mesma
      // leitura, a obs. interna e quem/quando aprovou a conferência (só usadas em venda de parceiro, por admin/backoffice).
      daVenda('extra', () => NG.sb.from('vendas').select('lead_numero, nio_viab_por, ponto_referencia, nio_os, nio_os_em, contato_nome, contato_relacao, nio_interesse, nio_interesse_em, titular_trocado_em, docs_dispensados_em, biometria_dispensada_em, biometria_dispensa_motivo, cartao_pago_em, conferencia_obs, conferencia_em, conferencia_por, parceiro_indevida, parceiro_indevida_motivo, parceiro_indevida_em, credito_origem, cliente_cpf_socio').eq('id', id).maybeSingle()),
      // 0064: pendências da venda (aberta + histórico) e a lista de motivos (config). 0076: avisos de ficha única (só aviso).
      daVenda('pend', () => NG.sb.from('venda_pendencias').select('*').eq('venda_id', id).order('aberta_em', { ascending: false })),
      motivosCache ? Promise.resolve({ data: motivosCache }) : NG.sb.from('config_motivos_pendencia').select('*').eq('ativo', true).order('ordem'),
      daVenda('avisos', () => NG.sb.rpc('ficha_avisos', { p_venda: id })),
      joMem || joSnap,   // 0090: etapa, próximo passo, precisa de ação (4b b: sem esperar a jornada_live — pJorDepois)
      planosCache ? Promise.resolve({ data: planosCache }) : NG.sb.from('config_planos').select('id, codigo, nome, nome_curto, preco, preco_cartao, cluster, portfolio, variante, forma_pagamento_permitida').eq('ativo', true).order('preco'),
      linksCache ? Promise.resolve({ data: linksCache }) : NG.sb.from('config_links').select('chave, url').in('chave', ['dfv_sudeste', 'nio_form_analise_viabilidade']),
      // 0105: andamento na Nio — status do portal PAP (extensão 0.4) e biometria do GED360 (robô n8n). Só admin/backoffice.
      bo ? daVendaLinha('andamento', () => opc(NG.sb.from('v_venda_andamento').select('*').eq('venda_id', id).maybeSingle())) : null,
      bo ? (cicloCache !== undefined ? cicloCache : opc(NG.sb.from('config_regras').select('valor').eq('chave', 'comissao_ciclo_regra').maybeSingle())) : null,
      NG.tetoContato(),   // 0102: nulo = sem teto (Ricardo, 10/11)
      NG.funilNomes(),    // 0147: nomes de etapa e destino (cache da página)
      // 13/11 (4a): as trilhas do topo — a escada (v_leads) e o dinheiro (v_dinheiro: só existe depois de instalar). Mesma rodada.
      daVendaLinha('lead', () => opcL(NG.sb.from('v_leads').select('*').eq('venda_id', id).limit(1))),
      daVendaLinha('din', () => opcL(NG.sb.from('v_dinheiro').select('*').eq('venda_id', id).limit(1))),
      leadCfg(),
      // 0186: o selo Meta da venda (✓ enviado · ✗ erro · — não veio de anúncio) e o anúncio de origem.
      bo ? daVendaLinha('meta', () => opc(NG.sb.from('v_venda_meta').select('*').eq('venda_id', id).maybeSingle())) : null,
      // 0323 (Ricardo, 19/11, caso Queroly): a Situação do agendamento lida na Consulta OS, na ordem — a trilha do dia da visita.
      bo ? opc(NG.sb.from('os_leituras').select('lido_em, status_agendamento, agendamento_data, janela, pedido, numero_ba').eq('venda_id', id)
        .not('status_agendamento', 'is', null).order('lido_em', { ascending: false }).limit(30)) : null,
    ]);
    if (rv.error || !rv.data) return { erro: rv.error ? NG.msgErro(rv.error) : 'Venda não encontrada (ou sem permissão para vê-la).' };
    usuariosCache = ru;
    if (bo && cicloRow) cicloCache = cicloRow;
    if (!rpl.error) planosCache = rpl.data || [];
    if (!rlk.error) linksCache = rlk.data || [];
    if (!rmot.error) motivosCache = rmot.data || [];
    const v = rv.data;
    const ehParc = v.origem === 'parceiro_pap' && bo;
    if (rx27.data) {
      const { conferencia_obs, conferencia_em, conferencia_por, parceiro_indevida, parceiro_indevida_motivo, parceiro_indevida_em, ...viab } = rx27.data;
      Object.assign(v, viab, ehParc ? { conferencia_obs, conferencia_em, conferencia_por, parceiro_indevida, parceiro_indevida_motivo, parceiro_indevida_em } : {});
    }
    const convId = ((rc.data || [])[0] || {}).id || null;
    if (convId !== convPrev) adiantarConv(convId);   // 4b (b): a conversa só se soube agora
    adiantarInd(convId);   // (repetir a mesma venda e conversa não lê de novo)
    const planoLista = v.plano_id ? (planosCache || []).find((p) => p.id === v.plano_id) : null;
    // 2ª rodada: o que depende da conversa (se não saiu adiantado) e da venda (parceiro, faturas).
    const [rpCurto, rparc, rconv, fatRow, concRow] = await Promise.all([
      v.plano_id && !planoLista ? NG.sb.from('config_planos').select('nome_curto').eq('id', v.plano_id).maybeSingle() : null,   // plano inativo: fora da lista
      // Venda de parceiro (admin/backoffice): máximo de tentativas, comissão configurada e se o lançamento já saiu.
      ehParc ? Promise.all([
        NG.sb.from('config_parceiros').select('conferencia_max_tentativas').maybeSingle(),
        v.plano_id ? NG.sb.from('parceiro_comissao').select('parceiro_id, valor').eq('plano_id', v.plano_id) : Promise.resolve({ data: [] }),
        NG.sb.from('parceiro_pagamentos').select('id, tipo, status').eq('venda_id', id),
      ]) : null,
      !convId ? null : (convId === convPrev && pPrev ? pPrev.then((x) => x || daConversa(convId)) : daConversa(convId)),
      // 10/11: faturas do M-10 (v_adimplencia) e conciliação (v_conciliacao). As views ainda são rascunho: sem elas, a ficha
      // mostra "aguardando o extrato da Nio" (nunca dado de exemplo).
      v.instalado_em ? opc(NG.sb.from('v_adimplencia').select('faturas').eq('venda_id', id).maybeSingle()) : null,
      bo && v.comissao_paga != null ? opc(NG.sb.from('v_conciliacao').select('*').eq('venda_id', id).maybeSingle()) : null,
    ]);
    const [rcad, rnm, rbq, rut, rqd] = rconv || [null, { count: 0 }, { data: [] }, null, null];
    const nomeCurto = planoLista ? planoLista.nome_curto || null : ((rpCurto && rpCurto.data) || {}).nome_curto || null;
    const nomeDe = Object.fromEntries(ru.map((u) => [u.id, u.nome]));
    let parc = null;
    if (rparc) {
      const [rcfg, rcom, rpag] = rparc;
      const linhasCom = (rcom.data || []).filter((x) => x.parceiro_id === v.parceiro_id || x.parceiro_id === null);
      const doParc = linhasCom.find((x) => x.parceiro_id === v.parceiro_id);
      const padrao = linhasCom.find((x) => x.parceiro_id === null);
      const valor = doParc ? Number(doParc.valor) : padrao ? Number(padrao.valor) : null;
      parc = {
        max: (rcfg.data || {}).conferencia_max_tentativas || 3,
        comissaoValor: valor,
        temPagamentoComissao: (rpag.data || []).some((x) => x.tipo === 'comissao' || x.tipo === 'comissao_instalacao'),
      };
    }
    const abertura = [...(re.data || [])].reverse().find((e) => e.tipo === 'conferencia' && (e.detalhe || {}).para === 'pendente');
    const desde = abertura ? new Date(abertura.criado_em) : new Date(v.criado_em);
    const semResposta = (rk.data || []).filter((c) => c.toque === 'CONF_SEM_RESPOSTA' && new Date(c.em) >= desde).length;
    let cad = null;
    if (rcad) {
      const [rkc, rtc, tpl] = rcad;
      cad = { k: rkc.error ? null : rkc.data, enviados: NG.cadEnviados(rtc.data), lista: rtc.data || [], tpl: tpl || {} };
    }
    await agP;
    const pendHist = (rph.data || []).filter((p) => p.encerrada_em).map((p) => ({ ...p, autor: nomeDe[p.encerrada_por] || nomeDe[p.aberta_por] }));
    const pendAberta = (rph.data || []).find((p) => !p.encerrada_em) || null;
    const res = {
      jor: jo || null,
      q: rqd && !rqd.error && rqd.data ? rqd.data : {},
      lead, din, leadCfg: lcfg || [],
      andamento: andRow || null,
      osTrilha: osTri && Array.isArray(osTri.data) ? osTri.data : (Array.isArray(osTri) ? osTri : []),
      faturas: fatRow && Array.isArray(fatRow.faturas) ? fatRow.faturas : null,
      concil: concRow || null,
      cicloRegra: cicloRow && cicloRow.valor && typeof cicloRow.valor === 'object' ? cicloRow.valor : null,
      planos: planosCache || [],
      links: Object.fromEntries((linksCache || []).map((l) => [l.chave, l.url])),
      nMsgs: rnm && rnm.count != null ? rnm.count : null,
      bloqueada: ((rbq && rbq.data) || [])[0] || null,
      avisos: rav && !rav.error ? rav.data : null,
      pedNio: await pedP,
      pend: NG.pendencia(v), pendAberta, pendHist, motivos: motivosCache || [],
      cad,
      parc, semResposta,
      v,
      eventos: (re.data || []).map((e) => ({ ...e, autor: nomeDe[e.criado_por] })),
      lim: rl.data || { hoje: 0, mes: 0 },
      teto,
      ultTime: (rut && rut.txt) || null, ultTimeEm: (rut && rut.em) || null,
      adics: ra.data || [],
      conversaId: ((rc.data || [])[0] || {}).id || null,
      convInfo: (rc.data || [])[0] || null,   // 0082: dono no Chatwoot (Assumir só aparece sem dono)
      fnome,                                  // 0147: nomes do funil
      chatwoot: NG.linkChatwoot(((rc.data || [])[0] || {}).chatwoot_conversation_id),
      contatos: rk.data || [],
      usuarios: ru,
      meta: metaRow || null,   // 0186: selo Meta ✓/✗/— da venda (opc devolve o data direto)
      nota: await notaP,       // 0296: post-it do lead
      faturas: await fatP,     // 0407: faturas em aberto (aba FPD SPD TPD do Dashboard)
      leadNum: (((rc.data || [])[0] || {}).lead_numero) || (rx27.data || {}).lead_numero || null,   // 0296: L-n
      nomeCurto,
    };
    // 07/12 (varredura, Ricardo: "Publicar após testes"): a Live 1.0 saiu e o "Casar pedido" do portal ficou sem tela. Na ficha
    // da venda: pedido do portal sem venda cuja sugestão é esta venda → botão Casar (portal_pedido_casar, como na Live 1.0).
    if (ehBO()) {
      NG.sb.from('v_andamento_pendencias').select('tipo, chave, rotulo, nome, sugestoes').eq('tipo', 'casar_pedido').then((r) => {
        if (r.error || d !== res) return;
        const meus = (r.data || []).filter((p) => (p.sugestoes || []).some((x) => x.venda_id === v.id));
        if (!meus.length) return;
        res.casar = meus;
        if (!formAtivo && !edicao) render();
      }, () => {});
    }
    // 4b (b): a linha nova da jornada chega depois da ficha desenhada — troca e redesenha só se mudou
    if (pJorDepois) {
      pJorDepois.then((j) => {
        if (!j || d !== res || formAtivo || edicao) return;
        if (JSON.stringify(j) === JSON.stringify(res.jor)) return;
        res.jor = j;
        render();
      }, () => {});
    }
    return res;
  }

  // ---------- próximo passo: botão e formulário que resolvem ----------
  const BOTAO = {
    pedido: 'Registrar pedido + OS', portal: 'Registrar pedido + OS (venda)', credito: 'Gravar o crédito', bio_status: 'Atualizar biometria', contato: 'Registrar contato',
    dfv: 'Consultar cobertura', sem_cobertura: 'Encerrar sem cobertura', agendar: 'Agendar instalação',
    reagendar: 'Reagendar', docs: 'Registrar envio dos documentos', viab: 'Registrar resultado do portal',
    pendencia: 'Ver a pendência',
  };
  // Bloco ligado a cada passo (é o único que abre sozinho).
  const BLOCO_DO_PASSO = {
    pedido: 'pedido', portal: 'pedido', credito: 'pedido', bio_status: 'pedido', invalida: 'pedido', contato: 'contatos', dfv: 'endereco', sem_cobertura: 'endereco',
    agendar: 'instalacao', reagendar: 'instalacao', docs: 'instalacao',
  };
  function blocoPadrao(v, pr) {
    if (pr.resolver && BLOCO_DO_PASSO[pr.resolver]) return BLOCO_DO_PASSO[pr.resolver];
    if (v.status === 'saida') return 'historico';
    if (NG.etapaDe(v.status).id === 'ativo') return 'comissao';
    return null;
  }

  const hojeISO = () => NG.diaSP();
  const amanhaISO = () => NG.somaDias(NG.diaSP(), 1);
  // 0064: próximo dia útil (pula domingo) depois de base (ou de hoje) — sugestão da data de revisão da pendência.
  const proximoDiaUtil = (base) => {
    let x = NG.somaDias(base && base >= hojeISO() ? base : hojeISO(), 1);
    while (new Date(`${x}T12:00:00-03:00`).getUTCDay() === 0) x = NG.somaDias(x, 1);
    return x;
  };
  const periodoDe = (ts) => (ts && Number(new Intl.DateTimeFormat('pt-BR', { timeZone: NG.TZ, hour: '2-digit', hour12: false }).format(new Date(ts))) >= 12 ? '13:00' : '08:00');
  const campoData = (rot, nome, valor, extra = '') => `<label class="campo">${esc(rot)}<input type="date" name="${nome}" value="${esc(valor || '')}" ${extra}></label>`;
  // 0345 (caso L-217): atual = '' → "Escolher" (sem período pronto; a tarde que vinha marcada virou agenda errada)
  const campoPeriodo = (nome, atual) => `<label class="campo">Período<select name="${nome}">${atual === '' ? '<option value="" selected>Escolher</option>' : ''}
      <option value="08:00" ${atual === '08:00' ? 'selected' : ''}>Manhã · 8–12h</option>
      <option value="13:00" ${atual === '13:00' ? 'selected' : ''}>Tarde · 13–17h</option></select></label>`;
  const optBiometria = (atual) => NG.opcoes(NG.BIOMETRIA, atual);
  // Venda remota (05/11): pedido aberto no portal PAP (perfil BO) e biometria por LINK ao cliente.
  const botoesPortal = `<div class="f-form-acoes f-portal"><a class="btn btn-ghost" href="${NG.PORTAL_PAP_NOVO_PEDIDO}" target="_blank" rel="noopener">Abrir no portal PAP ↗</a>
      <button type="button" class="btn btn-ghost" data-f="copiar-endereco">Copiar endereço para o portal</button></div>`;
  const enderecoPortal = (v) => [`CEP ${v.cep || '?'}`, `nº ${v.numero || '?'}${v.complemento ? ` · ${v.complemento}` : ''}`,
    [v.logradouro, v.bairro, [v.cidade, v.uf].filter(Boolean).join('/')].filter(Boolean).join(', '),
    'referência: informado no atendimento'].join(' · ');
  const turnoDe = (fd, campo = 'periodo') => (fd.get(campo) === '13:00' ? 'tarde' : 'manha');
  const TURNO = { manha: 'manhã', tarde: 'tarde' };
  const acoesForm = (rotulo) => `<div class="f-form-acoes"><button type="button" class="btn btn-ghost" data-f="cancelar">Cancelar</button><button type="submit" class="btn btn-acc">${esc(rotulo)}</button></div>`;
  const TIT_SAIDA = 'SAÍDA · ENCERRAR COM MOTIVO';   // 13/11: o painel da ficha única diz que é a Saída (antes ficava o título do próximo passo)
  const formWrap = (id, titulo, texto, corpo, rotulo) => `<form class="f-formulario" data-form="${id}" novalidate>
      <h3>${esc(titulo)}</h3>${texto ? `<p>${texto}</p>` : ''}${corpo}${acoesForm(rotulo || 'Salvar')}</form>`;

  // 13/11 (4a): saída única. O porquê (sub-motivo) é texto livre no banco; a tela oferece a lista da decisão D4.
  const SAIDA_SUBS = { recusou: ['preço', 'concorrente', 'momento', 'desistiu', 'outro'], ja_cliente_nio: ['cliente ativo', 'suporte'],
    nio_nao_instalou: ['inviabilidade', 'pendência sem solução', 'outro'],
    credito_negado: ['sem aprovação', 'só cartão, sem cartão'] };   // 18/11 (caso Maria Fernanda): aprovado só no cartão e o cliente não tem cartão
  const SAIDA_SO_VENDA = ['reprovado_biometria', 'nio_nao_instalou', 'venda_indevida_fraude'];
  // Nomes antigos (NG.MOTIVOS_SAIDA, saída sugerida pela pendência) → motivo e porquê da lista única.
  const SAIDA_DE_ANTIGO = { 'Sem cobertura': ['fachada_nao_atendida'], 'Já é cliente Nio': ['ja_cliente_nio'], Concorrente: ['recusou', 'concorrente'], 'Preço': ['recusou', 'preço'],
    'Sem contato (cadência esgotada)': ['sem_resposta'], Desistiu: ['recusou', 'desistiu'], 'Reprovado na biometria': ['reprovado_biometria'], 'Crédito negado': ['credito_negado'], 'Só cartão, sem cartão': ['credito_negado', 'só cartão, sem cartão'],
    'Fora da área': ['cidade_nao_atendida'], 'Interesse futuro (com data)': ['recusou', 'momento'] };
  function ajustarSaida(form, inicial) {
    const sel = form.querySelector('[data-saida-motivo]');
    if (!sel) return;
    const op = sel.selectedOptions[0];
    const cod = sel.value;
    const aj = form.querySelector('[data-saida-ajuda]');
    aj.hidden = !cod;
    aj.textContent = cod ? `${op.dataset.ajuda}${op.dataset.volta ? ` Volta: ${op.dataset.volta}.` : ''}` : '';
    const subs = SAIDA_SUBS[cod] || [];
    const box = form.querySelector('[data-saida-sub]');
    const pre = inicial ? sel.dataset.preSub : '';
    box.hidden = !subs.length;
    box.querySelector('select').innerHTML = subs.length ? `<option value="">Escolher…</option>${subs.map((x) => `<option${x === pre ? ' selected' : ''}>${esc(x)}</option>`).join('')}` : '';
    const volta = form.querySelector('[name="volta"]');
    if (cod === 'fachada_nao_atendida' && !volta.value) { volta.value = NG.somaDias(NG.diaSP(), 90); volta.dataset.auto = '1'; }   // a rede cresce: rever em 90 dias
    else if (cod !== 'fachada_nao_atendida' && volta.dataset.auto) { volta.value = ''; delete volta.dataset.auto; }
  }
  // 18/11 (caso Maria Fernanda): aprovado só no cartão e o cliente não tem cartão → antes, o CPF de outra pessoa da casa; sem ninguém,
  // Saída "Crédito negado · só cartão, sem cartão" (o formulário já abre com o motivo e o porquê escolhidos).
  function semCartaoBt(res) {
    if (!ehBO() || !['aprovado_cartao', 'so_cartao'].includes(res || '')) return '';
    if ((d.lead && d.lead.destino === 'saida') || (d.v && d.v.status === 'saida')) return '';
    return '<div class="fc-op-bts"><button type="button" class="btn btn-sm" data-f="saida-form" data-pre="Só cartão, sem cartão">Cliente não tem cartão → Saída</button>'
      + '<span class="nota-campo">antes, ofereça o CPF de outra pessoa da casa (que tenha cartão ou seja aprovada no boleto) — 1 nova consulta; sem ninguém, registre a Saída</span></div>';
  }
  async function sairLead(motivo, sub, volta, obs, cancelou) {
    const { data, error } = await NG.sb.rpc('lead_sair', { p_conversa: d.soConversa ? d.conversaId : null, p_venda: d.soConversa ? null : d.v.id,
      p_motivo: motivo, p_sub: sub || null, p_volta: volta || null, p_obs: obs || null, p_cancelou_portal: cancelou });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
    NG.toast(data.resumo || 'Saída registrada', 'ok');
    feitoUltimo = { resumo: data.resumo || '✓ Saída registrada', aviso: data.pedido_aberto ? 'Falta cancelar o pedido na Nio: a linha "Cancelar na Nio" fica na Live até alguém confirmar.' : null };
    formAtivo = null; edicao = null; saidaPreset = null;
    await recarregar();
    avisarOuvintes(data);
    return true;
  }
  // 16/11 (0236, caso Lígia): lead conduzido pelo time (crédito pela ficha/extensão) não virava venda e a OS não tinha onde gravar.
  async function virarVenda(bt) {
    if (!d || !d.soConversa || !d.conversaId) return false;
    if (!window.confirm('Abrir a venda deste lead?\n\nUse quando o pedido foi (ou vai ser) aberto no portal. A venda nasce em Qualificado e aí você grava o nº do pedido / OS e a agenda — na ficha ou pela extensão.')) return false;
    if (bt) bt.disabled = true;
    const { data, error } = await NG.sb.rpc('lead_virar_venda', { p_conversa: d.conversaId });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); if (bt && bt.isConnected) bt.disabled = false; return false; }
    NG.toast(data && data.repetido ? 'Este lead já tinha venda: abrindo a ficha da venda' : 'Venda aberta · grave o nº do pedido / OS', 'ok');
    feitoUltimo = { resumo: '✓ venda aberta' };
    formAtivo = null;
    await recarregar();   // a conversa virou venda: recarregar abre a ficha da venda
    avisarOuvintes(data);
    return true;
  }
  async function reabrirLead(bt) {
    if (!window.confirm('Reabrir este lead?\n\nEle sai da Saída (Recusou e Não contatar também) e volta para o degrau onde parou. A conversa reabre no Chatwoot e a Mari volta a responder.')) return false;
    if (bt) bt.disabled = true;
    const { data, error } = await NG.sb.rpc('lead_reabrir', { p_conversa: d.soConversa ? d.conversaId : null, p_venda: d.soConversa ? null : d.v.id });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); if (bt && bt.isConnected) bt.disabled = false; return false; }
    NG.toast(data.resumo || 'Reaberto', 'ok');
    feitoUltimo = { resumo: data.resumo || '✓ reaberto' };
    formAtivo = null;
    await recarregar();
    avisarOuvintes(data);
    return true;
  }

  const formMotivoConf = () => `<label class="campo">Motivo (o parceiro vê este texto)<select name="motivo_conf"><option value="">Escolher o motivo…</option>${Object.entries(NG.MOTIVOS_CONFERENCIA).map(([k, t]) => `<option value="${k}">${esc(t)}</option>`).join('')}</select></label>
      <label class="campo">Observação interna <span class="nota-campo">(não aparece para o parceiro)</span><textarea name="obs_conf" maxlength="500"></textarea></label>`;
  // Formulários (faixa do próximo passo, "Mover para…" e "Editar" dos blocos). Cada um grava o que a tela antiga gravava.
  const FORMS = {
    // Qualificado → Vendido (era o modal "Registrar venda": pedido + biometria; a trava do banco confere DFV e o resto).
    pedido: (v) => FORMS.portal(v),   // 0087: "Registrar venda" = pedido + OS (o mesmo formulário do portal)
    // Venda remota: o nosso time abre o pedido no portal e roda o crédito. Prompt 19: o link da biometria é disparado pela
    // própria Nio (WhatsApp + e-mail) na hora do pedido — salvar o nº do pedido marca a biometria pendente e a contagem
    // 24/72 h e o D+1 partem dali (trigger vendas_antes_biometria, 0032). O backoffice só avisa o cliente na conversa.
    // 0111 (Ricardo, 10/11): o nº do pedido só existe na OS (OS = nº do pedido, o único ID da Nio). Aqui só o crédito.
    portal: (v) => formWrap('portal', 'Crédito no portal',
      'Portal PAP (perfil BO): viabilidade · cadastro e crédito · oferta. Grave aqui o resultado do crédito. Depois, no portal: forma de pagamento → agenda → OS (é a OS que faz a venda contar; a Nio manda o link da biometria em seguida). Nunca abra pedido com CPF de teste.',
      `${botoesPortal}<span class="nota-campo mono">${esc(enderecoPortal(v))}</span>
       <label class="campo">Análise de crédito<select name="credito" autofocus>${NG.opcoes(NG.CREDITO, v.credito_resultado)}</select></label>
       <label class="campo">Link da biometria (opcional — só referência; quem manda é a Nio)<input type="url" name="link" value="${esc(v.biometria_link || '')}" placeholder="https://…" autocomplete="off"></label>${v.status === '0_qualificado' ? checkRecompra() : ''}`, 'Salvar'),
    bio_status: (v) => formWrap('bio_status', 'Biometria e crédito', 'A biometria vem depois da OS: o GED360 (degrau Biometria › Consultar agora) e o portal mostram Pendente, com Risco ou Validada.',
      `${botoesPortal}<div class="grade2"><label class="campo">Biometria<select name="biometria">${optBiometria(v.biometria_status)}</select></label>
       <label class="campo">Análise de crédito<select name="credito">${NG.opcoes(NG.CREDITO, v.credito_resultado)}</select></label></div>`, 'Salvar'),
    // Contato. 0102 (Ricardo, 10/11): sem teto 2/dia · 15/mês — só vale se alguém configurar contato_teto_dia/_mes.
    contato: () => formWrap('contato', 'Registrar contato', `Contatos ${NG.contatosTxt(d.lim.hoje, d.lim.mes, d.teto)}.`,
      `<div class="grade2"><label class="campo">Canal<select name="canal"><option value="whatsapp">WhatsApp</option><option value="ligacao">Ligação</option><option value="presencial">Presencial</option></select></label>
       <label class="campo">Direção<select name="direcao"><option value="saida">Nós chamamos o cliente</option><option value="entrada">O cliente nos chamou</option></select></label></div>
       <label class="campo">Resumo<textarea name="resumo" maxlength="500"></textarea></label>
       <label class="check"><input type="checkbox" name="autorizado"> O cliente pediu ou autorizou este contato</label>`, 'Registrar contato'),
    // Instalação: agendar (Vendido → Aguardando) ou reagendar; limpa a pendência da Nio (os campos do antigo NG.registrarAgendamento).
    agendar: (v) => formWrap('agendar', v.instalacao_agendada_para ? 'Reagendar a instalação' : 'Agendar a instalação',
      v.instalacao_agendada_para ? 'Exceção: só quando a Nio ou o cliente mudar a data. O NIOGEN confirma a nova data ao cliente sozinho.'
        : 'A OS está gravada sem data. Grave o dia e o período que o portal agendou — o NIOGEN avisa o cliente sozinho.',
      `<div class="grade2">${campoData('Data da instalação', 'dia', v.instalacao_agendada_para ? NG.diaSP(v.instalacao_agendada_para) : amanhaISO(), 'required')}
       ${campoPeriodo('periodo', v.instalacao_agendada_para ? periodoDe(v.instalacao_agendada_para) : '08:00')}</div>`, v.instalacao_agendada_para ? 'Reagendar' : 'Agendar'),
    // 0111: etapa 2 → 3 pelo CRÉDITO (sem número). Aprovado = a Nio manda o link da biometria; negado = outro CPF + pendência.
    credito: (v) => formWrap('credito', 'Gravar o crédito',
      'Viabilidade ok. Abra o Novo Pedido no portal (a extensão preenche), rode a análise de crédito e grave aqui o resultado — <b>não precisa de número</b>. Aprovado: siga no portal (forma de pagamento → agenda → OS) e grave a OS e a data no passo seguinte. Negado: o NIOGEN pede outro CPF ao cliente e abre a pendência.',
      `${botoesPortal}<label class="campo">Análise de crédito<select name="credito" required autofocus>${NG.opcoes(NG.CREDITO, credPreset || (['aprovado', 'so_cartao', 'pendente', 'negado'].includes(v.credito_resultado) ? v.credito_resultado : ''), 'Escolher o resultado…')}</select>${credPreset ? '<span class="nota-campo">Resultado trazido do operador de crédito — confira e grave.</span>' : ''}</label>
       ${checkRecompra()}`, 'Gravar o crédito'),
    // 20/11 (etapa A, 0330 — Ricardo: corrigir só admin/BKO, com motivo): crédito já gravado (pelo robô ou à mão) → Corrigir.
    credito_corrigir: (v) => formWrap('credito_corrigir', 'Corrigir o crédito',
      `Gravado: <b>${esc(NG.CREDITO[v.credito_resultado] || v.credito_resultado || '—')}</b>${CRED_ORIGEM[v.credito_origem] ? ` (${esc(CRED_ORIGEM[v.credito_origem])})` : ''}. Vale a leitura mais nova do portal: corrija só se o portal mostra outro resultado. O cliente é avisado do resultado novo.`,
      `<label class="campo">Resultado certo<select name="credito" required autofocus>${NG.opcoes(NG.CREDITO, '', 'Escolher')}</select></label>
       <label class="campo">Motivo<select name="motivo" required><option value="">Escolher</option>${Object.entries(CRED_MOTIVOS).map(([k, t]) => `<option value="${k}">${esc(t)}</option>`).join('')}</select></label>
       <label class="campo">O que o portal mostrou (opcional)<input type="text" name="obs" autocomplete="off"></label>
       ${checkRecompra()}`, 'Corrigir'),
    // 0096 / 0111: etapa 3 → 4 (VENDA). O nº do pedido = a OS (o único ID da Nio); agendar é o passo seguinte.
    // 0247 (Ricardo, 16/11: "a biometria aprovada é uma etapa anterior à criação da OS"): um passo só — o nº da OS.
    // A agenda vem sozinha da Consulta OS (operador); o dia só se preenche se ela não chegar.
    os: (v) => formWrap('os', 'Gravar venda',
      'Biometria aprovada → no portal: forma de pagamento → agenda → OS. Grave aqui <b>só o nº da OS</b>. A venda conta (no cartão, quando o cliente cadastrar o cartão) e <b>a agenda chega sozinha</b> pela Consulta OS em instantes.',
      `${botoesPortal}<div class="grade2"><label class="campo">Nº da OS<input type="text" name="os" value="${esc(v.nio_os || v.nio_pedido || '')}" inputmode="numeric" autocomplete="off" autofocus required></label>
       <label class="campo">Forma de pagamento<select name="forma">${Object.entries(FORMAS).map(([k, tx]) => `<option value="${k}"${k === (v.forma_pagamento || '') ? ' selected' : ''}>${esc(tx)}</option>`).join('')}</select></label></div>
       <details class="f-agenda-mao" style="margin-top:8px"><summary>A agenda não chegou? Gravar o dia à mão (o cliente recebe a confirmação na hora; no cartão, só depois do cadastro)</summary><div class="grade2">${campoData('Dia da instalação', 'dia', '', `min="${hojeISO()}"`)}
       ${campoPeriodo('periodo', '')}</div></details>`, 'Gravar venda'),
    // 0089 (mantido): OS + dia + período num formulário só.
    // 0194 (Ricardo, 14/11): no portal a ordem é forma de pagamento + plano → agenda → nº da OS → a Nio manda o link da biometria.
    os_agendar: (v) => formWrap('os_agendar', 'Gravar OS e agenda = VENDA',
      'No portal: forma de pagamento → agenda → OS. Grave o nº da OS, o dia e o período que o portal agendou e a forma de pagamento escolhida. Com isso a venda conta (venda bruta; <b>no cartão, só quando o cliente cadastrar o cartão</b>), a Nio manda o link da biometria e <b>o NIOGEN avisa o cliente sozinho</b>. Também dá para gravar pela extensão, na etapa Abrir OS.',
      `${botoesPortal}<div class="grade2"><label class="campo">Nº da OS<input type="text" name="os" value="${esc(v.nio_os || '')}" inputmode="numeric" autocomplete="off" autofocus></label>
       <label class="campo">Forma de pagamento<select name="forma">${Object.entries(FORMAS).map(([k, tx]) => `<option value="${k}"${k === (v.forma_pagamento || '') ? ' selected' : ''}>${esc(tx)}</option>`).join('')}</select></label>
       ${campoData('Dia da instalação', 'dia', amanhaISO(), `min="${hojeISO()}" required`)}
       ${campoPeriodo('periodo', '08:00')}</div>
       <label class="check"><input type="checkbox" name="sem_aviso"> Já avisei o cliente da biometria (o NIOGEN não manda o aviso)</label>`, 'Gravar OS e agenda → vira Venda'),
    // 0277 (18/11, troca da forma de pagamento): a Nio não troca o pagamento numa OS aberta — cancela a OS no portal e reemite o pedido.
    // Mesma porta do "Gravar venda" (momento 'os' com um nº diferente = reemitir); só o admin (0275).
    reemitir: (v) => formWrap('reemitir', 'Reemitir pedido (OS nova)',
      `A OS <b>${esc(v.nio_os || '')}</b> foi cancelada no portal (troca da forma de pagamento, por exemplo) e o pedido foi emitido de novo? Grave aqui <b>o nº da OS nova</b> e a forma de pagamento. A biometria aprovada continua valendo; a agenda antiga sai e a nova chega pela Consulta OS (ou grave o dia depois). A OS antiga fica no histórico. Só o admin.`,
      `<div class="grade2"><label class="campo">Nº da OS nova<input type="text" name="os" value="" inputmode="numeric" autocomplete="off" autofocus required></label>
       <label class="campo">Forma de pagamento<select name="forma">${Object.entries(FORMAS).map(([k, tx]) => `<option value="${k}"${k === (v.forma_pagamento || '') ? ' selected' : ''}>${esc(tx)}</option>`).join('')}</select></label></div>
       <label class="campo">Motivo<input type="text" name="motivo" value="cliente trocou a forma de pagamento" autocomplete="off"></label>`, 'Gravar a OS nova'),
    docs: () => formWrap('docs', 'Documentos entregues à Nio', 'Contrato: termos assinados e documentação em até 15 dias após a habilitação.',
      campoData('Entregues em', 'dia', hojeISO(), 'required'), 'Registrar'),
    // 13/11 (4a): a saída única (lead_sair, 0157) — vale para venda e para conversa sem venda. Motivos da config_lead.
    saida: () => {
      const A = NG.ajuda;
      const semVenda = !!d.soConversa;
      const v = semVenda ? null : d.v;
      const pre = saidaPreset ? (SAIDA_DE_ANTIGO[saidaPreset] || [saidaPreset]) : [];
      const motivos = (d.leadCfg || []).filter((x) => x.tipo === 'saida' && !(semVenda && SAIDA_SO_VENDA.includes(x.codigo)) && !(!semVenda && x.codigo === 'nao_contatar'));
      const aberto = v && (String(v.nio_pedido || '').trim() || String(v.nio_os || '').trim());
      const amanha = NG.somaDias(NG.diaSP(), 1);
      return formWrap('saida', 'Saída: encerrar com motivo', `${saidaPreset ? `Motivo sugerido: <b>${esc(((d.leadCfg || []).find((x) => x.tipo === 'saida' && x.codigo === (SAIDA_DE_ANTIGO[saidaPreset] || [saidaPreset])[0]) || {}).nome || saidaPreset)}</b>. Confira e registre. ` : ''}O motivo vale para a tela Leads e para as contas do funil. ${NG.dicaTxt(A.saida_form)}`,
        `<label class="campo">Motivo<select name="motivo" data-saida-motivo data-pre-sub="${esc(pre[1] || '')}" required><option value="">Escolher…</option>${motivos.map((x) => `<option value="${esc(x.codigo)}" data-ajuda="${esc(x.ajuda || '')}" data-volta="${esc(x.volta || '')}"${x.codigo === pre[0] ? ' selected' : ''}>${esc(x.nome)}</option>`).join('')}</select></label>
         <span class="nota-campo" data-saida-ajuda hidden></span>
         <div class="campo" data-saida-sub hidden><span>Porquê ${NG.dicaTxt(A.saida_sub)}</span><select name="sub" aria-label="Porquê"></select></div>
         <div class="campo"><span>Volta em (opcional) ${NG.dicaTxt(A.saida_volta)}</span><input type="date" name="volta" min="${amanha}" aria-label="Volta em"></div>
         <label class="campo">Observação (opcional)<input type="text" name="obs" maxlength="200"></label>
         ${aberto && saidaOsMorre ? `<span class="nota-campo f-saida-portal-ok">${NG.AVISO_OS_MORRE(saidaOsMorre)}</span>` : ''}
         ${aberto && !saidaOsMorre ? `<div class="campo f-saida-portal"><span><b>Cancelou o pedido no portal?</b> ${NG.dicaTxt(A.saida_portal)}</span>
           <label class="check"><input type="radio" name="cancelou" value="sim"> Sim, já cancelei no portal PAP</label>
           <label class="check"><input type="radio" name="cancelou" value="nao"> Ainda não — deixar a linha "Cancelar na Nio" na Live</label></div>` : ''}
         ${!semVenda && d.conversaId ? '<span class="nota-campo">O cliente pediu para parar? Use o atalho "Cliente pediu para parar": ele põe a etiqueta nao-contatar e resolve a conversa.</span>' : ''}
         ${motivos.length ? '' : '<span class="nota-campo bad-txt">A lista de motivos não carregou. Feche e abra a ficha de novo.</span>'}`, 'Registrar saída');
    },
    sem_cobertura: (v) => formWrap('sem_cobertura', v.dfv_resultado === 'endereco_ocupado' ? 'Encerrar: já é cliente Nio' : 'Encerrar: sem cobertura',
      v.dfv_resultado === 'endereco_ocupado' ? 'Use só se o cliente confirmou que já tem Nio (vender seria estorno 100 %). A venda vai para Saída "Já é cliente Nio".'
        : 'Use só depois de conferir no portal (com variações de CEP, rua e número) que não há viabilidade. A venda vai para Saída "Sem cobertura" e volta para a fila em 90 dias.', '', 'Encerrar'),
    // Conferência de qualidade (venda de parceiro): motivo da lista fechada (0038) + observação INTERNA.
    conf_reprovar: () => formWrap('conf_reprovar', 'Reprovar a venda do parceiro',
      'A venda vai para Saída com este motivo e o parceiro vê só o motivo da lista. Suspeita de fraude: avise o Ricardo na hora.', formMotivoConf(), 'Reprovar e encerrar'),
    conf_devolver: () => formWrap('conf_devolver', 'Devolver ao parceiro',
      'A venda volta ao parceiro com o motivo da lista para ele corrigir e reenviar. Continua em Qualificado.', formMotivoConf(), 'Devolver ao parceiro'),
    // 0115: venda indevida (só admin) — não paga, cancela o que estava previsto e zera a ajuda de custo do mês do parceiro.
    // 0495 (Ricardo, 04/12): rua → parceiro e parceiro → parceiro; nunca parceiro → rua. Admin/backoffice, com motivo.
    trocar_parceiro: (v) => {
      const ehParc = v.origem === 'parceiro_pap';
      const vendida = ['1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio', '5_comissao_firme'].includes(v.status);
      const lista = (parceirosAtivos || []).filter((p) => !(ehParc && p.id === v.parceiro_id));
      const texto = (ehParc ? `Hoje a venda é de <b>${esc(v.parceiro_nome || 'outro parceiro')}</b>. A conferência de qualidade fica como está.`
        : vendida ? 'A venda já passou de Qualificado: a conferência de qualidade entra <b>aprovada</b>.'
          : 'A venda entra em conferência de qualidade, como na Nova venda.')
        + ' Depois de ser de parceiro, ela não volta a ser "rua". Instalada e confirmada pela Nio, os lançamentos do parceiro saem na hora.';
      const corpo = lista.length
        ? `<label class="campo">Parceiro (só ativos)<select name="parceiro" required><option value="">Escolher o parceiro…</option>${lista.map((p) => `<option value="${esc(p.id)}">${esc(p.nome)}${p.cidade ? ` · ${esc(p.cidade)}` : ''}</option>`).join('')}</select></label>
           <label class="campo">Motivo (obrigatório)<textarea name="motivo_par" maxlength="300" required placeholder="Ex.: lançada como rua, é do parceiro"></textarea></label>`
        : '<p class="vazio">Nenhum parceiro ativo para escolher: cadastre e aprove o parceiro em Parceiros PAP antes.</p>';
      return formWrap('trocar_parceiro', ehParc ? 'Trocar o parceiro da venda' : 'Passar a venda para um parceiro', texto, corpo, ehParc ? 'Trocar parceiro' : 'Passar para o parceiro');
    },
    conf_indevida: () => formWrap('conf_indevida', 'Marcar venda indevida',
      'Venda fora das regras do programa (fraude, cliente que já era Nio, dado falso…). O que esta venda ia pagar é cancelado e o parceiro fica sem a ajuda de custo do mês. O parceiro vê só "Venda fora das regras do programa". Dá para desmarcar.',
      '<label class="campo">Motivo interno (obrigatório)<textarea name="motivo_ind" maxlength="300" required></textarea></label>', 'Marcar indevida'),
    // Viabilidade do portal (prompt 27): os 4 estados; "Não consultado" apaga o registro. Abre dentro do cartão Viabilidade.
    viab: (v) => formWrap('viab', 'Registrar o resultado do portal', 'O que o portal PAP respondeu na consulta de viabilidade (etapa 2 do Novo Pedido). Só "Viável" libera a venda; "Sem viabilidade" ou "não encontrado" = tente variações de CEP, rua e número antes de encerrar.',
      `<div class="grade2"><label class="campo">Resultado no portal<select name="viab" autofocus>${NG.opcoes(NG.VIAB_PORTAL_REGISTRO, ['viavel', 'sem_viabilidade', 'nao_encontrado'].includes(v.nio_viab_resultado) ? v.nio_viab_resultado : '', 'Não consultado')}</select></label>
       <label class="campo">Velocidade máxima (opcional)<input type="text" name="vel" value="${esc(v.nio_viab_velocidade || '')}" placeholder="1GB"></label>
       <label class="campo">Interesse no portal (opcional)<input type="text" name="interesse" value="${esc(v.nio_viab_interesse_id || '')}" autocomplete="off"></label>
       <label class="campo">Como a Nio cadastrou o endereço (opcional)<input type="text" name="endp" value="${esc(v.nio_viab_endereco_portal || '')}"></label></div>`, 'Registrar resultado'),
    // Referência (o portal exige na etapa 2). Não entra em trava: o backoffice registra quando o cliente passar.
    ref: (v) => formWrap('ref', 'Ponto de referência', 'Peça ao cliente um ponto de referência perto da casa (o portal exige na etapa 2).',
      `<label class="campo">Referência<input type="text" name="ref" value="${esc(v.ponto_referencia || '')}" maxlength="200" autocomplete="off" autofocus></label>`, 'Salvar referência'),
    // Pendência com terceiro (0064): abrir · adiar · encerrar. Abrem DENTRO do cartão Pendência.
    pend_abrir: () => formWrap('pend_abrir', 'Abrir pendência (venda em espera)',
      'A venda fica na etapa, sai de "Precisam de ação" até a data de revisão e a cadência da Mari pausa. Na data, volta em vermelho para todos.',
      `<label class="campo">Motivo<select name="motivo_pend" required autofocus><option value="">Escolher…</option>${(d.motivos || []).map((m) => `<option value="${esc(m.codigo)}"${pendPreset === m.codigo ? ' selected' : ''}>${esc(m.nome)} · destrava: ${esc(NG.QUEM_DESTRAVA[m.quem_destrava] || m.quem_destrava)}${m.exige_descricao ? ' (descreva)' : ''}</option>`).join('')}</select></label>
       <label class="campo">Descrição <span class="nota-campo">(o que falta e com quem; obrigatória em "Outro motivo")</span><textarea name="descricao" maxlength="500">${esc(pendDescPreset || '')}</textarea></label>
       ${campoData('Revisar em', 'revisar', proximoDiaUtil(), `min="${hojeISO()}" required`)}`, 'Abrir pendência'),
    pend_adiar: () => formWrap('pend_adiar', 'Adiar a revisão',
      d.pend && d.pend.revisoes >= 1 ? 'Já foi adiada antes: com 2 adiamentos o selo mostra "⚠️ adiada 2×" e sobe para o Ricardo decidir.' : 'Use quando o terceiro pediu mais prazo. Fica registrado no histórico.',
      `${campoData('Nova data de revisão', 'revisar', proximoDiaUtil(d.pend ? d.pend.revisar_em : null), `min="${hojeISO()}" required autofocus`)}
       <label class="campo">Nota <span class="nota-campo">(por que adiou)</span><input type="text" name="nota" maxlength="300" autocomplete="off"></label>`, 'Adiar'),
    pend_encerrar: () => formWrap('pend_encerrar', 'Encerrar a pendência',
      '<b>Destravou</b> = o terceiro resolveu e a venda segue · <b>Virou Saída</b> = confirmou o problema (depois você registra a Saída) · <b>Cancelada</b> = aberta por engano.',
      `<label class="campo">Como terminou<select name="resultado" required autofocus><option value="">Escolher…</option>${Object.entries(NG.RESULTADO_PENDENCIA).map(([k, t]) => `<option value="${k}">${esc(t)}</option>`).join('')}</select></label>
       <label class="campo">Nota <span class="nota-campo">(o que o terceiro respondeu)</span><input type="text" name="nota" maxlength="300" autocomplete="off"></label>`, 'Encerrar'),
    // Mover para Aguardando pelo seletor (era o modal de NG.moverStatus: só a data).
    mover_aguardando: (v) => formWrap('mover_aguardando', 'Mover para Aguardando instalação', 'Informe a data combinada com o cliente.',
      `<div class="grade2">${campoData('Data da instalação', 'dia', v.instalacao_agendada_para ? NG.diaSP(v.instalacao_agendada_para) : amanhaISO(), 'required')}
       ${campoPeriodo('periodo', '08:00')}</div>`, 'Mover'),
  };

  // ---------- gravação ----------
  async function gravar(campos, msgOk) {
    const { error } = await NG.sb.from('vendas').update(campos).eq('id', d.v.id);
    if (error) {
      NG.toast(NG.msgErro(error), 'bad');
      // A trava da conferência é do banco; a ficha só explica, em faixa amarela dentro do cartão da conferência.
      if (d.v.origem === 'parceiro_pap' && /confer[eê]ncia/i.test(NG.msgErro(error))) { d.avisoBanco = NG.msgErro(error); render(); }
      return false;
    }
    if (d) { d.avisoBanco = null; d.avisoTent = null; }
    saidaPreset = null;
    NG.toast(msgOk, 'ok');
    formAtivo = null;
    edicao = null;
    if (campos.status) abertos = null;   // mudou a etapa: abre o bloco do novo próximo passo
    await recarregar();
    avisarOuvintes(null);
    return true;
  }
  const quandoDe = (fd) => `${fd.get('dia')}T${fd.get('periodo')}:00-03:00`;
  // 0082: o botão do momento — o banco grava a venda e enfileira o Chatwoot; a ficha guarda a linha do que foi feito.
  function avisarOuvintes(r) {
    if (modo === 'cheia' && d && fc.passo && !formAtivo) { fc.passo = false; render(); }   // 12/11: a ação terminou → o painel de ações fecha
    ouvintes.forEach((f) => { try { f(d && d.v, r || null); } catch (e) { /* tela que ouve */ } }); }
  async function rodarMomento(qual, dados) {
    const r = await NG.momento(d.v.id, qual, dados);
    if (!r) return null;
    feitoUltimo = { resumo: r.resumo, aviso: r.aviso || null };
    formAtivo = null;
    edicao = null;
    abertos = null;
    saidaPreset = null;
    await recarregar();
    avisarOuvintes(r);
    return r;
  }
  async function rodarMomentoConversa(qual) {
    if (qual === 'parar' && !window.confirm('O cliente pediu para parar?\n\nA conversa ganha a etiqueta nao-contatar, uma nota, é resolvida e ninguém mais chama esse cliente.')) return null;
    const r = await NG.momento(null, qual, { conversa_id: d.conversaId });
    if (!r) return null;
    feitoUltimo = { resumo: r.resumo, aviso: r.aviso || null };
    await recarregar();
    avisarOuvintes(r);
    return r;
  }
  // 0100 (Ricardo, 10/11: "não consigo jogar o cliente para Saída … botão para silenciar … somos revenda, não suporte da Nio"):
  // conversa SEM venda → Saída (perdida / fora de área / já cliente) ou Silenciar (cliente Nio · suporte) · Reativar desfaz.
  const SAIDA_CONV = {
    suporte_nio: 'Silenciar este cliente?\n\nCliente Nio com suporte/reclamação — não é venda. A Mari não responde mais, a conversa sai do Live e NÃO volta quando ele escrever (continua em Conversas › Todas, com o selo 📵). No Chatwoot: etiqueta suporte-nio, time backoffice, nota e adiada.\n\nDesfaz pelo botão "Reativar".',
    perdida: 'Mandar para Saída · Recusou?\n\nPara a cadência, põe a etiqueta saida-recusou e resolve no Chatwoot. Se ele escrever de novo, reabre na mesma etapa.',
    recusou: 'Mandar para Saída · Recusou?\n\nPara a cadência, põe a etiqueta saida-recusou e resolve no Chatwoot. Se ele escrever de novo, reabre na mesma etapa.',
    sem_cobertura: 'Mandar para Saída · Sem cobertura?\n\nUse só depois de conferir no portal. Para a cadência, etiqueta saida-sem-cobertura e resolve no Chatwoot.',
    credito_negado: 'Mandar para Saída · Crédito negado?\n\nUse só depois da 2ª consulta negada (titular e parente). Etiqueta saida-credito e resolve no Chatwoot.',
    sem_resposta: 'Mandar para Saída · Sem resposta?\n\nO cliente não respondeu à cadência. Etiqueta saida-sem-resposta e resolve no Chatwoot. Se ele escrever, reabre.',
    teste_duplicada: 'Marcar como Teste ou duplicada?\n\nSai das contas do funil e do Agente de Tráfego. Resolve no Chatwoot.',
    fora_area: 'Mandar para Saída · Fora de área?\n\nPara a cadência e resolve no Chatwoot. Se ele escrever de novo, volta para o Live.',
    ja_cliente: 'Mandar para Saída · Já é cliente Nio?\n\nPara a cadência e resolve no Chatwoot. Se ele escrever de novo, volta — para não voltar mais, use "Silenciar".',
    reativar: 'Reativar a conversa?\n\nEla volta para o Live com o time (a Mari segue calada; para ela voltar, "Devolver para a Mari").',
  };
  // Sinais de que a conversa é venda (pedido de suporte/reclamação não tem nenhum deles).
  function sinaisVenda(c) {
    if (!c) return [];
    const s = [];
    if ((c.chatwoot_etiquetas || []).includes('handoff-venda')) s.push('a Mari passou como venda (etiqueta handoff-venda)');
    if (c.plano_escolhido) s.push('tem plano escolhido');
    if (c.cep) s.push('tem CEP coletado');
    if (c.nio_viab_resultado) s.push('já teve viabilidade consultada');
    if (c.handoff_motivo && !['pedido_humano', 'ja_cliente_nio', 'ja_cliente', 'recusa_compra', 'fora_de_area', 'fora_area', 'sem_cobertura', 'urgencia_alta'].includes(c.handoff_motivo)) s.push(`a Mari passou por "${c.handoff_motivo.replace(/_/g, ' ')}"`);
    return s;
  }
  async function rodarSaidaConversa(motivo) {
    if (!SAIDA_CONV[motivo] || !window.confirm(SAIDA_CONV[motivo])) return null;
    // 12/11 (Ricardo; caso Joana, lead de venda silenciada por engano): com sinal de venda, o silenciar pede uma 2ª confirmação.
    if (motivo === 'suporte_nio') {
      const sv = sinaisVenda(d.conv);
      if (sv.length && !window.confirm(`Esta conversa parece VENDA, não suporte:\n· ${sv.join('\n· ')}\n\nSilenciar mesmo? Ela some do Live e a Mari não responde mais.`)) return null;
    }
    const { data, error } = await NG.sb.rpc('backoffice_conversa_saida', { p_conversa: d.conversaId, p_motivo: motivo });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return null; }
    NG.toast(data.resumo || 'Feito', 'ok');
    feitoUltimo = { resumo: data.resumo };
    await recarregar();
    avisarOuvintes(data);
    return data;
  }
  // 0101: espera da conversa (ate = 'AAAA-MM-DD'; nulo = Retomar agora).
  async function rodarEsperaConversa(ate, motivo) {
    const { data, error } = await NG.sb.rpc('backoffice_conversa_espera', { p_conversa: d.conversaId, p_ate: ate, p_motivo: motivo });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return null; }
    NG.toast(data.resumo || 'Feito', 'ok');
    feitoUltimo = { resumo: data.resumo };
    formAtivo = null;
    await recarregar();
    avisarOuvintes(data);
    return data;
  }
  // 0064: as três ações da pendência vão por RPC (SECURITY DEFINER, checam admin/backoffice e gravam em eventos_venda).
  async function rpcPendencia(fn, args, msgOk) {
    const { error } = await NG.sb.rpc(fn, args);
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
    NG.toast(msgOk, 'ok');
    formAtivo = null;
    abertos = null;
    await recarregar();
    avisarOuvintes(null);
    return true;
  }

  // 0102 (trava B1): recompra / cliente já Nio = multa R$ 500 + estorno 100 %. "Gravar pedido" com selo de possível duplicado
  // (⚠️ ↩️ 🏠 📱) ou nota "VENDA NÃO CRIADA" exige marcar a conferência. Não bloqueia a venda; grava o evento conferencia_recompra.
  const selosRecompra = () => ((d && d.avisos && d.avisos.selos) || []).filter((s) => s.venda_id !== (d.v || {}).id);
  // 0474 (Ricardo, 02/12, caso L-918 x L-728): venda feita por fora e a mesma pessoa numa conversa da Mari -> ligar pela porta.
  // Aparece so na venda SEM conversa, quando o aviso de telefone aponta UMA conversa (o banco confere telefone e o resto).
  function botaoLigarConversa(v) {
    if (!v || v.status === 'saida' || (d && d.conversaId)) return '';
    const s = ((d && d.avisos && d.avisos.selos) || []).find((x) => x.tipo === 'telefone' && x.conversa_id && !/outras conversas/.test(x.texto || ''));
    if (!s) return '';
    return `<div class="f-ligar-conv"><button type="button" class="btn btn-sm" data-f="ligar-conv" data-conv="${esc(s.conversa_id)}" title="A conversa da Mari passa a ser desta venda: um lead só, e os avisos da venda (OS, instalação, véspera) chegam ao cliente">🔗 Ligar esta conversa à venda</button></div>`;
  }
  async function ligarConversa(conv) {
    if (!window.confirm('Ligar a conversa da Mari a esta venda?\n\nVira um lead só: a conversa passa a ser desta venda e os avisos da venda (OS, dia da instalação, véspera) chegam ao cliente por ela. A viabilidade Viável que o robô já leu na conversa vem junto. O banco confere se o telefone é o mesmo.')) return;
    const { data, error } = await NG.sb.rpc('venda_ligar_conversa', { p_venda: d.v.id, p_conversa: conv, p_motivo: 'ficha' });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
    NG.toast((data && data.resumo) || 'Conversa ligada à venda', 'ok');
    await recarregar();
    avisarOuvintes(data);
  }
  const naoCriada = () => /VENDA N[ÃA]O CRIADA/i.test(String((d && d.convInfo && d.convInfo.handoff_briefing) || ''));
  const precisaConferir = () => selosRecompra().length > 0 || naoCriada();
  const checkRecompra = () => (precisaConferir()
    ? `<label class="check recompra"><input type="checkbox" name="conferi_recompra"> <b>Conferi: não é cliente nem endereço Nio</b>
        <small class="apagado">${esc([...new Set(selosRecompra().map((s) => NG.ICONE_SELO[s.tipo] || '⚠️'))].join(' '))}${naoCriada() ? ' ⚠️ VENDA NÃO CRIADA' : ''} · recompra = multa R$ 500; cliente ou endereço já Nio = estorno 100 %</small></label>`
    : '');
  async function conferiuRecompra(fd, origem) {
    if (!precisaConferir()) return true;
    if (!fd.get('conferi_recompra')) {
      NG.toast('Marque "Conferi: não é cliente nem endereço Nio" — há aviso de possível duplicado nesta venda.', 'bad');
      return false;
    }
    const { error } = await NG.sb.rpc('venda_conferencia_recompra', {
      p_venda: d.v.id, p_selos: [...selosRecompra().map((s) => s.tipo), ...(naoCriada() ? ['venda_nao_criada'] : [])], p_origem: origem,
    });
    if (error) NG.toast(`Conferência não registrada: ${NG.msgErro(error)}`, 'bad');   // não segura a venda
    return true;
  }

  // 0103: última fala do time na conversa (turno 'humano' ou mensagem do time na outbox) — vira o motivo sugerido do ⏸.
  async function ultimaFalaTime(cid) {
    const [rt, ra] = await Promise.all([
      NG.sb.from('mari_turnos').select('texto, created_at').eq('conversa_id', cid).eq('papel', 'humano').order('created_at', { ascending: false }).limit(1),
      NG.sb.from('chatwoot_acoes').select('payload, criada_em').eq('conversa_id', cid).eq('tipo', 'mensagem').in('status', ['pendente', 'executando', 'feita']).order('criada_em', { ascending: false }).limit(1),
    ]);
    const t = ((rt && rt.data) || [])[0];
    const a = ((ra && ra.data) || []).filter((x) => x.payload && x.payload.como === 'humano')[0];
    const doTurno = !a || (t && new Date(t.created_at) >= new Date(a.criada_em));
    const ult = doTurno ? (t && t.texto) : a.payload.content;
    // 13/11: devolve também QUANDO o time falou — a faixa "Lembretes da Mari" não acusa "a Mari não respondeu" se o time respondeu.
    return ult ? { txt: String(ult).replace(/\s+/g, ' ').trim().slice(0, 80), em: doTurno ? t.created_at : a.criada_em } : null;
  }
  // 0103: o cliente só confirmou ("ok", 👍) depois da nossa última fala — v_jornada.confirmou_em (na Sua vez de novo após 4 h úteis).
  const soConfirmou = (j) => !!(j && j.confirmou_em);
  let pendDescPreset = null;   // 0103: descrição sugerida no "Abrir pendência" (a última fala do time)

  // 14/11 (ficha nova, 0203): corrige os dados do lead sem venda (lead_corrigir) e o endereço da venda antes da OS.
  async function viaCep(cep) {
    try { const r = await fetch(`https://viacep.com.br/ws/${cep}/json/`); const j = await r.json(); return j && !j.erro ? j : null; } catch (e) { return null; }
  }
  // 20/11 (Ricardo: "a medida que o cliente vai passando os dados pela conversa… sem copiar e colar dado por dado"): o chat mostra
  // "＋ Gravar CPF …" nas falas do cliente e "Gravar como…" no trecho selecionado. Grava pelas mesmas portas do lápis da ficha:
  // lead sem venda = lead_corrigir; venda = o mesmo update da ficha (endereço da venda sem o CEP, como o "Editar endereço").
  function gravarDoChat() {
    if (!ehBO()) return null;
    const lead = () => !!(d && d.soConversa);
    const so14 = (x) => (NG.soDigitos(x || '').length === 14 ? NG.soDigitos(x) : '');   // CPF gravado não conta como CNPJ
    return {
      campos: lead() ? ['nome', 'cpf', 'cnpj', 'email', 'cep', 'rua', 'numero', 'complemento', 'referencia']
        : ['nome', 'cpf', 'cnpj', 'email', 'rua', 'numero', 'complemento', 'referencia']
          .filter((k) => !(titularTravado(d && d.v) && (k === 'nome' || k === 'cpf' || (k === 'cnpj' && !faltaCnpj(d.v))))),   // 16/12: depois da OS, só o CNPJ que falta
      atual() {
        if (!d) return {};
        if (lead()) {
          const c = d.conv || {};
          const x = convDados(c);
          return { nome: x.nome || '', cpf: x.cpf || '', cnpj: so14(x.cpf), email: x.email || '', cep: c.cep || '', rua: convLogr(c) || '', numero: c.numero || '', complemento: c.complemento || '', referencia: x.referencia || '' };
        }
        const v = d.v || {};
        return { nome: v.cliente_nome || '', cpf: v.cliente_cpf_cnpj || '', cnpj: so14(v.cliente_cpf_cnpj), email: v.cliente_email || '', rua: v.logradouro || '', numero: v.numero || '', complemento: v.complemento || '', referencia: v.ponto_referencia || '' };
      },
      async salvar(campo, valor) {
        if (!d) return false;
        if (campo === 'cnpj') {
          const n = NG.soDigitos(valor);
          if (n.length !== 14 || !NG.documentoValido(n)) { NG.toast('CNPJ inválido: confira os 14 números.', 'bad'); return false; }
          return gravarCnpj(n);
        }
        if (campo === 'cpf' && !NG.documentoValido(valor)) { NG.toast('CPF inválido — confira os números.', 'bad'); return false; }
        if (campo === 'email' && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(valor)) { NG.toast('E-mail inválido.', 'bad'); return false; }
        if (campo === 'cpf' && NG.soDigitos(valor).length === 14) return gravarCnpj(valor);   // 0548: CNPJ vai com o sócio e o tipo
        if (lead()) {
          const campos = { [campo]: valor };
          if (campo === 'cep') {
            const vc = await viaCep(NG.soDigitos(valor));
            if (!vc) { NG.toast('CEP não encontrado no ViaCEP — confira o número.', 'bad'); return false; }
            campos.cep = NG.soDigitos(valor); campos.endereco_cep = vc;
          }
          const { data, error } = await NG.sb.rpc('lead_corrigir', { p_conversa: d.conversaId, p_campos: campos });
          if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
          NG.toast((data && data.resumo) || 'Gravado na ficha', 'ok');
          await recarregar({ quieto: true });
          avisarOuvintes(data);
          return true;
        }
        if ((campo === 'nome' || campo === 'cpf') && titularTravado(d.v)) { NG.toast(MSG_TITULAR, 'bad'); return false; }   // 0449
        const COL = { nome: 'cliente_nome', cpf: 'cliente_cpf_cnpj', email: 'cliente_email', rua: 'logradouro', numero: 'numero', complemento: 'complemento', referencia: 'ponto_referencia' };
        const up = { [COL[campo]]: campo === 'cpf' ? NG.soDigitos(valor) : valor };
        if (campo === 'cpf') up.trava_cpf_valido = true;
        return gravar(up, `${{ nome: 'Nome', cpf: 'CPF', email: 'E-mail', rua: 'Rua', numero: 'Número', complemento: 'Complemento', referencia: 'Referência' }[campo]} gravado na ficha`);
      },
    };
  }
  const SALVAR = {
    async lead_corr(fd, form) {
      const c = d.conv;
      const x = convDados(c);
      const g = form.dataset.g;
      const val = (k) => String(fd.get(k) ?? '').trim();
      const campos = {};
      if (g === 'contato') {
        // 22/11 (caso L-219): o campo vem preenchido com o nome do WhatsApp quando o lead ainda não tem nome gravado; comparar com
        // ele fazia o Salvar não mandar nada ("nome salvo" na tela, vazio no banco — e o Virar venda acusava "falta o nome").
        if (val('nome') && val('nome') !== String(x.nome || '').trim()) campos.nome = val('nome');
        if (NG.soDigitos(val('cpf')) !== NG.soDigitos(x.cpf || '')) campos.cpf = val('cpf');
        if (val('email').toLowerCase() !== String(x.email || '').toLowerCase()) campos.email = val('email');
      } else if (g === 'endereco') {
        const cep = NG.soDigitos(val('cep'));
        if (cep !== NG.soDigitos(c.cep || '')) {
          const vc = await viaCep(cep);
          if (!vc) { NG.toast('CEP não encontrado no ViaCEP — confira o número.', 'bad'); return false; }
          campos.cep = cep; campos.endereco_cep = vc;
        }
        if (val('numero') !== String(c.numero || '').trim()) campos.numero = val('numero');
        if (val('complemento') !== String(c.complemento || '').trim()) campos.complemento = val('complemento');
        if (val('rua') !== String(convLogr(c) || '').trim()) campos.rua = val('rua');
        if (val('referencia') !== String(x.referencia || '').trim()) campos.referencia = val('referencia');
      } else {
        if (val('plano') !== String(c.plano_escolhido || '')) campos.plano = val('plano');
        if (val('forma') !== String(c.forma_pagamento || '')) campos.forma = val('forma');
        if (val('instalacao') !== String(c.instalacao_preferencia || '').trim()) campos.instalacao = val('instalacao');
      }
      if (!Object.keys(campos).length) { fc.edG = null; render(); return true; }
      const { data, error } = await NG.sb.rpc('lead_corrigir', { p_conversa: c.id, p_campos: campos });
      if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
      NG.toast((data && data.resumo) || 'Corrigido', 'ok');
      fc.edG = null;
      if (data && data.endereco) { fc.etapa = 'viab'; fc.etapaX = false; }
      await recarregar();
      avisarOuvintes(data);
      return true;
    },
    async venda_end(fd) {
      const v = d.v;
      const val = (k) => String(fd.get(k) ?? '').trim();
      const campos = { logradouro: val('logradouro') || null, numero: val('numero') || null, complemento: val('complemento') || null,
        bairro: val('bairro') || null, ponto_referencia: val('referencia') || null };
      const cep = NG.soDigitos(val('cep'));
      if (cep !== NG.soDigitos(v.cep || '')) {
        const vc = await viaCep(cep);
        if (!vc) { NG.toast('CEP não encontrado no ViaCEP — confira o número.', 'bad'); return false; }
        Object.assign(campos, { cep, cidade: vc.localidade, uf: vc.uf });
      }
      const mudouEnd = ['cep', 'logradouro', 'numero', 'complemento'].some((k) => k in campos && String(campos[k] || '') !== String(v[k] || ''));
      if (mudouEnd) Object.assign(campos, { nio_viab_resultado: null, nio_viab_em: null, nio_viab_velocidade: null });
      fc.edG = null;
      const ok = await gravar(campos, mudouEnd ? 'Endereço corrigido · consulte a viabilidade de novo' : 'Endereço salvo');
      if (ok && mudouEnd) { fc.etapa = 'viab'; fc.etapaX = false; render(); }
      return ok;
    },
    async conv_espera(fd) { return !!(await rodarEsperaConversa(fd.get('ate'), String(fd.get('motivo') || '').trim())); },
    async pedido(fd) {
      const v = d.v;
      const pedido = String(fd.get('pedido') || '').trim();
      const biometria = fd.get('biometria') || null;
      // 0295: pelo passo Pedido da porta (a etapa anda com a OS, no passo OS — a tela não grava a etapa direto)
      void v; void biometria;
      return !!(await rodarMomento('pedido', { pedido }));
    },
    async portal(fd) {
      const v = d.v;
      const link = String(fd.get('link') || '').trim();
      if (link && !/^https?:\/\//i.test(link)) { NG.toast('O link da biometria tem que começar com https://', 'bad'); return false; }
      const cred = fd.get('credito') || null;
      // 0111: crédito mudou = momento "credito" (aprovado na etapa 2 → etapa 3: etiqueta, nota e aviso do link pelo sistema).
      if (cred && cred !== (v.credito_resultado || null) && ehBO()) {
        if (['aprovado', 'so_cartao'].includes(cred) && v.status === '0_qualificado' && !(await conferiuRecompra(fd, 'ficha'))) return false;
        if (!(await rodarMomento('credito', { resultado: cred }))) return false;
        if (!link || link === (v.biometria_link || '')) return true;
        return gravar({ biometria_link: link }, 'Link da biometria salvo');
      }
      return gravar({ credito_resultado: cred, biometria_link: link || v.biometria_link || null }, 'Crédito atualizado');
    },
    async bio_status(fd) {
      return gravar({ biometria_status: fd.get('biometria') || null, credito_resultado: fd.get('credito') || null }, 'Biometria e crédito atualizados');
    },
    async viab(fd) {
      // 0082: momento "viabilidade" (grava os mesmos campos e deixa a nota no Chatwoot).
      return !!(await rodarMomento('viabilidade', { resultado: fd.get('viab') || null, velocidade: fd.get('vel') || null,
        interesse: fd.get('interesse') || null, endereco_portal: fd.get('endp') || null }));
    },
    async ref(fd) {
      return gravar({ ponto_referencia: String(fd.get('ref') || '').trim() || null }, 'Referência registrada');
    },
    async ed_viab(fd) {
      const r = fd.get('viab') || null;
      return gravar({
        nio_viab_resultado: r, nio_viab_origem: r ? 'manual' : null, nio_viab_em: r ? new Date().toISOString() : null,
        nio_viab_velocidade: String(fd.get('vel') || '').trim() || null,
        nio_viab_interesse_id: String(fd.get('interesse') || '').trim() || null,
        nio_viab_endereco_portal: String(fd.get('endp') || '').trim() || null,
      }, r ? 'Viabilidade do portal registrada' : 'Viabilidade do portal apagada');
    },
    async contato(fd) {
      const saida = fd.get('direcao') === 'saida';
      if (saida && NG.noTetoContato(d.lim.hoje, d.lim.mes, d.teto) && !fd.get('autorizado')) {
        NG.toast('Teto de contatos configurado atingido. Só registre se o cliente pediu ou autorizou.', 'bad');
        return false;
      }
      const resumo = String(fd.get('resumo') || '').trim();
      const { error } = await NG.sb.from('contatos_cliente').insert({
        venda_id: d.v.id, canal: fd.get('canal'), direcao: fd.get('direcao'), por: saida ? 'vendedor' : 'cliente',
        resumo: (fd.get('autorizado') ? '[autorizado pelo cliente] ' : '') + resumo || null,
      });
      if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
      NG.toast('Contato registrado', 'ok');
      formAtivo = null;
      edicao = null;
      await recarregar();
      avisarOuvintes(null);
      return true;
    },
    async agendar(fd) {
      if (!fd.get('dia')) { NG.toast('Informe a data da instalação.', 'bad'); return false; }
      // 0089: reagendar (exceção, depois da venda) — confirma ao cliente e resolve a conversa, pelo sistema.
      return !!(await rodarMomento('agendar', { dia: fd.get('dia'), periodo: fd.get('periodo') }));
    },
    async credito_corrigir(fd) {
      const resultado = fd.get('credito') || '';
      const motivo = fd.get('motivo') || '';
      if (!resultado || !motivo) { NG.toast('Escolha o resultado certo e o motivo.', 'bad'); return false; }
      if (['aprovado', 'so_cartao'].includes(resultado) && !(await conferiuRecompra(fd, 'ficha'))) return false;
      const { error } = await NG.sb.rpc('credito_corrigir', { p_venda: d.v.id, p_resultado: resultado, p_motivo: motivo, p_obs: String(fd.get('obs') || '').trim() || null });
      if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
      NG.toast('Crédito corrigido', 'ok');
      formAtivo = null;
      await recarregar();
      avisarOuvintes(null);
      return true;
    },
    async credito(fd) {
      const resultado = fd.get('credito') || '';
      if (!resultado) { NG.toast('Escolha o resultado do crédito.', 'bad'); return false; }
      if (['aprovado', 'so_cartao'].includes(resultado) && !(await conferiuRecompra(fd, 'ficha'))) return false;
      return !!(await rodarMomento('credito', { resultado }));
    },
    async os(fd) {
      const os = String(fd.get('os') || '').trim();
      if (!os) { NG.toast('Informe o nº do pedido (OS).', 'bad'); return false; }
      // 0247: "Gravar venda" = só a OS (e a forma do portal). Com o dia preenchido (a Consulta OS não leu), grava a agenda junto.
      const forma = fd.get('forma') || null;
      if (fd.get('dia') && !fd.get('periodo')) { NG.toast('Escolha o período que o portal agendou (manhã ou tarde).', 'bad'); return false; }
      // 15/12 (L-1364): biometria validada e fora do cartão → a confirmação da instalação sai no clique (0463). No cartão (espera o
      // cadastro) ou sem a biometria validada, segue sem aviso aqui.
      const avisaJa = d.v.biometria_status === 'validada' && (forma || d.v.forma_pagamento) !== 'cartao';
      if (fd.get('dia')) return !!(await rodarMomento('os_agendar', { os, dia: fd.get('dia'), periodo: fd.get('periodo'), forma, sem_aviso: !avisaJa }));
      return !!(await rodarMomento('os', { os, forma }));
    },
    async os_agendar(fd) {
      const os = String(fd.get('os') || '').trim();
      if (!os) { NG.toast('Informe o nº do pedido (OS).', 'bad'); return false; }
      if (!fd.get('dia')) { NG.toast('Informe o dia da instalação.', 'bad'); return false; }
      return !!(await rodarMomento('os_agendar', { os, dia: fd.get('dia'), periodo: fd.get('periodo'), forma: fd.get('forma') || null, sem_aviso: !!fd.get('sem_aviso') }));
    },
    async reemitir(fd) {
      const os = String(fd.get('os') || '').trim();
      if (!os) { NG.toast('Informe o nº da OS nova.', 'bad'); return false; }
      if (os === String(d.v.nio_os || '').trim()) { NG.toast('Essa é a OS atual: informe o nº da OS nova.', 'bad'); return false; }
      return !!(await rodarMomento('os', { os, forma: fd.get('forma') || null, motivo: String(fd.get('motivo') || '').trim() || null }));
    },
    async docs(fd) {
      if (!fd.get('dia')) { NG.toast('Informe a data.', 'bad'); return false; }
      return gravar({ docs_entregues_em: `${fd.get('dia')}T12:00:00-03:00` }, 'Documentos registrados');
    },
    // ---------- pendência com terceiro (0064): só pelas RPCs (escrita direta na tabela é proibida pelo RLS) ----------
    async pend_abrir(fd) {
      const motivo = fd.get('motivo_pend');
      if (!motivo) { NG.toast('Escolha o motivo da pendência.', 'bad'); return false; }
      if (!fd.get('revisar')) { NG.toast('Informe a data de revisão.', 'bad'); return false; }
      pendPreset = null; pendDescPreset = null;
      return rpcPendencia('pendencia_abrir', { p_venda: d.v.id, p_motivo: motivo, p_descricao: String(fd.get('descricao') || '').trim() || null, p_revisar_em: fd.get('revisar') },
        'Pendência aberta · a venda está em espera e a cadência da Mari pausou');
    },
    async pend_adiar(fd) {
      if (!fd.get('revisar')) { NG.toast('Informe a nova data de revisão.', 'bad'); return false; }
      return rpcPendencia('pendencia_adiar', { p_id: d.pend.id, p_novo_revisar_em: fd.get('revisar'), p_nota: String(fd.get('nota') || '').trim() || null },
        `Revisão adiada para ${NG.diaCurto(fd.get('revisar'))}`);
    },
    async pend_encerrar(fd) {
      const res = fd.get('resultado');
      if (!res) { NG.toast('Escolha como a pendência terminou.', 'bad'); return false; }
      const sugerida = d.pend.saida_sugerida;
      const ok = await rpcPendencia('pendencia_encerrar', { p_id: d.pend.id, p_resultado: res, p_nota: String(fd.get('nota') || '').trim() || null },
        res === 'saida' ? 'Pendência encerrada · agora registre a Saída' : 'Pendência encerrada · a venda voltou ao fluxo normal');
      // "Virou Saída" só registra: a etapa muda pelo formulário de Saída de sempre (já com o motivo sugerido, se houver).
      if (ok && res === 'saida' && d.v.status !== 'saida') { saidaPreset = sugerida || null; formAtivo = 'saida'; render(); }
      return ok;
    },
    async saida(fd) {
      const motivo = fd.get('motivo');
      if (!motivo) { NG.toast('Escolha o motivo da saída.', 'bad'); return false; }
      const sub = String(fd.get('sub') || '').trim();
      if (motivo === 'recusou' && !sub) { NG.toast('Diga o porquê da recusa.', 'bad'); return false; }
      const volta = fd.get('volta') || null;
      if (motivo === 'recusou' && sub === 'momento' && !volta) { NG.toast('Informe a data de volta que o cliente deu.', 'bad'); return false; }
      const aberto = !d.soConversa && (String(d.v.nio_pedido || '').trim() || String(d.v.nio_os || '').trim());
      if (aberto && saidaOsMorre) return sairLead(motivo, sub, volta, String(fd.get('obs') || '').trim(), false);   // 0404: a Nio deixa virar Draft
      const canc = fd.get('cancelou');
      if (aberto && !canc) { NG.toast('Diga se o pedido já foi cancelado no portal.', 'bad'); return false; }
      return sairLead(motivo, sub, volta, String(fd.get('obs') || '').trim(), aberto ? canc === 'sim' : null);
    },
    async sem_cobertura() {
      const ocupado = d.v.dfv_resultado === 'endereco_ocupado';
      return sairLead(ocupado ? 'ja_cliente_nio' : 'fachada_nao_atendida', ocupado ? 'cliente ativo' : null, ocupado ? null : NG.somaDias(NG.diaSP(), 90), null, null);
    },
    async conf_reprovar(fd) { return confSalvar(fd, 'reprovada'); },
    async conf_devolver(fd) { return confSalvar(fd, 'devolvida'); },
    async trocar_parceiro(fd) {
      const par = String(fd.get('parceiro') || '');
      const motivo = String(fd.get('motivo_par') || '').trim();
      if (!par) { NG.toast('Escolha o parceiro.', 'bad'); return false; }
      if (!motivo) { NG.toast('Escreva o motivo da troca.', 'bad'); return false; }
      const { data, error } = await NG.sb.rpc('venda_trocar_parceiro', { p_venda: d.v.id, p_parceiro: par, p_motivo: motivo });
      if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
      NG.toast((data && data.resumo) || 'Parceiro trocado', 'ok');
      formAtivo = null;
      await recarregar();
      avisarOuvintes(null);
      return true;
    },
    async conf_indevida(fd) {
      const motivo = String(fd.get('motivo_ind') || '').trim();
      if (!motivo) { NG.toast('Escreva o motivo da venda indevida.', 'bad'); return false; }
      return confIndevida(true, motivo);
    },
    async mover_aguardando(fd) {
      if (!fd.get('dia')) { NG.toast('Informe a data da instalação.', 'bad'); return false; }
      // 0295: pelo passo Agendar da porta (mesmo efeito e mesmas regras da faixa do próximo passo)
      return !!(await rodarMomento('agendar', { dia: fd.get('dia'), periodo: fd.get('periodo') }));
    },
    // ----- edição por bloco -----
    async ed_plano(fd) {
      const id = fd.get('plano');
      const forma = fd.get('forma');
      if (!id || !forma) { NG.toast('Escolha o plano e a forma de pagamento.', 'bad'); return false; }
      // 0549: telefone fixo pela porta, antes do plano (a comissão recalcula sozinha e a ficha recarrega já com ele)
      if (fd.has('fixo') && (fd.get('fixo') === '1') !== temFixo()) {
        const { data: rFx, error: eFx } = await NG.sb.rpc('venda_adicional_definir', { p_venda: d.v.id, p_codigo: 'FIXO', p_qtd: Number(fd.get('fixo')) });
        if (eFx) { NG.toast(NG.msgErro(eFx), 'bad'); return false; }
        if (String(d.v.plano_id) === String(id) && d.v.forma_pagamento === forma) {   // só o fixo mudou: não é troca de plano
          NG.toast((rFx && rFx.resumo) || 'Telefone fixo gravado', 'ok');
          formAtivo = null; edicao = null;
          await recarregar();
          avisarOuvintes(null);
          return true;
        }
      }
      const p = (d.planos || []).find((x) => String(x.id) === String(id));
      const antes = `${d.nomeCurto || d.v.plano_nome || '—'} · ${FORMAS[d.v.forma_pagamento] || '—'}`;
      const ok = await gravar({ plano_id: id, forma_pagamento: forma }, `Plano trocado: ${p ? p.nome : 'novo plano'} · ${FORMAS[forma]}`);
      if (ok) {
        const { error: eEv } = await NG.sb.from('eventos_venda').insert({ venda_id: d.v.id, tipo: 'plano_trocado', detalhe: { antes, depois: `${p ? p.nome : id} · ${FORMAS[forma]}` } });
        if (eEv) NG.toast(`Plano trocado, mas o histórico não registrou: ${NG.msgErro(eEv)}`, 'bad');   // 07/12
      }
      return ok;
    },
    async ed_cliente(fd) {
      const trava = titularTravado(d.v);   // 0449: depois da OS o formulário não troca nome nem CPF (vão pelo Trocar o titular)
      const nome = trava ? String(d.v.cliente_nome || '').trim() : String(fd.get('nome') || '').trim();
      if (!nome) { NG.toast('O nome do cliente é obrigatório.', 'bad'); return false; }
      const doc = trava ? NG.soDigitos(d.v.cliente_cpf_cnpj) : NG.soDigitos(fd.get('doc'));
      if (doc && !NG.documentoValido(doc)) { NG.toast('CPF/CNPJ inválido (dígito não confere).', 'bad'); return false; }
      // 0548: CNPJ novo passa pela função do banco (sócio, tipo e biometria de empresa); o resto do formulário grava em seguida
      const cnpjNovo = !trava && doc.length === 14 && doc !== NG.soDigitos(d.v.cliente_cpf_cnpj);
      if (cnpjNovo && !(await gravarCnpj(doc, true))) return false;
      // 0525: o campo só existe em empresa; vazio pode (não segura a correção de outro dado), errado não
      const temSocio = fd.has('cpf_socio') && !cnpjNovo;
      const socio = NG.soDigitos(fd.get('cpf_socio') || '');
      if (socio && !(socio.length === 11 && NG.documentoValido(socio))) { NG.toast('CPF do sócio inválido: confira os 11 números.', 'bad'); return false; }
      return gravar({
        ...(temSocio ? { cliente_cpf_socio: socio || null } : {}),
        cliente_nome: nome, cliente_cpf_cnpj: doc || null, trava_cpf_valido: NG.documentoValido(doc),
        cliente_whatsapp: NG.soDigitos(fd.get('whatsapp')) || null, cliente_email: String(fd.get('email') || '').trim() || null,
        trava_contato_confirmado: !!fd.get('contato_ok'),
      }, 'Cliente atualizado');
    },
    async ed_pedido(fd) {
      const link = String(fd.get('link') || '').trim();
      if (link && !/^https?:\/\//i.test(link)) { NG.toast('O link da biometria tem que começar com https://', 'bad'); return false; }
      const os = String(fd.get('os') || '').trim() || null;   // 0111: OS = nº do pedido (um ID só)
      return gravar({
        nio_pedido: os,
        nio_os: os,
        nio_contrato: String(fd.get('contrato') || '').trim() || null,
        nio_viab_interesse_id: String(fd.get('interesse') || '').trim() || null,
        credito_resultado: fd.get('credito') || null,
        biometria_status: fd.get('biometria') || null,
        biometria_link: link || null,
        vendedor_id: fd.get('vendedor') || null,
      }, 'Pedido e biometria atualizados');
    },
    async ed_instalacao(fd) {
      const v = d.v;
      const campos = {};
      if (fd.get('dia')) {
        const novo = quandoDe(fd);
        const atual = v.instalacao_agendada_para;
        if (!atual || new Date(novo).getTime() !== new Date(atual).getTime()) {
          if (v.status === '1_vendido') {
            // 0295 (fase 2, passo 3): pôr a data numa venda "Vendida" é o passo Agendar — pela porta (anda a etapa, limpa a pendência
            // da Nio e avisa o cliente como o botão Agendar). A tela não grava a etapa direto.
            if (!(await rodarMomento('agendar', { dia: fd.get('dia'), periodo: fd.get('periodo') }))) return false;
          } else {
            Object.assign(campos, { instalacao_agendada_para: novo, instalacao_turno: turnoDe(fd), nio_pendencia_cod: null, nio_pendencia_desc: null });
          }
        }
      }
      const docs = fd.get('docs');
      const docsAtual = v.docs_entregues_em ? NG.diaSP(v.docs_entregues_em) : '';
      if (docs !== docsAtual) campos.docs_entregues_em = docs ? `${docs}T12:00:00-03:00` : null;
      if (!Object.keys(campos).length) { edicao = null; render(); return true; }
      return gravar(campos, 'Instalação atualizada');
    },
  };

  // ---------- conferência de qualidade (venda de parceiro) ----------
  async function confSalvar(fd, para) {
    const motivo = fd.get('motivo_conf');
    if (!motivo) { NG.toast('Escolha o motivo da lista: reprovar ou devolver sem motivo não é permitido.', 'bad'); return false; }
    const obsNova = String(fd.get('obs_conf') || '').trim();
    // 0341 (fase 2, passo 4b — D17): reprovar grava a conferência e faz a Saída pela porta (o motivo da conferência vira o motivo
    // da Saída da lista única). A tela não grava a etapa — o PATCH com status é recusado desde a 0295.
    if (para === 'reprovada') {
      const { data, error } = await NG.sb.rpc('venda_conferencia_reprovar', { p_venda: d.v.id, p_motivo: motivo, p_obs: obsNova || null });
      if (error) { NG.toast(NG.msgErro(error), 'bad'); d.avisoBanco = NG.msgErro(error); render(); return false; }
      d.avisoBanco = null; formAtivo = null; edicao = null; abertos = null;
      NG.toast((data && data.resumo) || 'Venda reprovada e encerrada', 'ok');
      await recarregar();
      avisarOuvintes(data || null);
      return true;
    }
    const campos = { conferencia_status: para, conferencia_motivo: motivo };
    if (obsNova) campos.conferencia_obs = [d.v.conferencia_obs, obsNova].filter(Boolean).join('\n');
    return gravar(campos, 'Venda devolvida ao parceiro');
  }
  async function confTentativa(atendeu) {
    const sel = raiz.querySelector('[data-conf-canal]');
    const { data, error } = await NG.sb.rpc('parceiro_conferencia_tentativa', {
      p_venda: d.v.id, p_canal: sel ? sel.value : 'ligacao', p_atendeu: atendeu, p_resumo: null });
    if (error) { d.avisoTent = NG.msgErro(error); render(); return; }   // horário/teto do contrato: nada foi gravado
    d.avisoTent = null;
    NG.toast(data && data.devolvida ? `${data.sem_resposta} tentativas sem resposta: devolvida ao parceiro` : atendeu ? 'Tentativa registrada: cliente atendeu' : `Tentativa registrada: sem resposta (${data ? data.sem_resposta : '?'} de ${data ? data.max : '?'})`, 'ok');
    await recarregar();
    ouvintes.forEach((f) => { try { f(d && d.v); } catch (e) { /* tela que ouve */ } });
  }
  async function confIndevida(marcar, motivo) {
    const { data, error } = await NG.sb.rpc('parceiro_marcar_indevida', { p_venda: d.v.id, p_indevida: marcar, p_motivo: motivo || null });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
    NG.toast(marcar ? `Venda indevida · ${data.pagamentos_mudados} pagamento(s) cancelado(s)${data.ajuda_mudada ? ' · ajuda de custo do mês cancelada' : ''}` : 'Venda desmarcada: o que foi cancelado voltou a previsto', 'ok');
    formAtivo = null;
    await recarregar();
    avisarOuvintes(null);
    return true;
  }
  async function confGerar() {
    const { data, error } = await NG.sb.rpc('parceiro_lancar_instalacao_admin', { p_venda: d.v.id });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
    NG.toast(data && data.lancado ? `Lançamentos gerados: ${data.pontos_novos} de pontos · ${data.pagamentos_novos} de pagamento` : `Nada gerado: ${(data || {}).motivo || 'sem motivo'}`, data && data.lancado ? 'ok' : 'bad');
    await recarregar();
    avisarOuvintes(null);
    return true;
  }

  // Cartão da conferência: só venda de parceiro. Admin e backoffice agem; o resto só lê o estado.
  function cartaoConferencia(v) {
    if (v.origem !== 'parceiro_pap') return '';
    const perfil = (NG.usuario || {}).perfil;
    const pode = ['admin', 'backoffice'].includes(perfil);
    const st = v.conferencia_status;
    const prazo = v.conferencia_prazo_ate ? new Date(v.conferencia_prazo_ate) : null;
    const estourou = st === 'pendente' && prazo && prazo.getTime() < Date.now();
    const max = (d.parc || {}).max || 3;
    const quem = v.conferencia_por ? (d.usuarios.find((u) => u.id === v.conferencia_por) || {}).nome : null;
    const instaladaConfirmada = ['3_instalado', '4_ativo_provisorio', '5_comissao_firme'].includes(v.status)
      && v.nio_situacao === 'Concluído' && v.nio_venda_valida !== false && !!v.instalado_em;   // 0533: o OSAB do painel não traz o campo
    const semLancar = pode && d.parc && instaladaConfirmada && !d.parc.temPagamentoComissao;
    const form = formAtivo && formAtivo.startsWith('conf_') && FORMS[formAtivo] ? FORMS[formAtivo](v) : '';
    const botoes = pode && st === 'pendente' && !form ? `<div class="conf-botoes">
        <select class="sel" data-conf-canal aria-label="Canal da tentativa"><option value="ligacao">Ligação</option><option value="whatsapp">WhatsApp</option></select>
        <button type="button" class="btn" data-f="conf-tent-ok">Tentativa — atendeu</button>
        <button type="button" class="btn" data-f="conf-tent-nao">Tentativa — sem resposta</button></div>
      <div class="conf-botoes">
        <button type="button" class="btn btn-acc" data-f="conf-aprovar">Aprovar</button>
        <button type="button" class="btn" data-f="conf-form-reprovar">Reprovar</button>
        <button type="button" class="btn" data-f="conf-form-devolver">Devolver ao parceiro</button></div>` : '';
    return `<section class="conf-card${estourou ? ' atrasada' : ''}" aria-label="Conferência de qualidade">
      <h3>Conferência de qualidade <span class="pill cf-${esc(st || 'pendente')}">${esc(NG.CONFERENCIA_STATUS[st] || st || '—')}</span></h3>
      ${linha('Parceiro', esc(v.parceiro_nome || '—'))}
      ${st === 'pendente' ? linha('Prazo', prazo ? `<span class="${estourou ? 'bad-txt' : ''}">${esc(NG.fmtDataHora(prazo))}${estourou ? ' · estourado' : ''}</span>` : '—') : ''}
      ${st === 'pendente' ? linha('Sem resposta', esc(`${d.semResposta} de ${max} desde a última abertura`)) : ''}
      ${linha('Contatos', esc(NG.contatosTxt(d.lim.hoje, d.lim.mes, d.teto)))}
      ${v.conferencia_motivo ? linha('Motivo', esc(NG.MOTIVOS_CONFERENCIA[v.conferencia_motivo] || v.conferencia_motivo)) : ''}
      ${v.conferencia_obs ? linha('Observação interna', `${esc(v.conferencia_obs)} <small class="apagado">· não aparece para o parceiro</small>`) : ''}
      ${st === 'aprovada' && v.conferencia_em ? linha('Aprovada em', esc(`${NG.fmtDataHora(v.conferencia_em)}${quem ? ' · ' + quem : ''}`)) : ''}
      ${st !== 'aprovada' && v.status === '0_qualificado' ? '<div class="faixa amarelo">Enquanto a conferência não for aprovada, o banco não deixa a venda passar de Qualificado.</div>' : ''}
      ${d.avisoBanco ? `<div class="faixa amarelo">${esc(d.avisoBanco)}</div>` : ''}
      ${d.avisoTent ? `<div class="faixa amarelo">${esc(d.avisoTent)} (nada foi gravado)</div>` : ''}
      ${botoes}${form}
      ${v.parceiro_indevida ? `<div class="faixa vermelho">Venda indevida${v.parceiro_indevida_em ? ` desde ${esc(NG.fmtDataHora(v.parceiro_indevida_em))}` : ''}: ${esc(v.parceiro_indevida_motivo || '')}. Não paga e o mês do parceiro fica sem ajuda de custo.
          ${perfil === 'admin' ? '<button type="button" class="btn btn-sm" data-f="conf-desmarcar-indevida">Desmarcar</button>' : ''}</div>`
        : perfil === 'admin' && !form ? '<div class="conf-botoes"><button type="button" class="btn btn-sm" data-f="conf-form-indevida">Marcar venda indevida…</button></div>' : ''}
      ${semLancar ? `<div class="faixa amarelo">${d.parc.comissaoValor ? 'Instalação confirmada, mas a comissão do parceiro ainda não foi lançada.' : 'Instalada sem comissão configurada para este plano: configure em Configurações › Programa Parceiro.'}
          ${perfil === 'admin' ? '<button type="button" class="btn btn-sm" data-f="conf-gerar">Gerar lançamentos</button>' : '<span class="nota-campo">O admin gera os lançamentos.</span>'}</div>` : ''}
    </section>`;
  }

  // ---------- pendência com terceiro (0064) ----------
  // Aparece em venda aberta (Qualificado a Instalado) ou quando há histórico. Admin/backoffice abrem, adiam e encerram;
  // os outros perfis só leem. O atalho "Confirmado? Encerrar como …" abre o formulário de Saída com o motivo sugerido
  // (a pendência é encerrada pelo trigger do banco quando a venda vai para Saída).
  function cartaoPendencia(v) {
    const pode = ['admin', 'backoffice'].includes((NG.usuario || {}).perfil);
    const aberta = ['0_qualificado', '1_vendido', '2_aguardando_instalacao', '3_instalado'].includes(v.status);
    const pe = d.pend;
    const hist = d.pendHist || [];
    if (!pe && !hist.length && (!aberta || !pode)) return '';
    const form = formAtivo && formAtivo.startsWith('pend_') && FORMS[formAtivo] ? FORMS[formAtivo](v) : '';
    const guia = '<a class="pend-guia" href="guia.html#pendencias" target="_blank" rel="noopener">Como funciona ↗</a>';
    const nomeMot = (c) => (d.motivos.find((m) => m.codigo === c) || {}).nome || c;
    const histHtml = hist.length ? `<div class="pend-hist"><div class="f-sub">Histórico</div>${hist.slice(0, 6).map((p) => `<span><b>${esc(nomeMot(p.motivo))}</b> · ${esc(NG.fmtData(p.aberta_em))} → ${esc(NG.fmtData(p.encerrada_em))} · ${esc(NG.RESULTADO_PENDENCIA[p.resultado] || p.resultado)}${p.revisoes ? ` · adiada ${p.revisoes}×` : ''}${p.nota_encerramento ? ` · ${esc(p.nota_encerramento)}` : ''}${p.autor ? ` · ${esc(p.autor)}` : ''}</span>`).join('')}</div>` : '';
    if (!pe) {
      return `<section class="conf-card pend-card" aria-label="Pendência" data-pend-card>
        <div class="cc-linha"><h3>Pendência <span class="pill dim">nenhuma</span></h3>${guia}</div>
        ${pode && aberta && !form ? '<div class="conf-botoes"><button type="button" class="btn" data-f="pend-abrir">⏸ Abrir pendência (depende de terceiro)</button></div>' : ''}
        ${form}${histHtml}
      </section>`;
    }
    const pill = pe.vencida ? '<span class="pill pend-vencida">⏰ revisar hoje</span>' : '<span class="pill pend-espera">⏸ em espera</span>';
    const dias = pe.desde ? Math.max(0, Math.round((new Date(`${NG.diaSP()}T12:00:00-03:00`) - new Date(`${NG.diaSP(pe.desde)}T12:00:00-03:00`)) / 86400000)) : null;
    const atalho = pode && pe.saida_sugerida && !form
      ? `<button type="button" class="btn btn-ghost" data-f="pend-saida">Confirmado? Encerrar como ${esc(pe.saida_sugerida)}</button>` : '';
    const botoes = pode && !form ? `<div class="conf-botoes">
        <button type="button" class="btn ${pe.vencida ? 'btn-acc' : ''}" data-f="pend-encerrar">Encerrar</button>
        <button type="button" class="btn" data-f="pend-adiar">Adiar</button>${atalho}</div>` : '';
    return `<section class="conf-card pend-card ${pe.vencida ? 'vencida' : 'espera'}" aria-label="Pendência" data-pend-card>
      <div class="cc-linha"><h3>Pendência ${pill}${pe.revisoes >= 2 ? `<span class="pill pend-adiada" title="Adiada duas ou mais vezes: o Ricardo decide">⚠️ adiada ${pe.revisoes}×</span>` : ''}</h3>${guia}</div>
      ${linha('Motivo', esc(pe.nome))}
      ${linha('Quem destrava', esc(pe.quemTxt))}
      ${linha('Desde', esc(`${NG.fmtDataHora(pe.desde)}${dias != null ? ` · ${dias} dia${dias === 1 ? '' : 's'} parada` : ''}`))}
      ${linha('Revisar em', `<span class="${pe.vencida ? 'bad-txt' : ''}">${esc(pe.diaTxt)}</span>`)}
      ${pe.descricao ? linha('Descrição', esc(pe.descricao)) : ''}
      <span class="nota-campo">A cadência da Mari está pausada para este cliente até a pendência ser encerrada. Avise o cliente uma vez, à mão (texto pronto no guia).</span>
      ${pode ? '' : '<span class="nota-campo">Só admin ou backoffice adia ou encerra.</span>'}
      ${botoes}${form}${histHtml}
    </section>`;
  }

  // DFV (bloco Endereço em edição): o mesmo "Salvar consulta" e "Dispensar (admin)" da venda.html.
  async function salvarDfv() {
    const dados = NG.dfvLer(raiz.querySelector('[data-dfv-campos]'));
    return gravar(dados, `DFV registrado: ${NG.DFV_OPCOES[dados.dfv_viabilidade]}${dados.dfv_origem === 'auto' ? ' (base automática)' : ''}`);
  }
  async function dispensarDfv() {
    const caixa = raiz.querySelector('[data-dispensa]');
    if (caixa.hidden) { caixa.hidden = false; caixa.querySelector('input').focus(); return; }
    const motivo = String(caixa.querySelector('input').value || '').trim();
    if (!motivo) { NG.toast('Escreva o motivo da dispensa.', 'bad'); return; }
    await gravar({ dfv_dispensado: true, dfv_dispensa_motivo: motivo }, 'Consulta do DFV dispensada');
  }

  // ---------- viabilidade pelo portal + dados para o portal (prompt 27) ----------
  const FORMS_NO_CARTAO = ['viab', 'ref', 'pend_abrir', 'pend_adiar', 'pend_encerrar'];   // abrem dentro dos cartões, não na faixa do próximo passo
  const mostraCartoesPortal = (v) => ['0_qualificado', 'saida'].includes(v.status);
  const cepNumero = (v) => [NG.fmtCep(v.cep), v.numero || ''].filter(Boolean).join(' ').trim();

  // Pista do DFV numa frase (sem cor de alerta): nunca decide a venda.
  function pistaDfv(v) {
    const foto = v.dfv_particao ? NG.fmtDiaISO(v.dfv_particao).slice(0, 5) : '03/11';
    const fr = {
      viavel: 'Viável — a foto da Nio mostra porta livre neste endereço. O portal confirma.',
      viavel_predio: 'Viável prédio — o prédio é atendido; a unidade só o portal confirma.',
      sem_viabilidade: v.dfv_resultado === 'endereco_ocupado'
        ? 'Indica Nio no endereço — pode ser outra unidade ou cliente antigo; o portal confere a posse.'
        : 'Sem porta livre na foto — pode ter mudado; o portal decide.',
      nao_encontrado: 'Não achou o endereço — pode ser sem cobertura ou endereço fora da foto da Nio; o portal decide.',
    }[v.dfv_viabilidade];
    return { foto, txt: fr || (v.dfv_dispensado ? 'Dispensado pelo admin.' : 'Não consultado.') };
  }

  function cartaoViabilidade(v) {
    if (!mostraCartoesPortal(v)) return '';
    const r = v.nio_viab_resultado;
    const estado = r ? (NG.VIAB_NIO[r] || r) : 'Não consultado';
    const cls = r === 'viavel' ? (NG.portalViavel(v) ? 'cf-aprovada' : 'cf-pendente') : r ? 'cf-reprovada' : 'cf-pendente';
    const quem = v.nio_viab_por ? (d.usuarios.find((u) => u.id === v.nio_viab_por) || {}).nome : null;
    const quando = r && v.nio_viab_em ? `${NG.fmtDataHora(v.nio_viab_em)}${quem ? ` · ${quem}` : v.nio_viab_origem === 'manual' ? '' : ' · automático'}` : '';
    const pd = pistaDfv(v);
    const form = formAtivo === 'viab' ? FORMS.viab(v) : '';
    const fechada = v.status === 'saida';
    // 07/11: recolhido = uma linha com o status do portal; abre no clique ou quando o formulário do resultado está aberto.
    const aberto = abertos.has('c_viab') || formAtivo === 'viab';
    return `<section class="conf-card portal-card recolhe${aberto ? ' aberto' : ''}" aria-label="Viabilidade">
      <div class="cc-cab"><button type="button" class="cc-tog" data-f="cartao" data-c="c_viab" aria-expanded="${aberto}"><b>Viabilidade</b><span class="pill ${cls}">${esc(estado)}</span>${quando ? `<small>${esc(quando)}</small>` : ''}</button>${NG.dicaTxt(NG.ajuda.viab_portal)}</div>
      <div class="cc-corpo">
      ${r && r !== 'viavel' && !fechada ? '<span class="nota-campo">Sem viabilidade ou endereço não encontrado: tente variações de CEP, rua e número no portal antes de encerrar.</span>' : ''}
      ${!fechada && !form ? `<div class="conf-botoes">
        <a class="btn ${r === 'viavel' ? '' : 'btn-acc'}" href="${NG.PORTAL_PAP_NOVO_PEDIDO}" target="_blank" rel="noopener" data-f="consultar-portal" title="${esc(NG.ajuda.viab_consultar)}">Consultar no portal ↗</a>
        ${ehBO() ? NG.botaoOperador({ vendaId: v.id }, '⌖ Consultar pelo operador') : ''}
        <button type="button" class="btn" data-f="viab-form" title="${esc(NG.ajuda.viab_registrar)}">Registrar resultado</button></div>` : ''}
      ${form}
      <div class="pista-dfv" title="${esc(NG.ajuda.dfv_pista)}"><span>Pista do DFV (foto da Nio de ${esc(pd.foto)})</span> ${esc(pd.txt)}</div>
      </div>
    </section>`;
  }

  // Campos na ordem das etapas do Novo Pedido. [rótulo, valor, obrigatório, só conferência]
  function camposPortal(v) {
    const adics = d.adics.map((a) => `${(a.config_adicionais || {}).nome || '?'} × ${a.qtd}`).join(', ');
    return [
      ['Etapa 2 · Viabilidade', [
        ['CEP', v.cep ? NG.fmtCep(v.cep) : '', true],
        ['Número', v.numero || '', true],
        ['Complemento', v.complemento || '', false],
        ['Referência', v.ponto_referencia || '', true],
        ['Rua (conferir)', v.logradouro || '', false, true],
        ['Bairro (conferir)', v.bairro || '', false, true],
        ['Cidade (conferir)', [v.cidade, v.uf].filter(Boolean).join('/'), false, true],
      ]],
      ['Etapa 3 · Cliente', [
        [NG.soDigitos(v.cliente_cpf_cnpj).length === 14 ? 'CNPJ' : 'CPF', v.cliente_cpf_cnpj ? fmtDoc(v.cliente_cpf_cnpj) : '', true],
        ...(v.cliente_cpf_socio ? [['CPF do sócio (botão "CPF" ao lado do CNPJ)', fmtDoc(v.cliente_cpf_socio), true]] : []),   // 0525
        ['Nome (o portal traz da Receita — conferir)', v.cliente_nome || '', true, true],
      ]],
      ['Etapa 4 · Contato', [
        ['Telefone', v.cliente_whatsapp ? fmtTel(v.cliente_whatsapp) : '', true],
        ['E-mail', v.cliente_email || '', true],
      ]],
      ['Etapa 5 · Oferta', [
        ['Plano', v.plano_nome || '', true],
        ['Adicionais', adics || 'nenhum', false],
        ['Forma de pagamento', FORMAS[v.forma_pagamento] || '', true],
      ]],
      ['Etapa 7 · Agendamento', [
        ['Período preferido e observação', v.instalacao_preferencia || '', true],
      ]],
    ];
  }
  const FALTA = { CEP: 'o CEP', Número: 'o número', Referência: 'a referência', CPF: 'o CPF', CNPJ: 'o CNPJ', Telefone: 'o telefone', 'E-mail': 'o e-mail',
    Plano: 'o plano', 'Forma de pagamento': 'a forma de pagamento', 'Período preferido e observação': 'o período preferido' };
  const rotCurto = (rot) => rot.replace(/ \(.*\)$/, '');
  function textoPortal(v) {
    return camposPortal(v).flatMap(([, cs]) => cs.map(([rot, val]) => `${rotCurto(rot)}: ${val || '—'}`)).join('\n');
  }

  function cartaoPortal(v) {
    if (!mostraCartoesPortal(v)) return '';
    let i = 0;
    const secoes = camposPortal(v).map(([etapa, cs]) => `<div class="pp-etapa"><div class="f-sub">${esc(etapa)}</div>${cs.map(([rot, val, obrig, conf]) => {
      const idx = i++;
      const falta = !val && obrig;
      const valor = val ? `<span class="${conf ? 'apagado' : 'mono'}">${esc(val)}</span>` : falta ? `<span class="bad-txt">falta ${esc(FALTA[rotCurto(rot)] || rotCurto(rot).toLowerCase())}</span>` : '<span class="apagado">—</span>';
      const extra = rot === 'Referência' && v.status !== 'saida' && formAtivo !== 'ref' ? ` <button type="button" class="btn btn-sm" data-f="ref-form">${val ? 'Editar' : 'Registrar'}</button>` : '';
      return `<div class="pp-linha${falta ? ' falta' : ''}"><span class="pp-rot">${esc(rot)}</span><span class="pp-val">${valor}${extra}</span>
        ${val ? `<button type="button" class="btn btn-sm pp-copiar" data-f="copiar-campo" data-i="${idx}" aria-label="Copiar ${esc(rotCurto(rot))}" title="Copiar ${esc(rotCurto(rot))}">⧉</button>` : '<span></span>'}</div>`;
    }).join('')}</div>`).join('');
    const faltam = camposPortal(v).flatMap(([, cs]) => cs).filter(([, val, obrig]) => obrig && !val).length;
    // 07/11: recolhido por padrão (status + "Copiar tudo" na linha); abre no clique ou ao editar a referência.
    const aberto = abertos.has('c_portal') || formAtivo === 'ref';
    return `<section class="conf-card portal-card recolhe${aberto ? ' aberto' : ''}" aria-label="Dados para o portal PAP">
      <div class="cc-cab"><button type="button" class="cc-tog" data-f="cartao" data-c="c_portal" aria-expanded="${aberto}"><b>Dados para o portal PAP</b>${faltam ? `<span class="pill cf-reprovada">${faltam} ${faltam === 1 ? 'falta' : 'faltam'}</span>` : '<span class="pill cf-aprovada">completo</span>'}</button>${NG.dicaTxt(NG.ajuda.portal_dados)}
        <button type="button" class="btn btn-sm" data-f="copiar-tudo" title="Um campo por linha, &quot;Rótulo: valor&quot;. O que falta vai como &quot;—&quot;.">Copiar tudo</button></div>
      <div class="cc-corpo">
      ${secoes}
      ${formAtivo === 'ref' ? FORMS.ref(v) : ''}
      <span class="nota-campo">"Copiar tudo": um campo por linha, "Rótulo: valor". O que falta vai como "—".</span>
      </div>
    </section>`;
  }

  // Só o fato vai para eventos_venda (quem e quando) — nunca o conteúdo copiado. No máximo 1 registro a cada 10 min por venda.
  let ultimaCopia = { id: null, em: 0 };
  async function registrarCopia(oQue) {
    if (ultimaCopia.id === d.v.id && Date.now() - ultimaCopia.em < 600000) return;
    ultimaCopia = { id: d.v.id, em: Date.now() };
    const { error } = await NG.sb.from('eventos_venda').insert({ venda_id: d.v.id, tipo: 'portal_dados_copiados', detalhe: { o_que: oQue } });
    if (error) { ultimaCopia = { id: null, em: 0 }; console.warn('portal_dados_copiados', error.message); }   // 07/12: tenta de novo na próxima cópia
  }
  async function copiar(texto, ok) {
    try { await navigator.clipboard.writeText(texto); NG.toast(ok, 'ok'); return true; } catch (e) { NG.toast('Não deu para copiar — selecione e copie à mão.', 'bad'); return false; }
  }

  // ---------- desenho ----------
  const DESTINOS = [['0_qualificado', 'Lead qualificado'], ['2_aguardando_instalacao', 'Ativação/Agenda'],
    ['3_instalado', 'Instalada'], ['saida', 'Saída']];   // só admin (menu ⋯); ativo vem do OSAB

  // 0186 — selo Meta na venda: ✓ a Meta recebeu o Purchase · ✗ o envio falhou (avisar o Claude Code, NÃO reenviar à mão)
  // · ⏳ está na fila (o envio roda de 5 em 5 min) · — não veio de anúncio, ou é anterior à 0186 (sem backfill).
  function seloMeta(m) {
    if (!m) return '';
    const T = {
      enviado:    ['✓', 'ok',   'A Meta recebeu esta venda (evento Purchase).'],
      erro:       ['✗', 'bad',  'O envio à Meta falhou depois de 3 tentativas. Avisar o Claude Code; não reenviar à mão.'],
      pendente:   ['⏳', '',    'Na fila para a Meta — o envio roda de 5 em 5 min.'],
      sem_clique: ['—', 'dim',  'A conversa não trouxe o id do clique do anúncio: não há o que enviar à Meta.'],
      sem_anuncio:['—', 'dim',  'Não há anúncio ligado a esta venda: a conversa não trouxe o clique de nenhum anúncio. Nada a enviar à Meta.'],
      anterior:   ['—', 'dim',  'Venda anterior à ligação com a Meta (13/11): não há envio retroativo.'],
      sem_evento: ['!', 'bad',  'Veio de anúncio e deveria ter gerado evento, mas não gerou. Avisar o Claude Code.'],
    };
    const t = T[m.meta_status];
    if (!t) return '';
    const anun = m.ad_nome || m.ad_id;
    return ` · <span class="selo-meta ${t[1]}" title="${esc(t[2])}${anun ? ` Anúncio: ${anun}.` : ''}">Meta ${t[0]}</span>`;
  }

  // 25/11 (Ricardo: "colocar um selo na Ficha do cliente de que a venda foi reconhecida") — selo Nio: o que a OSAB importada
  // diz desta venda. Só leitura dos campos que aplicar_osab grava (nio_osab_em, nio_situacao, nio_venda_valida); sem chamada nova.
  function seloNio(v) {
    const dia = (x) => (x ? NG.fmtDiaISO(String(x).slice(0, 10)) : '');
    const sit = String(v.nio_situacao || '').trim();
    let t;
    if (v.nio_osab_em) {
      const lida = `Lida na OSAB em ${dia(v.nio_osab_em)}.`;
      if (v.nio_venda_valida === false) t = ['✗ venda inválida', 'bad', `A Nio marcou esta venda como inválida na OSAB: risco de estorno. ${lida}`];
      else if (/^(Cancelado|Em Cancelamento|Reprovado|Draft-)/.test(sit)) t = [`✗ ${sit}`, 'bad', `Na OSAB a Nio mostra esta venda como "${sit}". ${lida}`];
      else if (sit === 'Concluído') t = ['✓ reconhecida', 'ok', `Reconhecida pela Nio: OS concluída na OSAB${v.instalado_em ? `, instalada em ${dia(v.instalado_em)}` : ''}. É essa confirmação que libera a comissão do parceiro. ${lida}`];
      else t = [`⏳ ${sit || 'sem situação'}`, '', `Na OSAB a venda aparece como "${sit || 'sem situação'}": ainda não foi concluída. ${lida}`];
    } else if (['3_instalado', '4_ativo_provisorio', '5_comissao_firme'].includes(v.status)) {
      t = ['— fora da OSAB', 'dim', 'A instalação foi marcada no NIOGEN, mas esta venda ainda não apareceu numa OSAB importada (Configurações › Importação).'];
    } else return '';
    return ` · <span class="selo-meta ${t[1]}" title="${esc(t[2])}">Nio ${esc(t[0])}</span>`;
  }

  // 25/11 (0407) — selo Fatura: a fatura em aberto da Nio mais atrasada desta venda (lida no Dashboard, 1x/dia).
  // Vencida = vermelho; a vencer = neutro com a data. Sem fatura em aberto, sem selo. Inadimplência não estorna (contrato).
  function seloFatura(fs) {
    const f = Array.isArray(fs) && fs.length ? fs[0] : null;
    if (!f) return '';
    const dia = f.vencimento ? NG.fmtDiaISO(f.vencimento).slice(0, 5) : '—';
    const atraso = Number(f.dias_atraso || 0);
    const lida = f.lido_em ? ` Lida no Dashboard da Nio em ${NG.fmtDiaISO(String(f.lido_em).slice(0, 10))}.` : '';
    const t = atraso > 0
      ? [`✗ ${atraso} d em atraso`, 'bad', `${f.indicador || 'Fatura'} em aberto, venceu em ${dia}: ${atraso} dia(s) de atraso. Falar com o cliente antes do D+5 (régua de pagamento).${lida}`]
      : [`⏳ vence ${dia}`, '', `${f.indicador || 'Fatura'} em aberto, vence em ${dia}.${fs.length > 1 ? ` (+${fs.length - 1} em aberto)` : ''}${lida}`];
    return ` · <span class="selo-meta ${t[1]}" title="${esc(t[2])}">Fatura ${esc(t[0])}</span>`;
  }

  function cabecalho(v) {
    const ehAdmin = (NG.usuario || {}).perfil === 'admin';
    const atual = NG.etapaDe(v).id;
    const ops = DESTINOS.filter(([st]) => NG.etapaDe(st).id !== atual);
    const ref = v.origem_ref && !/^mari:/i.test(v.origem_ref) ? ` · ${v.origem_ref}` : '';
    const linha2 = [[v.bairro, v.cidade].filter(Boolean).join(' · '), NG.origemTxt(v) + ref].filter(Boolean).join(' · ');
    const menu = [
      d.chatwoot ? `<a role="menuitem" href="${esc(d.chatwoot)}" target="_blank" rel="noopener">Conversa no Chatwoot ↗</a>` : '',
      v.cliente_whatsapp ? '<button type="button" role="menuitem" data-f="copiar-tel">Copiar telefone</button>' : '',
      d.conversaId ? `<a role="menuitem" href="mari.html?conversa=${esc(d.conversaId)}">Ver na tela Mari</a>` : '',
      `<a role="menuitem" href="vendas.html?vista=quadro&amp;etapa=${esc(atual)}">Ver no Funil (Quadro)</a>`,
      modo !== 'pagina' ? `<a role="menuitem" href="venda.html?id=${esc(v.id)}" target="_blank" rel="noopener">Abrir em página cheia ↗</a>` : '',
      // 0089: a etapa só anda pelo botão. "Mover para…" fica só para o admin corrigir à mão (as travas do banco valem igual).
      ehAdmin ? `<span class="f-menu-sep" role="separator">Admin · mover para</span>${ops.map(([st, nome]) => `<button type="button" role="menuitem" data-f="mover" data-st="${st}">${esc(nome)}</button>`).join('')}` : '',
    ].filter(Boolean).join('');
    return `<header class="f-cab">
      ${modo === 'pagina' ? '<a class="voltar" href="vendas.html">← Funil de vendas</a>' : ''}
      <div class="f-linha1"><div class="f-nome"><h2>${esc(v.cliente_nome)}</h2>${linhaPlano(d.nomeCurto || v.plano_nome, v.valor_mensal, v.forma_pagamento)}${seloData(v)}</div>
        <div class="f-ctl">${botaoVoltar()}<div class="f-menu"><button type="button" class="btn f-mais" data-f="menu" aria-haspopup="menu" aria-expanded="false" aria-label="Mais ações">⋯</button>
          <div class="f-menu-lista" role="menu" hidden>${menu}</div></div>
        ${modo !== 'pagina' ? '<button type="button" class="g-fechar" data-f="fechar" aria-label="Fechar a ficha">×</button>' : ''}</div></div>
      <div class="f-local">${linkConversa()}${chipsConversa(d.convInfo)}<span class="f-local-txt">${esc(linha2 || '—')}</span>${seloNio(v)}${seloFatura(d.faturas)}${seloMeta(d.meta)}</div>
    </header>`;
  }

  // ---------- 10/11 (Prompt_pendencia_some_ao_responder, Parte 2): ficha mais leve — nada sai, muda o lugar e o peso ----------
  const FORMA_TXT = { cartao: 'cartão', boleto: 'boleto', debito: 'débito em conta', debito_automatico: 'débito automático', pix: 'Pix' };
  // Plano embaixo do nome, em letra menor: "nome do plano · R$ valor · forma". Sem plano, não mostra.
  function linhaPlano(nome, valor, forma) {
    if (!nome) return '';
    const p = [nome, valor != null && Number(valor) ? NG.fmtMoeda(valor) : null, forma ? FORMA_TXT[forma] || String(forma).replace(/_/g, ' ') : null].filter(Boolean);
    return `<p class="f-plano">${esc(p.join(' · '))}</p>`;
  }
  const ICO_CAL = '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>';
  const periodoTxt = (v) => (v.instalacao_turno === 'tarde' || (v.instalacao_turno !== 'manha' && periodoDe(v.instalacao_agendada_para) === '13:00') ? 'tarde' : 'manhã');
  const dataCurta = (x) => `${NG.fmtDiaSemana(x)} ${NG.fmtData(x)}`.toLowerCase();
  // 0323 (Ricardo, 19/11, caso Queroly): Situação do agendamento da Nio no dia da visita — Sem técnico → Técnico definido → A caminho
  // → Instalando → Concluída, com a hora em que cada uma foi vista (o operador lê a cada 15 min). Cancelada fica vermelha.
  const AGENDA_PASSOS = [['Não atribuído', 'Sem técnico'], ['Atribuído', 'Técnico definido'], ['Em deslocamento', 'A caminho'], ['Em execução', 'Instalando'], ['Concluído com sucesso', 'Concluída']];
  function agendaDoDia(v) {
    const tri = (d.osTrilha || []).filter((l) => l.status_agendamento);
    if (!tri.length) return null;
    const dia = String(tri[0].agendamento_data || '').slice(0, 10);
    return { dia, linhas: tri.filter((l) => String(l.agendamento_data || '').slice(0, 10) === dia).slice().reverse(), atual: tri[0].status_agendamento, janela: tri[0].janela };
  }
  function trilhaAgenda(v) {
    const a = agendaDoDia(v);
    if (!a || v.instalado_em) return '';
    const norm = (s) => String(s || '').trim().toLowerCase();
    const viu = {};
    a.linhas.forEach((l) => { const k = norm(l.status_agendamento); if (!viu[k]) viu[k] = l.lido_em; });
    const hojeTxt = a.dia === NG.diaSP() ? 'hoje' : NG.fmtData(`${a.dia}T12:00:00-03:00`);
    if (norm(a.atual) === 'agendamento cancelado') {
      return linha('Agenda na Nio', `<span class="bad-txt">⚠ visita de ${esc(hojeTxt)} cancelada pela Nio · vista às ${esc(NG.fmtHora(viu['agendamento cancelado']))} — ligar e remarcar</span>`);
    }
    const iAtual = AGENDA_PASSOS.findIndex(([t]) => norm(t) === norm(a.atual));
    const passos = AGENDA_PASSOS.map(([t, nome], i) => {
      const h = viu[norm(t)];
      const cls = i === iAtual ? 'warn-txt' : h ? 'ok-txt' : '';
      return `<span class="${cls}">${i === iAtual ? '● ' : h ? '✓ ' : '○ '}${esc(nome)}${h ? ` ${esc(NG.fmtHora(h))}` : ''}</span>`;
    }).join(' → ');
    const outro = iAtual < 0 ? ` · <span class="warn-txt">${esc(a.atual)}</span>` : '';
    return linha(`Agenda na Nio · ${hojeTxt}${a.janela ? ` · ${a.janela}` : ''}`, passos + outro);
  }
  // Data logo de cara: agendada (azul) ou instalada (verde). Sem data, nada.
  function seloData(v) {
    if (v.instalado_em) return `<span class="f-data ok">${ICO_CAL}Instalada em ${esc(NG.fmtData(v.instalado_em))}</span>`;
    if (v.instalacao_agendada_para && v.status !== 'saida') return `<span class="f-data">${ICO_CAL}Instalação agendada · ${esc(dataCurta(v.instalacao_agendada_para))} · ${esc(periodoTxt(v))}</span>`;
    return '';
  }
  // Status da conversa ao lado da pílula "💬 Conversa · #nº" (Aberta · dono · janela), no mesmo tamanho pequeno.
  function chipsConversa(cv) {
    if (!cv || !cv.chatwoot_conversation_id) return d.conversaId ? '' : '<span class="f-chip">sem conversa</span>';
    const dono = donoConversa(cv);
    return `<span class="f-chip">${cv.chatwoot_status === 'resolved' ? 'Resolvida' : 'Aberta'}</span><span class="f-chip">${dono.html}</span><span class="f-chip">Janela ${esc(janelaTxt(cv))}</span>`;
  }
  // Régua de 5 passos numa linha (mesma largura): ícone + nome e, embaixo, o detalhe. Ordem da jornada.
  function regua(passos) {
    return `<ol class="f-regua" aria-label="Passos da venda">${passos.map((p) => `<li class="f-rp ${p.s}"><span class="f-rp-t"><i aria-hidden="true">${p.s === 'ok' ? '✓' : p.s === 'x' ? '✕' : p.s === 'wa' ? '⚠' : '○'}</i>${esc(p.nome)}</span><small class="f-rp-d${p.azul ? ' azul' : ''}" title="${esc(p.d || '')}">${esc(p.d || '—')}</small></li>`).join('')}</ol>`;
  }
  function passosVenda(v) {
    const viab = v.nio_viab_resultado;
    // 01/12 (Ricardo: "Aguardando retorno do form (CEP e número)" gravado na jornada): formulário de liberação enviado à Nio
    const formV = !NG.portalViavel(v) && liberacaoEspera();
    const pViab = NG.portalViavel(v) ? { s: 'ok', d: 'portal · ok' }
      : formV ? { s: 'wa', d: `${FORM_ROT} · enviado ${NG.fmtData(formV.desde)}` }
      : ['sem_viabilidade', 'nao_encontrado', 'posse'].includes(viab) ? { s: 'wa', d: (NG.VIAB_NIO[viab] || viab).toLowerCase() }
      : { s: 'no', d: '' };
    const bio = v.biometria_status;
    // 01/12 (Ricardo: "o status do GED… sempre dentro da jornada o status real: se foi enviado, ou pendente se ainda não"):
    // o envio vem do GED360 (andamento, lido a cada 5 min) ou do link gravado na venda; sem envio, "pendente · link não enviado".
    const ag = (d && !d.soConversa && d.andamento) || {};
    const bioEnv = ag.bio_envio || v.biometria_link_enviado_em;
    const gedTxt = ag.bio_resultado ? ` · GED360: ${String(ag.bio_rotulo || ag.bio_resultado).toLowerCase()}` : '';
    const pBio = bio === 'validada' && /^empresa/.test(v.biometria_dispensa_motivo || '') ? { s: 'ok', d: 'empresa não faz biometria' }
      : bio === 'validada' && v.biometria_dispensada_em ? { s: 'ok', d: `dispensada pela Nio ${NG.fmtData(v.biometria_dispensada_em)}` }
      : bio === 'validada' ? { s: 'ok', d: v.biometria_validada_em ? `validada ${NG.fmtData(v.biometria_validada_em)}` : 'validada' }
      : bio === 'com_risco' ? { s: 'wa', d: `com risco${gedTxt}` }
      : bioEnv ? { s: 'no', d: `link enviado ${NG.fmtDataHora(bioEnv)}${gedTxt || ' · aguardando o cliente'}`, azul: true }
      : { s: 'no', d: `pendente · link não enviado${['aprovado', 'so_cartao'].includes(v.credito_resultado) ? '' : ' (depois do crédito)'}` };   // 0247: a biometria vem antes da OS
    const pendNio = v.nio_pendencia_cod || v.nio_pendencia_desc;
    // 15/11 (revisão dos fluxos, F2/F7): o motivo da Saída vem da venda, do lead ou do texto do cancelamento da Nio (OSAB:
    // "Nio: …" — a venda não passou pela Saída manual e o saida_motivo fica vazio).
    const saiu = v.status === 'saida';
    const sm = !saiu ? null : v.saida_motivo || (d.lead && d.lead.saida_motivo) || (/^Nio:/.test(String(v.motivo_saida || '')) ? 'nio_cancelou' : null);
    const agH = !v.instalado_em ? agendaDoDia(v) : null;
    const agHoje = agH && agH.dia === NG.diaSP() ? agH : null;   // 0323
    const credH = v.credito_resultado === 'pendente' && v.credito_em ? Math.floor((Date.now() - new Date(v.credito_em)) / 3600000) : null;
    const pInst = v.cancelada_apos_instalar_em ? { s: 'x', d: `cancelada pela Nio depois de instalar · ${NG.fmtData(v.cancelada_apos_instalar_em)}` }
      : v.instalado_em ? { s: 'ok', d: NG.fmtData(v.instalado_em) }
      : d.lead && d.lead.status === 'aguarda_cartao' ? { s: 'wa', d: 'aguardando o cadastro do cartão' }
      : pendNio ? { s: 'wa', d: `pendência Nio${v.nio_pendencia_cod ? ' ' + v.nio_pendencia_cod : ''}` }
      : agHoje && /cancelado/i.test(agHoje.atual) ? { s: 'wa', d: 'visita cancelada pela Nio' }
      : agHoje ? { s: 'no', d: `hoje · ${(AGENDA_PASSOS.find(([t]) => t.toLowerCase() === String(agHoje.atual).trim().toLowerCase()) || [0, agHoje.atual])[1].toLowerCase()}`, azul: true }
      : v.instalacao_agendada_para ? { s: 'no', d: `${dataCurta(v.instalacao_agendada_para)} · ${periodoTxt(v)}`, azul: true }
      : { s: 'no', d: '' };
    return [
      { nome: 'Viabilidade', ...pViab },
      // 0111: o 2º passo é o crédito (o nº do pedido = a OS, no 4º passo).
      // 15/11 (Ricardo, caso Lucas: "o crédito não deveria ficar vermelho?"): venda em Saída mostra em vermelho a etapa onde parou.
      { nome: 'Crédito', ...(saiu && (sm === 'credito_negado' || v.credito_resultado === 'negado') ? { s: 'x', d: 'negado · saída' }
        : ['aprovado', 'so_cartao'].includes(v.credito_resultado) ? { s: 'ok', d: NG.CREDITO[v.credito_resultado] }
        : v.credito_resultado === 'negado' ? { s: 'x', d: 'negado · outro CPF?' }   // 20/11: negado = vermelho
        : v.credito_resultado === 'pendente' ? { s: 'wa', d: credH == null ? 'pendente' : credH >= 24 ? `pendente há ${credH} h · cobrar a Nio` : `pendente há ${credH} h` }
        : v.nio_pedido && !v.nio_os ? { s: 'ok', d: 'pedido gravado' } : { s: 'no', d: '' }) },
      // 0247 (Ricardo, 16/11): a biometria aprovada vem ANTES da OS.
      { nome: 'Biometria', ...(saiu && sm === 'reprovado_biometria' ? { s: 'x', d: 'reprovada · saída' } : pBio) },
      // F7: OS cancelada pela Nio não fica verde
      { nome: 'Pedido (OS)', ...(saiu && sm === 'nio_cancelou' && v.nio_os ? { s: 'x', d: `nº ${v.nio_os} · cancelada pela Nio` } : { s: v.nio_os ? 'ok' : 'no', d: v.nio_os ? `nº ${v.nio_os}` : '' }) },
      { nome: 'Instalação', ...(saiu && sm === 'nio_nao_instalou' ? { s: 'x', d: 'a Nio não instalou · saída' }
        : saiu && sm === 'nio_cancelou' && !v.nio_os ? { s: 'x', d: 'cancelada pela Nio · saída' } : pInst) },
    ];
  }
  // Próximo passo: TODO quadro nasce recolhido e com a mesma altura (rótulo + uma linha); clique expande as ações.
  let passoAberto = new Set();
  function quadroPasso(k, cls, rot, txt, corpo, forcar) {
    const aberto = !!corpo && (forcar || passoAberto.has(k));
    return `<section class="f-prox f-pp ${cls}${aberto ? ' aberto' : ''}" aria-label="Próximo passo">
      <button type="button" class="f-pp-cab" data-f="passo" data-k="${esc(k)}" aria-expanded="${aberto}" title="${esc(txt)}"${corpo ? '' : ' disabled'}>
        <span class="f-rot f-pp-rot"><span>${esc(rot)}</span>${corpo ? `<span aria-hidden="true">${aberto ? '▾' : '▸'}</span>` : ''}</span><b>${esc(txt || '—')}</b></button>
      ${aberto ? `<div class="f-pp-corpo">${corpo}</div>` : ''}</section>`;
  }
  // Estorno: o que já foi conferido (travas do contrato). Com trava, chip vermelho com o motivo.
  function linhaEstorno(falhas, conferidos) {
    return `<div class="f-st-g"><span class="f-rot">ESTORNO</span>${falhas.length ? falhas.map((x) => `<span class="f-chip bad">✕ ${esc(x)}</span>`).join('')
      : `<span class="f-chip ok" title="${esc(`Conferido: ${conferidos}`)}">✓ sem risco</span><span class="f-st-nota">${esc(conferidos)}</span>`}</div>`;
  }
  const MES_CURTO = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
  const partesSP = (x) => { const s = NG.diaSP(x); return { a: Number(s.slice(0, 4)), m: Number(s.slice(5, 7)), dia: Number(s.slice(8, 10)) }; };
  const mesAno = (a, m) => { const mm = ((m - 1) % 12 + 12) % 12; const aa = a + Math.floor((m - 1) / 12); return `${MES_CURTO[mm]}/${String(aa).slice(2)}`; };
  // Previsão do ciclo da comissão (config_regras.comissao_ciclo_regra — placeholder até a Nio confirmar; sempre "previsão").
  function cicloPrevisto(base) {
    const r = d.cicloRegra;
    if (!base || !r) return null;
    const p = partesSP(base);
    const corte = Number(r.corte_dia) || 15;
    return p.dia <= corte ? `${r.rotulo_ate_corte || '2ª quinz.'} ${mesAno(p.a, p.m)}` : `${r.rotulo_depois || '1ª quinz.'} ${mesAno(p.a, p.m + 1)}`;
  }
  // Comissão de relance (admin e backoffice): um chip por fato. O quadro detalhado continua em "Mais detalhes".
  function linhaComissao(v) {
    if (!ehBO() || v.status === 'saida' || (v.comissao_prevista == null && v.comissao_paga == null)) return '';
    const m = NG.fmtMoeda;
    const c = [];
    if (v.comissao_paga != null) {
      c.push(`<span class="f-chip ok">✓ paga ${esc(m(v.comissao_paga))}</span>`);
      if (v.ciclo_pago) c.push(`<span class="f-chip">ciclo ${esc(v.ciclo_pago)}</span>`);
      const k = d.concil;
      if (k && k.situacao === 'bate') c.push('<span class="f-chip ok">conciliação · bate</span>');
      else if (k && k.situacao === 'falta_nio') c.push('<span class="f-chip bad">falta na Nio</span>');
      else if (k && k.situacao === 'diferenca') {
        const ate = k.contestar_ate ? NG.fmtData(k.contestar_ate) : null;
        const perto = k.contestar_ate && (new Date(k.contestar_ate) - Date.now()) / 86400000 <= 15;
        c.push(`<span class="f-chip ${perto ? 'bad' : 'wa'}">⚠ diferença ${esc(m(k.diferenca))}${ate ? ` · contestar até ${esc(ate)}` : ''}</span>`);
      } else c.push('<span class="f-st-nota">conciliação: aguardando o extrato da Nio</span>');
    } else {
      c.push(`<span class="f-chip">prevista ${esc(m(v.comissao_prevista))}</span>`);
      const ciclo = cicloPrevisto(v.instalado_em || v.instalacao_agendada_para);
      if (ciclo) c.push(`<span class="f-chip info" title="Regra do ciclo ainda não confirmada pela Nio">previsão: ciclo ${esc(ciclo)}</span>`);
      c.push('<span class="f-st-nota">aguardando o extrato da Nio</span>');
    }
    if (Number(v.estorno_previsto || 0)) c.push(`<span class="f-chip bad">estorno ${esc(m(v.estorno_previsto))} · desconta no próximo ciclo</span>`);
    if (Number(v.bonus_m10_potencial || 0)) {
      const base = v.ativado_em || v.instalado_em;
      const p = base ? partesSP(base) : null;
      c.push(`<span class="f-st-nota">M-10 ${esc(m(v.bonus_m10_potencial))}${p ? ` · previsto ${esc(mesAno(p.a, p.m + 10))}` : ' · potencial'}</span>`);
    }
    return `<div class="f-st-g"><span class="f-rot">COMISSÃO</span>${c.join('')}</div>`;
  }
  // As 10 bolinhas das faturas (M-10) — a mesma regra da Adimplência (NG.faturasBolas). Sem extrato: contorno, nunca exemplo.
  function linhaFaturas(v) {
    if (!v.instalado_em || v.status === 'saida') return '';
    const fat = Array.isArray(d.faturas) ? d.faturas : [];
    const bolas = NG.faturasBolas(fat);
    if (!fat.length) {
      return `<div class="f-st-g"><span class="f-rot">FATURAS</span>${NG.faturasBolinhas(bolas, 'Faturas ainda não chegaram')}<span class="f-st-nota">aguardando o extrato da Nio</span></div>`;
    }
    const pagas = bolas.filter((b) => b.e.cls === 'paga').length;
    const base = v.ativado_em || v.instalado_em;
    const p = partesSP(base);
    const m10 = Number(v.bonus_m10_potencial || 0) ? ` · bônus M-10 ${NG.fmtMoeda(v.bonus_m10_potencial)} apurado em ${mesAno(p.a, p.m + 10)}` : '';
    return `<div class="f-st-g"><span class="f-rot">FATURAS</span>${NG.faturasBolinhas(bolas)}<span class="f-st-nota">${esc(`${pagas}/${NG.N_FATURAS} pagas${m10}`)}</span></div>`;
  }
  // Modo foco do Live: "← Lista" no cabeçalho da ficha (a tela diz o que fazer).
  let voltarFn = null;
  let largo = false;
  const botaoVoltar = () => (voltarFn && modo === 'lado' ? '<button type="button" class="btn btn-sm f-voltar" data-f="voltar-lista" title="Volta para a lista (Esc)">← Lista</button>' : '');

  // ---------- conversa da Mari (orelha à esquerda da ficha, 07/11) ----------
  // Só para quem lê mari_conversas (admin/backoffice): sem conversaId, sem orelha. Mesmos balões da tela Mari, só texto.
  function barraConversa(info) {
    if (!d.conversaId) return '';
    const cv = d.convInfo || info || {};
    const dono = donoConversa(cv);
    const st = cv.chatwoot_status === 'resolved' ? 'resolvida' : 'aberta';
    const n = d.nMsgs != null ? `${d.nMsgs} ${d.nMsgs === 1 ? 'mensagem' : 'mensagens'} · ` : '';
    return `<button type="button" class="f-convbar${convAberta ? ' on' : ''}" data-f="conversa" aria-expanded="${convAberta}">
      <span class="f-cb-ico" aria-hidden="true">💬</span><span class="f-cb-txt"><b>Conversa no WhatsApp</b><small>${esc(n)}${esc(st)} · ${dono.html}</small></span>
      <span class="f-cb-acao">${convAberta ? 'fechar' : 'abrir ⟵'}</span></button>`;
  }
  function painelConversa() {
    if (!d.conversaId || hostConversa) return '';
    return `<section class="f-conv" id="f-conv" aria-label="Conversa"${convAberta ? '' : ' hidden'}><div class="f-conv-host"></div></section>`;
  }
  function montarConversaInterna() {
    const host = raiz.querySelector('.f-conv-host');
    if (!host || !convAberta) { if (cvComp && !convAberta) { cvComp.destruir(); cvComp = null; } return; }
    if (cvComp && cvComp.id === d.conversaId && host.firstChild) return;
    if (cvComp) cvComp.destruir();
    cvComp = NGConversa.montar(host, { conversaId: d.conversaId, nome: d.v ? d.v.cliente_nome : null, rotuloFechar: '× Fechar',
      aoFechar: () => { convAberta = false; render(); }, gravar: gravarDoChat(), aoMudar: (r) => recarregar({ quieto: !!(r && r.eco) }) });
  }
  // 12/11 (Ricardo: "na Live a conversa volta para o topo o tempo todo"): o redesenho tira o nó da conversa do DOM e
  // o devolve — e o navegador zera a rolagem de quem sai do DOM. Lê a rolagem ANTES do innerHTML e devolve depois:
  // quem estava no fim continua no fim (inclusive com mensagem nova); quem subiu para ler fica onde estava.
  // 13/11 (Ricardo: "o destino também na ficha da venda"): destino e etapa da conversa que gerou a venda (0147).
  function linhaFunilVenda() {
    const cv = d && d.convInfo;
    if (!cv || !cv.funil_etapa) return '';
    const fn = d.fnome || { etapa: {}, destino: {} };
    const dest = cv.funil_destino && cv.funil_destino !== 'em_andamento'
      ? `${cv.funil_destino === 'instalada' ? '✅' : '⛔'} Destino: <b>${esc(fn.destino[cv.funil_destino] || cv.funil_destino)}</b>${cv.funil_detalhe ? ` (${esc(cv.funil_detalhe)})` : ''} · `
      : 'Destino: <b>em andamento</b> · ';
    return `<div class="f-funil-linha">${dest}Etapa: <b>${esc(fn.etapa[cv.funil_etapa] || cv.funil_etapa)}</b></div>`
      + (cv.funil_alerta ? `<div class="f-funil-linha warn">⚠ ${esc(NG.FUNIL_ALERTA[cv.funil_alerta] || cv.funil_alerta)}</div>` : '');
  }
  function guardarRolagemConv(vivo) {
    const m = vivo && vivo.querySelector('[data-msgs]');
    if (!m) return () => {};
    const noFim = m.scrollHeight - m.scrollTop - m.clientHeight < 60;
    const topo = m.scrollTop;
    return () => { m.scrollTop = noFim ? m.scrollHeight : topo; };
  }
  function reporConversa(vivo, foco, devolverRolagem) {
    const host = raiz.querySelector('.f-conv-host');
    if (vivo && host && cvComp && cvComp.id === d.conversaId) {
      host.appendChild(vivo);
      if (devolverRolagem) devolverRolagem();
      if (foco && vivo.contains(foco)) foco.focus({ preventScroll: true });   // mover o nó tira o cursor da caixa: devolve
      return;
    }
    if (cvComp) { cvComp.destruir(); cvComp = null; }
    montarConversaInterna();
  }
  function abrirConversa() {
    if (modo === 'cheia') { if (cvCheia) cvCheia.focar(); return; }
    if (hostConversa) { hostConversa({ conversaId: d.conversaId, nome: d.v ? d.v.cliente_nome : (d.conv && d.conv.nome), aoMudar: (r) => recarregar({ quieto: !!(r && r.eco) }) }); return; }
    convAberta = true;
    render();
  }
  // Esc fecha primeiro a conversa, depois a ficha (captura antes do Esc da gaveta).
  window.addEventListener('keydown', (ev) => {
    if (ev.key !== 'Escape' || !convAberta || !d || hostConversa || document.querySelector('dialog[open]') || document.querySelector('.dica-pop')) return;
    ev.stopPropagation();
    convAberta = false;
    render();
  }, true);

  // Dono da conversa com ícone de traço: robô = Mari, pessoa = humano (o nome; "você" só quando é você).
  const ICO_ROBO = '<svg class="ico-dono" viewBox="0 0 16 16" aria-hidden="true"><rect x="3" y="5" width="10" height="8" rx="2"/><path d="M8 2v3M6 9h0M10 9h0"/></svg>';
  const ICO_PESSOA = '<svg class="ico-dono" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="5" r="2.5"/><path d="M3 14c0-2.8 2.2-4.5 5-4.5s5 1.7 5 4.5"/></svg>';
  function donoConversa(cv) {
    const eu = ((NG.usuario || {}).nome || '').trim();
    if (!cv || !cv.chatwoot_conversation_id) return { tipo: null, html: 'sem conversa' };
    if (cv.nao_contatar) return { tipo: null, html: 'não contatar' };
    // 0091: assumida vale mesmo com a conversa resolvida (o Chatwoot sincroniza depois).
    if (cv.chatwoot_agente) return { tipo: 'pessoa', html: `${ICO_PESSOA} ${esc(cv.chatwoot_agente === eu ? 'você' : cv.chatwoot_agente)}` };
    if (cv.humano_atribuido) return { tipo: 'pessoa', html: `${ICO_PESSOA} time (assumida)` };
    if (cv.chatwoot_status === 'resolved') return { tipo: 'mari', html: `${ICO_ROBO} sem dono (a Mari volta se o cliente escrever)` };
    if (cv.chatwoot_time) return { tipo: 'time', html: `${ICO_PESSOA} time backoffice` };
    return { tipo: 'mari', html: `${ICO_ROBO} Mari atendendo` };
  }
  const NIVEL_ROT = { agora: 'PRÓXIMO PASSO · AGORA', hoje: 'PRÓXIMO PASSO · HOJE', espera: 'PRÓXIMO PASSO · AGUARDANDO', ok: 'PRÓXIMO PASSO · NADA A FAZER', fora: 'FORA DA JORNADA' };
  const NIVEL_CLS = { agora: 'bad', hoje: 'warn', espera: 'espera', ok: 'ok', fora: 'dim' };
  // O que o NIOGEN faz sozinho em cada botão (o texto que aparece embaixo do botão).
  const SOZINHO = {
    assumir: 'atribui a você no Chatwoot, cala a Mari e para a cadência.',
    viabilidade: 'nota no Chatwoot. Sem viabilidade: tente variações de CEP/rua/nº ou abra a pendência "Nio confirma".',
    pedido: 'etiqueta biometria-pendente · nota · avisa o cliente do link da biometria.',
    credito: 'nota no Chatwoot. Aprovado: o próximo passo é gravar a OS e a agenda do portal. Negado: pede outro CPF ao cliente e abre a pendência.',
    biometria: 'Validada (pelo GED360 ou aqui): tira a etiqueta biometria-pendente e deixa nota; o próximo passo é a OS no portal.',
    os: 'nota no Chatwoot · a venda conta · o robô lê a agenda na Consulta OS e grava sozinho · no cartão, a Mari avisa do cadastro do cartão.',
    agendar: 'etiqueta instalacao-agendada · nota · confirma o dia ao cliente · resolve a conversa (sem dono; a Mari volta se ele escrever).',
    os_agendar: 'etiquetas biometria-pendente e instalacao-agendada · nota · avisa o cliente do link da biometria com a data pré-agendada · lembra no D+1 · resolve a conversa (a Mari volta se ele escrever).',
    cartao: 'a Mari avisou do cadastro do cartão e lembra em 24 h; quando a Consulta OS deixar de mostrar "Aguardando Pagamento", segue sozinho para a confirmação da instalação.',
    reagendar: 'confirma a nova data ao cliente e resolve a conversa.',
    docs: 'registra a entrega (contrato: 15 dias depois da instalação).',
    pendencia: 'a venda sai da sua vez até a data de revisão e a cadência da Mari pausa.',
    manual: 'sai da sua vez.',
    responder: 'a resposta sai como pessoa (a Mari não responde).',
  };

  // 12/11: as partes do próximo passo (a ficha da gaveta junta em faixas; a tela cheia do Live põe no card Agora e no painel de ações).
  function faixaProximo(v, pr) {
    const p = passoPartes(v, pr);
    return `${p.faixaConv}${quadroPasso('venda', NIVEL_CLS[p.nivel] || 'dim', NIVEL_ROT[p.nivel] || 'PRÓXIMO PASSO', p.texto, p.corpo, p.forcar)}${p.feito}`;
  }
  function passoPartes(v, pr) {
    const jReal = d.jor;
    // Alerta da CONVERSA (mensagem que não saiu, cliente esperando): faixa própria em cima; o passo da VENDA segue com os botões dele.
    const alertaConv = jReal && ['manual', 'responder'].includes(jReal.botao) && jReal.nivel === 'agora';
    const j = alertaConv ? null : jReal;
    const nivel = j ? j.nivel : (pr.nivel === 'bad' ? 'agora' : pr.nivel === 'warn' ? 'hoje' : pr.espera ? 'espera' : 'ok');
    const texto = j ? j.o_que_fazer : pr.txt;
    const etapa = j ? j.etapa : (NG.etapaDe(v).n || 0);
    const bo = ehBO();
    const cv = d.convInfo;
    const semDono = bo && cv && cv.chatwoot_conversation_id && donoConversa(cv).tipo === 'mari' && !cv.nao_contatar && v.status !== 'saida';
    const B = (attrs, rot, forte) => `<button type="button" class="btn ${forte ? 'btn-acc' : ''}" ${attrs}>${esc(rot)}</button>`;
    const bts = [];
    let sozinho = '';
    let nota = '';
    const form = formAtivo && FORMS[formAtivo] && !formAtivo.startsWith('conf_') && !FORMS_NO_CARTAO.includes(formAtivo) ? FORMS[formAtivo](v) : '';
    if (!bo) {
      // Vendedor: o passo de sempre (contato, documentos…). Os botões dos momentos são do backoffice.
      if (pr.resolver && BOTAO[pr.resolver] && !['pedido', 'credito', 'portal', 'bio_status', 'os', 'agendar', 'reagendar', 'os_agendar'].includes(pr.resolver)) bts.push(`<button type="button" class="btn" data-resolver="${pr.resolver}">${esc(BOTAO[pr.resolver])}</button>`);
      if (etapa >= 2 && etapa <= 4) nota = 'O backoffice anda a venda pelo portal (crédito → forma de pagamento, agenda e OS → biometria → cartão, se for o caso).';
    } else if (j && j.botao === 'pendencia') {
      bts.push(B('data-resolver="pendencia"', 'Ver a pendência', nivel === 'agora'));
      sozinho = '';
    } else if (j && j.botao === 'conferencia') {
      bts.push(B('data-f="ir-conferencia"', 'Conferir a venda do parceiro', true));
    } else if (semDono && etapa <= 3 && v.status !== 'saida') {
      bts.push(B('data-momento="assumir"', 'Assumir', true));
      sozinho = SOZINHO.assumir;
    } else if (etapa === 2 && v.status === '0_qualificado') {
      if (!NG.portalViavel(v) && ['sem_viabilidade', 'nao_encontrado'].includes(v.nio_viab_resultado)) {
        // 0092 (Rogério): portal negou → DFV; endereço viável a até 200 m → formulário de análise da Nio + pendência.
        const L = d.links || {};
        bts.push(L.dfv_sudeste ? `<a class="btn" href="${esc(L.dfv_sudeste)}" target="_blank" rel="noopener">Conferir no DFV ↗</a>` : '',
          L.nio_form_analise_viabilidade ? `<a class="btn" href="${esc(L.nio_form_analise_viabilidade)}" target="_blank" rel="noopener">Formulário de análise da Nio ↗</a>` : '',
          B('data-f="pend-viab"', '⏸ Pendência: Nio confirma', true),
          B('data-f="viab-rapido" data-r="viavel"', 'Deu Viável', false));
        nota = 'Antes de desistir: tente variações de CEP, rua e número no portal. No DFV, se houver endereço viável a até 200 m do cliente, mande o formulário de análise da Nio e abra a pendência — a venda sai da sua vez até a resposta.';
        sozinho = 'a pendência tira a venda da sua vez até a data de revisão e pausa os lembretes da Mari.';
      } else if (!NG.portalViavel(v)) {
        bts.push(`<a class="btn" href="${NG.PORTAL_PAP_NOVO_PEDIDO}" target="_blank" rel="noopener" data-f="consultar-portal" title="${esc(NG.ajuda.viab_consultar)}">Abrir o portal ↗</a>`,
          B('data-f="viab-rapido" data-r="viavel"', 'Viável', true), B('data-f="viab-rapido" data-r="sem_viabilidade"', 'Sem viabilidade', false),
          B('data-f="viab-form"', 'Detalhes…', false));
        sozinho = SOZINHO.viabilidade + ' Também dá para registrar pela extensão, na etapa 2 do portal.';
      } else {
        if (!form) { formAtivoPadrao = 'credito'; }
        sozinho = SOZINHO.credito;
      }
    } else if (etapa === 3 && v.biometria_status !== 'validada') {
      // 0247 (Ricardo, 16/11): crédito aprovado → a Nio manda o link da biometria → aprovada → só então pagamento, agenda e OS.
      bts.push(B('data-f="bio-ler"', '⟳ Consultar a biometria agora', true), B('data-momento="biometria" data-r="validada"', 'Marcar como validada', false),
        B('data-momento="biometria" data-r="risco"', 'Marcar com risco', false), B('data-momento="biometria" data-r="dispensada"', 'Marcar: Nio dispensou', false));
      nota = ['pendente', 'com_risco'].includes(v.biometria_status)
        ? 'A Nio mandou o link da biometria ao cliente. O GED360 é lido sozinho; aprovada, o NIOGEN marca e o passo vira "Gravar venda". "Consultar agora" lê na hora (uns 10 s).'
        : 'Crédito aprovado: no portal, envie a biometria (a Nio manda o link ao cliente por WhatsApp e e-mail). Aprovada, siga para forma de pagamento, agenda e OS.';
      sozinho = SOZINHO.biometria;
    } else if (etapa === 3) {
      // 0247: biometria aprovada → no portal forma de pagamento, agenda e OS → "Gravar venda" (só o nº da OS; a agenda vem sozinha).
      if (!form) formAtivoPadrao = 'os';
      sozinho = SOZINHO.os;
    } else if (etapa === 4 && ['pendente', 'com_risco'].includes(v.biometria_status)) {
      // 0194: a biometria vem DEPOIS da OS.
      bts.push(B('data-f="bio-ler"', '⟳ Consultar a biometria agora', true), B('data-momento="biometria" data-r="validada"', 'Marcar como validada', false),
        B('data-momento="biometria" data-r="risco"', 'Marcar com risco', false), B('data-momento="biometria" data-r="dispensada"', 'Marcar: Nio dispensou', false));
      nota = 'A Nio mandou o link da biometria quando a OS foi aberta. "Consultar agora" lê o GED360 na hora (uns 10 s); aprovada, o NIOGEN marca sozinho. Sistema de biometria da Nio fora do ar? Peça à Nio a dispensa e toque "Nio dispensou a biometria".';
      sozinho = SOZINHO.biometria;
    } else if (etapa === 4 && d.lead && d.lead.status === 'aguarda_cartao') {
      bts.push(temOsNio() ? B('data-f="os-ler"', '⟳ Consultar a OS agora', nivel === 'agora') : '', B('data-resolver="reagendar"', 'Reagendar', false));
      nota = 'Pagamento no cartão: a Nio mandou o link do cadastro do cartão depois da biometria. A visita depende dele. Com 48 h sem cadastro, ligue para o cliente.';
      sozinho = SOZINHO.cartao;
    } else if (etapa === 4 && !v.instalacao_agendada_para) {
      if (!form) formAtivoPadrao = 'agendar';
      sozinho = SOZINHO.agendar;
    } else if (etapa === 4) {
      bts.push(B('data-resolver="reagendar"', 'Reagendar', nivel === 'agora' || nivel === 'hoje'));
      sozinho = SOZINHO.reagendar;
      if (nivel === 'espera' || nivel === 'ok') nota = 'Nada a fazer: vira Instalada sozinha quando a baixa da Nio chega no OSAB. Só volta para a sua vez se a data passar sem baixa.';
    } else if (etapa === 5 && v.status === '3_instalado' && !v.docs_entregues_em) {
      bts.push(B('data-resolver="docs"', 'Documentos ok', true));
      sozinho = SOZINHO.docs;
    }
    // Formulário padrão do passo (pedido / OS / agendar) aparece aberto dentro do bloco.
    let corpoForm = form;
    if (!corpoForm && formAtivoPadrao && FORMS[formAtivoPadrao]) corpoForm = FORMS[formAtivoPadrao](v).replace(`data-f="cancelar">Cancelar`, 'data-f="cancelar" hidden>Cancelar');
    formAtivoPadrao = null;
    const feito = feitoUltimo ? `<div class="f-feito${feitoUltimo.aviso ? ' warn' : ''}" role="status">${esc(feitoUltimo.resumo)}${feitoUltimo.aviso ? `<span>${esc(feitoUltimo.aviso)}</span>` : ''}</div>` : '';
    let faixaConv = '';
    let corpoConv = '';
    if (alertaConv && bo) {
      const bc = jReal.botao === 'manual' && d.bloqueada
        ? [B('data-f="manual-copiar"', 'Copiar o texto', false), d.chatwoot ? `<a class="btn" href="${esc(d.chatwoot)}" target="_blank" rel="noopener">Chatwoot ↗</a>` : '', B('data-f="manual-mandei"', 'Já mandei', true)]
        : [B('data-f="conversa"', 'Abrir a conversa e responder', true)];
      corpoConv = `<div class="f-prox-bts">${bc.filter(Boolean).join('')}</div><span class="f-sozinho">O NIOGEN faz sozinho: ${esc(jReal.botao === 'manual' ? SOZINHO.manual : SOZINHO.responder)}</span>`;
      faixaConv = quadroPasso('conv', 'bad f-alerta-conv', 'CONVERSA · AGORA', jReal.o_que_fazer, corpoConv);
    }
    // 0103: cliente só confirmou → atalho da pendência já à mão, com a última fala do time como descrição.
    const conf = bo && soConfirmou(jReal) && !d.pend && v.status !== 'saida';
    const notaConf = conf ? `<div class="f-conf-cli"><span class="f-nota">💬 O cliente só confirmou${d.ultTime ? ` ("${esc(d.ultTime)}")` : ''}. Está esperando a Nio ou outro terceiro? Abra a <b>⏸ Pendência</b> — senão a venda volta para a sua vez em 4 h úteis para você dar o retorno.</span>
        <div class="f-prox-bts"><button type="button" class="btn btn-sm" data-f="pend-conf">⏸ Pendência com esse motivo</button></div></div>` : '';
    // 10/11: o quadro nasce recolhido (rótulo + uma linha); expandido mostra o botão principal, o "faz sozinho" e as ações do passo.
    const corpo = `${notaConf}${nota ? `<span class="f-nota">${esc(nota)}</span>` : ''}
        ${bts.filter(Boolean).length && !form ? `<div class="f-prox-bts">${bts.filter(Boolean).join('')}</div>` : ''}
        ${corpoForm ? `<div class="f-prox-form">${corpoForm}</div>` : ''}
        ${sozinho && !form ? `<span class="f-sozinho">O NIOGEN faz sozinho: ${esc(sozinho)}</span>` : ''}
        ${atalhos(v)}`;
    const temAcao = bts.filter(Boolean).length > 0 || !!corpoForm;
    // 15/11 (revisão dos fluxos, F1): "só confirmou" NÃO abre o card sozinho — na ficha nova isso vira a gaveta com véu e prendia a
    // tela (X e véu reabriam). A dica fica no card; abre no clique.
    return { faixaConv, corpoConv, alertaConv: !!(alertaConv && bo), jReal, nivel, texto, corpo, forcar: !!form, feito, nota, sozinho, temAcao,
      rotuloAcao: (bts.filter(Boolean)[0] || '').replace(/<[^>]+>/g, '').trim() };
  }
  let formAtivoPadrao = null;

  function atalhos(v) {
    const bo = ehBO();
    const cv = d.convInfo;
    const temCw = cv && cv.chatwoot_conversation_id;
    const dono = temCw ? donoConversa(cv).tipo : null;
    const b = [];
    if (bo && !d.pend && NG.etapaDe(v).n <= 4) b.push('<button type="button" class="btn btn-ghost btn-sm" data-f="pend-abrir" title="A venda sai da sua vez até a data de revisão; a cadência da Mari pausa">⏸ Pendência</button>');
    if (bo && temCw && (dono === 'pessoa' || dono === 'time')) b.push('<button type="button" class="btn btn-ghost btn-sm" data-momento="devolver_mari" title="Tira a atribuição no Chatwoot e deixa nota: a Mari continua com o contexto">Devolver para a Mari</button>');
    if (bo && temCw && !cv.nao_contatar) b.push('<button type="button" class="btn btn-ghost btn-sm" data-momento="parar" title="Etiqueta nao-contatar, nota, resolve a conversa e para tudo">Cliente pediu para parar</button>');
    if (bo && NG.etapaDe(v).n >= 2 && NG.etapaDe(v).n <= 4) b.push('<button type="button" class="btn btn-ghost btn-sm" data-f="trocar-plano" title="Upsell ou troca feita no portal: o valor e a comissão se recalculam">Trocar plano</button>');
    // 0495: venda lançada sem o parceiro (ou no parceiro errado)
    if (bo && v.status !== 'saida' && !v.parceiro_indevida) b.push(`<button type="button" class="btn btn-ghost btn-sm" data-f="trocar-parceiro" title="Venda que é de um parceiro PAP: passa para ele (ou troca o parceiro), com motivo">${v.origem === 'parceiro_pap' ? 'Trocar parceiro' : 'É de parceiro…'}</button>`);
    // F5/F6: Saída só antes de instalar e só para o time ou o dono da venda (o que o lead_sair aceita)
    if ((bo || [v.vendedor_id, v.criado_por].includes((NG.usuario || {}).id)) && !v.instalado_em && !['saida', '3_instalado', '4_ativo_provisorio', '5_comissao_firme'].includes(v.status)) {
      b.push('<button type="button" class="btn btn-ghost btn-sm" data-f="saida-form">Saída…</button>');
    }
    return b.length ? `<div class="f-atalhos">${b.join('')}</div>` : '';
  }

  function barraJornada(etapaAtual, datas = {}) {
    const passos = NG.JORNADA.map((e) => {
      const feito = etapaAtual > e.n || (etapaAtual === 5 && e.n === 5 && datas.fim);
      const atual = etapaAtual === e.n;
      return `<li class="${feito ? 'feito' : ''}${atual ? ' atual' : ''}"><i style="--c:${e.cor}"></i><span>${esc(e.nome)}${feito ? ' ✓' : ''}</span>${datas[e.n] ? `<small>${esc(NG.fmtData(datas[e.n]))}</small>` : ''}</li>`;
    }).join('');
    return `<div class="f-jornada"><span class="f-rot">JORNADA</span><ol>${passos}</ol></div>`;
  }

  const ck = (ok, txt) => `<span class="f-ck ${ok ? 'ok' : 'no'}"><b>${ok ? '✓' : '○'}</b> ${txt}</span>`;
  function janelaTxt(cv) {
    if (!cv || !cv.ultima_msg_lead_at) return 'fechada (o cliente não escreveu)';
    const h = 24 - (Date.now() - new Date(cv.ultima_msg_lead_at)) / 3600000;
    return h <= 1 ? 'fechada · só template' : `fecha em ${Math.floor(h - 1)} h`;
  }
  function quadrosStatus(v) {
    const j = d.jor || {};
    const etapa = j.etapa != null ? j.etapa : (NG.etapaDe(v).n || 0);
    const et = NG.JORNADA.find((e) => e.n === etapa);
    const cv = d.convInfo;
    const dono = donoConversa(cv);
    const pe = d.pend;
    const agTxt = v.instalacao_agendada_para ? `${NG.fmtDiaSemana(v.instalacao_agendada_para)} ${NG.fmtData(v.instalacao_agendada_para)} ${NG.janela(v.instalacao_agendada_para)}` : '';
    const nio = [
      ck(NG.portalViavel(v), `Viabilidade${v.nio_viab_resultado ? `: ${esc((NG.VIAB_NIO[v.nio_viab_resultado] || v.nio_viab_resultado).toLowerCase())}` : ''}`),
      ck(!!v.nio_pedido, `Pedido${v.nio_pedido ? `: ${esc(v.nio_pedido)}` : ''}`),
      ck(v.biometria_status === 'validada', `Biometria${v.biometria_status ? `: ${esc((NG.BIOMETRIA[v.biometria_status] || v.biometria_status).split(' (')[0])}` : ''}`),
      ck(!!v.nio_os, `OS${v.nio_os ? `: ${esc(v.nio_os)}` : ''}`),
      ck(!!v.instalado_em, v.instalado_em ? `Instalada ${esc(NG.fmtData(v.instalado_em))}` : `Instalação${agTxt ? `: ${esc(agTxt)}` : ''}`),
    ].join('');
    const cw = !cv || !cv.chatwoot_conversation_id ? '<span>Sem conversa no Chatwoot (venda de rua ou parceiro).</span>'
      : `<strong>${cv.chatwoot_status === 'resolved' ? 'Resolvida' : 'Aberta'}</strong>
         <span class="f-dono">${dono.html}</span>
         <span>${dono.tipo === 'mari' ? (cv.chatwoot_status === 'resolved' ? 'Mari calada até o cliente escrever' : 'Mari atendendo') : 'Mari calada (tem dono)'}</span>
         <span>Janela 24 h: ${esc(janelaTxt(cv))}</span>`;
    return `<div class="f-status">
      <div class="f-sb"><span class="f-rot">NIOGEN</span><strong style="color:${et ? et.cor : 'inherit'}">${esc(j.etapa_nome || NG.etapaDe(v).nome)}</strong>
        <span>${etapa >= 4 ? 'venda conta' : etapa === 0 ? 'fora da jornada' : 'ainda não é venda'}</span>
        <span class="f-dono">dono: ${cv && cv.chatwoot_conversation_id ? dono.html : `${ICO_PESSOA} ${esc(v.vendedor_nome || 'sem dono')}`}</span>
        <span>${pe ? `⏸ pendência: ${esc(pe.nome)} · revisar ${esc(pe.diaTxt)}` : 'sem pendência'}</span></div>
      <div class="f-sb"><span class="f-rot">NIO · PORTAL E INSTALAÇÃO</span>${nio}</div>
      <div class="f-sb"><span class="f-rot">CHATWOOT · CONVERSA</span>${cw}</div>
      <div class="f-sb"><span class="f-rot">CONTRATO</span>
        ${ck(v.trava_sem_produto_ativo !== false, 'não é cliente Nio')}${ck(v.trava_sem_cancelamento_30d !== false, 'sem cancelamento em 30 d')}${ck(v.trava_area !== false, 'dentro da área')}
        <span>Contatos ${esc(NG.contatosTxt(d.lim.hoje, d.lim.mes, d.teto))}</span></div>
    </div>`;
  }

  // 0096 (Ricardo, 09/11: "a ficha é muito confusa, não sabe pra onde olhar"): UM destaque (o próximo passo); o status vira
  // uma linha curta de chips; o resto fica em "Mais detalhes".
  const chip = (ok, txt, cls) => `<span class="f-chip ${cls || (ok ? 'ok' : 'no')}">${ok === true ? '✓' : ok === false ? '○' : ''} ${txt}</span>`;
  // 10/11: o checklist da Nio virou a régua (em cima) e o status da conversa foi para a linha do nome. Aqui fica:
  // COMISSÃO (admin/backoffice) · FATURAS (instalada) · ESTORNO (o que foi conferido) · pendência.
  function linhaStatus(v) {
    const travas = [v.trava_sem_produto_ativo === false && 'já é cliente Nio', v.trava_sem_cancelamento_30d === false && 'cancelou há < 30 d',
      v.trava_area === false && 'fora da área', v.trava_cobertura === false && 'sem cobertura no endereço'].filter(Boolean);
    return `<div class="f-linha-status">
      ${linhaComissao(v)}
      ${linhaFaturas(v)}
      ${linhaEstorno(travas, 'cliente Nio · cancelou < 30 d · área · viabilidade')}
      ${linhasAndamento()}
      ${d.pend ? `<div class="f-st-g"><span class="f-rot">PENDÊNCIA</span><span class="f-chip espera">⏸ ${esc(d.pend.nome)} · ${esc(d.pend.diaTxt)}</span></div>` : ''}
    </div>`;
  }

  // 0105: o andamento do pedido na Nio, lido sozinho — PORTAL PAP (status do Histórico, extensão 0.4) e BIOMETRIA (GED360, a cada
  // 15 min). Alerta vivo aparece em vermelho/amarelo com "Visto" (tira do Live até o status mudar de novo).
  function linhasAndamento() {
    const a = d.andamento;
    if (!a) return '';
    const NIV = { agora: 'bad', hoje: 'wa' };
    const visto = (origem, chave) => `<button type="button" class="btn btn-sm" data-f="and-visto" data-origem="${origem}" data-chave="${esc(chave)}" title="Tira o alerta do Live até o status mudar de novo">Visto</button>`;
    const portal = a.portal_status ? `<div class="f-st-g"><span class="f-rot">PORTAL PAP</span>
        <span class="f-chip ${a.portal_status === 'GROSS' ? 'ok' : a.portal_alerta ? NIV[a.portal_alerta_nivel] || 'wa' : 'info'}">${esc(a.portal_rotulo || a.portal_status)}</span>
        <span class="apagado">desde ${esc(NG.fmtDataHora(a.portal_desde))} · lido ${esc(NG.fmtDataHora(a.portal_lido_em))} · nº ${esc(a.portal_pedido)}</span>
        ${a.portal_alerta ? `<span class="f-chip ${NIV[a.portal_alerta_nivel] || 'wa'}">${esc(a.portal_alerta)}</span>${visto('portal', a.portal_pedido)}` : ''}</div>` : '';
    const bio = a.bio_resultado ? `<div class="f-st-g"><span class="f-rot">BIOMETRIA</span>
        <span class="f-chip ${a.bio_acao === 'aprovada' ? 'ok' : a.bio_alerta ? NIV[a.bio_alerta_nivel] || 'wa' : a.bio_desconhecido ? 'wa' : 'espera'}">${esc(a.bio_rotulo || a.bio_resultado)}${a.bio_desconhecido ? ' · texto novo' : ''}</span>
        <span class="apagado">GED360 · protocolo ${esc(a.bio_protocolo)} · envio ${esc(NG.fmtDataHora(a.bio_envio))}${a.bio_conferencia ? ` · conferência ${esc(NG.fmtDataHora(a.bio_conferencia))}` : a.bio_acao === 'espera' ? ' · aguardando a Nio conferir' : ''} · lido ${esc(NG.fmtDataHora(a.bio_lido_em))}</span>
        ${a.bio_alerta ? `<span class="f-chip ${NIV[a.bio_alerta_nivel] || 'wa'}">${esc(a.bio_alerta)}</span>${visto('ged360', a.bio_protocolo)}` : ''}</div>` : '';
    return portal + bio;
  }
  const botaoConversa = (n) => (d.conversaId ? `<button type="button" class="btn btn-sm f-bt-conv" data-f="conversa">💬 ${convAberta && !hostConversa ? 'Fechar a conversa' : 'Conversa'}${n != null ? ` · ${n}` : ''}</button>` : '');
  // 0096: a conversa vira link no começo da linha do nome — "💬 Conversa · #32 | cidade · plano · origem".
  const linkConversa = () => {
    if (!d.conversaId) return '';
    const cw = d.convInfo && d.convInfo.chatwoot_conversation_id;
    const rot = convAberta && !hostConversa ? 'Fechar a conversa' : 'Conversa';
    return `<button type="button" class="f-link-conv" data-f="conversa" title="${convAberta && !hostConversa ? 'Fechar a conversa' : 'Abrir a conversa'}${d.nMsgs != null ? ` · ${d.nMsgs} mensagens` : ''}">💬 ${rot}${cw ? ` · #${esc(cw)}` : ''}</button>`;
  };

  // Lembretes automáticos da etapa: o que já saiu (✓), o próximo com horário, parada quando há dono, Pausar = pendência.
  function lembretes(v) {
    const etapa = d.jor ? d.jor.etapa : (NG.etapaDe(v).n || 0);
    const cv = d.convInfo;
    const comDono = cv && ['pessoa', 'time'].includes(donoConversa(cv).tipo);
    const k = d.cad && d.cad.k;
    const env = (d.cad && d.cad.enviados) || {};
    let nome = '', passos = [], obs = '';
    const prox = k && k.proximo_passo ? { cod: k.proximo_passo, em: k.proximo_em, bloqueio: k.bloqueio } : null;
    const PASSO_ROT = { P1: '1º contato', F1: '+1 h', F2: '+4 h', D3: 'D3', D7: 'D7', D15: 'D15', L15: '15 min', BIO1: 'D+1 do pedido', BIO3: 'Ligar (D+3)', INSTALACAO: 'Confirmação', VESPERA: 'Véspera' };
    if (v.status === 'saida') { nome = 'Lembretes automáticos'; obs = 'Nenhum — fora da jornada.'; }
    else if (d.pend) { nome = 'Lembretes automáticos'; obs = `Pausados pela pendência até ${d.pend.diaTxt}.`; }
    else if (etapa <= 2) {
      nome = 'Cadência do lead';
      passos = ['24 h', 'D3', 'Ligação', 'D7', 'D15'].map((x) => ({ rot: x }));
      if (comDono) obs = 'Parada: a conversa está com uma pessoa. Volta se devolver para a Mari.';
      else if (cv && cv.chatwoot_status === 'resolved') obs = 'Parada: conversa resolvida. Volta se o cliente escrever.';
    } else if (etapa === 3) {
      nome = 'Lembretes da biometria';
      passos = [['BIO1', 'D+1 do pedido'], ['BIO3', 'Ligar (D+3)']].map(([c, r]) => ({ cod: c, rot: r }));
      if (v.biometria_status === 'validada') obs = 'Encerrados: biometria validada.';
    } else if (etapa === 4) {
      nome = 'Lembretes da instalação';
      passos = [['INSTALACAO', 'Confirmação'], ['VESPERA', 'Véspera']].map(([c, r]) => ({ cod: c, rot: r }));
    } else {
      nome = 'Régua de pagamento';
      passos = ['D−2', 'D0', 'D+5', 'Ligação'].map((x) => ({ rot: x }));
      obs = v.forma_pagamento === 'cartao' ? 'Não se aplica: no cartão a cobrança é automática.' : 'Começa com a 1ª fatura (o extrato da Nio ainda não chega no NIOGEN).';
    }
    const trilha = passos.length ? `<div class="f-cad">${passos.map((p, i) => {
      const saiu = p.cod && env[p.cod];
      const proxEste = prox && p.cod && prox.cod === p.cod;
      return `${i ? '<i class="f-cad-s">›</i>' : ''}<span class="f-cad-p ${saiu ? 'ok' : proxEste ? 'cur' : ''}" title="${esc(saiu ? `enviada ${NG.fmtDataHora(saiu.em)}` : proxEste && prox.em ? `próxima ${NG.fmtDataHora(prox.em)}` : '')}">${saiu ? '✓ ' : ''}${esc(p.rot)}</span>`;
    }).join('')}</div>` : '';
    const proxTxt = prox && !comDono && !d.pend && v.status !== 'saida' && prox.em
      ? `<span>Próximo: <b>${esc(PASSO_ROT[prox.cod] || prox.cod)} · ${esc(NG.fmtDiaSemana(prox.em))} ${esc(NG.fmtDataHora(prox.em))}</b>${prox.bloqueio && prox.bloqueio !== 'aguardando' ? ` · ${esc(prox.bloqueio)}` : ''}</span>` : '';
    const pausar = ehBO() && v.status !== 'saida' && !d.pend ? '<button type="button" class="btn btn-sm" data-f="pend-abrir" title="Pausar = abrir uma pendência com data de revisão (a cadência para até lá)">Pausar</button>' : '';
    return `<div class="f-lembretes"><div class="f-lb-cab"><span class="f-rot">LEMBRETES AUTOMÁTICOS · ${esc(nome.toUpperCase())}</span>${pausar}</div>${trilha}${proxTxt}${obs ? `<span class="apagado">${esc(obs)}</span>` : ''}</div>`;
  }

  function trava(rotulo, valor, okTxt) {
    const cls = valor === true ? 'ok' : valor === false ? 'bad' : 'nd';
    const txt = valor === true ? (okTxt || '✓') : valor === false ? '✗' : 'não verificada';
    return `<div class="trava"><span>${esc(rotulo)}</span><span class="s ${cls}">${esc(txt)}</span></div>`;
  }

  // Cada bloco: título, resumo (fechado), corpo (aberto) e, quando editável, o formulário de edição.
  function blocos(v) {
    const m = NG.fmtMoeda;
    const valorAd = d.adics.reduce((s, a) => s + Number((a.config_adicionais || {}).preco || 0) * a.qtd, 0);
    const listaAd = d.adics.map((a) => `${a.qtd > 1 ? a.qtd + '× ' : ''}${(a.config_adicionais || {}).nome || '?'}`).join(', ');
    const cartao = v.forma_pagamento === 'cartao';
    const vendida = ['1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio', '5_comissao_firme'].includes(v.status);
    const formaTxt = FORMAS[v.forma_pagamento] || '—';
    const planoTxt = d.nomeCurto || v.plano_nome || 'sem plano';
    const dfvRot = (() => {
      if (NG.DFV_OK.includes(v.dfv_viabilidade)) return `DFV viável${v.dfv_consultado_em ? ' · ' + NG.fmtData(v.dfv_consultado_em) : ''}`;
      if (v.dfv_dispensado) return 'DFV dispensado';
      return NG.DFV_OPCOES[v.dfv_viabilidade] ? `DFV: ${NG.DFV_OPCOES[v.dfv_viabilidade].toLowerCase()}` : 'DFV não consultado';
    })();
    const recompra = d.eventos.filter((e) => e.tipo === 'alerta_recompra').pop();
    const ehAdmin = NG.usuario && NG.usuario.perfil === 'admin';
    const vendedores = d.usuarios.filter((u) => u.perfil !== 'backoffice');

    // Prompt 28: bolinhas dos avisos da Mari (acesa = enviada · piscando = próxima · apagada = futura; texto no mouse).
    const avisosMari = (codigos) => {
      if (!d.cad) return '';
      const nome = NG.nomeCadencia(v.cliente_nome);
      const ag = v.instalacao_agendada_para;
      const turnoTxt = (v.instalacao_turno || (ag && NG.janela(ag) === '13–17h' ? 'tarde' : 'manha')) === 'tarde';
      const diaLongo = ag ? `${new Intl.DateTimeFormat('pt-BR', { timeZone: NG.TZ, weekday: 'long' }).format(new Date(ag))}, ${NG.fmtData(ag)}` : '';
      const end = [v.logradouro, v.numero, v.complemento, v.bairro].map((x) => String(x || '').trim()).filter(Boolean).join(', ');
      const t = d.cad.tpl;
      const futuros = {
        BIO1: NG.renderTpl(t.nio_lembrete_biometria_v2, [nome]),
        BIO3: 'Não é mensagem: no D+3 do pedido sem biometria, o nosso time liga para o cliente (nunca automático).',
        INSTALACAO: NG.renderTpl(t.nio_instalacao_agendada, [nome, diaLongo, turnoTxt ? 'tarde, 13h às 17h' : 'manhã, 8h às 12h', end]),
        VESPERA: NG.renderTpl(t.nio_lembrete_instalacao, [nome, ag ? NG.fmtData(ag) : '', turnoTxt ? 'tarde' : 'manhã']),
      };
      const ROT = { BIO1: 'Lembrete da biometria (D+1 do pedido)', BIO3: 'D+3 sem biometria · o time liga', INSTALACAO: 'Aviso da instalação agendada (C2)', VESPERA: 'Véspera da instalação (C3)' };
      const k = d.cad.k;
      const proximo = k && codigos.includes(k.proximo_passo) ? { cod: k.proximo_passo, em: k.proximo_em, texto: k.texto, bloqueio: k.bloqueio } : null;
      const html = NG.cadBolinhas(codigos.map((cod) => ({ cod, rot: ROT[cod] })), { enviados: d.cad.enviados, proximo, futuros });
      return `<div class="d-l"><span>Avisos da Mari ${NG.dicaTxt(NG.ajuda.cad_avisos_venda)}</span><b>${html}</b></div>`;
    };

    // M-10: apurado no 10º mês após a ativação (decisão A3, 12/11; texto do contrato em NG.TEXTOS_COMISSAO.m10).
    let m10 = '—';
    if (vendida) {
      if (v.nio_venda_valida === false) m10 = esc(NG.textoComissao('m10Nao', 'a Nio marcou a venda como inválida'));
      else if (!Number(v.bonus_m10_potencial)) m10 = esc(NG.textoComissao('m10Nao', 'o plano não tem bônus M-10 na política vigente'));
      else {
        let quando = 'no 10º mês após a ativação';
        if (v.ativado_em || v.instalado_em) {
          const x = new Date(v.ativado_em || v.instalado_em);
          x.setMonth(x.getMonth() + 10);
          quando = `em ${new Intl.DateTimeFormat('pt-BR', { timeZone: NG.TZ, month: '2-digit', year: 'numeric' }).format(x)} (10º mês)`;
        }
        m10 = `${esc(m(v.bonus_m10_potencial))} · apurado ${esc(quando)} ${NG.dica('m10')}`;
      }
    }

    return [
      {
        id: 'cliente', titulo: 'Cliente e contato',
        resumo: [v.cliente_cpf_cnpj ? fmtDoc(v.cliente_cpf_cnpj) : 'sem CPF/CNPJ', fmtTel(v.cliente_whatsapp)].join(' · '),
        corpo: () => `${linha('Nome', esc(v.cliente_nome))}
          ${linha('CPF / CNPJ', v.cliente_cpf_cnpj ? `<span class="mono">${esc(fmtDoc(v.cliente_cpf_cnpj))}</span>` : '—')}
          ${v.cliente_cpf_socio ? linha('CPF do sócio', `<span class="mono">${esc(fmtDoc(v.cliente_cpf_socio))}</span>`)
            : ehEmpresa(v) ? linha('CPF do sócio', '<span class="bad-txt">falta</span> · a Nio pede junto com o CNPJ') : ''}
          ${linha('WhatsApp', esc(fmtTel(v.cliente_whatsapp)))}
          ${linha('E-mail', esc(v.cliente_email || '—'))}
          ${linha('Segmento', esc(SEGMENTOS[v.segmento] || '—'))}
          ${linha('Contato confirmado', v.trava_contato_confirmado === true ? '<span class="ok-txt">sim ✓</span>' : v.trava_contato_confirmado === false ? '<span class="bad-txt">não</span>' : 'não verificado')}
          ${v.contato_nome ? linha('Conversa com', `${esc(v.contato_nome)}${v.contato_relacao ? ` (${esc(v.contato_relacao)})` : ''}`) : ''}
          ${ehBO() && v.status !== 'saida' && !v.instalado_em ? '<div class="fc-op-bts"><button type="button" class="btn btn-sm" data-f="trocar-titular">Trocar o titular</button></div>' : ''}
          ${btCnpj(v) ? `<div class="fc-op-bts">${btCnpj(v)}</div>` : ''}`,
        editar: () => `<form class="f-formulario" data-form="ed_cliente" novalidate>
          <label class="campo">Nome<input type="text" name="nome" value="${esc(v.cliente_nome || '')}" required${titularTravado(v) ? ' readonly' : ''}></label>
          <div class="grade2"><label class="campo">CPF / CNPJ<input type="text" name="doc" inputmode="numeric" value="${esc(fmtDoc(v.cliente_cpf_cnpj) === '—' ? '' : fmtDoc(v.cliente_cpf_cnpj))}"${titularTravado(v) ? ' readonly' : ''}></label>
          <label class="campo">WhatsApp<input type="tel" name="whatsapp" value="${esc(v.cliente_whatsapp ? fmtTel(v.cliente_whatsapp) : '')}"></label></div>
          ${ehEmpresa(v) ? `<label class="campo">CPF do sócio<input type="text" name="cpf_socio" inputmode="numeric" placeholder="a Nio pede junto com o CNPJ" value="${esc(v.cliente_cpf_socio ? fmtDoc(v.cliente_cpf_socio) : '')}"></label>` : ''}
          <label class="campo">E-mail<input type="email" name="email" value="${esc(v.cliente_email || '')}"></label>
          <label class="check"><input type="checkbox" name="contato_ok" ${v.trava_contato_confirmado ? 'checked' : ''}> Endereço e telefone confirmados com o cliente</label>
          ${titularTravado(v) ? `<span class="nota-campo">${esc(MSG_TITULAR)}</span>` : ''}
          ${faltaCnpj(v) ? `<div class="fc-op-bts">${btCnpj(v)}<span class="nota-campo">venda de empresa sem CNPJ: grave aqui, mesmo depois da OS</span></div>` : ''}
          <span class="nota-campo">Empresa (CNPJ, CPF do sócio, MEI ou Empresa): menu ⋯ › Gravar CNPJ.</span>
          ${acoesForm('Salvar')}</form>`,
      },
      {
        id: 'endereco', titulo: 'Endereço e viabilidade',
        resumo: [[v.logradouro, v.numero].filter(Boolean).join(', ') || 'sem endereço',
          `portal: ${v.nio_viab_resultado ? (NG.VIAB_NIO[v.nio_viab_resultado] || v.nio_viab_resultado).toLowerCase() : 'não consultado'}`,
          NG.portalViavel(v) ? null : `DFV ${dfvRot.replace(/^DFV:? ?/, '')}`].filter(Boolean).join(' · '),
        corpo: () => `${linha('Endereço', esc([v.logradouro, v.numero, v.complemento].filter(Boolean).join(', ') || '—'))}
          ${linha('Bairro · cidade', esc([v.bairro, [v.cidade, v.uf].filter(Boolean).join('/')].filter(Boolean).join(' · ') || '—'))}
          ${linha('CEP', `<span class="mono">${esc(v.cep || '—')}</span>`)}
          ${linha('Referência', v.ponto_referencia ? esc(v.ponto_referencia) : '<span class="bad-txt">falta (o portal exige)</span>')}
          ${linha('Área de atuação', v.trava_area === true ? '<span class="ok-txt">dentro ✓</span>' : v.trava_area === false ? '<span class="bad-txt">fora</span>' : 'não verificada')}
          ${linha('Viabilidade Nio (portal)', v.nio_viab_resultado ? `<span class="${v.nio_viab_resultado === 'viavel' ? 'ok-txt' : 'warn-txt'}">${esc(NG.VIAB_NIO[v.nio_viab_resultado] || v.nio_viab_resultado)}</span>${esc([v.nio_viab_velocidade ? ` · até ${v.nio_viab_velocidade}` : '', v.nio_viab_origem ? ` · ${v.nio_viab_origem === 'manual' ? 'registrada à mão' : v.nio_viab_origem}` : '', v.nio_viab_em ? ` · ${NG.fmtDataHora(v.nio_viab_em)}` : ''].join(''))}` : 'não registrada')}
          ${v.nio_viab_endereco_portal ? linha('Como a Nio cadastrou', esc(v.nio_viab_endereco_portal)) : ''}
          ${v.nio_viab_interesse_id ? linha('Interesse no portal', `<span class="mono">${esc(v.nio_viab_interesse_id)}</span>`) : ''}
          ${v.nio_viab_resultado && v.nio_viab_resultado !== 'viavel' ? '<span class="nota-campo">Portal ≠ viável não nega a venda: confira variações de CEP, rua e número no portal antes de encerrar.</span>' : ''}
          ${linha('Pista do DFV', `<span title="${esc(NG.ajuda.dfv_pista)}">${esc(pistaDfv(v).txt)}</span>`)}
          <span class="nota-campo">${v.dfv_consultado_em ? `Última consulta ${esc(NG.fmtDataHora(v.dfv_consultado_em))}${v.dfv_dias != null ? ` · há ${esc(v.dfv_dias)} d` : ''}` : 'Ainda não consultado'} · ${esc(NG.TEXTOS_DFV.trava)}</span>
          ${v.dfv_dispensado ? `<span class="nota-campo">Dispensado pelo admin: ${esc(v.dfv_dispensa_motivo || '')}</span>` : ''}`,
        rotuloEditar: 'Consultar a pista do DFV',
        // Prompt 27: a viabilidade oficial se registra no cartão "Viabilidade" (topo da ficha); aqui fica só a pista do DFV.
        editar: () => `<div class="dfv-bloco" data-dfv>
          <div class="f-sub">Base DFV (pista — não decide a venda)</div>
          <div data-dfv-campos>${NG.dfvCampos(v)}</div>
          <div class="f-form-acoes">
            <button type="button" class="btn btn-ghost" data-f="cancelar">Cancelar</button>
            ${ehAdmin && !v.dfv_dispensado ? '<button type="button" class="btn btn-ghost" data-f="dfv-dispensar">Dispensar (admin)</button>' : ''}
            <button type="button" class="btn btn-acc" data-f="dfv-salvar">Salvar consulta do DFV</button>
          </div>
          <label class="campo" data-dispensa hidden>Motivo da dispensa (fica no histórico)<input type="text" placeholder="DFV fora do ar; confirmado no portal PAP"></label>
          <span class="nota-campo">O endereço não se edita aqui: as travas de área e de duplicidade rodam na entrada da venda.</span>
        </div>`,
      },
      {
        id: 'plano', titulo: 'Plano, valor e pagamento',
        resumo: [planoTxt, v.valor_mensal != null ? m(Number(v.valor_mensal) + valorAd) : null, formaTxt].filter(Boolean).join(' · '),
        corpo: () => `${linha('Plano', esc(v.plano_nome || '—'))}
          ${v.plano_velocidade ? linha('Velocidade', esc(v.plano_velocidade)) : ''}
          ${linha('Valor mensal', v.valor_mensal != null ? `<span class="mono">${esc(m(Number(v.valor_mensal) + valorAd))}</span>${valorAd ? ` <small class="apagado">plano ${esc(m(v.valor_mensal))} + ${esc(m(valorAd))}</small>` : ''}` : '—')}
          ${linha('Adicionais', esc(listaAd || '—'))}
          ${linha('Forma', esc(formaTxt))}
          ${linha('1º vencimento', esc(v.primeiro_vencimento ? `${NG.fmtDiaISO(v.primeiro_vencimento)} · ${cartao ? 'cobra todo dia' : 'depois todo dia'} ${v.vencimento_dia}` : cartao ? 'no dia da instalação' : '25 dias após a instalação'))}
          ${v.plano_taxa_a_vista ? linha('Fidelidade', 'sem fidelidade · taxa de habilitação à vista na 1ª fatura') : ''}
          <span class="nota-campo">Plano e forma de pagamento saem da tabela vigente. Upsell ou troca no portal: use <b>Trocar plano ou pagamento</b> (backoffice) — o valor e a comissão se recalculam.</span>`,
        rotuloEditar: 'Trocar plano ou pagamento',
        editar: ehBO() && v.status !== 'saida' ? () => {
          const atual = (d.planos || []).find((x) => x.id === v.plano_id) || {};
          const opcoes = (d.planos || []).filter((x) => (!atual.cluster || x.cluster === atual.cluster) && (!atual.portfolio || x.portfolio === atual.portfolio));
          const preco = (x) => `${m(x.preco)} boleto${x.preco_cartao ? ` · ${m(x.preco_cartao)} cartão` : ''}`;
          return `<form class="f-formulario" data-form="ed_plano" novalidate>
            <label class="campo">Plano (mesma faixa de preço da cidade)<select name="plano">${opcoes.map((x) => `<option value="${esc(x.id)}"${x.id === v.plano_id ? ' selected' : ''}>${esc(x.nome)} — ${esc(preco(x))}</option>`).join('')}</select></label>
            <label class="campo">Forma de pagamento<select name="forma">${Object.entries(FORMAS).map(([k, tx]) => `<option value="${k}"${k === v.forma_pagamento ? ' selected' : ''}>${esc(tx)}</option>`).join('')}</select></label>
            <label class="campo">Telefone fixo<select name="fixo"><option value="0"${temFixo() ? '' : ' selected'}>Não tem</option><option value="1"${temFixo() ? ' selected' : ''}>Tem</option></select></label>
            <span class="nota-campo">O valor sai da tabela: o preço do cartão só vale com cartão. Prometer o preço do cartão a quem paga no boleto é desconto fora da tabela (contrato).</span>
            ${acoesForm('Trocar')}</form>`;
        } : null,
      },
      {
        id: 'pedido', titulo: 'Crédito, biometria e pedido (OS)',
        resumo: [v.nio_pedido || v.nio_os ? `Pedido (OS) #${v.nio_os || v.nio_pedido}` : 'pedido (OS) depois da biometria',
          v.biometria_status === 'pendente' && v.biometria_link_enviado_em
            ? `link enviado pela Nio ${NG.fmtDataHora(v.biometria_link_enviado_em)}`
            : `biometria ${NG.BIOMETRIA[v.biometria_status] || NG.BIOMETRIA.nao_enviada}`,
          v.credito_resultado ? `crédito ${NG.CREDITO[v.credito_resultado]}` : null].filter(Boolean).join(' · '),
        corpo: () => `${linha('Nº do pedido (OS)', `<span class="mono">${esc(v.nio_os || v.nio_pedido || '—')}</span>${v.nio_os_em ? ' · ' + esc(NG.fmtDataHora(v.nio_os_em)) : ''}`)}
          ${linha('Contrato Nio', `<span class="mono">${esc(v.nio_contrato || '—')}</span>`)}
          ${linha('Interesse no portal', `<span class="mono">${esc(v.nio_viab_interesse_id || '—')}</span>`)}
          ${linha('Análise de crédito', esc(v.credito_resultado ? `${NG.CREDITO[v.credito_resultado]}${v.credito_em ? ' · ' + NG.fmtDataHora(v.credito_em) : ''}` : '—'))}
          ${linha('Biometria (link da Nio)', esc(`${NG.BIOMETRIA[v.biometria_status] || NG.BIOMETRIA.nao_enviada}${v.biometria_link_enviado_em ? ' · link enviado pela Nio ' + NG.fmtDataHora(v.biometria_link_enviado_em) : ''}${v.biometria_validada_em ? ' · validada ' + NG.fmtDataHora(v.biometria_validada_em) : ''}`))}
          ${avisosMari(['BIO1', 'BIO3'])}
          ${linha('Venda bruta em', esc(v.vendido_em ? NG.fmtDataHora(v.vendido_em) : v.nio_os && v.forma_pagamento === 'cartao' ? '— OS gerada; conta quando o cliente cadastrar o cartão' : '— ainda não é venda'))}
          ${linha('Vendedor', esc(v.vendedor_nome || '—'))}
          ${v.status === '0_qualificado' ? botoesPortal : ''}
          <div class="f-sub">Conferências do contrato</div>
          ${trava('Sem produto ativo / não era cliente Nio', v.trava_sem_produto_ativo, 'não ✓')}
          ${trava('Sem cancelamento nos últimos 30 d', v.trava_sem_cancelamento_30d, 'não ✓')}
          ${trava('Dentro da área de atuação', v.trava_area, v.cidade ? `${v.cidade} ✓` : '✓')}
          ${trava('Cobertura Nio no endereço', v.trava_cobertura)}
          ${trava('CPF/CNPJ válido', v.trava_cpf_valido)}
          ${trava('Endereço e telefone confirmados', v.trava_contato_confirmado)}`,
        editar: () => `<form class="f-formulario" data-form="ed_pedido" novalidate>
          <div class="grade2"><label class="campo">Nº do pedido (OS)<input type="text" name="os" value="${esc(v.nio_os || v.nio_pedido || '')}" autocomplete="off"></label>
          <label class="campo">Contrato Nio<input type="text" name="contrato" value="${esc(v.nio_contrato || '')}"></label>
          <label class="campo">Interesse no portal<input type="text" name="interesse" value="${esc(v.nio_viab_interesse_id || '')}" autocomplete="off"></label>
          <label class="campo">Análise de crédito<select name="credito">${NG.opcoes(NG.CREDITO, v.credito_resultado)}</select></label>
          <label class="campo">Biometria (link)<select name="biometria">${optBiometria(v.biometria_status)}</select></label>
          <label class="campo">Vendedor<select name="vendedor"><option value="">—</option>${vendedores.map((u) => `<option value="${u.id}" ${u.id === v.vendedor_id ? 'selected' : ''}>${esc(u.nome)}</option>`).join('')}</select></label></div>
          <label class="campo">Link da biometria<input type="url" name="link" value="${esc(v.biometria_link || '')}" placeholder="https://…" autocomplete="off"></label>
          <span class="nota-campo">A etapa só anda pelo botão do próximo passo. Venda = crédito aprovado + biometria validada + pedido (OS) aberto + viabilidade do portal (o banco confere); o agendamento vem depois.</span>
          ${acoesForm('Salvar')}</form>`,
      },
      {
        id: 'instalacao', titulo: 'Instalação',
        resumo: v.instalado_em ? `instalada ${NG.fmtData(v.instalado_em)}${v.docs_dispensados_em ? '' : v.docs_entregues_em ? ' · docs ✓' : v.docs_prazo_em ? ` · docs até ${NG.fmtData(v.docs_prazo_em)}` : ''}`
          : v.instalacao_agendada_para ? `${diaSemanaData(v.instalacao_agendada_para)} · ${NG.janela(v.instalacao_agendada_para)}` : vendida ? 'sem data' : 'depois da venda',
        corpo: () => {
          const h = v.vendido_em && v.agendamento_registrado_em ? (new Date(v.agendamento_registrado_em) - new Date(v.vendido_em)) / 3600000 : null;
          return `${linha('Agendada para', esc(v.instalacao_agendada_para ? `${diaSemanaData(v.instalacao_agendada_para)} · ${NG.janela(v.instalacao_agendada_para)}` : '—'))}
            ${v.biometria_validada_em ? linha('Biometria validada', esc(NG.fmtDataHora(v.biometria_validada_em))) : ''}
            ${linha('Agendamento', h != null ? `${esc(NG.fmtHoras(h))} depois da venda · ${h <= 4 ? '<span class="ok-txt">dentro das 4 h</span>' : '<span class="warn-txt">fora das 4 h</span>'}` : v.status === '1_vendido' && v.horas_sem_agendamento != null ? `<span class="${Number(v.horas_sem_agendamento) > 4 ? 'bad-txt' : 'warn-txt'}">sem agendamento há ${esc(NG.fmtHoras(v.horas_sem_agendamento))}</span>` : '—')}
            ${trilhaAgenda(v)}
            ${avisosMari(['INSTALACAO', 'VESPERA'])}
            ${linha('Preferência do cliente', esc(v.instalacao_preferencia || '—'))}
            ${v.instalacao_turno ? linha('Turno agendado no portal', esc(TURNO[v.instalacao_turno] || v.instalacao_turno)) : ''}
            ${linha('Instalada em', esc(v.instalado_em ? NG.fmtDataHora(v.instalado_em) : '—'))}
            ${linha('Situação OSAB', esc(v.nio_situacao || '—'))}
            ${v.nio_pendencia_cod || v.nio_pendencia_desc ? linha('Pendência Nio', `<span class="warn-txt">${esc([v.nio_pendencia_cod, v.nio_pendencia_desc].filter(Boolean).join(' · '))}</span>`) : ''}
            ${linha('Documentos à Nio', esc(v.docs_dispensados_em ? 'dispensados — venda remota, o aceite é a biometria da Nio' : v.docs_entregues_em ? `entregues ${NG.fmtDataAno(v.docs_entregues_em)}` : v.docs_prazo_em ? `prazo ${NG.fmtData(v.docs_prazo_em)} (15 dias)` : '—'))}`;
        },
        editar: vendida && v.status !== 'saida' ? () => `<form class="f-formulario" data-form="ed_instalacao" novalidate>
          <div class="grade2">${campoData('Data da instalação', 'dia', v.instalacao_agendada_para ? NG.diaSP(v.instalacao_agendada_para) : '')}
          ${campoPeriodo('periodo', v.instalacao_agendada_para ? periodoDe(v.instalacao_agendada_para) : '08:00')}
          ${campoData('Docs entregues à Nio em', 'docs', v.docs_entregues_em ? NG.diaSP(v.docs_entregues_em) : '')}</div>
          <span class="nota-campo">Mudar a data conta como reagendamento e limpa a pendência da Nio. Instalada/ativa chega pelo OSAB.</span>
          ${acoesForm('Salvar')}</form>` : null,
      },
      {
        id: 'comissao', titulo: 'Comissão',
        resumo: v.comissao_paga != null ? `paga ${m(v.comissao_paga)}` : v.status === 'saida' ? '—' : v.comissao_prevista != null ? `prevista ${m(v.comissao_prevista)}` : '—',
        corpo: () => `${linha('Prevista', `<span class="mono">${esc(m(v.comissao_prevista))}</span>`)}
          <span class="nota-campo">${esc(`${m(v.comissao_nominal)} nominal · ${m(v.comissao_adicionais)} adicionais · ${m(v.bonus_transicao_previsto)} transição · ${m(v.bonus_nmei_previsto)} NMEI`)}</span>
          ${linha('Paga', v.comissao_paga != null ? `<span class="mono ok-txt">${esc(m(v.comissao_paga))}</span>${v.ciclo_pago ? ` · ciclo ${esc(v.ciclo_pago)}` : ''}` : 'aguardando o extrato da Nio')}
          ${Number(v.estorno_previsto || 0) ? linha('Estorno', `<span class="bad-txt">${esc(m(v.estorno_previsto))} previsto · a Nio desconta no extrato</span>`) : ''}
          ${linha('Transição', esc(Number(v.bonus_transicao_previsto) ? `${m(v.bonus_transicao_previsto)} na comissão prevista` : '—'))}
          ${linha('Bônus M-10', m10)}
          ${NG.avisoDowngrade(v) && v.status !== 'saida' ? `<div class="faixa amarelo">${esc(NG.avisoDowngrade(v))}</div>` : ''}
          ${recompra ? `<div class="faixa amarelo">Possível recompra: o endereço já teve ${esc((recompra.detalhe || {}).anteriores || 1)} venda que saiu ou foi cancelada. A Nio aplica multa de R$ 500 por pedido — confirme com o Ricardo.</div>` : ''}`,
      },
      {
        id: 'contatos', titulo: 'Contatos e cadência',
        resumo: `${NG.contatosTxt(d.lim.hoje, d.lim.mes, d.teto)}${d.contatos[0] ? ` · último ${NG.quando(d.contatos[0].em)}` : ''}`,
        corpo: () => `<div class="faixa ${NG.noTetoContato(d.lim.hoje, d.lim.mes, d.teto) ? 'amarelo' : 'cinza'}">Contatos que nós fizemos: ${esc(NG.contatosTxt(d.lim.hoje, d.lim.mes, d.teto))}. Sem teto por dia ou mês; os toques automáticos da Mari só saem seg–sex 9–21, sáb 10–16, nunca domingo ou feriado.</div>
          ${d.contatos.length ? `<div class="timeline">${d.contatos.slice(0, 10).map((c) => `<div class="tl-item"><span class="tl-dot ${c.direcao === 'entrada' ? '' : 'futuro'}"></span><div class="tl-txt"><strong>${esc(CANAIS[c.canal] || c.canal)} · ${c.direcao === 'entrada' ? 'recebido' : 'enviado'} · ${esc(c.por)}</strong><span>${esc(NG.fmtDataHora(c.em))}${c.resumo ? ' · ' + esc(c.resumo) : ''}</span></div></div>`).join('')}</div>` : '<span class="nota-campo">Nenhum contato registrado.</span>'}`,
        rotuloEditar: 'Registrar contato',
        editar: v.status === 'saida' ? null : () => FORMS.contato(v),
      },
      {
        id: 'historico', titulo: 'Histórico de eventos',
        resumo: d.eventos.length ? `${d.eventos.length} ${d.eventos.length === 1 ? 'evento' : 'eventos'} · último ${NG.quando(d.eventos[d.eventos.length - 1].criado_em)}` : 'sem eventos',
        corpo: () => `<div class="timeline">${[...d.eventos].reverse().map((e) => eventoHtml(e, v)).join('') || '<span class="carregando">Sem eventos</span>'}${proximosMarcos(v)}</div>`,
      },
    ];
  }

  function render() {
    desenhar();
    const fs = raiz && raiz.querySelector('[data-form="saida"]');
    if (fs) ajustarSaida(fs, true);
    aplicarPorta();
  }

  // 17/11 (caso Geraldo, Ricardo: "O status do GED precisa ficar claro, para todos os usuários"): o que o GED360 diz da biometria
  // fica no card Agora, para qualquer perfil — a biometria é fato da Nio; o NIOGEN só mostra e só o robô (ou o admin) grava.
  const haGed = (iso) => { const m = Math.max(0, Math.round((Date.now() - new Date(iso)) / 60000)); return m < 60 ? `${m} min` : m < 2880 ? `${Math.floor(m / 60)} h` : `${Math.floor(m / 1440)} d`; };
  function gedLinha() {
    const a = d && !d.soConversa && d.andamento;
    if (!a || !a.bio_resultado || (d.v && d.v.instalado_em)) return '';
    // 18/11 (Ricardo: "GED360 só se der risco" no card Agora): aprovada ou aguardando a Nio não aparece aqui — o status segue
    // no degrau Biometria e no detalhe da ficha. Fica só quando o GED360 dá risco ou levanta alerta.
    // 19/11 (L-203, Ricardo: "Sinaliza de forma clara o status do GED"): enquanto a vez é da biometria (link enviado, aguardando
    // o cliente), o card Agora mostra o que o GED360 diz — envio, protocolo e quando foi lido. Depois dessa etapa, só risco/alerta.
    const naBio = d.porta && d.porta.situacao && d.porta.situacao.codigo === 'qualificado_biometria';
    if (a.bio_acao !== 'risco' && !a.bio_alerta && !naBio) return '';
    const cls = a.bio_acao === 'risco' || a.bio_alerta ? 'bad' : a.bio_acao === 'aprovada' ? 'ok' : 'wait';
    const extra = naBio && cls === 'wait'
      ? `${a.bio_envio ? ` · link enviado ${esc(NG.fmtDataHora(a.bio_envio))}` : ''} · protocolo ${esc(a.bio_protocolo || '—')} · aguardando o cliente fazer`
      : '';
    return `<div class="fc2-ged ${cls}" title="Biometria lida no GED360 da Nio · protocolo ${esc(a.bio_protocolo || '—')}"><b>GED360:</b> ${esc(a.bio_rotulo || a.bio_resultado)}${extra}${a.bio_lido_em ? ` · lido há ${esc(haGed(a.bio_lido_em))}` : ''}</div>`;
  }
  // Card Agora (passo 6, Ricardo 17/11): os botões de ação do passo da vez, tirados do painel de ações, à vista e do mesmo
  // tamanho (até 4). Só botões que viram evento na porta ou consultas; formulários e o resto continuam em "Ações".
  const F_CARD = ['bio-ler', 'os-ler', 'consultar-portal', 'viab-rapido', 'reabrir', 'virar-venda', 'conv-espera', 'pend-abrir'];
  function botoesDoPasso(html) {
    const tpl = document.createElement('template');
    tpl.innerHTML = html || '';
    const vistos = new Set();
    return [...tpl.content.querySelectorAll('button[data-momento], button[data-csaida], button[data-f]')]
      .filter((b) => !b.closest('form, [hidden], details') && (b.dataset.momento || b.dataset.csaida || F_CARD.includes(b.dataset.f)))
      .filter((b) => { const k = b.textContent.trim(); if (vistos.has(k)) return false; vistos.add(k); return true; })
      .slice(0, 4)
      .map((b) => { b.className = `btn${b.classList.contains('btn-acc') ? ' btn-acc' : ''}`; return b.outerHTML; }).join('');
  }

  // ---------- passo 6 (0269): os botões vêm da porta ----------
  // Regra de ouro 3: "Botão só existe se o banco aceita aquele evento naquela situação — e mostra, antes do clique, o que vai
  // desencadear." d.porta = porta_botoes(conversa, venda). A ficha continua decidindo QUAL é o próximo passo; a porta decide se
  // ele vale agora: o recusado sai da tela e vai para "Não vale agora" com a frase do banco; o aceito ganha o "vai acontecer".
  const EV_F = { reabrir: 'reabrir', 'virar-venda': 'virar_venda', 'trocar-titular': 'trocar_titular', mover: 'mover_admin:*',
    'saida-form': 'saida:*', 'conv-espera': 'aguardar', 'fc-concluir': 'dispensar', 'af-dec': 'antifraude:*' };
  function eventoDe(el) {
    const ds = el.dataset || {};
    if (ds.momento) return `momento:${ds.momento}${ds.r && ['viabilidade', 'credito', 'biometria'].includes(ds.momento) ? `:${ds.r}` : ''}`;
    if (ds.csaida) return `silenciar:${ds.csaida}`;
    return (ds.f && EV_F[ds.f]) || null;
  }
  const semDepois = (t) => String(t || '').replace(/\s*Depois:.*$/, '');
  function portaResp(ev) {
    const E = d && d.porta && d.porta.eventos;
    if (!E || !ev) return null;
    if (E[ev]) return E[ev];
    if (ev.endsWith(':*')) {   // família (Saída…): vale se algum motivo dela vale
      const ks = Object.keys(E).filter((k) => k.startsWith(ev.slice(0, -1)));
      if (!ks.length) return null;
      const ok = ks.find((k) => E[k].ok);
      return ok ? { ok: true, efeito: semDepois(E[ok].efeito) } : { ok: false, frase: E[ks[0]].frase };
    }
    const p = ev.split(':');
    for (let k = p.length - 1; k >= 1; k -= 1) { const f = `${p.slice(0, k).join(':')}:*`; if (E[f]) return E[f]; }
    return null;
  }
  function aplicarPorta() {
    if (!raiz || !d || !d.porta || !d.porta.eventos) return;
    const fora = new Map();
    raiz.querySelectorAll('button[data-momento], button[data-csaida], button[data-f], [role="menuitem"][data-f]').forEach((el) => {
      const p = portaResp(eventoDe(el));
      if (!p) return;
      const rot = el.textContent.replace(/\s+/g, ' ').trim();
      if (!p.ok) { if (rot && p.frase) fora.set(rot, p.frase); el.remove(); return; }
      if (p.ok && p.frase) { el.classList.add('so-admin'); el.dataset.aviso = p.frase; }   // 0273: liberado só para o admin
      if (p.efeito) {
        el.dataset.efeito = p.efeito;
        if (!el.dataset.tituloAntes) el.dataset.tituloAntes = el.title || '';
        el.title = `${el.dataset.tituloAntes ? `${el.dataset.tituloAntes}\n\n` : ''}${p.ok && p.frase ? `⚠ ${p.frase}\n\n` : ''}Se você clicar: ${p.efeito}`;
      }
    });
    // Saída: só os motivos que a porta aceita nesta situação
    raiz.querySelectorAll('select[data-saida-motivo] option').forEach((o) => {
      if (!o.value || o.selected) return;
      const p = portaResp(`saida:${o.value}`);
      if (p && !p.ok) o.remove();
    });
    raiz.querySelectorAll('[data-porta-fora]').forEach((x) => x.remove());
    raiz.querySelectorAll('.fc-passo-corpo').forEach((b) => b.insertAdjacentHTML('beforeend', '<p class="fc-efeito" hidden data-porta-fora></p>'));
    // no card Agora, o efeito do 1º botão já fica à vista; passar o mouse em outro troca o texto
    const card = raiz.querySelector('.fc2-agcard');
    // 17/11 (caso Geraldo): só o 1º botão do card mostra o efeito sozinho — e só se ele for uma ação (Consultar não muda nada)
    const prim = card && card.querySelector('.fc2-agb > :first-child');
    const linhaC = card && card.querySelector('.fc-efeito');
    // 20/11 (Ricardo: "o texto da faixa azul muda quando se passa o mouse… e acaba aumentando a faixa azul. Deixe ela fixa, com duas
    // linhas… se tiver saída gravada, mostre o motivo na faixa azul"): a faixa fica sempre à vista, com 2 linhas; o texto de base é
    // o motivo da Saída (se houver) ou o efeito do 1º botão; passar o mouse num botão troca, sair dos botões volta à base.
    if (linhaC) {
      const base = saidaTxt() || (prim && prim.dataset.efeito ? efeitoTxt(prim) : 'Passe o mouse num botão para ver o que ele faz antes de clicar.');
      linhaC.dataset.base = base;
      linhaC.dataset.baseAviso = saidaTxt() ? 'saida' : prim && prim.dataset.aviso ? '1' : '';
      voltarEfeito(linhaC);
    }
    const alvo = raiz.querySelector('.fc2-agcard') || raiz.querySelector('.fc-passo-corpo');
    if (fora.size && alvo) {
      alvo.insertAdjacentHTML('beforeend', `<details class="fc-naovale" data-porta-fora><summary>Não vale agora (${fora.size})</summary><ul>${
        [...fora].map(([r, f]) => `<li><b>${esc(r)}</b> — ${esc(f)}</li>`).join('')}</ul></details>`);
    }
  }
  // "Vai acontecer" à vista (não só no title, que o celular não mostra): passar o mouse ou o foco num botão mostra o efeito
  // na linha do card Agora ou do painel de ações.
  function efeitoTxt(b) {   // 17/11: "Ao clicar em “X”: …" — para não parecer que a ação já foi feita
    const rot = b.textContent.replace(/\s+/g, ' ').replace(/^[✓✔]\s*/, '').trim();
    return `${b.dataset.aviso ? `⚠ ${b.dataset.aviso} · ` : ''}Se você clicar em “${rot}”: ${b.dataset.efeito || ''}`;
  }
  // 20/11 (Ricardo: "a direita desses botões, adicione o botão de saída, que é muito usado (discretamente vermelho)"): abre o mesmo
  // formulário da Saída (lista única de motivos). A porta decide se vale ('saida:*'); em Saída ou instalada não aparece.
  function btSaidaAg() {
    const l = d && d.lead;
    if (!ehBO() || !l || ['saida', 'instalada', 'teste_duplicada'].includes(l.destino)) return '';
    if (d.soConversa && silenciadaConv()) return '';
    return '<button type="button" class="btn fc2-ag-saida" data-f="saida-form" data-efeito="abre a Saída: você escolhe o motivo da lista e o lead sai do andamento (a Mari para de falar).">Saída</button>';
  }
  function saidaTxt() {
    const l = d && d.lead;
    if (!l || l.destino !== 'saida') return '';
    const nome = l.saida_nome || l.saida_motivo || 'sem motivo';
    const sub = l.saida_sub && !String(l.saida_sub).toLowerCase().startsWith(String(nome).toLowerCase()) ? ` · ${l.saida_sub}` : '';
    return `⛔ Saída gravada: ${nome}${sub}`;
  }
  function voltarEfeito(linha) {
    if (!linha || linha.dataset.base == null) return;
    linha.textContent = linha.dataset.base;
    linha.classList.toggle('aviso', linha.dataset.baseAviso === '1');
    linha.classList.toggle('saida', linha.dataset.baseAviso === 'saida');
    linha.hidden = false;
  }
  function mostrarEfeito(ev) {
    const b = ev.target && ev.target.closest ? ev.target.closest('[data-efeito]') : null;
    const box = b && b.closest('.fc2-agcard, .fc-passo-corpo');
    const linha = box && box.querySelector('.fc-efeito');
    if (!linha) return;
    linha.textContent = efeitoTxt(b);
    linha.classList.toggle('aviso', !!b.dataset.aviso);
    linha.classList.remove('saida');
    linha.hidden = false;
  }
  function esconderEfeito(ev) {   // 20/11: saiu dos botões do card Agora → volta ao texto de base
    const agb = ev.target && ev.target.closest ? ev.target.closest('.fc2-agb') : null;
    if (!agb || (ev.relatedTarget && agb.contains(ev.relatedTarget))) return;
    voltarEfeito(agb.closest('.fc2-agcard') && agb.closest('.fc2-agcard').querySelector('.fc-efeito'));
  }
  function desenhar() {
    if (!raiz || !d) return;
    if (modo === 'cheia') { renderCheia(); return; }
    if (d.soConversa) { renderConversa(); return; }
    const v = d.v;
    const pr = NG.proximoPasso(v, (d.contatos[0] || {}).em);
    if (!abertos) abertos = new Set();   // 0089: tudo recolhido embaixo; abre o que o operador pedir
    if (edicao) { abertos.add(edicao); detalhes = true; }
    if (formAtivo && (FORMS_NO_CARTAO.includes(formAtivo) || formAtivo.startsWith('conf_'))) detalhes = true;
    const corpoAntes = raiz.querySelector('.f-corpo');
    const rolagem = corpoAntes ? corpoAntes.scrollTop : 0;
    if (modo === 'gaveta') document.title = `${v.cliente_nome} · ${document.title.split(' · ').pop()}`;
    else if (modo === 'pagina') document.title = `${v.cliente_nome} · NIOGEN`;
    const etapa = d.jor ? d.jor.etapa : (NG.etapaDe(v).n || 0);
    const datas = { 2: v.criado_em, 3: v.nio_pedido_em || v.biometria_link_enviado_em, 4: v.vendido_em, 5: v.instalado_em, fim: !!v.docs_entregues_em };
    const vivo = cvComp && convAberta ? raiz.querySelector('.f-conv-host > .cvp-raiz') : null;   // a conversa aberta não perde o rascunho
    const focoAntes = document.activeElement;
    const devolverRolagem = guardarRolagemConv(vivo);

    raiz.innerHTML = `<div class="ficha f-${modo}${largo ? ' f-largo' : ''}${convAberta && d.conversaId && !hostConversa ? ' conv-on' : ''}">
      ${painelConversa()}
      ${cabecalho(v)}
      <div class="f-corpo"><div class="f-col-a">
        ${linhaFunilVenda()}
        ${etapa === 0 ? `<div class="f-saida-linha">Saída · ${esc(v.motivo_saida || 'sem motivo')}${v.interesse_futuro_em ? ` · volta ${esc(NG.fmtDiaISO(v.interesse_futuro_em))}` : ''}</div>` : ''}
        ${regua(passosVenda(v))}
        ${faixaProximo(v, pr)}
        ${formAtivo === 'saida' || formAtivo === 'pend_abrir' ? `<div class="f-form-solto">${FORMS[formAtivo](v)}</div>` : ''}
        ${v.status === 'saida' ? '' : NG.selosFicha(d.avisos, { ignorar: v.id })}${botaoLigarConversa(v)}
        ${linhaStatus(v)}
        </div><div class="f-col-b">
        ${cartaoPendencia(v)}
        <button type="button" class="f-detalhes-cab" data-f="detalhes" aria-expanded="${detalhes}"><b>${detalhes ? '▾' : '▸'} 📋 Dados do cliente e da venda</b><span>cliente, endereço, plano, dados para o portal, viabilidade, pedido, instalação, comissão, lembretes, histórico</span></button>
        <div class="f-detalhes"${detalhes ? '' : ' hidden'}>
        ${detalhes ? `${lembretes(v)}
        ${cartaoViabilidade(v)}
        ${cartaoPortal(v)}
        ${cartaoConferencia(v)}
        ${blocos(v).map((b) => {
          const aberto = abertos.has(b.id);
          const editando = edicao === b.id && b.editar;
          return `<section class="f-bloco${aberto ? ' aberto' : ''}" data-bloco="${b.id}">
            <button type="button" class="f-bloco-cab" data-f="bloco" aria-expanded="${aberto}"><b>${esc(b.titulo)}</b><span>${esc(b.resumo)}</span></button>
            <div class="f-bloco-corpo">
              ${editando ? b.editar() : b.corpo()}
              ${!editando && b.editar ? `<div class="f-bloco-pe"><button type="button" class="btn btn-sm" data-f="editar">${esc(b.rotuloEditar || 'Editar')}</button></div>` : ''}
            </div>
          </section>`;
        }).join('')}` : ''}
        </div>
      </div></div>
    </div>`;
    const corpo = raiz.querySelector('.f-corpo');
    if (corpo && modo !== 'pagina') corpo.scrollTop = rolagem;
    reporConversa(vivo, focoAntes, devolverRolagem);
    ligarDfvSeEditando();
    const f = raiz.querySelector('[data-form] [autofocus]');
    if (f && formAtivo) f.focus({ preventScroll: true });
  }

  // ---------- ficha de CONVERSA (etapa 1: conversa sem venda) ----------
  // 11/11: uma rodada só (antes eram 3 em fila) e a linha da jornada vem da carga compartilhada.
  function credQuem(c, oc) {
    if (!c || !c.credito_resultado || !c.credito_em) return null;
    // 0336: a conversa guarda quem gravou (mari · ficha · humano = ficha/extensão pela venda); antes dela, pela consulta registrada
    const ORIG = { mari: 'Mari', ficha: 'ficha', humano: 'ficha', operador: 'robô do portal', correcao: 'corrigido', sistema: 'sistema' };
    if (ORIG[c.credito_origem]) return ORIG[c.credito_origem];
    if (oc && oc.resultado === c.credito_resultado && Math.abs(new Date(oc.criado_em) - new Date(c.credito_em)) < 5 * 60000) return oc.origem === 'mari' ? 'Mari' : 'ficha';
    return c.credito_origem === 'humano' ? 'ficha' : 'Mari';
  }
  async function carregarConversa(cid, fresco) {
    if (fresco) NG.limparCache();
    // 15/11 noite: a 2ª linha do topo mostra plano · valor · forma também na conversa sem venda (1 leitura por sessão, em paralelo)
    const plP = planosCache ? null : NG.sb.from('config_planos').select('id, codigo, nome, nome_curto, preco, preco_cartao, cluster, portfolio, variante, forma_pagamento_permitida').eq('ativo', true).order('preco')
      .then((r) => { if (!r.error) planosCache = r.data || []; }, () => {});
    // 18/11 (0296): post-it do lead, em paralelo (1 leitura)
    const notaP = Promise.resolve(NG.sb.from('lead_nota').select('texto, atualizado_em').eq('conversa_id', cid).maybeSingle())
      .then((r) => (r && !r.error && r.data ? { texto: r.data.texto, em: r.data.atualizado_em } : null), () => null);
    // 20/11 (Ricardo, L-207: "foi a ficha, não a Mari"): quem gravou o crédito do lead — a última consulta registrada (operador_consultas:
    // 'tela' = ficha/extensão do NIOGEN, 'mari' = a Mari). Vale só se bate com o resultado e a hora gravados na conversa.
    const agP = NG.origemAgenciaDe({ conversa: cid });   // 0528
    const credP = Promise.resolve(NG.sb.from('operador_consultas').select('origem, resultado, criado_em').eq('conversa_id', cid).eq('tipo', 'credito').order('criado_em', { ascending: false }).limit(1))
      .then((r) => (r && !r.error && r.data && r.data[0]) || null, () => null);
    const pedP = pedidoNioAberto('conversa_id', cid);   // 0527: o pedido à Nio em aberto (não some quando o cliente escreve)
    const [rc, jo, rq, rk, rn, rt, rb, ultFala, fnome, lead, lcfg] = await Promise.all([
      NG.sb.from('mari_conversas').select('id, lead_numero, venda_id, telefone, cidade, cep, numero, complemento, endereco_cep, rua_conferir, rua_conferir_em, nio_viab_em, nio_viab_velocidade, cobertura_decisao, cobertura_em, cobertura_detalhe, forma_pagamento, instalacao_preferencia, cluster, segmento, mei, uf, origem, nome_contato, dados, plano_escolhido, chatwoot_conversation_id, chatwoot_status, chatwoot_agente, chatwoot_time, chatwoot_etiquetas, humano_atribuido, nao_contatar, ultima_msg_lead_at, nio_viab_resultado, credito_resultado, credito_em, credito_origem, credito_endereco, credito_formas, credito_consultas, nio_pedido_aberto, antifraude_situacao, antifraude_em, antifraude_hist, status, handoff_motivo, handoff_briefing, handoff_em, quadro_encerrada_motivo, espera_ate, espera_motivo, espera_em, funil_etapa, funil_destino, funil_detalhe, funil_alerta, created_at, cadencia_passo, cadencia_retorno_em, agendamento_retorno, chatwoot_resolvida, time_atribuido, retomada_desde, retomada_passo, retomada_passo_em, retomada_fim_em, retomada_fim, retomada_ligacao_em, janela_acao, janela_acao_em').eq('id', cid).maybeSingle(),
      NG.jornadaLinha({ conversa: cid }),
      NG.sb.from('v_mari_quadro_jornada').select('coluna, itens, itens_total, itens_validados, faltam, plano_nome, trava_cliente_nio, trava_endereco_nio, trava_viabilidade').eq('id', cid).maybeSingle(),
      NG.sb.rpc('mari_cadencia_avaliar', { p_conversa: cid }).maybeSingle(),   // 13/11: só esta conversa (60 ms; a view avalia todas)
      NG.sb.from('mari_turnos').select('id', { count: 'exact', head: true }).eq('conversa_id', cid).in('papel', ['lead', 'mari', 'humano']),
      NG.sb.from('mari_turnos').select('texto, tags, created_at').eq('conversa_id', cid).eq('papel', 'mari').or('tags->>cadencia.not.is.null,tags->>backoffice.eq.retomada').order('created_at'),
      NG.sb.from('chatwoot_acoes').select('id, payload, erro, criada_em').eq('conversa_id', cid).eq('status', 'bloqueada').order('criada_em', { ascending: false }).limit(1),
      ultimaFalaTime(cid),   // 0103 (só usada se o cliente apenas confirmou)
      NG.funilNomes(),       // 0147: nomes de etapa e destino (cache da página)
      opcL(NG.sb.from('v_leads').select('*').eq('conversa_id', cid).limit(1)),   // 13/11 (4a): a trilha da escada
      leadCfg(),
    ]);
    if (plP) await plP;
    await agP;
    if (rc.error || !rc.data) return { erro: rc.error ? NG.msgErro(rc.error) : 'Conversa não encontrada (ou sem permissão).' };
    if (rc.data.venda_id) return { venda: rc.data.venda_id };
    const c = rc.data;
    const ultTime = jo && jo.confirmou_em && ultFala ? ultFala.txt : null;   // 0103
    return {
      soConversa: true, ultTime, ultTimeEm: (ultFala && ultFala.em) || null, fnome, lead, leadCfg: lcfg || [], conv: { ...c, nome: (c.dados && c.dados.nome) || c.nome_contato || 'Contato' },
      jor: jo || null, q: rq.error ? {} : (rq.data || {}),
      cad: { k: rk.error ? null : rk.data, enviados: NG.cadEnviados(rt.data), lista: rt.data || [] },
      conversaId: c.id, convInfo: c, nMsgs: rn.count, bloqueada: ((rb && rb.data) || [])[0] || null,
      chatwoot: NG.linkChatwoot(c.chatwoot_conversation_id),
      nota: await notaP, leadNum: c.lead_numero || null,   // 0296
      pedNio: await pedP,
      credQuem: credQuem(c, await credP),
    };
  }
  // 14/11 (0202, Ricardo: "o NIOGEN não permite corrigir a viabilidade desses clientes"): o endereço do lead vem das COLUNAS da
  // conversa (cep · numero · complemento · endereco_cep do ViaCEP). dados.cep_origem é de onde veio o CEP ("digitado"), não o CEP,
  // e dados.numero não existe — a ficha mostrava "digitado" no CEP e o operador dizia "falta CEP"/"falta o número".
  const convDados = (c) => ((c && c.dados && typeof c.dados === 'object') ? c.dados : {});
  const convCep = (c) => { const n = NG.soDigitos((c && c.cep) || ''); return n.length === 8 ? NG.fmtCep(n) : null; };
  const convLogr = (c) => { const x = convDados(c); return x.rua_confirmada || x.rua_informada || ((c && c.endereco_cep) || {}).logradouro || null; };
  const convRua = (c) => { const r = convLogr(c); const n = String((c && c.numero) || '').trim(); return r ? (n ? `${r}, ${n}` : r) : (n ? `nº ${n}` : null); };
  const convComp = (c) => { const x = convDados(c); const k = String((c && c.complemento) || '').trim();
    return k || (x.complemento_ok === true ? 'sem complemento' : typeof x.complemento_ok === 'string' ? x.complemento_ok : null); };
  // 0096 (Ricardo: "não estou vendo opção para ver os demais dados do cliente"): os valores que a Mari coletou, com copiar.
  function dadosConversa(c) {
    const x = (c.dados && typeof c.dados === 'object') ? c.dados : {};
    const L = [
      ['Nome', x.nome || c.nome_contato], ['Telefone', c.telefone || x.telefone], ['CPF', x.cpf], ['E-mail', x.email],
      ['CEP', convCep(c)], ['Endereço', convRua(c)], ['Complemento', convComp(c)],
      ['Referência', x.referencia], ['Cidade', c.cidade], ['Operadora atual', x.operadora_atual], ['Plano escolhido', c.plano_escolhido],
    ].filter(([, val]) => val != null && String(val).trim() !== '');
    return `<div class="f-lembretes f-dados-conv"><div class="f-lb-cab"><span class="f-rot">DADOS DO CLIENTE (COLETADOS PELA MARI)</span></div>
      ${L.length ? `<dl class="f-dl">${L.map(([k, val]) => `<dt>${esc(k)}</dt><dd><span>${esc(String(val))}</span><button type="button" class="f-copia" data-copiar="${esc(String(val))}" title="Copiar ${esc(k)}">⧉</button></dd>`).join('')}</dl>`
        : '<span class="apagado">A Mari ainda não coletou dados deste cliente.</span>'}</div>`;
  }
  // 12/11: as partes da ficha de conversa (a gaveta desenha em faixas; a tela cheia do Live, no card Agora e nos cards).
  function conversaPartes() {
    const c = d.conv;
    const j = d.jor || {};
    const q = d.q || {};
    const dono = donoConversa(c);
    const nivel = j.nivel || 'espera';
    const bo = ehBO();
    const bts = [];
    let sozinho = '';
    if (bo && j.botao === 'manual' && d.bloqueada) {
      bts.push('<button type="button" class="btn" data-f="manual-copiar">Copiar o texto</button>', '<button type="button" class="btn btn-acc" data-f="manual-mandei">Já mandei</button>');
      sozinho = SOZINHO.manual;
    } else if (bo && dono.tipo === 'mari' && !c.nao_contatar) {
      bts.push('<button type="button" class="btn btn-acc" data-momento="assumir">Assumir</button>');
      sozinho = SOZINHO.assumir;
    } else if (bo && (dono.tipo === 'pessoa' || dono.tipo === 'time')) {
      bts.push('<button type="button" class="btn btn-acc" data-f="conversa">Abrir a conversa e responder</button>');
      sozinho = SOZINHO.responder;
    }
    const silenciada = c.quadro_encerrada_motivo === 'suporte_nio';
    // 0101 (Ricardo, Valdirene: "agora eu tenho é que aguardar, deixar em standby"): espera ativa = marcada e o cliente não
    // escreveu depois. Some da Sua vez até o dia (09h) e volta como "Retomar · motivo"; se ele escrever antes, a espera cai.
    const emEspera = !!c.espera_ate && (!c.ultima_msg_lead_at || new Date(c.ultima_msg_lead_at) <= new Date(c.espera_em));
    if (silenciada || (emEspera && new Date(c.espera_ate) > new Date())) { bts.length = 0; sozinho = ''; }
    if (bo && !silenciada && emEspera) bts.push('<button type="button" class="btn btn-acc" data-cespera="retomar">▶ Retomar agora</button>');
    else if (bo && !silenciada && !c.nao_contatar && (dono.tipo === 'pessoa' || dono.tipo === 'time')) bts.push('<button type="button" class="btn" data-f="conv-espera">⏸ Aguardar…</button>');
    const amanhaC = NG.somaDias(NG.diaSP(), 1);
    // 0103: o cliente só confirmou ("ok") → o ⏸ Aguardar já vem aberto, com a última fala do time como motivo. Um clique resolve.
    // 15/11 (Ricardo, moraesligia575: "abriu travada… não permite fazer nada"): na ficha nova o formulário aberto vira a gaveta com
    // véu; abrir sozinho prendia a tela (o X e o véu limpavam e a regra reabria). Agora só a dica; o ⏸ Aguardar abre no clique.
    // E "Pediu um consultor" não é "só confirmou": o "ok" é a resposta ao "já chamei o consultor" — o time precisa falar.
    const confC = bo && soConfirmou(j) && !emEspera && !silenciada && !c.nao_contatar && (dono.tipo === 'pessoa' || dono.tipo === 'time')
      && !/^Pediu um consultor/.test(String(j.o_que_fazer || ''));
    const formEspera = formAtivo === 'conv_espera' ? `<form class="f-form" data-form="conv_espera">
        ${confC ? `<span class="f-nota">💬 O cliente só confirmou. Se você ficou de dar um retorno, marque a espera — senão a conversa volta para a sua vez em 4 h úteis.</span>` : ''}
        <label>Aguardando o quê? <input name="motivo" list="f-esp-motivos" maxlength="80" placeholder="ex.: parente decidir" value="${esc(confC && d.ultTime ? d.ultTime : '')}" required autofocus></label>
        <datalist id="f-esp-motivos"><option value="parente/família decidir"><option value="cliente pediu para chamar depois"><option value="cliente mandar os dados"><option value="dia do pagamento do cliente"></datalist>
        <label>Até <input type="date" name="ate" min="${amanhaC}" value="${amanhaC}" required></label>
        <div class="f-prox-bts">${[1, 2, 3, 7].map((n) => `<button type="button" class="btn btn-ghost btn-sm" data-espera-dias="${n}">${n === 1 ? 'amanhã' : `+${n} dias`}</button>`).join('')}</div>
        <span class="f-nota">Sai do Live e da contagem até o dia, às 9h (aparece em "Acompanhando"). Se o cliente escrever antes, volta na hora. No Chatwoot: nota e conversa adiada até o dia. A Mari continua calada.</span>
        <div class="f-prox-bts"><button type="submit" class="btn btn-acc btn-sm">Aguardar</button><button type="button" class="btn btn-ghost btn-sm" data-f="cancelar">Cancelar</button></div></form>` : '';
    const at = [];
    if (bo && !silenciada) at.push(NG.botaoOperador({ conversaId: c.id }, '⌖ Consultar viabilidade e crédito'));   // 13/11: atalho do operador
    if (bo && !silenciada && (dono.tipo === 'pessoa' || dono.tipo === 'time')) at.push('<button type="button" class="btn btn-ghost btn-sm" data-momento="devolver_mari">Devolver para a Mari</button>');
    if (bo && !c.nao_contatar && c.chatwoot_conversation_id) at.push('<button type="button" class="btn btn-ghost btn-sm" data-momento="parar">Cliente pediu para parar</button>');
    // 0100: Saída e Silenciar (conversa sem venda) · Reativar quando silenciada.
    if (bo && silenciada) at.unshift('<button type="button" class="btn btn-sm" data-csaida="reativar">🔔 Reativar</button>');
    else if (bo && !c.nao_contatar) {
      at.unshift('<button type="button" class="btn btn-sm" data-csaida="suporte_nio" title="Cliente Nio pedindo suporte ou reclamando: não é venda. A Mari cala e ele não volta para o Live.">📵 Cliente Nio · suporte — silenciar</button>');
      at.push('<button type="button" class="btn btn-ghost btn-sm" data-f="saida-form">Saída…</button>');   // 13/11 (4a): o mesmo formulário da venda (lead_sair)
    }
    at.push(`<a class="btn btn-ghost btn-sm" href="mari.html?conversa=${esc(c.id)}">Ver na tela Mari</a>`);
    const itens = Array.isArray(q.itens) ? q.itens.filter((x) => x.obrigatorio !== false) : [];
    const ESTADO = { validado: 'ok', coletado: 'meio', vazio: 'no' };
    const feito = feitoUltimo ? `<div class="f-feito${feitoUltimo.aviso ? ' warn' : ''}" role="status">${esc(feitoUltimo.resumo)}${feitoUltimo.aviso ? `<span>${esc(feitoUltimo.aviso)}</span>` : ''}</div>` : '';
    const k = d.cad.k;
    const viabC = c.nio_viab_resultado;
    // 15/11 (revisão dos fluxos, F3/F4): lead só de conversa também pinta o crédito (antes sempre neutro) e a etapa onde parou.
    const smC = d.lead && d.lead.destino === 'saida' ? d.lead.saida_motivo : null;
    const crC = c.credito_resultado;
    const crPadrao = c.credito_endereco === 'padrao' && /^aprovado/.test(crC || '');
    const pCredC = smC === 'credito_negado' ? { s: 'x', d: 'negado · saída' }
      : crPadrao ? { s: 'wa', d: 'endereço padrão · consultar de novo' }
      : /^aprovado/.test(crC || '') ? { s: 'ok', d: crC === 'aprovado_cartao' ? 'aprovado só no cartão' : 'aprovado' }
      // 20/11 (Ricardo, L-207): negado é etapa que parou — vermelho na Jornada (outro CPF ainda pode reabrir)
      : crC === 'negado_antifraude' ? { s: 'x', d: 'negado · antifraude' }
      : crC === 'negado_debito' ? { s: 'x', d: 'negado · débito na Nio' }   // 0380 (L-70)
      : crC === 'negado' ? { s: 'x', d: 'negado · outro CPF?' }
      : crC === 'pendente' ? { s: 'wa', d: 'pendente' } : crC === 'pedido_em_andamento' ? { s: 'wa', d: 'já tem pedido Nio no CPF' } : crC === 'pedido_endereco' ? { s: 'wa', d: 'já tem pedido Nio no endereço' } : { s: 'no', d: '' };
    const formC = viabC !== 'viavel' && liberacaoEspera();   // 01/12: formulário de liberação enviado à Nio
    const pViabC = ['fachada_nao_atendida', 'cidade_nao_atendida'].includes(smC) ? { s: 'x', d: smC === 'cidade_nao_atendida' ? 'fora da área · saída' : 'sem cobertura · saída' }
      : formC ? { s: 'wa', d: `${FORM_ROT} · enviado ${NG.fmtData(formC.desde)}` }
      : { s: viabC === 'viavel' ? 'ok' : ['sem_viabilidade', 'nao_encontrado', 'posse'].includes(viabC) ? 'wa' : 'no', d: viabC ? (viabC === 'viavel' ? 'portal · ok' : (NG.VIAB_NIO[viabC] || viabC).toLowerCase()) : '' };
    // 01/12 (Ricardo: status do GED sempre na jornada): sem venda não há pedido na Nio, então o link da biometria ainda não saiu
    const passosConv = [
      { nome: 'Viabilidade', ...pViabC },
      { nome: 'Crédito', ...pCredC }, { nome: 'Biometria', s: 'no', d: 'pendente · link não enviado' }, { nome: 'Pedido (OS)', s: 'no', d: '' }, { nome: 'Instalação', s: 'no', d: '' },
    ];
    const travasC = [q.trava_cliente_nio === 'bloqueia' && 'já é cliente Nio', q.trava_endereco_nio === 'bloqueia' && 'endereço com Nio', q.trava_viabilidade === 'bloqueia' && 'sem viabilidade'].filter(Boolean);
    // 0147: destino único + etapa; alerta quando alguém agiu direto no Chatwoot.
    const fn = d.fnome || { etapa: {}, destino: {} };
    const linhaFunil = `<span class="f-nota">${c.funil_destino && c.funil_destino !== 'em_andamento' ? `${c.funil_destino === 'instalada' ? '✅' : '⛔'} Destino: <b>${esc(fn.destino[c.funil_destino] || c.funil_destino)}</b>${c.funil_detalhe ? ` (${esc(c.funil_detalhe)})` : ''} · ` : ''}Etapa: <b>${esc(fn.etapa[c.funil_etapa] || c.funil_etapa || '—')}</b></span>`
      + (c.funil_alerta ? `<span class="f-nota warn">⚠ ${esc(NG.FUNIL_ALERTA[c.funil_alerta] || c.funil_alerta)}. ${c.funil_alerta === 'resolvida_fora_niogen' ? 'Use Saída ▾ abaixo.' : 'O atendimento é só pelo NIOGEN.'}</span>` : '');
    const corpoPasso = `${linhaFunil}${silenciada ? '<span class="f-nota">📵 Silenciada (cliente Nio · suporte): a Mari não responde e ela não volta para o Live, mesmo se ele escrever. "Reativar" desfaz.</span>' : ''}
          ${dono.tipo === 'mari' && nivel !== 'agora' && !silenciada ? '<span class="f-nota">Não precisa fazer nada. Se quiser entrar, assuma antes de escrever.</span>' : ''}
          ${emEspera && !silenciada ? `<span class="f-nota">⏸ Em espera até ${esc(NG.fmtData(c.espera_ate))} · ${esc(c.espera_motivo || '')}. Volta para o Live no dia, ou antes se o cliente escrever.</span>` : ''}
          ${bts.length ? `<div class="f-prox-bts">${bts.join('')}</div>` : ''}
          ${sozinho ? `<span class="f-sozinho">O NIOGEN faz sozinho: ${esc(sozinho)}</span>` : ''}
          ${confC && formAtivo !== 'conv_espera' ? '<span class="f-nota">💬 O cliente só confirmou. Se você ficou de dar um retorno, use ⏸ Aguardar… — senão a conversa volta para a sua vez em 4 h úteis.</span>' : ''}
          ${formEspera}${formAtivo === 'saida' ? `<div class="f-prox-form">${FORMS.saida()}</div>` : ''}
          <div class="f-atalhos-t">Outras ações</div><div class="f-atalhos">${at.join('')}</div>`;
    return { c, j, q, dono, nivel, silenciada, emEspera, corpoPasso, itens, ESTADO, feito, k, passosConv, travasC };
  }
  function renderConversa() {
    const vivo = cvComp && convAberta ? raiz.querySelector('.f-conv-host > .cvp-raiz') : null;
    const focoAntes = document.activeElement;
    const devolverRolagem = guardarRolagemConv(vivo);
    const { c, j, q, dono, nivel, silenciada, corpoPasso, itens, ESTADO, feito, k, passosConv, travasC } = conversaPartes();
    raiz.innerHTML = `<div class="ficha f-${modo}${largo ? ' f-largo' : ''}${convAberta && !hostConversa ? ' conv-on' : ''}">
      ${painelConversa()}
      <header class="f-cab"><div class="f-linha1"><div class="f-nome"><h2>${esc(c.nome)}</h2>${linhaPlano(q.plano_nome || c.plano_escolhido, null, null)}</div><div class="f-ctl">${botaoVoltar()}${modo !== 'pagina' ? '<button type="button" class="g-fechar" data-f="fechar" aria-label="Fechar a ficha">×</button>' : ''}</div></div>
        <div class="f-local">${linkConversa()}${chipsConversa(c)}<span class="f-local-txt">${esc([c.cidade, c.origem ? NG.origemTxt(c) : ''].filter(Boolean).join(' · ') || '—')}</span></div></header>
      <div class="f-corpo"><div class="f-col-a">
        ${regua(passosConv)}
        ${quadroPasso('conversa', silenciada ? 'dim' : (NIVEL_CLS[nivel] || 'dim'), silenciada ? 'SILENCIADA' : (NIVEL_ROT[nivel] || 'PRÓXIMO PASSO'),
          silenciada ? 'Cliente Nio · suporte — fora do Live' : (j.o_que_fazer || 'Mari atendendo'), corpoPasso, formAtivo === 'conv_espera' || formAtivo === 'saida')}${feito}
        <div class="f-linha-status">
          <div class="f-st-g"><span class="f-rot">MARI</span><span class="f-chip">dados ${esc(q.itens_validados ?? 0)}/${esc(q.itens_total ?? 0)}</span></div>
          ${linhaEstorno(travasC, 'cliente Nio · cancelou < 30 d · endereço · área · viabilidade')}
        </div>
        </div><div class="f-col-b">
        <button type="button" class="f-detalhes-cab" data-f="detalhes" aria-expanded="${detalhes}"><b>${detalhes ? '▾' : '▸'} 📋 Dados do cliente</b><span>o que a Mari coletou (nome, CPF, endereço, contato) e os lembretes</span></button>
        <div class="f-detalhes"${detalhes ? '' : ' hidden'}>
        ${detalhes ? `${dadosConversa(c)}<div class="f-lembretes"><div class="f-lb-cab"><span class="f-rot">LEMBRETES AUTOMÁTICOS · CADÊNCIA DO LEAD</span></div>
          <div class="f-cad">${['24 h', 'D3', 'Ligação', 'D7', 'D15'].map((x, i) => `${i ? '<i class="f-cad-s">›</i>' : ''}<span class="f-cad-p">${esc(x)}</span>`).join('')}</div>
          ${dono.tipo === 'pessoa' || dono.tipo === 'time' ? '<span class="apagado">Parada: a conversa está com uma pessoa. Volta se devolver para a Mari.</span>'
            : k && k.proximo_passo && k.proximo_em ? `<span>Próximo: <b>${esc(k.proximo_passo)} · ${esc(NG.fmtDiaSemana(k.proximo_em))} ${esc(NG.fmtDataHora(k.proximo_em))}</b>${k.bloqueio && k.bloqueio !== 'aguardando' ? ` · ${esc(k.bloqueio)}` : ''}</span>` : '<span class="apagado">Nenhum lembrete marcado agora.</span>'}</div>
        ${itens.length ? `<div class="f-lembretes"><div class="f-lb-cab"><span class="f-rot">DADOS QUE A MARI COLETOU</span></div><div class="f-itens">${itens.map((x) => `<span class="f-item ${ESTADO[x.estado] || 'no'}">${x.estado === 'validado' ? '✓' : x.estado === 'vazio' ? '○' : '◐'} ${esc(x.nome)}</span>`).join('')}</div></div>` : ''}` : ''}
        </div>
      </div></div>
    </div>`;
    reporConversa(vivo, focoAntes, devolverRolagem);
  }

  function ligarDfvSeEditando() {
    consultarDfv = null;
    const bloco = raiz.querySelector('[data-dfv-campos]');
    if (!bloco) return;
    NG.ligarLinkDfv(raiz.querySelector('[data-dfv]'));
    consultarDfv = NG.ligarDfvAuto(bloco, () => ({ cep: d.v.cep, numero: d.v.numero, complemento: d.v.complemento }), {
      // Escolher a unidade do prédio grava o complemento (igual à venda.html).
      aoEscolher: async (comp) => {
        const { error } = await NG.sb.from('vendas').update({ complemento: comp || null }).eq('id', d.v.id);
        if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
        d.v.complemento = comp || null;
      },
      aoMudar: (r) => { if (r && r.resultado !== 'precisa_numero') NG.toast('Base DFV consultada — confira e toque em "Salvar consulta do DFV".', 'ok'); },
    });
  }

  // quieto (10/11): recarga automática (eco da conversa, refresh de 60 s do Live) — só redesenha se o dado mudou e nunca
  // por cima de um formulário aberto (não apaga o que a pessoa está digitando).
  let sigDados = '';
  async function recarregar(op) {
    if (!idAtual) return;
    const quieto = !!(op && op.quieto);
    if (quieto && (formAtivo || edicao)) return;
    const id = idAtual;
    const ehConv = String(id).startsWith('c:');
    const fresco = !quieto && !(op && op.abrindo);   // depois de ação: dado fresco; ao abrir ou no eco, o que já está em memória
    // Passo 6 (0269, regra de ouro 3): os botões que valem nesta situação e o que cada um faz — na mesma rodada, em paralelo.
    // Sem resposta (função fora do ar ou ainda não publicada): a ficha desenha como antes, sem esconder nada.
    const pPorta = NG.sb.rpc('porta_botoes', ehConv ? { p_conversa: id.slice(2) } : { p_venda: id })
      .then((x) => (x.error ? null : x.data), () => null);
    const r = ehConv ? await carregarConversa(id.slice(2), fresco) : await carregar(id, fresco);
    if (r && !r.erro && !r.venda) r.porta = await pPorta;
    if (id !== idAtual) return;   // trocou de venda no meio
    let sig = '';
    try { sig = JSON.stringify(r); } catch (e) { sig = String(Date.now()); }
    if (quieto && (sig === sigDados || formAtivo || edicao)) return;
    sigDados = sig;
    if (r.venda) { idAtual = r.venda; abrir(r.venda); return; }   // a conversa virou venda: abre a ficha da venda
    if (r.erro) {
      d = null;
      raiz.innerHTML = `<div class="ficha f-${modo}"><header class="f-cab"><div class="f-linha1"><h2>${ehConv ? 'Conversa' : 'Venda'}</h2>${modo !== 'pagina' ? '<button type="button" class="g-fechar" data-f="fechar" aria-label="Fechar">×</button>' : ''}</div></header>
        <div class="f-corpo"><div class="placeholder">${esc(r.erro)} <a href="vendas.html">Voltar a Vendas</a></div></div></div>`;
      return;
    }
    if (d && d.estrela != null && !r.erro) r.estrela = d.estrela;   // mantém o ⭐ já lido entre recargas (a leitura abaixo confirma)
    d = r;
    render();
    extrasCab(id);
  }
  // 01/12 (Ricardo): ⭐ estrela (0464) e o selo Regular/BTU da cidade — lidos depois de desenhar, sem segurar a abertura da ficha.
  let areaCache = null;   // config_area ativa (cidade, uf, cluster), uma leitura por página
  async function extrasCab(id) {
    if (!d || id !== idAtual) return;
    const ehConv = String(id).startsWith('c:');
    const cid = d.conversaId || (ehConv ? id.slice(2) : null);
    const vid = !ehConv && d.v ? d.v.id : null;
    const filtro = [cid ? `conversa_id.eq.${cid}` : '', vid ? `venda_id.eq.${vid}` : ''].filter(Boolean).join(',');
    const [re, ra] = await Promise.all([
      ehBO() && filtro ? NG.sb.from('lead_estrelas').select('id').or(filtro).limit(1) : Promise.resolve(null),
      areaCache ? Promise.resolve(null) : NG.sb.from('config_area').select('cidade, uf, bairro, cluster').eq('ativo', true),
    ]);
    if (ra && !ra.error) areaCache = ra.data || [];
    if (!d || id !== idAtual) return;
    const est = !!(re && !re.error && (re.data || []).length);
    const mudou = est !== !!d.estrela || (ra && !ra.error);
    d.estrela = est;
    if (mudou && !formAtivo && !edicao) render();
  }
  // A faixa de preço da cidade (config_area: regular ou btu). Vem do que a Mari gravou na conversa ou da cidade (CEP ou dita na conversa).
  const normA = (s) => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').trim().toLowerCase();
  function clusterCidade() {
    if (!d) return null;
    const c = d.soConversa ? d.conv || {} : d.v || {};
    const cv = d.conv || d.convInfo || {};
    const cidade = c.cidade || cv.cidade;
    const uf = c.uf || cv.uf;
    if (!cidade) return null;
    let cl = (d.soConversa ? c.cluster : null) || null;
    if (!cl && areaCache) {
      const a = areaCache.filter((x) => normA(x.cidade) === normA(cidade) && (!uf || normA(x.uf) === normA(uf)) && !x.bairro)[0]
        || areaCache.filter((x) => normA(x.cidade) === normA(cidade) && (!uf || normA(x.uf) === normA(uf)))[0];
      cl = a ? a.cluster : areaCache.length ? 'fora' : null;
    }
    return cl ? { cl, cidade: [cidade, uf].filter(Boolean).join('-') } : null;
  }
  function seloCluster() {
    const x = clusterCidade();
    if (!x) return '';
    const T = { regular: ['Regular', 'ok', 'Cidade Regular: tabela cheia, com desconto no cartão.'],
      btu: ['BTU', 'warn', 'Cidade BTU (Oferta 50%): tabela própria, sem desconto no cartão.'],
      fora: ['Fora da área', 'bad', 'A cidade não está na área de atuação ativa (config_area).'] };
    const t = T[String(x.cl).toLowerCase()] || [String(x.cl).toUpperCase(), 'mute', `Faixa de preço da cidade: ${x.cl}.`];
    return `<span class="fc-pill ${t[1]} fc-cluster" title="${esc(`${x.cidade} · ${t[2]}`)}">${esc(t[0])}</span>`;
  }
  function botaoEstrela() {
    if (!d || !ehBO() || (!d.conversaId && !(d.v && d.v.id))) return '';
    return `<button type="button" class="fc-estrela${d.estrela ? ' on' : ''}" data-f="fc-estrela" aria-pressed="${!!d.estrela}" title="${d.estrela ? 'Com estrela: fica na Live 2.0 sem critério nenhum. Clique para tirar.' : 'Marcar com estrela: o lead vai para a Live 2.0 e fica lá até você tirar a estrela'}">${d.estrela ? '★' : '☆'}</button>`;
  }

  // ---------- eventos (delegação na raiz) ----------
  function fecharMenus() {
    raiz && raiz.querySelectorAll('.f-menu-lista').forEach((m) => { m.hidden = true; });
    raiz && raiz.querySelectorAll('[data-f="menu"]').forEach((b) => b.setAttribute('aria-expanded', 'false'));
  }
  function ligar(el) {
    el.addEventListener('mouseover', mostrarEfeito);
    el.addEventListener('mouseout', esconderEfeito);
    el.addEventListener('focusin', mostrarEfeito);
    el.addEventListener('click', async (ev) => {
      const cp = ev.target.closest('[data-copiar]');
      if (cp) { copiar(cp.dataset.copiar, 'Copiado.'); return; }
      const mo = ev.target.closest('[data-momento]');
      if (mo && d) {
        const qual = mo.dataset.momento;
        const res = mo.dataset.r || null;
        // 18/11 (Ricardo, caso Geraldo: "Cliquei sem querer no botão de validar a biometria"): marcar à mão sempre confirma,
        // dizendo o que o GED360 mostra agora — e não tem desfazer.
        if (qual === 'biometria' && ['validada', 'risco'].includes(res)) {
          const a = (d && d.andamento) || {};
          const ged = a.bio_resultado ? `\n\nO GED360 mostra agora: ${a.bio_rotulo || a.bio_resultado}.` : '';
          if (!window.confirm(`Marcar a biometria como ${res === 'validada' ? 'VALIDADA' : 'COM RISCO'} à mão?${ged}\n\nSó faça isso se o GED360 ou o portal mostram esse resultado. Não tem desfazer.`)) return;
        }
        if (qual === 'parar' && !window.confirm('O cliente pediu para parar?\n\nA conversa ganha a etiqueta nao-contatar, uma nota, é resolvida e ninguém mais chama esse cliente.')) return;
        if (res === 'dispensada' && !window.confirm('A Nio liberou esta venda da biometria (sistema de biometria fora do ar)?\n\nVale como biometria aprovada: a venda segue para a instalação, a comissão é normal e, no cartão, a Mari avisa do cadastro do cartão. Fica registrado quem marcou.')) return;
        if (res === 'negado' && !window.confirm('Crédito negado no CPF do cliente?\n\nO sistema manda ao cliente o pedido de outro CPF e abre a pendência "aguardando outro CPF".')) return;
        mo.disabled = true;
        const r = d.soConversa ? await rodarMomentoConversa(qual) : await rodarMomento(qual, res ? { resultado: res } : {});
        if (!r && mo.isConnected) mo.disabled = false;
        return;
      }
      const ed = ev.target.closest('[data-espera-dias]');
      if (ed) { const i = ed.form && ed.form.querySelector('[name="ate"]'); if (i) i.value = NG.somaDias(NG.diaSP(), Number(ed.dataset.esperaDias)); return; }
      const ce = ev.target.closest('[data-cespera]');
      if (ce && d && d.soConversa) {
        if (!window.confirm('Retomar agora?\n\nA conversa volta para o Live e reabre no Chatwoot.')) return;
        ce.disabled = true;
        const ok = await rodarEsperaConversa(null, null);
        if (!ok && ce.isConnected) ce.disabled = false;
        return;
      }
      const cs = ev.target.closest('[data-csaida]');
      if (cs && d && d.soConversa) {
        fecharMenus();
        cs.disabled = true;
        const res = await rodarSaidaConversa(cs.dataset.csaida);
        if (!res && cs.isConnected) cs.disabled = false;
        return;
      }
      const r = ev.target.closest('[data-resolver]');
      if (r && d) {
        const qual = r.dataset.resolver;
        if (qual === 'pendencia') {   // 0064: leva ao cartão Pendência (vencida já abre o "Encerrar" para quem pode)
          formAtivo = d.pend && d.pend.vencida && ['admin', 'backoffice'].includes((NG.usuario || {}).perfil) ? 'pend_encerrar' : null;
          render();
          const c = raiz.querySelector('[data-pend-card]');
          if (c) c.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
          return;
        }
        if (qual === 'dfv') {   // abre o bloco Endereço em edição e já consulta a base
          edicao = 'endereco';
          formAtivo = null;
          render();
          if (consultarDfv) consultarDfv();
          const b = raiz.querySelector('[data-bloco="endereco"]');
          if (b) b.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
          return;
        }
        formAtivo = qual === 'reagendar' ? 'agendar' : qual;
        render();
        if (FORMS_NO_CARTAO.includes(formAtivo)) {
          const f = raiz.querySelector(`[data-form="${formAtivo}"]`);
          if (f) f.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
        }
        return;
      }
      const b = ev.target.closest('[data-f]');
      if (!b) { if (!ev.target.closest('.f-menu')) fecharMenus(); return; }
      const acao = b.dataset.f;
      if (acao !== 'menu') fecharMenus();
      if (acao === 'fechar') { if (modo === 'cheia') fecharCheia(); else if (modo === 'lado') fecharLado(); else NG.gaveta.fechar(); return; }
      if (acao === 'passo') {   // 10/11: próximo passo recolhido ▸ / expandido ▾
        const k = b.dataset.k;
        if (passoAberto.has(k)) { passoAberto.delete(k); if (formAtivo && !formAtivo.startsWith('conf_') && !FORMS_NO_CARTAO.includes(formAtivo) && formAtivo !== 'saida' && formAtivo !== 'pend_abrir') formAtivo = null; } else passoAberto.add(k);
        render();
        return;
      }
      if (acao === 'voltar-lista') { if (voltarFn) voltarFn(); return; }
      if (acao === 'bio-ler') { abrirBioModal(); return; }   // 0194: biometria no GED360, agora
      if (acao === 'gravar-cnpj') { gravarCnpj(); return; }   // 0548
      if (acao === 'trocar-titular') { trocarTitular(); return; }   // 0210: titular diferente de quem conversa
      if (acao === 'gravar-interesse') { gravarInteresse(); return; }   // 0210: nº do Interesse do portal
      if (acao === 'os-ler') { abrirOsModal(); return; }
      if (acao === 'menu') {
        const lista = b.parentElement.querySelector('.f-menu-lista');
        lista.hidden = !lista.hidden;
        b.setAttribute('aria-expanded', String(!lista.hidden));
        return;
      }
      if (acao === 'copiar-endereco') {
        const t = enderecoPortal(d.v);
        try { await navigator.clipboard.writeText(t); NG.toast('Endereço copiado para colar no portal', 'ok'); } catch (e) { NG.toast(t); }
        return;
      }
      // Prompt 27: "Consultar no portal" é um link (abre a aba nova sozinho); aqui só copia "CEP número" para colar na busca.
      if (acao === 'consultar-portal') { copiar(cepNumero(d.v), `Copiado "${cepNumero(d.v)}" — cole na viabilidade do portal`); return; }
      if (acao === 'viab-form' || acao === 'ref-form') {
        formAtivo = acao === 'viab-form' ? 'viab' : 'ref';
        render();
        const f = raiz.querySelector(`[data-form="${formAtivo}"]`);
        if (f) f.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
        return;
      }
      if (acao === 'copiar-campo') {
        const todos = camposPortal(d.v).flatMap(([, cs]) => cs);
        const c = todos[Number(b.dataset.i)];
        if (c && c[1] && await copiar(c[1], `${rotCurto(c[0])} copiado`)) registrarCopia('campo');
        return;
      }
      if (acao === 'copiar-tudo') {
        if (await copiar(textoPortal(d.v), 'Dados copiados — cole no portal campo a campo')) registrarCopia('tudo');
        return;
      }
      if (acao === 'fc-retorno') {   // 24/11 (0379): agenda de retornos — dia e hora combinados com o cliente
        const am = new Date(Date.now() + 86400000);
        const dia = `${am.getFullYear()}-${String(am.getMonth() + 1).padStart(2, '0')}-${String(am.getDate()).padStart(2, '0')}`;
        const fd = await NG.modal(`<h3>📅 Retornar em…</h3><p>O dia e a hora que você combinou com o cliente. Conversa com a Mari: ela chama na hora (se ele não responder em 2 h, volta para o time). Com o time: o 🔔 aparece na Live 15 min antes.</p>
          <label class="campo">Dia<input type="date" name="dia" value="${dia}" required></label>
          <label class="campo">Hora<input type="time" name="hora" value="09:00" min="09:00" max="21:00" required></label>
          <label class="campo">O que combinou (opcional)<input type="text" name="combinado" maxlength="300" placeholder="ex.: ligar depois do almoço para fechar o plano"></label>`);
        if (!fd) return;
        const quando = new Date(`${fd.get('dia')}T${fd.get('hora')}:00-03:00`);
        if (Number.isNaN(quando.getTime())) { NG.toast('Dia ou hora inválidos', 'bad'); return; }
        const { data, error } = await NG.sb.rpc('retorno_marcar', { p_conversa: d.conversaId, p_quando: quando.toISOString(), p_combinado: String(fd.get('combinado') || '') });
        if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
        NG.toast((data && data.resumo) || 'Retorno marcado', 'ok');
        fc.menu = false;
        await recarregar();
        return;
      }
      if (acao === 'fc-indicado-por') {   // 26/11 (0427): registrar quem indicou — prévia do banco antes de gravar (regra de ouro 3)
        const fd = await NG.modal(`<h3>🤝 Indicado por…</h3><p>Quem indicou este cliente? Digite o <b>número do lead</b> de quem indicou (ex.: L-156) ou o <b>WhatsApp</b> dele. Nenhuma mensagem sai para ninguém.</p>
          <label class="campo">Quem indicou<input type="text" name="quem" maxlength="30" placeholder="L-156 ou (32) 9 9999-9999" required></label>`);
        if (!fd) return;
        const quem = String(fd.get('quem') || '').trim();
        const pv = await NG.sb.rpc('indicacao_registrar', { p_indicado_conversa: d.conversaId, p_indicador: quem, p_confirmar: false });
        if (pv.error) { NG.toast(NG.msgErro(pv.error), 'bad'); return; }
        if (!window.confirm(`${pv.data.resumo}${pv.data.aviso ? `

⚠ ${pv.data.aviso}` : ''}

Registrar?`)) return;
        const { data, error } = await NG.sb.rpc('indicacao_registrar', { p_indicado_conversa: d.conversaId, p_indicador: quem, p_confirmar: true });
        if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
        NG.toast((data && data.resumo) || 'Indicação registrada', 'ok');
        fc.menu = false;
        fc.ind = undefined;
        await recarregar();
        return;
      }
      if (acao === 'fc-estrela') {   // 01/12 (0464): ⭐ põe o lead na Live 2.0 sem critério nenhum; clicar de novo tira
        if (!d || !ehBO()) return;
        const ligar = !d.estrela;
        b.disabled = true;
        const { data, error } = await NG.sb.rpc('lead_estrela', { p_conversa: d.conversaId || null, p_venda: d.soConversa ? null : (d.v && d.v.id) || null, p_ligar: ligar });
        b.disabled = false;
        if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
        d.estrela = ligar;
        NG.toast((data && data.resumo) || (ligar ? 'Estrela marcada' : 'Estrela tirada'), 'ok');
        render();
        avisarOuvintes(data);
        return;
      }
      if (acao === 'fc-nota-ok') {   // 24/11: fecha o balão do post-it nesta abertura
        notaVista = `${idAtual}|${d && d.nota && d.nota.texto ? String(d.nota.texto).trim() : ''}`;
        const w = b.closest('.fc-notaw');
        if (w) { w.querySelector('.fc-nota-balao')?.remove(); w.querySelector('.fc-nota-ic')?.classList.remove('pulsa'); }
        return;
      }
      if (acao === 'fc-nota') {
        notaVista = `${idAtual}|${d && d.nota && d.nota.texto ? String(d.nota.texto).trim() : ''}`;
        const atual = d && d.nota && d.nota.texto ? String(d.nota.texto) : '';
        const fd = await NG.modal(`<h3>Post-it do lead</h3><p>Anotação livre para o time. Não muda nada no fluxo (situação, vez, Chatwoot, Mari).</p>
          <label class="campo">Nota<textarea name="texto" rows="4" maxlength="2000" placeholder="ex.: prefere que liguem depois das 18h">${esc(atual)}</textarea></label>`);
        if (!fd) return;
        const conv = d.soConversa ? d.conversaId : null;
        const { error } = await NG.sb.rpc('lead_nota_gravar', { p_conversa: conv, p_venda: d.soConversa ? null : d.v.id, p_texto: String(fd.get('texto') || '') });
        if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
        NG.toast('Post-it gravado', 'ok');
        await recarregar();
        return;
      }
      if (acao === 'copiar-tel') {
        const t = fmtTel(d.v.cliente_whatsapp);
        try { await navigator.clipboard.writeText(t); NG.toast(`Telefone copiado: ${t}`, 'ok'); } catch (e) { NG.toast(t); }
        return;
      }
      if (acao === 'conversa') {
        if (convAberta && !hostConversa) { convAberta = false; render(); } else abrirConversa();
        return;
      }
      if (acao === 'detalhes') { detalhes = !detalhes; render(); return; }
      if (acao === 'trocar-parceiro') {
        if (formAtivo === 'trocar_parceiro') { formAtivo = null; render(); return; }
        if (!parceirosAtivos) {
          const { data, error } = await NG.sb.from('parceiros').select('id, nome, cidade').eq('status', 'ativo').order('nome');
          if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
          parceirosAtivos = data || [];
        }
        formAtivo = 'trocar_parceiro'; render();
        return;
      }
      if (acao === 'trocar-plano') {
        detalhes = true; edicao = 'plano'; formAtivo = null; render();
        const bl = raiz.querySelector('[data-bloco="plano"]');
        if (bl) bl.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
        return;
      }
      if (acao === 'pend-viab') { pendPreset = 'viabilidade_confirmar'; formAtivo = 'pend_abrir'; render(); return; }
      if (acao === 'pend-conf') { pendDescPreset = d.ultTime ? `Cliente confirmou: ${d.ultTime}` : null; formAtivo = 'pend_abrir'; render(); return; }
      if (acao === 'conv-espera') { formAtivo = formAtivo === 'conv_espera' ? null : 'conv_espera'; convEsperaFechado = formAtivo == null; passoAberto.add('conversa'); render(); return; }
      if (acao === 'saida-form') {
        formAtivo = formAtivo === 'saida' && !b.dataset.pre ? null : 'saida'; saidaPreset = b.dataset.pre || (d.soConversa && d.lead && d.lead.destino === 'saida' ? d.lead.saida_motivo : null) || null; if (d.soConversa) passoAberto.add('conversa');
        saidaOsMorre = null;
        render();
        // 0404 (L-377, L-29): OS em Aguardando Pagamento, Draft ou Cancelado → some a pergunta "Cancelou o pedido no portal?"
        if (formAtivo === 'saida' && !d.soConversa && d.v && (String(d.v.nio_pedido || '').trim() || String(d.v.nio_os || '').trim())) {
          const vid = d.v.id;
          NG.osMorreDe(vid).then((s) => {
            if (!s || formAtivo !== 'saida' || !d.v || d.v.id !== vid) return;
            saidaOsMorre = s;
            raiz.querySelectorAll('.f-saida-portal').forEach((el) => { el.outerHTML = `<span class="nota-campo f-saida-portal-ok">${NG.AVISO_OS_MORRE(s)}</span>`; });
          });
        }
        return;
      }
      if (acao === 'reabrir') { await reabrirLead(b); return; }
      if (acao === 'virar-venda') { await virarVenda(b); return; }
      if (acao === 'auditar') {
        if (!NG.auditoria || !d.conversaId) { NG.toast('Auditoria indisponível nesta tela.', 'bad'); return; }
        b.disabled = true;
        await NG.auditoria.pedir(d.conversaId);
        if (b.isConnected) b.disabled = false;
        return;
      }
      if (acao === 'af-dec') {   // 0212: decisão do antifraude
        const dec = b.dataset.dec;
        const cid = (d.conv && d.conv.id) || d.conversaId;
        let obs = null;
        if (dec === 'outro_morador') {
          obs = window.prompt('Defesa na Nio — o que foi (ou vai ser) enviado e por onde?\n\nEx.: comprovante de residência e contrato de aluguel no nome do cliente, mudou em 08/2026; e-mail ao Rogério.');
          if (obs == null) return;
        } else if (dec === 'dele' || dec === 'recusado') {
          if (!window.confirm(dec === 'dele' ? 'A Nio do endereço é do cliente ou de alguém da casa?\n\nO lead vai para Saída · Já é cliente Nio. Mudança de plano é com a Nio (App Nio).' : 'A Nio recusou a defesa?\n\nO lead vai para Saída · Já é cliente Nio.')) return;
          obs = window.prompt('Observação (opcional):', '') || null;
        } else {
          obs = window.prompt(dec === 'liberado' ? 'Como a Nio liberou? (opcional — depois consulte o crédito de novo)' : 'Observação (opcional):', '') || null;
        }
        b.disabled = true;
        const { data, error } = await NG.sb.rpc('lead_antifraude_decidir', { p_conversa: cid, p_decisao: dec, p_obs: obs });
        if (error) { NG.toast(NG.msgErro(error), 'bad'); if (b.isConnected) b.disabled = false; return; }
        NG.toast(data.resumo || 'Registrado', 'ok');
        feitoUltimo = { resumo: data.resumo || '✓ antifraude registrado' };
        fc.etapa = null;
        await recarregar();
        avisarOuvintes(data);
        return;
      }
      if (acao === 'fc-copia-negocia') {   // 0380 (Ricardo, 24/11): link do Nio Negocia para o BKO mandar ao cliente com débito
        try { await navigator.clipboard.writeText(NIO_NEGOCIA); NG.toast('Link do Nio Negocia copiado — cole na conversa', 'ok'); } catch (e) { NG.toast(NIO_NEGOCIA); }
        return;
      }
      if (acao === 'fc-op-lead') {   // 0159: grava no lead sem venda o que o operador leu
        // 18/11 (caso Lucia Helena): o aviso dizia "a Mari vai oferecer o CPF de um parente", mas este botão só grava o resultado no
        // lead — não manda nada ao cliente. E o crédito já negado (operador/Mari) não precisa ser gravado de novo.
        if (b.dataset.mao && b.dataset.t === 'viab') {   // 0425 (L-434): avisa antes de gravar por cima de um "não" do portal
          const cv = d.conv || {};
          const portalNao = cv.nio_viab_resultado === 'sem_viabilidade' || ['sem_cobertura', 'elegivel_200m'].includes(cv.cobertura_decisao);
          const qd = cv.cobertura_em || cv.nio_viab_em;
          if (b.dataset.r === 'viavel' && portalNao && !window.confirm(`O portal respondeu SEM VIABILIDADE para este endereço${qd ? ` (${NG.fmtDataHora(qd)})` : ''}.\n\nGravar VIÁVEL mesmo assim? Confirme só se você viu "viável" no portal agora. A Mari passa a oferecer os planos ao cliente.`)) return;
          if (b.dataset.r === 'desfazer' && !window.confirm('Desfazer o "viável" gravado pela ficha?\n\nA viabilidade volta ao que o robô do portal respondeu para este endereço (ou a "não consultado", e o robô consulta de novo).')) return;
        }
        if (b.dataset.mao && b.dataset.t !== 'viab') {
          const cv = d.conv || {};
          if (cv.credito_resultado && cv.credito_resultado === b.dataset.r) {
            NG.toast(`Este resultado já está gravado${cv.credito_em ? ` (${NG.fmtDataHora(cv.credito_em)})` : ''}: nada a fazer aqui.${b.dataset.r === 'negado' ? ' Próximo: pedir ao cliente o CPF de outra pessoa da casa como titular.' : ''}`, 'ok');
            return;
          }
          const comTime = cv.humano_atribuido || cv.time_atribuido || cv.chatwoot_agente || cv.status === 'handoff_realizado';
          if (b.dataset.r === 'negado' && !window.confirm(`Gravar crédito NEGADO neste lead?\n\n${comTime
            ? 'O NIOGEN avisa o cliente e oferece um parente como titular (uma vez, em seu nome). Siga com a resposta dele.'
            : 'O NIOGEN avisa o cliente e oferece um parente como titular (uma vez). Quando ele responder, a Mari passa para o time.'}`)) return;
        }
        b.disabled = true;
        const { data, error } = await NG.sb.rpc('lead_registrar_consulta', { p_conversa: d.conversaId, p_tipo: b.dataset.t === 'viab' ? 'viabilidade' : 'credito', p_resultado: b.dataset.r });
        if (error) { NG.toast(NG.msgErro(error), 'bad'); if (b.isConnected) b.disabled = false; return; }
        NG.toast(data.resumo || 'Registrado no lead', 'ok');
        feitoUltimo = { resumo: data.resumo || '✓ registrado no lead' };
        fc.etapa = null;
        fc.op[b.dataset.t] = null;
        await recarregar();
        avisarOuvintes(data);
        return;
      }
      if (acao === 'mover') { await mover(b.dataset.st); return; }
      if (acao === 'viab-rapido') {
        if (b.dataset.r !== 'viavel' && !window.confirm('O portal respondeu sem viabilidade?\n\nAntes de encerrar, tente variações de CEP, rua e número. Se só a Nio pode confirmar, abra a pendência.')) return;
        b.disabled = true;
        const r = await rodarMomento('viabilidade', { resultado: b.dataset.r });
        if (!r && b.isConnected) b.disabled = false;
        return;
      }
      if (acao === 'ir-conferencia') { detalhes = true; render(); const c = raiz.querySelector('[data-conf-card], .f-conf'); if (c) c.scrollIntoView({ block: 'nearest', behavior: 'smooth' }); return; }
      if (acao === 'manual-copiar') {
        const txt = d.bloqueada && d.bloqueada.payload ? d.bloqueada.payload.content : '';
        try { await navigator.clipboard.writeText(txt); NG.toast('Texto copiado — cole na conversa do Chatwoot', 'ok'); } catch (e) { NG.toast('Não deu para copiar: abra os detalhes e copie à mão.', 'bad'); }
        return;
      }
      if (acao === 'manual-mandei') {
        if (!d.bloqueada) return;
        b.disabled = true;
        const { error } = await NG.sb.rpc('backoffice_acao_manual', { p_id: d.bloqueada.id, p_enviei: true });
        if (error) { NG.toast(NG.msgErro(error), 'bad'); b.disabled = false; return; }
        feitoUltimo = { resumo: '✓ registrado: mensagem enviada à mão (conta no limite do contrato)' };
        await recarregar();
        avisarOuvintes({ resumo: feitoUltimo.resumo });
        return;
      }
      if (acao === 'cartao') {
        const id = b.dataset.c;
        const forcado = (id === 'c_viab' && formAtivo === 'viab') || (id === 'c_portal' && formAtivo === 'ref');
        if (abertos.has(id) || forcado) { abertos.delete(id); if (forcado) formAtivo = null; } else abertos.add(id);
        render();
        return;
      }
      if (acao === 'bloco') {
        const id = b.closest('[data-bloco]').dataset.bloco;
        if (abertos.has(id)) { abertos.delete(id); if (edicao === id) edicao = null; } else abertos.add(id);
        render();
        return;
      }
      if (acao === 'editar') { edicao = b.closest('[data-bloco]').dataset.bloco; formAtivo = null; render(); return; }
      if (acao === 'cancelar') {
        if (b.closest('.f-bloco')) edicao = null; else { if (formAtivo === 'conv_espera') convEsperaFechado = true; formAtivo = null; }
        saidaPreset = null;
        render();
        return;
      }
      if (acao === 'conf-tent-ok' || acao === 'conf-tent-nao') { b.disabled = true; await confTentativa(acao === 'conf-tent-ok'); return; }
      if (acao === 'conf-aprovar') { b.disabled = true; const ok = await gravar({ conferencia_status: 'aprovada' }, 'Conferência aprovada'); if (!ok && b.isConnected) b.disabled = false; return; }
      if (acao === 'conf-form-reprovar' || acao === 'conf-form-devolver') { formAtivo = acao === 'conf-form-reprovar' ? 'conf_reprovar' : 'conf_devolver'; render(); return; }
      if (acao === 'conf-gerar') { b.disabled = true; if (!(await confGerar()) && b.isConnected) b.disabled = false; return; }   // 07/12: erro não deixa o botão morto
      if (acao === 'conf-form-indevida') { formAtivo = 'conf_indevida'; render(); return; }
      if (acao === 'conf-desmarcar-indevida') { b.disabled = true; if (!(await confIndevida(false, null)) && b.isConnected) b.disabled = false; return; }
      if (acao === 'and-visto') {
        b.disabled = true;
        const { error } = await NG.sb.rpc('andamento_alerta_visto', { p_origem: b.dataset.origem, p_chave: b.dataset.chave });
        if (error) { NG.toast(NG.msgErro(error), 'bad'); b.disabled = false; return; }
        NG.toast('Alerta marcado como visto');
        await recarregar();
        return;
      }
      if (acao === 'pend-abrir' || acao === 'pend-adiar' || acao === 'pend-encerrar') {
        formAtivo = acao.replace('-', '_');
        if (formAtivo !== 'pend_abrir') detalhes = true;
        render();
        const f = raiz.querySelector(`[data-form="${formAtivo}"]`);
        if (f) f.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
        return;
      }
      if (acao === 'pend-saida') { saidaPreset = d.pend ? d.pend.saida_sugerida : null; formAtivo = 'saida'; render(); return; }
      if (acao === 'dfv-salvar') { b.disabled = true; await salvarDfv(); b.disabled = false; return; }
      if (acao === 'dfv-dispensar') { await dispensarDfv(); }
    });
    el.addEventListener('submit', async (ev) => {
      const form = ev.target.closest('[data-form]');
      if (!form) return;
      ev.preventDefault();
      const salvar = SALVAR[form.dataset.form];
      if (!salvar) return;
      const bt = form.querySelector('[type=submit]');
      if (bt) bt.disabled = true;
      const ok = await salvar(new FormData(form), form);
      if (!ok && bt && bt.isConnected) bt.disabled = false;
    });
    el.addEventListener('change', (ev) => {
      const sel = ev.target.closest('[data-mover]');
      if (sel && sel.value && d) { mover(sel.value); return; }
      const sm = ev.target.closest('[data-saida-motivo]');
      if (sm) ajustarSaida(sm.form, false);
    });
  }

  // "Mover para…": os mesmos destinos e campos de NG.moverStatus, mas o formulário abre na ficha.
  async function mover(destino) {
    const v = d.v;
    if (destino === v.status) return;
    if (v.status === 'saida') { await reabrirLead(null); return; }   // 13/11 (4a): sair da Saída é sempre pela função (lead_reabrir)
    if (['1_vendido', '2_aguardando_instalacao'].includes(destino) && v.status === '0_qualificado') { formAtivo = 'os'; render(); return; }
    if (destino === '2_aguardando_instalacao') { formAtivo = 'mover_aguardando'; render(); return; }
    if (destino === 'saida') { formAtivo = 'saida'; render(); return; }
    formAtivo = null;
    // 18/11 (0295, fase 2 passo 3): a tela não grava mais a etapa direto. Fora OS, agendamento e Saída (que têm o seu botão),
    // todo "Mover para" do admin vai pela porta (venda_mover_admin), com o motivo — inclusive o caminho natural (E7: instalada à mão).
    const fd = await NG.modal(`<h3>Mover ${esc(NG.primeiroNome(v.cliente_nome))} para ${esc(STATUS_MAP[destino].curto)}</h3>
      <p>Você está voltando ou pulando um degrau (hoje: ${esc(STATUS_MAP[v.status].curto)}). Isso fica registrado no histórico da venda, com o seu nome.</p>
      <label class="campo">Por quê?<textarea name="motivo" rows="3" required minlength="5" placeholder="ex.: marcada como instalada por engano"></textarea></label>`);
    if (!fd) return;
    const { error } = await NG.sb.rpc('venda_mover_admin', { p_venda: v.id, p_destino: destino, p_motivo: String(fd.get('motivo') || '').trim() });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
    NG.toast(`${NG.primeiroNome(v.cliente_nome)} → ${STATUS_MAP[destino].curto}`, 'ok');
    NG.limparCache();
    await recarregar();
    avisarOuvintes(null);   // 07/12 (varredura): a lista atrás da ficha não sabia da mudança
  }

  document.addEventListener('click', (ev) => {
    // Links #venda=<id> / #conversa=<id> (Quadro, Painel, Mari…): abrem a ficha sem recarregar. Ctrl/⌘/meio = nova aba.
    const a = ev.target.closest('a[href^="#venda="], a[href^="#conversa="]');
    if (a && !ev.ctrlKey && !ev.metaKey && !ev.shiftKey && ev.button === 0) {
      const h = a.getAttribute('href');
      const m = h.match(HASH);
      const mc = h.match(HASH_C);
      if (m) { ev.preventDefault(); abrir(m[1]); } else if (mc) { ev.preventDefault(); abrirConversaFicha(mc[1]); }
    }
    if (raiz && !ev.target.closest('.f-menu')) fecharMenus();
  });

  // ---------- gaveta + URL ----------
  function garantirGaveta() {
    if (gav) return;
    gav = document.createElement('aside');
    gav.className = 'gaveta larga';
    gav.id = 'ficha-venda';
    gav.setAttribute('aria-label', 'Ficha da venda');
    gav.setAttribute('aria-hidden', 'true');
    gav.innerHTML = '<div class="ficha-raiz"></div>';
    document.body.appendChild(gav);
    raiz = gav.querySelector('.ficha-raiz');
    ligar(raiz);
  }
  const idDoHash = () => { const m = location.hash.match(HASH); if (m) return m[1]; const c = location.hash.match(HASH_C); return c ? `c:${c[1]}` : null; };
  const hashDe = (id) => (String(id).startsWith('c:') ? `#conversa=${id.slice(2)}` : `#venda=${id}`);
  const semHash = () => `${location.pathname}${location.search}`;
  let tituloOriginal = document.title;
  // 13/11: o título da aba leva o nome da tela de onde a ficha abriu (antes dizia "Live" em qualquer tela).
  const tituloCom = (nome) => `${nome || 'Contato'} · ${String(tituloOriginal || 'NIOGEN').replace(/^\(\d+\)\s*/, '')}`;

  const ouvintesFechar = [];
  function aoFecharGaveta() {
    idAtual = null;
    d = null;
    if (cvComp) { cvComp.destruir(); cvComp = null; }
    ouvintesFechar.forEach((f) => { try { f(); } catch (e) { /* */ } });
    document.title = tituloOriginal;
    if (idDoHash()) {
      if (empurrou) { empurrou = false; history.back(); } else history.replaceState(history.state, '', semHash());
    }
  }
  async function mostrar(id) {
    if (modo === 'gaveta' && !fichaAntiga()) usarGlobal();   // 13/11 (4a): a ficha única no lugar da gaveta
    if (modo === 'cheia') {
      if (globalEl && raiz === globalEl) {
        if (!globalEl.classList.contains('open')) tituloOriginal = document.title;
        globalEl.classList.add('open');
        document.body.classList.add('fc-global-on');
      }
      if (idAtual !== id) { idAtual = id; d = null; abertos = null; edicao = null; formAtivo = null; convAberta = false; conv = null; feitoUltimo = null; passoAberto = new Set(); sigDados = ''; convEsperaFechado = false; pendDescPreset = null; credPreset = null; fc = novoFc(); if (cheiaOpts.etapa) { fc.etapa = cheiaOpts.etapa; cheiaOpts.etapa = null; }
        if (cvCheia) { cvCheia.destruir(); cvCheia = null; }
        raiz.innerHTML = '<div class="fc"><div class="fc-carregando">Carregando…</div></div>'; }
      await recarregar({ abrindo: true });
      return;
    }
    if (modo === 'lado') {
      if (idAtual !== id) { idAtual = id; d = null; abertos = null; edicao = null; formAtivo = null; convAberta = false; conv = null; feitoUltimo = null; detalhes = largo; passoAberto = new Set(); sigDados = ''; convEsperaFechado = false; pendDescPreset = null;
        raiz.innerHTML = '<div class="ficha f-lado"><div class="f-corpo"><div class="carregando">Carregando…</div></div></div>'; }
      ladoEl.hidden = false;
      document.body.classList.add('ficha-ao-lado');
      await recarregar({ abrindo: true });
      return;
    }
    garantirGaveta();
    if (idAtual !== id) {
      idAtual = id;
      d = null; abertos = null; edicao = null; formAtivo = null; convAberta = false; conv = null; feitoUltimo = null; detalhes = largo; passoAberto = new Set(); sigDados = ''; convEsperaFechado = false; pendDescPreset = null;
      raiz.innerHTML = '<div class="ficha f-gaveta"><div class="f-corpo"><div class="carregando">Carregando…</div></div></div>';
    }
    if (!gav.classList.contains('aberta')) {
      tituloOriginal = document.title;
      NG.gaveta.abrir(gav, { foco: false, aoFechar: aoFecharGaveta });
    }
    await recarregar({ abrindo: true });
  }
  function abrir(id) {
    if (!id) return;
    if (modo === 'pagina') { location.href = String(id).startsWith('c:') ? `live2.html#conversa=${id.slice(2)}` : `venda.html?id=${id}`; return; }
    if (idDoHash() !== id) {
      if (idDoHash()) history.replaceState(null, '', `${semHash()}${hashDe(id)}`);   // troca de venda sem empilhar
      else { history.pushState({ ficha: id }, '', `${semHash()}${hashDe(id)}`); empurrou = true; }
    }
    mostrar(id);
  }
  const abrirConversaFicha = (cid) => abrir(`c:${cid}`);
  function fecharLado() {
    idAtual = null; d = null; notaVista = null;
    if (cvComp) { cvComp.destruir(); cvComp = null; }
    if (ladoEl) { ladoEl.hidden = true; raiz.innerHTML = ''; }
    document.body.classList.remove('ficha-ao-lado');
    if (idDoHash()) { if (empurrou) { empurrou = false; history.back(); } else history.replaceState(history.state, '', semHash()); }
    ouvintesFechar.forEach((f) => { try { f(); } catch (e) { /* */ } });
  }
  function sincronizar() {
    if (modo === 'pagina') return;
    const id = idDoHash();
    if (id) { if (id !== idAtual) { empurrou = false; mostrar(id); } }
    else if (idAtual) { empurrou = false; if (modo === 'cheia') fecharCheia(); else if (modo === 'lado') fecharLado(); else NG.gaveta.fechar(); }
  }
  window.addEventListener('popstate', sincronizar);
  window.addEventListener('hashchange', sincronizar);

  // Página cheia (venda.html?id=): o mesmo componente, sem gaveta.
  async function pagina(el, id) {
    if (id && !fichaAntiga()) { el.innerHTML = ''; paginaVolta = 'vendas.html'; usarGlobal(); await mostrar(id); return; }   // 13/11 (4a)
    modo = 'pagina';
    raiz = el;
    ligar(raiz);
    idAtual = id;
    if (!id) { raiz.innerHTML = '<div class="placeholder">Venda não informada. <a href="vendas.html">Voltar a Vendas</a></div>'; return; }
    await recarregar();
  }

  // 0090: ficha AO LADO (Live · Lista): a mesma ficha, sem gaveta, dentro de um elemento da tela.
  function lado(el) {
    modo = 'lado';
    ladoEl = el;
    raiz = el;
    ligar(raiz);
  }
  // Troca o modo (Live: Lista = ao lado · Quadro = gaveta) sem recarregar a página.
  function usarGaveta() {
    if (modo !== 'lado' && modo !== 'cheia') return;
    if (modo === 'cheia' && globalEl && raiz === globalEl) return;   // já está na ficha única por cima da tela
    if (idAtual) { if (modo === 'cheia') fecharCheia(); else fecharLado(); }
    if (!fichaAntiga()) { usarGlobal(); return; }
    modo = 'gaveta';
    raiz = gav ? gav.querySelector('.ficha-raiz') : null;
  }
  function usarLado() {
    if (!ladoEl || modo === 'lado') return;
    if (idAtual && gav && gav.classList.contains('aberta')) NG.gaveta.fechar();
    modo = 'lado';
    raiz = ladoEl;
  }

  // =====================================================================================================================
  // 12/11 — TELA CHEIA DO CLIENTE (Live redesenhada · docs/Prompt_live_redesenho_111126_2120.md · protótipo UXtiACpUJj9Fq7wdEUuqug)
  // A tela não rola: cabeçalho fixo · trilha das 5 etapas (o detalhe abre por baixo, na largura da etapa, com os operadores de
  // viabilidade e crédito) · duas metades: Conversa (NGConversa, com a faixa da Mari acima da caixa) | Ficha (card Agora com a
  // pendência na última linha · cards Cliente e Venda · "Ver tudo" por cima dos dois · conferências dentro do card Venda ·
  // Histórico por cima da metade). Tudo que abre ocupa o card mais próximo; nada empurra nada. Os dados são os mesmos da ficha
  // (carregar/carregarConversa), as ações são as mesmas (data-f / data-momento / data-resolver / SALVAR): só mudou o lugar.
  // Operadores = CONSULTA-SÓ: o resultado aparece na etapa e entra no Histórico como leitura; gravar só por "Registrar na venda".
  // =====================================================================================================================
  let cheiaOpts = {};      // { posicao: () => ({ i, n, prev, next }), aoNavegar(dir), aoConcluir() }
  let cvCheia = null;      // NGConversa montado na metade esquerda
  let credPreset = null;   // resultado do operador de crédito levado ao formulário "Gravar o crédito"
  const novoFc = () => ({ dfv: undefined, ind: undefined, dados: false, cadAberto: false, edG: null, etapaX: false, etapa: null, pend: false, ver: null, conf: false, hist: false, histF: 'tudo', menu: false, reg: false, cad: false, cadp: null, passo: false, op: {}, leituras: [], tr: null, aba: 'ficha', erros: null });
  let fc = novoFc();
  const pausa = (ms) => new Promise((r) => setTimeout(r, ms));
  const SVG = (p, cls = '') => `<svg class="fc-ic ${cls}" viewBox="0 0 24 24" aria-hidden="true">${p}</svg>`;
  const IC = {
    voltar: SVG('<path d="M19 12H5"/><path d="m11 18-6-6 6-6"/>'), cima: SVG('<path d="m18 15-6-6-6 6"/>'), baixo: SVG('<path d="m6 9 6 6 6-6"/>'),
    ok: SVG('<path d="M20 6 9 17l-5-5"/>'), mais: SVG('<path d="M5 12h.01"/><path d="M12 12h.01"/><path d="M19 12h.01"/>'),
    copiar: SVG('<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V5a1 1 0 0 1 1-1h10"/>'), x: SVG('<path d="M18 6 6 18"/><path d="m6 6 12 12"/>'),
    expandir: SVG('<path d="M15 3h6v6"/><path d="M9 21H3v-6"/><path d="m21 3-7 7"/><path d="m3 21 7-7"/>'), pausa: SVG('<path d="M9 5v14"/><path d="M15 5v14"/>'),
    hist: SVG('<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l3 2"/>'), play: SVG('<path d="m6 4 14 8-14 8Z"/>'),
    gira: SVG('<path d="M21 12a9 9 0 1 1-6.2-8.6"/>', 'fc-gira'), seta: SVG('<path d="M5 12h14"/><path d="m13 6 6 6-6 6"/>'),
  };
  const btCopiar = (val, rot) => (val ? `<button type="button" class="fc-cp" data-copiar="${esc(String(val))}" aria-label="Copiar ${esc(rot)}" title="Copiar ${esc(rot)}">${IC.copiar}</button>` : '<span></span>');
  const TOM = { agora: 'now', hoje: 'today', espera: 'wait', ok: 'ok', fora: 'mute' };
  const NIVEL_K = { agora: 'Agora', hoje: 'Hoje', espera: 'Aguardando', ok: 'Nada a fazer agora', fora: 'Fora da jornada' };

  // ---------- trilha das etapas ----------
  const ETAPAS_K = ['viab', 'cred', 'bio', 'os', 'inst'];   // 0247: a biometria aprovada vem antes da OS
  // 10/12 (Ricardo, L-1308: "a Escada e a Jornada… precisam estar alinhadas, inclusive com cores" — 0521): a posição do lead é
  // UMA só, a da Escada (v_leads.etapa; em Saída, onde parou). A Jornada pinta a partir dela: em Atendimento nenhuma etapa
  // daqui é "a da vez" (a da vez é o Atendimento); de Pré-qualificado em diante a da vez é a primeira não feita DEPOIS da
  // Viabilidade. Sem a leitura da escada (d.lead), vale a regra de antes: a primeira não feita.
  const ESC_ORD = { atendimento: 1, viabilidade: 2, pre_qualificado: 3, qualificado: 4, instalacao: 5, instalada: 6 };
  function escadaPos() {
    const l = d && d.lead;
    if (!l) return null;
    const fora = l.destino === 'saida' || l.destino === 'teste_duplicada';
    const etapa = fora ? l.etapa_parou || l.etapa : l.etapa;
    return ESC_ORD[etapa] ? { etapa, ord: ESC_ORD[etapa], fora } : null;
  }
  function trilhaPassos(passos) {
    const pos = escadaPos();
    const desde = pos && pos.ord >= 3 ? 1 : 0;
    const iAtual = pos && pos.ord === 1 ? -1 : passos.findIndex((p, i) => i >= desde && p.s !== 'ok');
    const parou = passos.some((p) => p.s === 'x');
    // 15/11 (revisão dos fluxos, F4): lead em Saída sem etapa que falhou (recusou, sem resposta, já cliente…) não mostra "agora":
    // a etapa onde parou diz "parou aqui · Saída" (parouAqui: a Jornada pinta de vermelho, como o degrau da Escada).
    const fora = !!(d && ((d.lead && d.lead.destino === 'saida') || (!d.soConversa && d.v && d.v.status === 'saida')));
    return passos.map((p, i) => {
      const st = p.s === 'ok' ? 'done' : p.s === 'x' ? 'fail' : p.s === 'wa' ? 'wait' : parou || fora ? 'todo' : i === iAtual ? (d.pend ? 'wait' : 'now') : 'todo';
      const parouAqui = fora && !parou && i === iAtual;
      const dd = parouAqui ? `${p.d ? `${p.d} · ` : ''}parou aqui · Saída` : p.d;
      // atual: a etapa da vez, também quando está esperando ("sem viabilidade", pendência) — amarela como o degrau da Escada
      return { ...p, d: dd, k: ETAPAS_K[i], st, atual: i === iAtual && !parou && !fora, parouAqui, segDone: p.s === 'ok' && passos[i + 1] && passos[i + 1].s === 'ok' };
    });
  }
  const linhaDet = (k, v) => `<div class="fc-dr"><span>${esc(k)}</span><b>${v}</b></div>`;
  const VIAB_ROT = { viavel: 'Viável', sem_viabilidade: 'Sem viabilidade', complemento_fora_lista: 'Unidade fora da lista do portal', pedido_endereco: 'Já tem pedido Nio no endereço' };   // 0383
  const NIO_NEGOCIA = 'https://negociacao.niointernet.com.br/negociar/';   // 0380: Nio Negocia (débito na Nio)
  const CRED_ROT = { aprovado_todas: 'Aprovado — todas as formas', aprovado_cartao: 'Aprovado — só cartão', aprovado_parcial: 'Aprovado', negado: 'Negado', negado_antifraude: 'Negado — Critérios Antifraude', negado_debito: 'Negado — CPF com débito na Nio',
    pedido_em_andamento: 'Já tem pedido Nio no CPF', pedido_endereco: 'Já tem pedido Nio no endereço', pendente: 'Pendente', nao_classificado: 'Não classificado', sem_viabilidade: 'Endereço sem viabilidade',
    complemento_fora_lista: 'Unidade fora da lista do portal', contato_repetido: 'Celular recusado pelo portal', email_invalido: 'E-mail recusado pelo portal — confira o e-mail do cliente (ex.: @uol.com.br)', erro_receita: 'Erro da Receita', erro: 'Erro na consulta' };
  const FORMA_OP = { BOLETO: 'boleto', CREDITO: 'cartão', DACC: 'débito automático' };
  const CRED_ORIGEM = { operador: 'robô do portal (sozinho)', humano: 'gravado na ficha ou na extensão', sistema: 'sistema', correcao: 'corrigido à mão' };
  const CRED_MOTIVOS = { portal_outro: 'O portal mostrou outro resultado', troca_titular: 'Troca de titular', robo_errou: 'O robô leu errado' };
  // O que o operador precisa (venda: da ficha; conversa: o que a Mari coletou). Falta = selo no lugar do botão.
  function celularBR(t) {
    let n = NG.soDigitos(t || '');
    if (/^55\d{10,11}$/.test(n)) n = n.slice(2);
    if (n.length === 10 && /[6-9]/.test(n[2])) n = `${n.slice(0, 2)}9${n.slice(2)}`;
    return n;
  }
  function entradaOp(tipo) {
    const v = d.soConversa ? null : d.v;
    const x = d.soConversa ? ((d.conv && d.conv.dados) || {}) : {};
    const cv = d.conv || {};
    const cep = NG.soDigitos(v ? v.cep : (cv.cep || ''));   // 14/11: coluna da conversa (dados.cep_origem é "digitado", não o CEP)
    const numero = String(v ? v.numero || '' : cv.numero || x.numero || '').trim();
    // lead: só complemento que é unidade (apto, bloco, casa A…) — "Casa" sozinho não vai ao portal (igual à mari_viab_pendentes)
    const kc = String(v ? v.complemento || '' : cv.complemento || '').trim();
    const complemento = v ? kc : (/(ap|apto|apartamento|bloco|bl|sala|loja|casa\s+[a-z0-9]\b|fundos|\d)/i.test(kc) && !/^\s*(casa|nenhum|nao|não|sem)\s*$/i.test(kc) ? kc.slice(0, 60) : '');
    const end = { cep, numero, complemento, opcao: '', logradouro_esperado: String(v ? v.logradouro || '' : convLogr(cv) || '').slice(0, 120) };
    if (cep.length !== 8) return { falta: 'falta CEP' };
    if (!numero) return { falta: 'falta o número' };
    if (tipo === 'viab') return { end };
    const cpf = NG.soDigitos(v ? v.cliente_cpf_cnpj : x.cpf);
    if (cpf.length !== 11) return { falta: cpf.length === 14 ? 'CNPJ: consulte no portal' : 'falta CPF' };
    // 15/11 (Helton): o WhatsApp da conversa vem como 55 + 10 dígitos (sem o 9) e o portal não libera o Avançar da etapa 4.
    // Usa o celular que a Mari confirmou (dados.telefone) e, se ainda vier com 10 dígitos de celular, põe o 9.
    const cel = celularBR(v ? v.cliente_whatsapp : (x.telefone || (d.conv || {}).telefone));
    if (![10, 11].includes(cel.length)) return { falta: 'falta o celular' };
    const email = String(v ? v.cliente_email || '' : x.email || '').trim();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return { falta: 'falta o e-mail' };
    return { end, cpf, contato: { celular: cel, email } };
  }
  function opResultado(tipo, s) {
    if (tipo === 'viab') {
      const rot = VIAB_ROT[s.resultado] || 'Não decidiu';
      const det = s.resultado === 'viavel' && s.velocidade ? `até ${s.velocidade}` : s.resultado in VIAB_ROT ? 'viabilidade oficial do portal' : (s.motivo || s.resultado || '—');
      return { rot, det, cls: s.resultado === 'viavel' ? 'ok' : s.resultado === 'sem_viabilidade' ? 'bad' : 'warn',
        registrar: ['viavel', 'sem_viabilidade'].includes(s.resultado) ? s.resultado : null };
    }
    const formas = s.formas_liberadas || [];
    let rot = CRED_ROT[s.resultado] || s.resultado || '—';
    if (s.resultado === 'aprovado_parcial' && formas.length) rot = `Aprovado — ${formas.map((f) => FORMA_OP[f] || f).join(', ')}`;
    const so = s.resultado === 'aprovado_cartao' || (s.resultado === 'aprovado_parcial' && formas.length === 1 && formas[0] === 'CREDITO');
    // 19/11 (L-203): "aprovado parcial" sem a lista de formas não se grava como "aprovado" — a tela do portal vai junto e o BKO grava à mão o que leu.
    const parcialCego = s.resultado === 'aprovado_parcial' && !formas.length;
    if (parcialCego) rot = 'Aprovado — formas não lidas: confira o texto do portal';
    const reg = parcialCego ? null : so ? 'so_cartao' : /^aprovado/.test(s.resultado || '') ? 'aprovado' : s.resultado === 'negado' ? 'negado' : s.resultado === 'pendente' ? 'pendente' : null;
    const padrao = s.endereco && s.endereco.origem === 'padrao';
    if (padrao && /^aprovado/.test(s.resultado || '')) rot = `${rot} · NO ENDEREÇO PADRÃO`;
    const avisosTela = !s.popup && s.texto_tela ? (String(s.texto_tela).split('\n').find((l) => /^Avisos:/.test(l)) || '').replace(/^Avisos:\s*/, '') : '';
    const disse = `${s.cache ? `resultado guardado de uma consulta anterior${s.consultado_em ? ` (${NG.fmtHora(s.consultado_em)})` : ''} · ` : ''}${padrao ? 'lido com o endereço padrão — não vale para o endereço do cliente · ' : ''}${s.popup && s.popup.texto ? '' : avisosTela ? `o portal mostrou: "${avisosTela}"` : (s.motivo || '')}`.replace(/ · $/, '');
    return { rot, det: disse || (s.motivo && !reg ? s.motivo : (s.endereco && s.endereco.origem === 'padrao' ? 'medido com o endereço padrão' : 'crédito do CPF no portal PAP')),
      cls: padrao || parcialCego ? 'warn' : /^aprovado/.test(s.resultado || '') ? 'ok' : ['negado', 'negado_antifraude', 'negado_debito', 'pedido_em_andamento', 'pedido_endereco'].includes(s.resultado) ? 'bad' : 'warn', registrar: padrao ? null : reg };
  }
  // 15/11 (Ricardo: "retirar essa msg 2x"): o texto do portal uma vez, sem linhas repetidas nem os nomes dos botões do popup.
  function telaPortal(s) {
    const bruto = s.popup && s.popup.texto ? `${s.popup.titulo || ''}\n${s.popup.texto}` : String(s.texto_tela || '');
    const botoes = new Set(((s.popup && s.popup.botoes) || []).map((b) => String(b).trim().toLowerCase()));
    const vistas = new Set();
    return bruto.split('\n').map((l) => l.trim()).filter((l) => {
      const k = l.toLowerCase();
      if (!l || vistas.has(k) || botoes.has(k)) return false;
      vistas.add(k);
      return true;
    }).join('\n').slice(0, 900);
  }
  // 15/11 (0212, caso Helton): "Negado - Critérios Antifraude" — a Nio vê Nio no endereço. Não é saída automática (Ricardo: "pode ter
  // solução se for tratado pelo backoffice ... outro morador que se mudou"): o BKO confere com o cliente e, se for outro morador, defende na Nio.
  function antifraudeBloco() {
    const c = d.conv || {};
    if (!c.antifraude_situacao) return '';
    const ult = (c.antifraude_hist || []).slice(-1)[0];
    const quando = c.antifraude_em ? NG.fmtDataHora(c.antifraude_em) : '';
    const bt = (dec, txt, acc) => `<button type="button" class="btn btn-sm${acc ? ' btn-acc' : ''}" data-f="af-dec" data-dec="${dec}">${esc(txt)}</button>`;
    const conferir = c.antifraude_situacao === 'conferir';
    const txt = conferir
      ? '<b>Crédito negado por "Critérios Antifraude".</b> A Nio vê Nio neste endereço. <b>Não consulte outro CPF</b> — vira fraude/recompra. Pergunte ao cliente: a Nio é dele (ou de alguém da casa) ou de outro morador que se mudou?'
      : `<b>Defesa na Nio em andamento</b>${ult && ult.obs ? ` — ${esc(ult.obs)}` : ''}. A vez é da Nio (48 h). Quando ela responder, grave aqui.`;
    const bts = !ehBO() ? '' : conferir
      ? `${bt('outro_morador', 'É de outro morador → defesa na Nio', true)}${bt('dele', 'É dele / da casa → Já é cliente Nio')}${bt('cobrar', 'Cliente não respondeu')}`
      : `${bt('liberado', 'A Nio liberou', true)}${bt('recusado', 'A Nio recusou → Já é cliente Nio')}${bt('cobrar', 'Cobrei a Nio')}`;
    return `<div class="fc-aviso bad">${txt}${quando ? ` <small class="apagado">· desde ${esc(quando)}</small>` : ''}</div>${bts ? `<div class="fc-op-bts">${bts}</div>` : ''}`;
  }
  // 20/11 (L-219, Cintia: "consultei pela Ficha e deu sem viabilidade; na Cobertura, o DFV tem a fachada viável"): o "sem viabilidade"
  // do portal na Ficha cruza com o DFV (fc.dfv, o mesmo dfv-consulta da Cobertura) e mostra a mesma decisão (NG.semViabDecisao), com o
  // formulário da Nio já preenchido e o link para acompanhar a resposta. Só leitura: nada é gravado.
  const lkForms = { ok: false, lib: null, acomp: null, email: '' };
  function carregarLinksForms() {
    if (lkForms.ok || lkForms.vindo) return;
    lkForms.vindo = true;
    Promise.all([NG.linkConfig('nio_pedido_liberacao'), NG.linkConfig('nio_acompanhar_liberacao'), NG.sb.auth.getSession().then((x) => (((x.data || {}).session || {}).user || {}).email || '', () => '')])
      .then(([lib, acomp, email]) => { Object.assign(lkForms, { ok: true, lib, acomp, email }); atualizarOp('viab'); }, () => { lkForms.vindo = false; });
  }
  // 20/11 (Ricardo: "tá muito confuso… Portal: Sem viabilidade · DFV: Fachada viável e em seguida as orientações. A tela Cobertura
  // mostra isso bem"): duas linhas (o que o portal disse, o que o DFV diz), os passos numerados e os botões.
  // "Aguardando liberação da Nio" (Ricardo: "Cria o estado… com prazo"): lead sem venda = Em espera (backoffice_conversa_espera,
  // 2 dias, motivo fixo); venda = pendência "Confirmar viabilidade com a Nio" (pendencia_abrir, quem destrava: Nio). Os dois já passam
  // pela porta, saem do Live até o prazo, pausam a Mari e voltam para o time no dia (ou antes, se o cliente escrever).
  // 01/12 (Ricardo, 0464): o nome do estado na jornada é "Aguardando retorno do form (CEP e número)"; enquanto espera, o lead
  // aparece na Live 2.0 para conferir a resposta da Nio. O motivo antigo ("liberação da Nio") continua reconhecido.
  const FORM_ROT = 'Aguardando retorno do form (CEP e número)';
  const LIB_MOTIVO = FORM_ROT;
  // 05/12 (Ricardo: "em casos de que foi enviado para Nio o cadastro, uma forma de registrar isso"): o tipo do formulário enviado
  // vai no motivo da espera (conversa) ou na descrição da pendência (venda) — os mesmos registros que a Live 2.0 já mostra (0464).
  const FORM_TIPOS = { lib200: 'Liberação da fachada (200 m)', mancha: 'Liberação (dentro da mancha)', unidade: 'Cadastro da unidade', endereco: 'Cadastro do endereço' };
  const tipoDoTexto = (t) => { const x = String(t || ''); return Object.values(FORM_TIPOS).find((n) => x.toLowerCase().includes(n.toLowerCase())) || ''; };
  // 0527 (Ricardo, 11/12, L-1237: "depois que marco … ele se perde"): o pedido é um registro próprio (nio_pedidos); a espera da
  // conversa termina quando o cliente escreve, o pedido continua até a Nio responder. Sem a tabela, vale só a espera, como antes.
  function pedidoNioAberto(coluna, id) {
    return Promise.resolve(NG.sb.from('nio_pedidos').select('id, tipo, enviado_em, conferir_em').eq(coluna, id).is('resposta', null).limit(1))
      .then((r) => (r && !r.error && r.data && r.data[0]) || null, () => null);
  }
  function liberacaoEspera() {
    if (!d) return null;
    if (d.pedNio) return { ate: d.pedNio.conferir_em, desde: d.pedNio.enviado_em, ped: d.pedNio.id, semi: false, tipo: FORM_TIPOS[d.pedNio.tipo] || '' };
    if (d.soConversa) {
      const c = d.conv || {};
      return c.espera_ate && /liberação da Nio|retorno do form|semi bloqueada/i.test(c.espera_motivo || '') && new Date(c.espera_ate) > new Date() ? { ate: c.espera_ate, desde: c.espera_em, semi: /semi bloqueada/i.test(c.espera_motivo || ''), tipo: tipoDoTexto(c.espera_motivo) } : null;
    }
    const p = d.pendAberta;
    return p && p.motivo === 'viabilidade_confirmar' ? { ate: p.revisar_em, desde: p.aberta_em, id: p.id, semi: /semi bloqueada/i.test(p.descricao || ''), tipo: tipoDoTexto(p.descricao) } : null;
  }
  async function liberacaoAcao(acao, tipo) {
    if (!d || !ehBO()) return;
    const ate = NG.somaDias(NG.diaSP(), 2);
    const le = liberacaoEspera();
    const nomeT = FORM_TIPOS[tipo] || '';
    if (le && le.ped && (acao === 'liberou' || acao === 'mais')) {   // 0527: a resposta fecha (ou adia) o pedido, a espera e a pendência
      const { data, error } = await NG.sb.rpc('nio_pedido_acao', { p_id: le.ped, p_acao: acao });
      if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
      NG.toast(acao === 'liberou' ? 'Pedido respondido · consultando o portal' : data.resumo, 'ok');
      formAtivo = null;
      await recarregar();
      avisarOuvintes(data);
      if (acao === 'liberou') rodarOp('viab');
      return;
    }
    if (acao === 'pedido' && nomeT) {   // 05/12: o registro com o tipo (bloco "Pedido à Nio" da Ficha)
      if (d.soConversa) { await rodarEsperaConversa(ate, `Aguardando retorno do form (${nomeT.toLowerCase()})`); return; }
      await rpcPendencia('pendencia_abrir', { p_venda: d.v.id, p_motivo: 'viabilidade_confirmar', p_descricao: `Formulário enviado à Nio: ${nomeT}`, p_revisar_em: ate },
        `Aguardando a Nio (${nomeT.toLowerCase()}) · revisão em ${NG.diaCurto(ate)}`);
      return;
    }
    if (acao === 'semi') {   // 0492 (P169): célula semi bloqueada → pendência "conferir com a Nio", revisar em 2 dias (sem descarte)
      if (d.soConversa) { await rodarEsperaConversa(ate, SEMI_ROT); return; }
      await rpcPendencia('pendencia_abrir', { p_venda: d.v.id, p_motivo: 'viabilidade_confirmar', p_descricao: 'Célula semi bloqueada da mancha da Nio: conferir com a Nio', p_revisar_em: ate },
        `Pendência aberta · revisão em ${NG.diaCurto(ate)}`);
      return;
    }
    if (d.soConversa) {
      if (acao === 'liberou') { if (await rodarEsperaConversa(null, null)) rodarOp('viab'); return; }
      await rodarEsperaConversa(ate, LIB_MOTIVO);   // pedido e "mais 2 dias"
      return;
    }
    if (acao === 'pedido') {
      await rpcPendencia('pendencia_abrir', { p_venda: d.v.id, p_motivo: 'viabilidade_confirmar', p_descricao: svUlt === 'elegivel_mancha' ? 'Formulário de liberação enviado à Nio (endereço dentro da mancha da Nio)' : 'Formulário de liberação da fachada enviado à Nio', p_revisar_em: ate },
        `Aguardando a Nio · revisão em ${NG.diaCurto(ate)}`);
    } else if (acao === 'mais' && le) {
      await rpcPendencia('pendencia_adiar', { p_id: le.id, p_novo_revisar_em: ate, p_nota: 'Nio ainda não respondeu a liberação' }, `Revisão em ${NG.diaCurto(ate)}`);
    } else if (acao === 'liberou' && le) {
      if (await rpcPendencia('pendencia_encerrar', { p_id: le.id, p_resultado: 'destravou', p_nota: le.tipo ? `A Nio respondeu: ${le.tipo.toLowerCase()} feito` : 'A Nio liberou a fachada' }, 'Pendência encerrada · consultando o portal')) rodarOp('viab');
    }
  }
  // 05/12: o bloco "Pedido à Nio" — onde o portal não deu viável e o cartão "Sem viabilidade" não aparece (unidade fora da lista,
  // portal em erro, venda vendida pelos 200 m…). Esperando: o que foi enviado, quando, prazo e a resposta. Senão: o tipo e "Enviei".
  function pedidoNioBloco(sugestao) {
    if (!d || !ehBO()) return '';
    const le = liberacaoEspera();
    if (le) {
      return `<div class="fc-sv-espera"><b>⏳ Aguardando a Nio${le.tipo ? `: ${esc(le.tipo.toLowerCase())}` : le.semi ? `: ${esc(SEMI_ROT.toLowerCase())}` : ''}</b> — enviado ${esc(NG.fmtData(le.desde))}; prazo ${esc(NG.fmtData(le.ate))}. Ele fica na tela <a href="pedidosnio.html">Pedidos à Nio</a> até a resposta.</div>
        <span class="nota-campo">A Nio recusou? Saída › Fachada não atendida.</span>
        <div class="fc-op-bts"><button type="button" class="btn btn-sm btn-acc" data-f="lib-acao" data-acao="liberou">A Nio respondeu → consultar o portal</button><button type="button" class="btn btn-sm" data-f="lib-acao" data-acao="mais">Ainda não respondeu: +2 dias</button></div>`;
    }
    const sug = FORM_TIPOS[sugestao] ? sugestao : 'lib200';
    return `<div class="fc-pnio"><span class="fc-vf-of">Pedido à Nio</span>
      <div class="fc-op-bts"><select class="sel" data-pnio-tipo aria-label="Formulário enviado à Nio">${Object.entries(FORM_TIPOS).map(([k, n]) => `<option value="${k}"${k === sug ? ' selected' : ''}>${esc(n)}</option>`).join('')}</select>
      <button type="button" class="btn btn-sm" data-f="lib-acao" data-acao="pedido" title="Grava que o formulário foi enviado à Nio: o pedido fica na tela Pedidos à Nio até a resposta">Enviei à Nio</button></div></div>`;
  }
  const SV_DFV = { viavel: ['Fachada viável', 'ok'], elegivel: ['Fachadas viáveis no CEP (200 m)', 'warn'], sem: ['Nenhuma viável a 200 m', 'bad'] };
  // 04/12 (P169, 0492 — artefato "Ficha › Viabilidade"): no formato da Cobertura — passos numerados à esquerda (1 Portal · 2 DFV ·
  // 3 Mancha Nio · 4 Crédito, cada um com selo) e o mini-mapa da mancha embaixo; o cartão do resultado à direita com "O que fazer"
  // numerado; "Mais dados do DFV e da célula" recolhido; a faixa Diagnóstico (copiável) no pé. A mancha só é consultada quando o DFV
  // não resgatou (nada a 200 m) e nunca é viabilidade: dentro de célula livre = Pedir liberação; semi bloqueada = pendência.
  const SEMI_ROT = 'Célula semi bloqueada: conferir com a Nio';
  let svUlt = null;   // a última decisão mostrada (o "Enviei o pedido" da venda leva o motivo "mancha" na pendência)
  function carregarManchaFicha(forcar) {
    if (!d || !ehBO()) return;
    const e = endForms();
    if (NG.soDigitos(e.cep).length !== 8) return;
    const x = fc.dfv;
    const r = x && x.estado === 'pronto' ? x.r : null;
    const gravada = (((d.conv || {}).cobertura_detalhe) || {}).mancha || null;
    const chave = `${e.cep}|${String(e.numero || '').toUpperCase()}`;
    if (!forcar && fc.mancha && fc.mancha.chave === chave) return;
    const alvo = idAtual;
    fc.mancha = { chave, estado: 'rodando' };
    NG.manchaConsultar({ end: e, dfv: r, gravada }).then((res) => { if (idAtual === alvo && d) { fc.mancha = { chave, estado: 'pronto', ...res }; render(); } },
      (err) => { if (idAtual === alvo && d) { fc.mancha = { chave, estado: 'erro', erro: NG.msgErro(err) }; render(); } });
  }
  // a coordenada colada na ficha: a conversa grava pela função do banco (mancha_coordenada refaz a decisão só com o portal "sem
  // viabilidade" e o lead em andamento) e a mancha é consultada de novo
  let svCoordT = null;
  document.addEventListener('ng-coord', (ev) => {
    if (!d || !ehBO() || !fc.mancha) return;
    const e = endForms();
    if (ev.detail.chave !== `ng-coord:${NG.soDigitos(e.cep)}|${String(e.numero || '').trim().toUpperCase()}`) return;
    clearTimeout(svCoordT);
    svCoordT = setTimeout(async () => {
      const m = String(ev.detail.coord || '').split(',').map((s) => Number(s.trim()));
      if (m.length === 2 && Number.isFinite(m[0]) && Number.isFinite(m[1]) && (d.conversaId || (d.v && d.v.id))) {
        const { data, error } = await NG.sb.rpc('mancha_coordenada', { p_conversa: d.conversaId || null, p_venda: d.soConversa ? null : d.v.id,
          p_lat: m[0], p_lon: m[1], p_origem: 'atendente' });
        if (error) NG.toast(NG.msgErro(error), 'bad');
        else if (data && data.resgate_fechado) NG.toast('Tarefa do resgate fechada: a coordenada confirmada está fora da mancha. O lead segue na Saída.', 'ok');   // 0496
        else if (data && data.mudou) { NG.toast(`Decisão refeita pela coordenada: ${data.decisao === 'elegivel_mancha' ? 'dentro da mancha' : data.decisao === 'mancha_semi' ? 'célula semi bloqueada' : 'sem cobertura'}`, 'ok'); await recarregar(); }
      }
      carregarManchaFicha(true);
    }, 900);
  });
  // s: o que o operador leu (ou {} quando o "sem viabilidade" veio gravado) · m: {quando} para a linha do portal
  function semViabFicha(s, m) {
    const x = fc.dfv;
    const r = x && x.estado === 'pronto' ? x.r : null;
    const ver = x && x.estado === 'rodando' ? undefined : NG.dfvVeredito(r);
    carregarLinksForms();
    const ruaP = String((s.endereco && s.endereco.resolvido) || '').split(',')[0].trim();
    const ruaD = r && r.fachada ? `${r.fachada.logradouro || ''}${r.fachada.numero ? `, ${r.fachada.numero}` : ''}` : '';
    const parcial = !!s.cadastro_endereco;
    // a mancha entra sempre que o DFV não tem a fachada (05/12, regra única: também nos 200 m — elegível + mancha bloqueada
    // confirmada = conferir antes de pedir)
    const usaMancha = ver !== undefined && ver !== 'viavel' && !parcial;
    if (usaMancha) carregarManchaFicha();
    const mm = usaMancha && fc.mancha && fc.mancha.estado === 'pronto' ? fc.mancha : null;
    const mc = mm ? mm.m : null;
    // 05/12: a REGRA ÚNICA (NG.regraCobertura, a mesma da Cobertura) decide; o cartão mostra a resposta e o caminho
    const rg = NG.regraCobertura({ numCliente: endForms().numero, numConsultado: endForms().numero,
      portal: { estado: 'pronto', resultado: 'sem_viabilidade', cadastro: parcial, rua: ruaP }, dfv: ver,
      mancha: mc, manchaEstado: usaMancha && fc.mancha ? fc.mancha.estado : null, ...NG.regraExtra(endForms(), r) });
    const dz = { chave: rg.chave, cor: rg.cor === 'bad' ? 'bad' : 'warn', rot: rg.rot, motivoForms: rg.motivoForms === 'cadastro' ? 'fachada' : rg.motivoForms };
    svUlt = dz.chave;
    const e = endForms();
    const quando = s.consultado_em ? NG.fmtHora(s.consultado_em) : (m && m.quando) || '';
    // os quatro passos, como na Cobertura
    const geral = NG.cepGeral(endForms().cep);   // 06/12 (L-1160): CEP geral da cidade
    const [dRot, dCls] = ver === undefined ? ['consultando…', 'mute'] : ver === 'elegivel' && geral ? ['Viáveis na cidade (CEP geral)', 'warn'] : SV_DFV[ver] || ['não respondeu', 'warn'];
    const [mRot, mCls, mDet] = !usaMancha ? [ver === undefined ? 'espera o DFV' : 'não precisou', 'mute', ver === undefined ? '' : 'o DFV já resgata']
      : !fc.mancha || fc.mancha.estado === 'rodando' ? ['consultando…', 'mute', '']
        : fc.mancha.estado === 'erro' ? ['não respondeu', 'warn', fc.mancha.erro] : NG.manchaRotulo(mc);
    const cc = d.soConversa ? d.conv || {} : d.v || {};
    const cr = cc.credito_resultado;
    const [cRot, cCls] = !cr ? ['não consultado', 'mute'] : [CRED_ROT[cr] || NG.CREDITO[cr] || cr, /^aprovado|so_cartao/.test(cr) ? 'ok' : cr === 'pendente' ? 'warn' : 'bad'];
    // 05/12 noite (Ricardo: "olha quanta informação… tive que rolar a tela 2x" → "Bem melhor. Os textos explicativos… dentro (i)"):
    // uma resposta só no topo (a regra única), as 4 fontes em linhas curtas (elas mesmas são o "por quê"), mapa e coordenada lado a
    // lado só quando a ação pede, e o resto recolhido em Detalhes. O "Por quê" numerado, as notas e o diagnóstico vão para o ⓘ.
    const P = (k, rot, cls, det) => `<li><span class="fc-vf2-k">${k}</span><span class="fc-pill ${cls}">${esc(rot)}</span><small title="${esc(det || '')}">${esc(det || '')}</small></li>`;
    const mDet2 = [mDet, mc && mc.precisao === 'provavel' ? NG.manchaOrigem(mc) : ''].filter(Boolean).join(' · ');
    const passosV = `<ul class="fc-vf2-l">
      ${P('Portal', parcial ? 'viabilidade parcial' : '✕ sem viabilidade', parcial ? 'warn' : 'bad', [parcial ? 'a Nio precisa cadastrar o endereço' : '', ruaP ? `consultou ${ruaP}` : '', quando].filter(Boolean).join(' · '))}
      ${P('DFV', dRot, dCls, ver === 'viavel' ? ruaD : ver === 'elegivel' && r ? `${r.total_fachadas_no_cep} viáveis no CEP` : '')}
      ${P('Mancha', mRot, mCls, mDet2)}
      ${P('Crédito', cRot, cCls, '')}</ul>`;
    const mapa = mm ? NG.manchaMapa(mm, e.uf) : '';
    const diag = `Portal: ✕ sem viabilidade · DFV: ${ver === 'viavel' ? '✓ fachada viável' : ver === 'elegivel' ? (geral ? 'viáveis na cidade (CEP geral)' : '✓ viáveis a 200 m') : ver === 'sem' ? 'nenhuma a 200 m' : ver === undefined ? 'consultando' : 'não respondeu'}`
      + `${usaMancha ? ` · Mancha: ${mc ? `${NG.manchaRotulo(mc)[0]}${manchaCel(mc)}` : 'consultando'}` : ''} → ${rg.rot}`;
    if (ver === undefined && !parcial) return { ver, html: `<div class="fc-vf2">${passosV}</div>` };
    const le = liberacaoEspera();
    const url = dz.motivoForms && lkForms.lib ? NG.formsNioUrl(lkForms.lib, dz.motivoForms, { end: e, portal: s, dfv: r, email: lkForms.email, mancha: mc }) : null;
    const cob = e.cep ? `cobertura.html?${new URLSearchParams({ cep: e.cep, numero: e.numero || '', complemento: e.complemento || '' })}` : 'cobertura.html';
    const aAcomp = dz.motivoForms && lkForms.acomp ? `<a class="btn btn-sm" href="${esc(NG.urlRespostaNio(lkForms.acomp, e.cep, e.numero))}" target="_blank" rel="noopener noreferrer" title="Onde a Nio responde o pedido de liberação (login do PDV)">Acompanhar a resposta da Nio ↗</a>` : '';
    const aCob = `<a class="btn btn-sm" href="${esc(cob)}" target="_blank" rel="noopener" title="Mesma consulta na tela Cobertura: mapa dos 200 m, fachadas do CEP e a mancha">Consultar outro endereço ↗</a>`;
    const B = (acao, txt, acc, dicaT) => `<button type="button" class="btn btn-sm${acc ? ' btn-acc' : ''}" data-f="lib-acao" data-acao="${acao}"${dicaT ? ` title="${esc(dicaT)}"` : ''}>${esc(txt)}</button>${dicaT ? NG.dicaTxt(dicaT) : ''}`;
    let cartao;
    let botoes;
    let meio = '';
    if (le) {   // o estado: aguardando a Nio
      cartao = `<div class="fc-vf2-res warn"><b>⏳ ${esc(le.semi ? SEMI_ROT : FORM_ROT)}</b>${NG.dicaTxt('O pedido fica na tela Pedidos à Nio até a resposta, mesmo se o cliente escrever. A Nio recusou? Saída › Fachada não atendida.')}
        <div>${le.semi ? 'Pendência aberta' : 'Pedido enviado'} ${esc(NG.fmtData(le.desde))} · prazo ${esc(NG.fmtData(le.ate))}</div></div>`;
      botoes = `${aAcomp}${B('liberou', 'A Nio liberou → consultar o portal', true)}${B('mais', 'Ainda não respondeu: +2 dias')}`;
    } else {
      const porque = rg.trilha.map((t, i) => `${i + 1}. ${t}`).join('  ');
      cartao = `<div class="fc-vf2-res ${dz.cor === 'bad' ? 'bad' : 'warn'}"><b>${esc(dz.rot)}</b>${porque ? NG.dicaTxt(`Por quê: ${porque}`) : ''}<div>${rg.txt}</div></div>`;
      const coord = dz.motivoForms || rg.coord ? NG.coordBloco({ end: e, portal: s, dfv: r }) : '';
      meio = mapa || coord ? `<div class="fc-vf2-mc${mapa && coord ? '' : ' so1'}">${mapa}${coord}</div>` : '';
      botoes = `${url ? `<a class="btn btn-sm btn-acc" data-forms-nio href="${esc(url)}" target="_blank" rel="noopener noreferrer" title="Abre o formulário da Nio já preenchido. Falta só a coordenada (mapa) e a foto da fachada">Pedir liberação (formulário) ↗</a>` : ''}${dz.motivoForms ? B('pedido', 'Enviei o pedido à Nio', false, 'Mandou o formulário? Toque aqui: o pedido fica na tela Pedidos à Nio até a resposta (conferir em 2 dias). Sem isso, o "Viável" à mão não grava depois.') : ''}${dz.chave === 'mancha_semi' ? B('semi', 'Abrir pendência', true) : ''}${aAcomp}`;
    }
    // detalhes (recolhido): DFV, a célula da mancha e outro endereço; o diagnóstico só no botão Copiar
    const L = dfvLeitura();
    const cel = mc && (mc.celula || mc.proxima);
    const linhasMais = [
      r ? ['Clientes Nio', L && L.f ? nioTxt(L) : 'número fora da lista de viáveis do CEP'] : null,
      r && r.classificacao ? ['Classificação', r.classificacao] : null,
      r && r.celula ? ['Célula (DFV)', r.celula] : null,
      r && r.faixa_credito_bairro ? ['Crédito no bairro', r.faixa_credito_bairro] : null,
      cel ? ['Célula (mancha)', [cel.nome, cel.status_texto || cel.status, cel.ocupacao != null ? `ocupação ${Math.round(Number(cel.ocupacao) * 100)}%` : '', cel.hp != null ? `${cel.hp} HP` : '', cel.cidade].filter(Boolean).join(' · ')] : null,
      mc && mc.lat != null ? ['Ponto', `${Number(mc.lat).toFixed(6)}, ${Number(mc.lon).toFixed(6)} · ${mc.precisao === 'confirmada' ? 'confirmado' : 'provável'} (${{ atendente: 'coordenada colada', dfv: 'fachada do DFV', rua: 'vizinha no DFV', cep: 'CEP', tela: 'CEP', resgate: 'CEP' }[mc.origem] || mc.origem})`] : null,
      cel && cel.importado_em ? ['Mancha carregada', NG.fmtData(cel.importado_em)] : null,
    ].filter(Boolean);
    const pe = `<div class="fc-vf2-pe"><details class="fc-vf-mais"><summary>Detalhes${linhasMais.length ? ' (DFV, célula, outro endereço)' : ' (outro endereço)'}</summary>${linhasMais.map(([k, v]) => `<div class="fc-vf-ml"><span>${esc(k)}</span><span>${esc(v)}</span></div>`).join('')}<div class="fc-op-bts">${aCob}</div></details>
      <button type="button" class="btn btn-sm" data-f="vf-diag" data-txt="${esc(diag)}" title="${esc(diag)}">Copiar diagnóstico</button></div>`;
    return { ver, html: `<div class="fc-vf2">${cartao}${passosV}${meio}${botoes ? `<div class="fc-op-bts">${botoes}</div>` : ''}${pe}</div>` };
  }
  const manchaCel = (mc) => (NG.manchaCelula(mc) && ['livre', 'semi', 'bloqueada'].includes(mc.situacao) ? ` (${NG.manchaCelula(mc)})` : '');
  // "Sem viabilidade" já gravado (pela Mari, pela extensão ou à mão), sem consulta nova nesta ficha: o mesmo cruzamento com o DFV.
  function semViabGravada(cond, s) {
    if (!cond || !ehBO() || (fc.op.viab && fc.op.viab.estado === 'pronto')) return '';
    const c = d.soConversa ? d.conv || {} : d.v || {};
    return semViabFicha(s || {}, { quando: c.nio_viab_em ? NG.fmtDataHora(c.nio_viab_em) : '' }).html;
  }
  function opPainel(tipo) {
    const bo = ehBO();
    if (!bo) return '';
    const e = entradaOp(tipo);
    const o = fc.op[tipo];
    const nome = tipo === 'viab' ? 'Consultar no portal da Nio' : 'Operador de crédito';
    let corpo = '';
    if (o && o.estado === 'rodando') {
      const s = o.s || {};
      const seg = Math.round((Date.now() - o.t0) / 1000);
      const txt = s.estado === 'fila' ? `na fila (posição ${s.posicao_fila || 1})` : s.etapa ? `etapa ${s.etapa} no portal` : 'abrindo o portal';
      corpo = `<div class="fc-op-run">${IC.gira}<span>${esc(txt)} · ${seg} s <small>(${tipo === 'viab' ? '~20–40 s' : '~30–40 s'})</small></span></div>`;
    } else if (o && o.estado === 'pronto') {
      const r = opResultado(tipo, o.s);
      const sv = tipo === 'viab' && o.s.resultado === 'sem_viabilidade' ? semViabFicha(o.s) : null;
      if (sv && ['viavel', 'elegivel', undefined, null].includes(sv.ver)) r.cls = 'warn';   // DFV com fachada (ou sem resposta): não é "não" ainda
      const podeReg = r.registrar && !d.soConversa && d.v.status !== 'saida' && !o.gravado;
      const rLead = !d.soConversa || !bo || silenciadaConv() ? null : tipo === 'viab' ? (r.registrar === 'viavel' ? 'viavel' : null)
        : (o.s.endereco && o.s.endereco.origem === 'padrao' && /^aprovado/.test(o.s.resultado || '')) ? null   // 15/11 (Helton): aprovado no endereço padrão não se grava
        : (['aprovado_todas', 'aprovado_parcial', 'aprovado_cartao', 'pendente', 'negado', 'negado_antifraude', 'negado_debito', 'pedido_em_andamento', 'pedido_endereco'].includes(o.s.resultado) ? o.s.resultado : null);
      // 15/11 (Ricardo: "o sistema deve mostrar também a msg do Portal"): sem resultado claro, a tela do portal vai junto
      const telaP = !['viavel'].includes(o.s.resultado) && (!/^aprovado/.test(o.s.resultado || '') || (o.s.resultado === 'aprovado_parcial' && !(o.s.formas_liberadas || []).length)) && (o.s.texto_tela || (o.s.popup && o.s.popup.texto))
        ? `<details class="fc2-tela" open><summary>O que o portal mostrou</summary><pre>${esc(telaPortal(o.s))}</pre></details>` : '';
      // 20/11 (Ricardo, caso Michele L-82: "Clico em 'Gravar o que o portal mostrou'?"): pedido em andamento e antifraude não são um
      // resultado de crédito para gravar — o que fazer vai à vista, e o "Gravar o que o portal mostrou" sai (ver o cartão do crédito).
      const respPed = String((((d.conv || d.convInfo || {}).dados) || {}).pedido_aberto_resposta || '').trim();
      const oQueFazer = tipo !== 'cred' ? ''
        : o.s.resultado === 'pedido_em_andamento' ? `<div class="fc-aviso bad"><b>Já existe pedido Nio em andamento neste CPF — NÃO abra outro</b> (recompra = multa de R$ 500).
            Confira no portal, em <b>Histórico de Pedidos</b>, de quem é e em que status está.${respPed ? ` O cliente disse à Mari: «${esc(respPed.slice(0, 160))}».` : ''}
            Se ele cancelou, o portal só libera quando a Nio baixar o cancelamento: <b>reconsulte depois</b>. Se o pedido for dele e seguir ativo (outra revenda ou Nio direto), é <b>Saída › Já tem pedido Nio no CPF</b>; na dúvida, fale com o Ricardo.</div>`
        // 0383 (L-82, Michele): o popup do ENDEREÇO — vale até para outro CPF da casa (trocar o titular não resolve)
        : o.s.resultado === 'pedido_endereco' ? `<div class="fc-aviso bad"><b>Já existe pedido Nio em andamento NESTE ENDEREÇO — NÃO abra outro</b> (nem em outro CPF da casa: o portal trava pelo endereço).
            Pergunte ao cliente de quem é (outra revenda ou a Nio). Se ele cancelar, o portal só libera quando a Nio baixar o cancelamento: <b>reconsulte depois</b>. Se não for cancelar, é <b>Saída › Já tem pedido Nio no endereço</b>.</div>`
        : o.s.resultado === 'negado_debito' ? `<div class="fc-aviso bad"><b>CPF com débito na Nio</b> (fatura antiga em aberto). O cliente <b>não foi avisado do negado</b>. Veja no portal o valor da negociação (a Nio dá desconto) e ofereça <b>quitar hoje</b> pelo Nio Negocia; pagou → <b>Reconsultar</b> e fazer o pedido. Não quis quitar → outra pessoa da casa como titular.<br><span class="nota-campo">Nio Negocia: <code>${esc(NIO_NEGOCIA)}</code></span> <button type="button" class="btn btn-sm" data-f="fc-copia-negocia">Copiar link</button></div>`
        : o.s.resultado === 'negado_antifraude' ? '<div class="fc-aviso bad"><b>Negado por critérios antifraude</b>: a Nio vê Nio neste endereço. <b>Nunca consulte outro CPF.</b> Pergunte ao cliente se a Nio é dele (ou de alguém da casa) ou de outro morador que se mudou e grave na ficha › Crédito (Antifraude).</div>'
        : '';
      corpo = `${sv ? '' : `<div class="fc-op-res"><span class="fc-pill ${r.cls}">${esc(r.rot)}</span><small>${esc(r.det)} · lido ${esc(NG.fmtHora(o.em))} · ${o.gravado ? 'gravado sozinho ✓' : podeReg || rLead ? 'não gravado — confira e grave' : 'não gravado'}</small></div>`}${sv ? sv.html : ''}${sv ? telaP.replace('<details class="fc2-tela" open>', '<details class="fc2-tela">') : telaP}${oQueFazer}
        <div class="fc-op-bts">${podeReg ? `<button type="button" class="btn btn-sm btn-acc" data-f="fc-op-reg" data-t="${tipo}" data-r="${esc(r.registrar)}">Registrar na venda</button>` : ''}${rLead && !o.gravado ? `<button type="button" class="btn btn-sm btn-acc" data-f="fc-op-lead" data-t="${tipo}" data-r="${esc(rLead)}">${tipo === 'viab' ? 'Gravar "viável" na ficha' : 'Gravar na ficha'}</button>${NG.dicaTxt(NG.ajuda.lead_registrar)}` : ''}
        <button type="button" class="btn btn-sm" data-f="fc-op" data-t="${tipo}">Reconsultar</button></div>`;
    } else if (o && o.estado === 'erro') {
      corpo = `<div class="fc-op-res"><span class="fc-pill warn">${esc(o.erro)}</span></div><div class="fc-op-bts"><button type="button" class="btn btn-sm" data-f="fc-op" data-t="${tipo}">Tentar de novo</button>${tipo === 'viab' ? '' : ''}</div>`;
    } else if (e.falta) {
      const grupoFalta = /CEP|número/.test(e.falta) ? 'endereco' : 'contato';
      corpo = `<div class="fc-op-res"><span class="fc-pill warn">${esc(e.falta)}</span><small>complete a ficha para rodar o operador</small></div>${d.soConversa && bo && !silenciadaConv()
        ? `<div class="fc-op-bts"><button type="button" class="btn btn-sm btn-acc" data-f="fc2-ed" data-g="${grupoFalta}">Preencher na ficha</button></div>` : ''}`;
    } else {
      corpo = `${tipo === 'cred' ? '<label class="fc-chk"><input type="checkbox" data-fc-autoriza> O titular autorizou a consulta do CPF</label>' : ''}
        <div class="fc-op-bts"><button type="button" class="btn btn-sm${tipo === 'viab' ? ' btn-acc' : ''}" data-f="fc-op" data-t="${tipo}">${IC.play}${tipo === 'viab' ? 'Consultar agora' : 'Rodar operador'}</button>${tipo === 'viab' ? NG.dicaTxt('O robô lê o portal da Nio (20–40 s, sem clicar em nada que grave lá) e grava aqui o que leu (sem viabilidade e aprovado com aviso de recompra ficam com você).') : ''}</div>`;
    }
    return `<div class="fc-op" data-fc-op="${tipo}"><span class="fc-src op">${esc(nome)}</span>${corpo}</div>`;
  }
  function atualizarOp(tipo) {
    const el = raiz && raiz.querySelector(`[data-fc-op="${tipo}"]`);
    if (el) el.outerHTML = opPainel(tipo);
  }
  // 13/11 (etapa 3): o degrau "OS aberta" (código instalacao) da Escada consulta a OS na Nio (Operador de OS) e responde num modal.
  // Mudou alguma coisa → recarrega a ficha (status, data, Live).
  const temOsNio = () => !!(d && !d.soConversa && d.v && ehBO() && /\d{8}/.test(String(d.v.nio_os || d.v.nio_pedido || '')));
  // 0194: degrau Biometria → o robô do GED360 lê na hora (edge credito-consulta, acao bio). Mudou → recarrega a ficha.
  // 15/11: CPF que a conversa guardou (lead sem venda) — o GED360 casa pelo CPF.
  function cpfConversa() { const c = d && d.conv; const x = String(((c && c.dados) || {}).cpf || '').replace(/\D/g, ''); return x.length === 11 ? x : ''; }
  async function abrirBioModal() {
    if (!d || !ehBO()) return;
    const alvo = idAtual;
    if (d.soConversa || !d.v) {
      if (!cpfConversa() || !d.conversaId) { NG.toast('Esta conversa ainda não tem CPF.', 'bad'); return; }
      await NG.bioModal(null, d.conv && d.conv.nome, { conversaId: d.conversaId });
      return;
    }
    const r = await NG.bioModal(d.v.id, d.v.cliente_nome);
    if (r && r.mudou && idAtual === alvo) { NG.limparCache(); await recarregar(); }
  }
  // 0210 (15/11, caso Grace): crédito negado no CPF de quem conversa → o pedido sai no CPF de um parente. O titular vira o nome/CPF
  // da venda (o que a Nio registra: biometria, OS e comissão casam pelo CPF) e quem conversa fica como contato.
  async function trocarTitular() {
    if (d && d.soConversa) { trocarTitularLead(); return; }   // 0451 (L-596): lead sem venda
    if (!d || d.soConversa || !d.v || !ehBO()) return;
    const v = d.v;
    const quem = esc(NG.primeiroNome(v.contato_nome || v.cliente_nome));
    const fd = await NG.modal(`<h3>Trocar o titular</h3>
      <p>Use quando o pedido sai no CPF de outra pessoa (crédito negado no CPF de quem conversa). ${quem} continua como contato; a biometria é do <b>novo titular</b>.</p>
      ${titularTravado(v) ? `<p>A OS <b>${esc(v.nio_os || v.nio_pedido)}</b> não foi pra frente (Draft, Aguardando Pagamento ou Cancelada). Depois de trocar, emita o pedido no CPF novo e grave a OS nova no botão <b>Reemitir pedido (OS nova)</b>, no bloco da OS.</p>` : ''}
      <label class="campo">Nome completo do titular (como saiu na Receita)<input name="nome" required minlength="5" autocomplete="off"></label>
      <label class="campo">CPF do titular<input name="cpf" required inputmode="numeric" autocomplete="off"></label>
      <label class="campo">Parentesco com ${quem}<input name="relacao" required list="f-rel" placeholder="ex.: filho" autocomplete="off"></label>
      <datalist id="f-rel"><option value="pai"><option value="mãe"><option value="filho(a)"><option value="cônjuge"><option value="irmão(ã)"><option value="avô/avó"><option value="outro parente"></datalist>
      <label class="campo">Crédito no CPF do titular<select name="credito"><option value="">ainda não consultado</option><option value="aprovado">aprovado</option><option value="so_cartao">aprovado só no cartão</option><option value="pendente">pendente</option><option value="negado">negado</option></select></label>
      <label class="campo">Observação (opcional)<input name="motivo" maxlength="200" placeholder="ex.: crédito negado no CPF dela" autocomplete="off"></label>`);
    if (!fd) return;
    const { error } = await NG.sb.rpc('venda_trocar_titular', { p_venda: v.id, p_nome: String(fd.get('nome') || ''), p_cpf: String(fd.get('cpf') || ''),
      p_relacao: String(fd.get('relacao') || ''), p_motivo: String(fd.get('motivo') || '') || null, p_credito: String(fd.get('credito') || '') || null });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
    NG.toast('Titular trocado · o GED360 casa a biometria dele pelo CPF', 'ok');
    NG.limparCache();
    await recarregar();
  }
  // 15/12 (0548, L-1376 — Ricardo: "Não consegui gravar o CNPJ na ficha"): CNPJ, CPF do sócio e tipo da empresa. Venda → venda_empresa_gravar
  // (antes ou depois da OS); lead sem venda → lead_corrigir. Empresa não faz biometria: o banco pula a etapa. Devolve true se gravou.
  async function gravarCnpj(inicial, semRecarregar) {
    if (!d || !ehBO()) return false;
    const lead = !!d.soConversa, v = d.v || {}, c = d.conv || {}, x = lead ? convDados(c) : {};
    const doc = NG.soDigitos(lead ? x.cpf : v.cliente_cpf_cnpj);
    const cnpj = NG.soDigitos(inicial || (doc.length === 14 ? doc : ''));
    const socio = NG.soDigitos((lead ? x.cpf_socio : v.cliente_cpf_socio) || (doc.length === 11 ? doc : ''));
    const tipo = lead ? (c.mei === true ? 'MEI' : '') : (docTam(v) === 14 && v.segmento !== 'PF' ? v.segmento : v.segmento === 'MEI' ? 'MEI' : '');
    const fd = await NG.modal(`<h3>Dados da empresa</h3>
      <label class="campo">CNPJ<input name="cnpj" required inputmode="numeric" autocomplete="off" value="${esc(cnpj ? fmtDoc(cnpj) : '')}"></label>
      <label class="campo">CPF do sócio<input name="socio" inputmode="numeric" autocomplete="off" value="${esc(socio ? fmtDoc(socio) : '')}"></label>
      <label class="campo">Tipo<select name="tipo" required><option value="">Escolher…</option><option value="MEI"${tipo === 'MEI' ? ' selected' : ''}>MEI</option><option value="NMEI"${tipo === 'NMEI' ? ' selected' : ''}>Empresa (ME, LTDA e outras)</option></select></label>
      <label class="campo">Razão social (opcional)<input name="razao" maxlength="120" autocomplete="off" placeholder="vazio: mantém o nome atual"></label>
      <p class="nota-campo">O tipo muda a comissão. Empresa não faz biometria: essa etapa é pulada.</p>`);
    if (!fd) return false;
    const novo = NG.soDigitos(fd.get('cnpj')), s = NG.soDigitos(fd.get('socio')), mei = fd.get('tipo') === 'MEI', razao = String(fd.get('razao') || '').trim();
    if (novo.length !== 14 || !NG.documentoValido(novo)) { NG.toast('CNPJ inválido: confira os 14 números.', 'bad'); return false; }
    if (s && !(s.length === 11 && NG.documentoValido(s))) { NG.toast('CPF do sócio inválido: confira os 11 números.', 'bad'); return false; }
    const { data, error } = lead
      ? await NG.sb.rpc('lead_corrigir', { p_conversa: d.conversaId, p_campos: { cpf: novo, mei, ...(s ? { cpf_socio: s } : {}), ...(razao ? { nome: razao } : {}) } })
      : await NG.sb.rpc('venda_empresa_gravar', { p_venda: v.id, p_cnpj: novo, p_cpf_socio: s || null, p_mei: mei, p_razao: razao || null });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return false; }
    NG.toast([(data && data.resumo) || 'CNPJ gravado', data && data.aviso].filter(Boolean).join(' · '), data && data.aviso ? 'bad' : 'ok');
    if (semRecarregar) return true;
    NG.limparCache();
    await recarregar();
    avisarOuvintes(data);
    return true;
  }
  // 30/11 (0451, caso L-596 — Ricardo: "preciso trocar o titular, mas não encontro esse botão na ficha"): lead sem venda, crédito
  // negado no CPF de quem conversa e o de um parente aprovado. Vira venda e troca o titular num passo só (lead_trocar_titular).
  async function trocarTitularLead() {
    if (!d || !d.soConversa || !d.conversaId || !ehBO()) return;
    const x = (d.conv && d.conv.dados) || {};
    const quem = esc(NG.primeiroNome(x.nome || (d.conv && d.conv.nome_contato) || 'o cliente'));
    const fd = await NG.modal(`<h3>Trocar o titular</h3>
      <p>Use quando o crédito foi negado no CPF de ${quem} e o pedido vai sair no CPF de um parente. Este lead <b>vira venda</b> já no nome do novo titular; ${quem} fica como contato e a biometria é do <b>novo titular</b>.</p>
      <p class="nota-campo">Antes, consulte o crédito no CPF do novo titular (portal ou extensão): sem crédito aprovado nele não há venda para abrir.</p>
      <label class="campo">Nome completo do titular (como saiu na Receita)<input name="nome" required minlength="5" autocomplete="off"></label>
      <label class="campo">CPF do titular<input name="cpf" required inputmode="numeric" autocomplete="off"></label>
      <label class="campo">Parentesco com ${quem}<input name="relacao" required list="f-rel-l" placeholder="ex.: filha" autocomplete="off"></label>
      <datalist id="f-rel-l"><option value="pai"><option value="mãe"><option value="filho(a)"><option value="cônjuge"><option value="irmão(ã)"><option value="avô/avó"><option value="outro parente"></datalist>
      <label class="campo">Crédito que o portal mostrou no CPF do titular<select name="credito" required><option value="" selected disabled>Escolher o que o portal mostrou…</option><option value="aprovado">aprovado</option><option value="so_cartao">aprovado só no cartão</option></select>
        <span class="nota-campo">10/12 (L-1297): não marque "aprovado" sem ter visto o crédito <b>deste CPF</b> no portal. Se o portal negar depois, a extensão grava o negado na venda.</span></label>
      <label class="campo">Observação (opcional)<input name="motivo" maxlength="200" placeholder="ex.: crédito negado no CPF dela" autocomplete="off"></label>`);
    if (!fd) return;
    const { data, error } = await NG.sb.rpc('lead_trocar_titular', { p_conversa: d.conversaId, p_nome: String(fd.get('nome') || ''), p_cpf: String(fd.get('cpf') || ''),
      p_relacao: String(fd.get('relacao') || ''), p_motivo: String(fd.get('motivo') || '') || null, p_credito: String(fd.get('credito') || '') || null });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
    NG.toast('Venda aberta no nome do novo titular · grave o nº do pedido / OS', 'ok');
    feitoUltimo = { resumo: '✓ venda aberta · titular trocado' };
    formAtivo = null;
    NG.limparCache();
    await recarregar();   // a conversa virou venda: recarregar abre a ficha da venda
    avisarOuvintes(data);
  }
  async function gravarInteresse() {
    if (!d || d.soConversa || !d.v || !ehBO()) return;
    const v = d.v;
    const fd = await NG.modal(`<h3>Interesse salvo no portal</h3>
      <p>O portal não abre a OS antes da biometria: o pedido fica em <b>Histórico de Pedidos › tipo Interesse</b>. Grave o nº aqui — quando a biometria aprovar, a Live avisa para voltar nele e gerar a OS.</p>
      <label class="campo">Nº do Interesse<input name="num" inputmode="numeric" value="${esc(v.nio_interesse || '')}" placeholder="ex.: 202611150250837725" autocomplete="off"></label>`);
    if (!fd) return;
    const { error } = await NG.sb.rpc('venda_gravar_interesse', { p_venda: v.id, p_numero: String(fd.get('num') || '') });
    if (error) { NG.toast(NG.msgErro(error), 'bad'); return; }
    NG.toast('Interesse gravado', 'ok');
    NG.limparCache();
    await recarregar();
  }
  async function abrirOsModal() {
    if (!temOsNio()) return;
    const alvo = idAtual;
    const r = await NG.osModal(d.v.id, d.v.cliente_nome);
    if (r && r.mudou && idAtual === alvo) { NG.limparCache(); await recarregar(); }
  }
  async function rodarOp(tipo) {
    const e = entradaOp(tipo);
    if (e.falta) { NG.toast(e.falta, 'bad'); return; }
    if (tipo === 'cred') {
      const ck = raiz.querySelector('[data-fc-autoriza]');
      if (ck && !ck.checked) { NG.toast('Marque que o titular autorizou a consulta.', 'bad'); return; }
    }
    const alvo = idAtual;
    const t0 = Date.now();
    fc.op[tipo] = { estado: 'rodando', s: { estado: 'fila', posicao_fila: 0 }, t0 };
    atualizarOp(tipo);
    const tick = setInterval(() => { if (idAtual === alvo && fc.op[tipo] && fc.op[tipo].estado === 'rodando') atualizarOp(tipo); else clearInterval(tick); }, 1000);
    try {
      let s = tipo === 'viab' ? await NG.viabIniciar(e.end) : await NG.creditoIniciar({ cpf: e.cpf, autorizado: true, contato: e.contato, endereco: e.end });
      const fim = Date.now() + 4 * 60 * 1000;
      while (s && !['pronto', 'erro'].includes(s.estado)) {
        if (idAtual !== alvo) return;
        if (Date.now() > fim) throw new Error('o portal demorou demais — tente de novo em alguns minutos');
        fc.op[tipo] = { estado: 'rodando', s, t0 };
        await pausa(tipo === 'viab' ? 2000 : 3000);
        s = await NG.creditoStatus(s.job_id);
      }
      if (idAtual !== alvo) return;
      const em = new Date().toISOString();
      fc.op[tipo] = { estado: 'pronto', s: s || {}, em };
      const r = opResultado(tipo, s || {});
      fc.leituras.unshift({ em, tipo, rot: r.rot, det: r.det });
      autoGravarOp(tipo, s || {}, r);
    } catch (err) {
      if (idAtual !== alvo) return;
      fc.op[tipo] = { estado: 'erro', erro: err.naoInstalado ? 'operador fora do ar — consulte direto no portal' : NG.msgErro(err) };
    } finally { clearInterval(tick); }
    atualizarOp(tipo);
  }

  // 20/11 (etapa A, 0330 — Ricardo: "se é o Portal, seja quem for gravar, que grave, sem o humano se envolver"): o que o operador leu
  // grava sozinho, pela mesma porta dos botões. Fica com o humano: sem viabilidade (tentar variações antes), aprovado com aviso de
  // possível recompra (a conferência — multa R$ 500), endereço padrão, "aprovado" sem as formas lidas. O espelho do banco leva o
  // crédito para a conversa (e a conversa para a venda); o aviso ao cliente sai uma vez (0327).
  async function autoGravarOp(tipo, s, r) {
    if (!ehBO()) return;
    const o = fc.op[tipo];
    if (!o || o.gravado) return;
    if (d.soConversa) {
      if (silenciadaConv() || !d.conversaId) return;
      const res = tipo === 'viab' ? (r.registrar === 'viavel' ? 'viavel' : null)
        : (s.endereco && s.endereco.origem === 'padrao') ? null
        : (['aprovado_todas', 'aprovado_parcial', 'aprovado_cartao', 'pendente', 'negado', 'negado_antifraude', 'negado_debito', 'pedido_em_andamento', 'pedido_endereco'].includes(s.resultado) ? s.resultado : null);
      if (!res) return;
      const { error } = await NG.sb.rpc('lead_registrar_consulta', { p_conversa: d.conversaId, p_tipo: tipo === 'viab' ? 'viabilidade' : 'credito', p_resultado: res });
      if (error) { NG.toast(`Não gravou sozinho: ${NG.msgErro(error)}`, 'bad'); return; }
      o.gravado = true;
      NG.toast(tipo === 'viab' ? 'Viabilidade gravada (lida do portal)' : 'Crédito gravado (lido do portal) — o cliente é avisado sozinho', 'ok');
      await recarregar();
      return;
    }
    const v = d.v || {};
    if (!r.registrar || v.status === 'saida' || v.instalado_em || String(v.nio_os || '').trim()) return;
    if (tipo === 'viab' && r.registrar !== 'viavel') return;
    if (tipo === 'cred' && ['aprovado', 'so_cartao'].includes(r.registrar) && precisaConferir()) return;
    if (tipo === 'cred' && v.credito_resultado === r.registrar) { o.gravado = true; atualizarOp(tipo); return; }
    const ok = await rodarMomento(tipo === 'viab' ? 'viabilidade' : 'credito', tipo === 'viab' ? { resultado: 'viavel', origem: 'operador' } : { resultado: r.registrar, origem: 'operador' });
    if (ok && fc.op[tipo]) { fc.op[tipo].gravado = true; atualizarOp(tipo); }
  }
  // 15/11 (revisão dos fluxos, F3): lead só de conversa — gravar à mão o que se viu no portal ou na extensão (lead_registrar_consulta).
  // Sem viabilidade não se grava aqui: é Saída › Fachada não atendida.
  function regMaoConv(tipo) {
    if (!ehBO() || silenciadaConv() || !d.conversaId || (d.lead && ['saida', 'instalada', 'teste_duplicada'].includes(d.lead.destino))) return '';
    const bt = (r, rot) => `<button type="button" class="btn btn-sm" data-f="fc-op-lead" data-t="${tipo}" data-r="${r}" data-mao="1">${esc(rot)}</button>`;
    // 20/11 (Ricardo, L-207: "continuam aparecendo botões… pode induzir ao erro. A gravação é automática"): com o resultado já gravado
    // (pelo operador da ficha, pela extensão ou pela Mari), os botões ficam recolhidos atrás de "Corrigir"; rodando a consulta, somem.
    if (tipo === 'cred') {
      const oc = fc.op.cred;
      if (oc && oc.estado === 'rodando') return '';
      const cc = d.conv || {};
      const gravado = (cc.credito_resultado && cc.credito_endereco !== 'padrao') || (oc && oc.gravado);
      if (gravado) {
        const outroCpf = /^negado/.test(String(cc.credito_resultado || '')) && !(d.lead && d.lead.destino && d.lead.destino !== 'em_andamento')
          ? '<div class="fc-op-bts"><button type="button" class="btn btn-sm" data-f="trocar-titular">Trocar o titular (outro CPF)</button><span class="nota-campo">crédito aprovado no CPF de um parente? o lead vira venda no nome dele</span></div>' : '';
        return `${outroCpf}<details class="fc-corrigir"><summary class="btn btn-sm">Corrigir</summary><div class="fc-op-bts"><span class="nota-campo">Já gravado sozinho. Corrija só se o portal mostrou outro resultado — o cliente é avisado do novo.</span>${bt('aprovado_todas', 'Aprovado')}${bt('aprovado_cartao', 'Só cartão')}${bt('pendente', 'Pendente')}${bt('negado', 'Negado')}</div></details>`;
      }
      if (oc && oc.estado === 'pronto' && ['pedido_em_andamento', 'pedido_endereco', 'negado_antifraude'].includes((oc.s || {}).resultado)) return '';
    }
    return tipo === 'viab'
      ? `<div class="fc-op-bts">${bt('viavel', 'Registrar "viável" à mão')}<span class="nota-campo">viu viável no portal ou na extensão? grave aqui · sem viabilidade: antes da Saída, confira o DFV e a Cobertura — fachada viável lá vira pedido de liberação</span></div>`
      : `<div class="fc-op-bts"><span class="nota-campo">Rodou o crédito no portal ou pela extensão? Grave aqui:</span>${bt('aprovado_todas', 'Aprovado')}${bt('aprovado_cartao', 'Só cartão')}${bt('pendente', 'Pendente')}${bt('negado', 'Negado')}</div>`;
  }
  // 26/11 (Ricardo, L-434: "sem querer eu marquei a mão como viável e agora não consigo corrigir mais") — 0425: o viável gravado
  // pela ficha tem volta. Só aparece quando o banco aceita desfazer (registrado_na_ficha); viável do robô não se desfaz por aqui.
  function corrigirViabConv() {
    const c = d.conv || {};
    if (!ehBO() || silenciadaConv() || !d.conversaId || !(c.cobertura_detalhe && c.cobertura_detalhe.registrado_na_ficha)) return '';
    if (d.lead && ['saida', 'instalada', 'teste_duplicada'].includes(d.lead.destino)) return '';
    return `<details class="fc-corrigir"><summary class="btn btn-sm">Corrigir</summary><div class="fc-op-bts"><span class="nota-campo">Este "viável" foi gravado pela ficha. Gravou por engano? Desfazer volta ao que o robô do portal respondeu para este endereço (ou a "não consultado").</span><button type="button" class="btn btn-sm" data-f="fc-op-lead" data-t="viab" data-r="desfazer" data-mao="1">Desfazer o viável</button></div></details>`;
  }
  // Detalhe de cada etapa (abre por baixo dela, na mesma largura).
  function etapaDetalhe(p) {
    const conv = !!d.soConversa;
    const v = conv ? {} : d.v;
    const a = d.andamento || {};
    const fonte = (t, op) => `<span class="fc-src${op ? ' op' : ''}">fonte: ${esc(t)}</span>`;
    // F5: venda em Saída ou instalada não ganha operador, GED360 nem registro à mão; com a OS aberta o crédito não se consulta mais.
    const fimV = !conv && (v.status === 'saida' || !!v.instalado_em);
    const comOS = !conv && !!String(v.nio_os || '').trim();
    const visto = (origem, chave) => `<button type="button" class="btn btn-sm" data-f="and-visto" data-origem="${origem}" data-chave="${esc(chave)}">Visto</button>`;
    let corpo = '';
    if (p.k === 'viab' && conv) {   // 14/11 (Ricardo: "o que se abre é confuso") — lead sem venda: endereço, último resultado, aviso, ação
      const c = d.conv;
      const r = c.nio_viab_resultado;
      const dec = c.cobertura_decisao;
      const rc = c.rua_conferir_em && c.rua_conferir ? c.rua_conferir : null;
      // o cartão "Sem viabilidade" (portal × DFV × mancha) só na família do "sem viabilidade"; o resto ganha o bloco "Pedido à Nio"
      const svC = dec !== 'viavel' && (r === 'sem_viabilidade' || ['elegivel_200m', 'elegivel_mancha', 'mancha_semi', 'sem_cobertura'].includes(dec));
      const DEC = { viavel: ['Viável', 'ok'], elegivel_200m: ['Portal disse não', 'warn'], sem_cobertura: ['Sem cobertura', 'bad'],
        elegivel_mancha: ['Dentro da mancha da Nio', 'warn'], mancha_semi: ['Célula semi bloqueada', 'warn'],
        unidade_fora_lista: ['Unidade fora da lista do portal', 'warn'], indefinida: ['O portal não decidiu', 'warn'] };
      const [rot, cls] = DEC[dec] || (r ? [NG.VIAB_NIO[r] || r, r === 'viavel' ? 'ok' : 'warn'] : ['Ainda não consultada', 'mute']);
      const quando = c.cobertura_em || c.nio_viab_em;
      const endTxt = [convRua(c), convComp(c) && convComp(c) !== 'sem complemento' ? convComp(c) : '', convCep(c) ? `CEP ${convCep(c)}` : '', c.cidade].filter(Boolean).join(' · ');
      const fazer = rc ? `O portal consultou <b>${esc(String(rc.portal || '?').split(',')[0])}</b>, não a rua do cliente (<b>${esc(rc.esperada || convLogr(c) || '?')}</b>). Consulte de novo — o robô agora escolhe a rua certa.`
        : dec === 'viavel' ? 'Nada a fazer: a viabilidade já está gravada.'
          : dec === 'elegivel_200m' ? 'O portal disse não, mas o mapa da Nio tem casa viável perto. Consulte de novo; se manter, peça a liberação (até 200 m).'
            : dec === 'elegivel_mancha' ? 'O portal disse não e o DFV não tem casa viável a 200 m, mas o endereço está dentro da mancha da Nio: peça a liberação (formulário, motivo "dentro da mancha").'
              : dec === 'mancha_semi' ? 'O portal disse não e o endereço cai numa célula semi bloqueada da mancha da Nio: abra a pendência para conferir com a Nio (não descarte).'
            : dec === 'unidade_fora_lista' ? 'Confirme a unidade (apto, bloco, casa A/B) com o cliente e consulte de novo. Se ela não existe no portal, peça o cadastro da unidade pelo formulário e registre abaixo (Enviei à Nio).'
              : !dec ? 'Ainda não consultado no portal.' : 'Consulte de novo no portal.';
      const svH = svC ? semViabGravada(true, rc ? { endereco: { resolvido: rc.portal } } : {}) : '';
      if (svC && (svH || (fc.op.viab && fc.op.viab.estado === 'pronto'))) {   // 05/12 noite: gaveta enxuta, uma coluna
        corpo = `<div class="fc-vf2-raiz">${rc ? `<div class="fc2-v-fazer warn">${fazer}</div>` : ''}${svH}${opPainel('viab')}${regMaoConv('viab')}</div>`;
      } else corpo = `<div class="fc2-v-res"><span class="fc-pill ${cls}">${esc(rot)}</span>${c.nio_viab_velocidade && dec === 'viavel' ? `<b>até ${esc(c.nio_viab_velocidade)}</b>` : ''}${quando ? `<small class="apagado">${esc(NG.fmtDataHora(quando))}</small>` : ''}</div>
        <div class="fc2-v-end" title="${esc(endTxt)}">${esc(endTxt || '—')}</div>
        <div class="fc2-v-fazer ${rc || (dec && dec !== 'viavel') ? 'warn' : ''}">${fazer}</div>
        ${svH}
        ${!svC && dec !== 'viavel' && (dec || r || liberacaoEspera()) ? pedidoNioBloco(dec === 'unidade_fora_lista' || r === 'complemento_fora_lista' ? 'unidade' : '') : ''}
        ${opPainel('viab')}${dec === 'viavel' ? corrigirViabConv() : regMaoConv('viab')}${dfvBloco()}`;
    } else if (p.k === 'viab') {
      const r = conv ? d.conv.nio_viab_resultado : v.nio_viab_resultado;
      const svV = !conv ? semViabGravada(!fimV && r === 'sem_viabilidade' && !NG.portalViavel(v), {}) : '';
      if (svV || (!conv && !fimV && fc.op.viab && fc.op.viab.estado === 'pronto' && (fc.op.viab.s || {}).resultado === 'sem_viabilidade')) {   // 05/12 noite: gaveta enxuta
        corpo = `<div class="fc-vf2-raiz">${svV}${opPainel('viab')}${!fimV && ehBO() ? `<div class="fc-op-bts"><a class="btn btn-sm" href="${NG.PORTAL_PAP_NOVO_PEDIDO}" target="_blank" rel="noopener" data-f="consultar-portal">Abrir o portal ↗</a><button type="button" class="btn btn-sm" data-f="viab-form">Registrar resultado à mão</button></div>` : ''}</div>`;
      } else corpo = `${linhaDet('Resultado', r ? esc(NG.VIAB_NIO[r] || r) : 'não consultado')}
        ${!conv && r ? linhaDet('Quando', `${esc(v.nio_viab_em ? NG.fmtDataHora(v.nio_viab_em) : '—')} · ${NG.portalViavel(v) ? '<span class="ok-txt">válida (não vence)</span>' : 'portal ≠ viável não nega a venda'}`) : ''}
        ${!conv && v.nio_viab_velocidade ? linhaDet('Velocidade', esc(v.nio_viab_velocidade)) : ''}
        ${svV}
        ${!conv && !fimV && !NG.portalViavel(v) && r !== 'sem_viabilidade' ? pedidoNioBloco(r === 'complemento_fora_lista' || r === 'nao_encontrado' ? 'unidade' : '') : ''}
        ${!conv ? dfvBloco() : ''}
        ${fonte(conv ? 'Mari / portal' : v.nio_viab_origem === 'manual' ? 'registrada à mão (portal PAP)' : v.nio_viab_origem ? `portal PAP · ${v.nio_viab_origem}` : 'portal PAP')}
        ${fimV ? '' : opPainel('viab')}
        ${!conv && !fimV && ehBO() ? `<div class="fc-op-bts"><a class="btn btn-sm" href="${NG.PORTAL_PAP_NOVO_PEDIDO}" target="_blank" rel="noopener" data-f="consultar-portal">Abrir o portal ↗</a><button type="button" class="btn btn-sm" data-f="viab-form">Registrar resultado à mão</button></div>` : ''}`;
    } else if (p.k === 'cred') {
      const cc = conv ? d.conv : null;
      const afB = antifraudeBloco();
      const padraoC = cc && cc.credito_endereco === 'padrao' && /^aprovado/.test(cc.credito_resultado || '');
      corpo = conv ? `${linhaDet('Resultado', padraoC ? '<span class="warn-txt">sem resultado válido para este endereço</span>'
          : cc.credito_resultado ? `${esc(CRED_ROT[cc.credito_resultado] || NG.CREDITO[cc.credito_resultado] || cc.credito_resultado)}${cc.credito_em ? ` <small class="apagado">· ${esc(d.credQuem || 'Mari')} ${esc(NG.fmtDataHora(cc.credito_em))}</small>` : ''}` : 'ainda não consultado')}
        ${padraoC ? `<div class="fc-aviso warn">${d.credQuem === 'ficha' ? 'A ficha gravou' : 'A Mari leu'} "${esc(CRED_ROT[cc.credito_resultado] || cc.credito_resultado)}" em ${esc(NG.fmtDataHora(cc.credito_em))}, mas com o <b>endereço padrão</b> — não vale para o endereço do cliente. Consulte aqui.</div>` : ''}
        ${dfvRisco() ? '<div class="fc-aviso bad"><b>O mapa da Nio mostra cliente Nio neste endereço.</b> Um "Negado – Critérios Antifraude" costuma vir daí — veja a etapa Viabilidade.</div>' : ''}${afB}${opPainel('cred')}${regMaoConv('cred')}${semCartaoBt(cc && cc.credito_resultado)}`
        : `${linhaDet('Resultado', esc(v.credito_resultado ? `${NG.CREDITO[v.credito_resultado]}${v.credito_em ? ` · ${NG.fmtDataHora(v.credito_em)}` : ''}` : 'não gravado'))}
        ${v.credito_resultado && CRED_ORIGEM[v.credito_origem] ? linhaDet('Gravado por', esc(CRED_ORIGEM[v.credito_origem])) : ''}
        ${fonte('portal PAP (análise de crédito do Novo Pedido)')}${afB}${v.status === 'saida' ? '<span class="nota-campo">Venda em Saída — para consultar de novo, reabra o lead.</span>'
          : comOS && !v.credito_resultado && !fimV && ehBO()   // 09/12 (L-1276): OS gravada sem crédito — a etapa ficava parada em "agora", sem botão
            ? `<div class="fc-op-bts"><button type="button" class="btn btn-sm btn-acc" data-f="cred-faltou">Gravar crédito ${v.forma_pagamento === 'cartao' ? 'aprovado só no cartão' : 'aprovado'}</button><span class="nota-campo">O pedido (OS) já foi aberto no portal, e a Nio só abre pedido com o crédito aprovado: falta só gravar aqui.</span></div>`
          : comOS ? '<span class="nota-campo">O pedido (OS) já foi aberto: o crédito passou e não se consulta de novo.</span>' : opPainel('cred')}
        ${!fimV && !comOS && ehBO() ? (v.credito_resultado && 'credito_origem' in v   // 0330: o Corrigir (credito_corrigir) só com a migration no ar
          ? '<div class="fc-op-bts"><button type="button" class="btn btn-sm" data-f="fc-form" data-form="credito_corrigir">Corrigir</button><span class="nota-campo">o portal mostrou outro resultado? corrija com o motivo</span></div>'
          : fc.op.cred && fc.op.cred.estado === 'pronto' && ['pedido_em_andamento', 'pedido_endereco', 'negado_antifraude'].includes((fc.op.cred.s || {}).resultado) ? ''
          : '<div class="fc-op-bts"><button type="button" class="btn btn-sm" data-f="fc-op-reg" data-t="cred" data-r="">Gravar o que o portal mostrou</button><span class="nota-campo">rodou o crédito no portal sem a extensão? grave aqui (aprovado, só cartão, pendente ou negado)</span></div>') : ''}${!fimV && !comOS ? semCartaoBt(v.credito_resultado) : ''}`;
    } else if (p.k === 'bio') {
      // 15/11 (Ricardo, caso Grace): "Consultar no GED360 agora" para TODOS os leads — com venda ou só conversa com CPF.
      const btBio = '<div class="fc-op-bts"><button type="button" class="btn btn-sm btn-acc" data-f="bio-ler">⟳ Consultar no GED360 agora</button><span class="nota-campo">o robô lê o Relatório Detalhado (uns 10 s)</span></div>';
      // 22/11 (caso L-219, Ricardo: "Não consigo passar da etapa Biometria. Estou tentando pela Ficha"): no lead sem venda este passo
      // só consultava o GED360 e não dizia como seguir. A biometria se marca na VENDA: o Virar venda fica aqui também, e a 0353
      // aplica na hora o que o GED360 já leu (aprovada → o próximo passo é gravar a OS).
      const btVirarBio = ehBO() && !(d.conv && d.conv.funil_destino && d.conv.funil_destino !== 'em_andamento') && d.conv && /^(aprovado|cartao)/.test(d.conv.credito_resultado || '')
        ? '<div class="fc-op-bts"><button type="button" class="btn btn-sm btn-acc" data-f="virar-venda" title="Abre a venda deste lead; a biometria que o GED360 já leu vale na hora">Virar venda</button><span class="nota-campo">pedido feito no portal? Este lead ainda não é venda: a biometria e a OS se gravam na venda. Ao virar venda, o que o GED360 já leu (link enviado ou aprovada) entra sozinho.</span></div>' : '';
      corpo = conv ? `${linhaDet('Biometria', cpfConversa() ? 'sem venda ainda — dá para consultar o GED360 pelo CPF da conversa' : 'depois do crédito')}${cpfConversa() && ehBO() ? btBio : ''}${btVirarBio}`
        : `${linhaDet('Biometria', esc(NG.BIOMETRIA[v.biometria_status] || NG.BIOMETRIA.nao_enviada))}
        ${v.contato_nome ? linhaDet('Quem faz', `<b>${esc(v.cliente_nome)}</b> (titular) — o link chegou no contato de ${esc(NG.primeiroNome(v.contato_nome))}${v.contato_relacao ? ` (${esc(v.contato_relacao)})` : ''}`) : ''}
        ${v.nio_interesse && !v.nio_pedido ? linhaDet('Interesse no portal', `<span class="mono">${esc(v.nio_interesse)}</span> · aprovada a biometria, abrir em Histórico de Pedidos › Interesse e gerar a OS`) : ''}
        ${v.biometria_link_enviado_em ? linhaDet('Link da Nio', esc(NG.fmtDataHora(v.biometria_link_enviado_em))) : ''}
        ${v.biometria_validada_em ? linhaDet('Validada', esc(NG.fmtDataHora(v.biometria_validada_em))) : ''}
        ${v.biometria_dispensada_em ? linhaDet('Dispensada', esc(`${NG.fmtDataHora(v.biometria_dispensada_em)} · ${v.biometria_dispensa_motivo || 'sistema fora do ar'}`)) : ''}
        ${a.bio_resultado ? linhaDet('GED360', `${esc(a.bio_rotulo || a.bio_resultado)} · protocolo ${esc(a.bio_protocolo)} · lido ${esc(NG.fmtDataHora(a.bio_lido_em))}`) : ''}
        ${a.bio_alerta ? `<div class="fc-op-bts"><span class="fc-pill warn">${esc(a.bio_alerta)}</span>${visto('ged360', a.bio_protocolo)}</div>` : ''}
        ${fonte(a.bio_resultado ? 'GED360' : 'portal PAP (Consulta OS)')}
        ${ehBO() && !fimV ? btBio : ''}
        ${ehBO() && !fimV && v.biometria_status !== 'validada' && (String(v.nio_pedido || '').trim() || ['aprovado', 'so_cartao'].includes(v.credito_resultado))
          // 17/11 (Ricardo, caso Lucas: "Não consigo gravar a biometria como concluída"): o registro à mão fica no próprio cartão,
          // como no Crédito — antes só existia em ⋯ › Ações da venda (e sumia atrás do "Cliente escreveu").
          ? `<div class="fc-op-bts"><button type="button" class="btn btn-sm btn-acc" data-momento="biometria" data-r="validada">Marcar como validada</button><button type="button" class="btn btn-sm" data-momento="biometria" data-r="risco">Marcar com risco</button><button type="button" class="btn btn-sm" data-momento="biometria" data-r="dispensada">Marcar: Nio dispensou</button><span class="nota-campo">o GED360 mostra Concluído/Aprovado ou o portal liberou? grave aqui</span></div>` : ''}
        ${ehBO() && !fimV && ['pendente', 'com_risco'].includes(v.biometria_status) ? '<div class="fc-op-bts"><button type="button" class="btn btn-sm" data-f="saida-form" data-pre="reprovado_biometria">Biometria reprovada → registrar a Saída</button><span class="nota-campo">a Nio reprovou de vez? abre a Saída já com o motivo</span></div>' : ''}`;
    } else if (p.k === 'os') {
      corpo = conv ? `${linhaDet('Pedido (OS)', 'depois do crédito aprovado')}${ehBO() && !(d.conv && d.conv.funil_destino && d.conv.funil_destino !== 'em_andamento') ? '<div class="fc-op-bts"><button type="button" class="btn btn-sm btn-acc" data-f="virar-venda" title="Lead conduzido pelo time: abre a venda para gravar o pedido / OS">Virar venda</button></div>' : ''}` : `${linhaDet('Nº do pedido (OS)', `<span class="mono">${esc(v.nio_os || v.nio_pedido || '—')}</span>${v.nio_os_em ? ` · ${esc(NG.fmtDataHora(v.nio_os_em))}` : ''}`)}
        ${a.portal_status ? linhaDet('Portal', `${esc(a.portal_rotulo || a.portal_status)} · desde ${esc(NG.fmtDataHora(a.portal_desde))} · lido ${esc(NG.fmtDataHora(a.portal_lido_em))}`) : ''}
        ${a.portal_alerta ? `<div class="fc-op-bts"><span class="fc-pill warn">${esc(a.portal_alerta)}</span>${visto('portal', a.portal_pedido)}</div>` : ''}
        ${fonte('portal PAP')}
        ${ehBO() && v.status === '0_qualificado' ? (v.biometria_status === 'validada'
          // 17/11 (Ricardo): gravar a OS e o agendamento pela ficha, no próprio cartão. Mesma porta do "Gravar venda" (os / os_agendar).
          ? '<div class="fc-op-bts"><button type="button" class="btn btn-sm btn-acc" data-f="fc-form" data-form="os" data-agenda="1">Gravar a OS e o agendamento</button><span class="nota-campo">nº da OS do portal; o dia e o período, se a Consulta OS ainda não trouxe</span></div>'
          : '<span class="nota-campo">A OS só se grava com a biometria aprovada: grave a biometria no cartão acima.</span>') : ''}
        ${(NG.usuario || {}).perfil === 'admin' && ['1_vendido', '2_aguardando_instalacao'].includes(v.status) && !v.instalado_em && String(v.nio_os || '').trim()
          // 0277 (18/11): OS cancelada no portal e pedido reemitido (troca da forma de pagamento) → grava a OS nova, a biometria fica.
          ? '<div class="fc-op-bts"><button type="button" class="btn btn-sm" data-f="fc-form" data-form="reemitir">Reemitir pedido (OS nova)</button><span class="nota-campo">a OS foi cancelada no portal e o pedido emitido de novo? só o admin</span></div>' : ''}`;
    } else {
      corpo = conv ? linhaDet('Instalação', 'depois do pedido') : `${linhaDet('Agendada', esc(v.instalacao_agendada_para ? `${diaSemanaData(v.instalacao_agendada_para)} · ${NG.janela(v.instalacao_agendada_para)}` : '—'))}
        ${linhaDet('Instalada', esc(v.instalado_em ? NG.fmtDataHora(v.instalado_em) : '—'))}
        ${linhaDet('OSAB', esc(v.nio_situacao || '—'))}
        ${v.nio_pendencia_cod || v.nio_pendencia_desc ? linhaDet('Pendência Nio', `<span class="warn-txt">${esc([v.nio_pendencia_cod, v.nio_pendencia_desc].filter(Boolean).join(' · '))}</span>`) : ''}
        ${linhaDet('Documentos', esc(v.docs_dispensados_em ? 'dispensados (venda remota)' : v.docs_entregues_em ? `entregues ${NG.fmtData(v.docs_entregues_em)}` : v.docs_prazo_em ? `até ${NG.fmtData(v.docs_prazo_em)} (15 dias)` : '—'))}
        ${fonte('portal PAP · OSAB da Nio')}
        ${ehBO() && ['1_vendido', '2_aguardando_instalacao'].includes(v.status) && !v.instalado_em
          // 17/11 (Ricardo): agendar ou reagendar pela ficha, no próprio cartão (mesma porta do "Agendar"/"Reagendar").
          ? `<div class="fc-op-bts"><button type="button" class="btn btn-sm${v.instalacao_agendada_para ? '' : ' btn-acc'}" data-f="fc-form" data-form="agendar">${v.instalacao_agendada_para ? 'Reagendar a instalação' : 'Gravar o agendamento'}</button><span class="nota-campo">${v.instalacao_agendada_para ? 'só se a Nio ou o cliente mudou a data' : 'o dia e o período que o portal agendou'}</span></div>` : ''}`;
    }
    return `<div class="fc-pop" role="dialog" aria-label="${esc(p.nome)}"><div class="fc-pop-h"><b>${esc(p.nome)}</b><small>${esc(p.d || '')}</small>
      <button type="button" class="fc-x" data-f="fc-etapa" data-k="${p.k}" aria-label="Fechar">${IC.x}</button></div>${corpo}</div>`;
  }
  function trilhaHtml(passos) {
    const L = trilhaPassos(passos);
    return `<nav class="fc-rail" aria-label="Etapas da venda">${L.map((p) => {
      const o = fc.op[p.k] && fc.op[p.k].estado === 'rodando';
      const st = o ? 'run' : p.st;
      const ic = st === 'done' ? IC.ok : st === 'now' ? '<span class="fc-rdot"></span>' : st === 'wait' ? IC.pausa : st === 'run' ? IC.gira : '';
      return `<div class="fc-rs r-${st}${p.segDone ? ' seg-ok' : ''}">
        <button type="button" class="fc-rb${fc.etapa === p.k ? ' on' : ''}" data-f="fc-etapa" data-k="${p.k}" aria-expanded="${fc.etapa === p.k}">
          <span class="fc-ri">${ic}</span><span class="fc-rt"><b>${esc(p.nome)}</b><small title="${esc(p.d || '')}">${esc(o ? 'rodando operador…' : p.d || (st === 'now' ? 'agora' : '—'))}</small></span></button>
        ${fc.etapa === p.k ? etapaDetalhe(p) : ''}</div>`;
    }).join('')}</nav>`;
  }

  // ---------- 13/11 (etapa 4a): as três trilhas no topo — escada (v_leads) · OS (o que a venda já tem) · dinheiro (v_dinheiro) ----------
  const VEZ_ROT = { mari: 'Mari', time: 'nosso time', cliente: 'cliente', nio: 'Nio' };
  const DIN_PASSOS = [['prevista', 'Prevista'], ['em_risco', 'Em risco'], ['firme', 'Firme'], ['no_extrato', 'No extrato'], ['paga', 'Paga']];
  const DIN_ROT = { em_risco: 'Em risco', firme: 'Firme', no_extrato: 'No extrato', paga: 'Paga', estornada: 'Estornada', contestada: 'Contestada' };
  const DIN_CLS = { em_risco: 'warn', firme: 'ok', no_extrato: 'ok', paga: 'ok', estornada: 'bad', contestada: 'warn' };
  // No celular o rótulo abre e fecha a trilha (fechada = uma linha com o estado atual); no computador ela fica sempre aberta.
  const trK = (k, rot, ajuda) => `<span class="fc-tr-k"><button type="button" class="fc-tr-tg" data-f="fc-tr" data-k="${k}" aria-expanded="${fc.tr === k}">${esc(rot)}</button>${NG.dicaTxt(ajuda)}</span>`;
  const silenciadaConv = () => !!(d.soConversa && d.conv && d.conv.quadro_encerrada_motivo === 'suporte_nio');
  // 13/11 (Ricardo: "o olho cansa", "foco no que a tela está pedindo"): no topo fica SÓ a escada, em uma linha. O status, a vez
  // e o prazo vão para o cartão Agora (o único lugar que diz o que fazer); a OS vira a lista vertical do cartão Venda e o
  // dinheiro, uma linha discreta no pé dele. Nada se repete.
  // 13/11 (Ricardo): no fim da Escada, o PAGAMENTO da comissão pela Nio. Não é um 7º degrau do funil (não entra na conta do
  // Funil nem do Painel): só mostra o estado da trilha do dinheiro. Cinza = antes de instalar · amarelo = aguardando ·
  // verde = paga · vermelho = estornada. O clique abre o detalhe do Dinheiro (valores e datas), que já existia.
  const PG_TXT = { em_risco: 'aguardando — ainda dentro do prazo em que a Nio pode estornar', firme: 'aguardando — firme, esperando o extrato da Nio',
    no_extrato: 'aguardando — já está no extrato da Nio, falta o pagamento', contestada: 'aguardando — contestada com a Nio', paga: 'paga pela Nio', estornada: 'estornada pela Nio' };
  function pagamentoItem() {
    const x = d && !d.soConversa ? d.din : null;
    const e = x ? x.estado : null;
    const cor = e === 'paga' ? 'ok' : e === 'estornada' ? 'bad' : e ? 'warn' : 'off';
    const dica = `Pagamento da comissão pela Nio: ${e ? (PG_TXT[e] || e) : 'a comissão nasce quando a Nio instala'}.${e ? ' Clique para ver os valores e as datas.' : ''}`;
    const ic = cor === 'ok' ? IC.ok : cor === 'bad' ? IC.x : '';
    return e
      ? `<button type="button" class="fc-es fc-es-pg pg-${cor}" data-f="fc-etapa" data-k="din" title="${esc(dica)}"><i>${ic}</i>Pagamento</button>`
      : `<span class="fc-es fc-es-pg pg-off" title="${esc(dica)}"><i></i>Pagamento</span>`;
  }
  function escadaPartes(semNome, naTrilha) {   // naTrilha (19/11): o motivo e o "parou em" já estão no degrau vermelho
    const l = d.lead;
    const A = NG.ajuda;
    const etapas = (d.leadCfg || []).filter((x) => x.tipo === 'etapa');
    if (!l || !etapas.length) return null;
    const fora = l.destino === 'saida' || l.destino === 'teste_duplicada';
    const iAt = etapas.findIndex((e) => e.codigo === (fora ? l.etapa_parou || l.etapa : l.etapa));
    const steps = etapas.map((e, i) => {
      const st = l.destino === 'instalada' || i < iAt ? 'done' : i === iAt ? (fora ? 'stop' : 'now') : 'todo';
      if (e.codigo === 'instalacao' && temOsNio()) {
        return `<button type="button" class="fc-es fc-es-os s-${st}" data-f="fc-os-ler" title="${esc(`${e.ajuda || ''} Clique para consultar esta OS agora na Nio (uns 15 segundos).`.trim())}"><i>${st === 'done' ? IC.ok : st === 'stop' ? IC.x : ''}</i>${esc(e.nome)}<span class="fc-es-g" aria-hidden="true">⟳</span></button>`;
      }
      if (/viab/i.test(e.codigo || '')) {   // 14/11: o degrau Viabilidade abre o painel de viabilidade (antes não fazia nada)
        return `<button type="button" class="fc-es fc-es-os s-${st}" data-f="fc-etapa" data-k="viab" aria-expanded="${fc.etapa === 'viab'}" title="${esc(`${e.ajuda || ''} Clique para ver e consultar a viabilidade deste endereço.`.trim())}"><i>${st === 'done' ? IC.ok : st === 'stop' ? IC.x : ''}</i>${esc(e.nome)}<span class="fc-es-g" aria-hidden="true">›</span></button>`;
      }
      return `<span class="fc-es s-${st}" title="${esc(e.ajuda || '')}"><i>${st === 'done' ? IC.ok : st === 'stop' ? IC.x : ''}</i>${esc(e.nome)}</span>`;
    }).join('') + pagamentoItem();
    const cv = d.soConversa ? d.conv : d.convInfo;
    const alerta = cv && cv.funil_alerta ? `<span class="fc-pill warn">⚠ ${esc(NG.FUNIL_ALERTA[cv.funil_alerta] || cv.funil_alerta)}</span>${NG.dicaTxt(A.ficha_fora)}` : '';
    let info;
    let curto;
    let reabrir = '';
    if (fora) {
      const parou = (etapas.find((e) => e.codigo === l.etapa_parou) || {}).nome;
      const nome = l.saida_nome || (l.destino === 'teste_duplicada' ? 'Teste ou duplicada' : 'sem motivo');
      const sub = l.saida_sub && !String(l.saida_sub).toLowerCase().startsWith(nome.toLowerCase()) ? l.saida_sub : '';
      curto = `Saída · ${nome}`;
      info = naTrilha
        ? `${l.saida_ajuda ? `<span>Sobre a Saída</span>${NG.dicaTxt(l.saida_ajuda)}` : ''}${l.volta_em ? `<span>${l.saida_ajuda ? '· ' : ''}volta ${esc(NG.fmtDiaISO(l.volta_em))}</span>` : ''}`
        : `${semNome ? '' : `<span>Saída: <b>${esc(nome)}</b>${sub ? ` · ${esc(sub)}` : ''}</span>`}${l.saida_ajuda ? NG.dicaTxt(l.saida_ajuda) : ''}${parou ? `<span>${semNome ? '' : '· '}parou em ${esc(parou)}</span>` : ''}${l.volta_em ? `<span>· volta ${esc(NG.fmtDiaISO(l.volta_em))}</span>` : ''}`;
      if (ehBO() && !silenciadaConv()) reabrir = `<span class="fc-reab"><button type="button" class="btn btn-sm" data-f="reabrir">Reabrir</button>${NG.dicaTxt(A.saida_reabrir)}</span>`;
    } else if (l.destino === 'instalada') {
      const canc = d.din && d.din.cancelada_apos_instalar_em;
      curto = canc ? 'Instalada · cancelada depois' : 'Instalada';
      info = canc ? `<span class="fc-pill bad">cancelada depois de instalar em ${esc(NG.fmtData(canc))}</span>` : '';
    } else {
      const prazo = l.prazo_em ? `<span class="${l.atrasado ? 'bad-txt' : ''}">· prazo ${esc(NG.fmtDiaSemana(l.prazo_em))} ${esc(NG.fmtHora(l.prazo_em))}${l.atrasado ? ' · atrasado' : ''}</span>` : '';
      curto = `${l.etapa_nome || ''} · vez: ${VEZ_ROT[l.vez] || '—'}${l.atrasado ? ' · atrasado' : ''}`;
      info = `<span>${esc(l.status_nome || l.status || '—')}</span>${l.status_ajuda ? NG.dicaTxt(l.status_ajuda) : ''}<span>· vez: <b class="fc-vez v-${esc(l.vez || '')}">${esc(VEZ_ROT[l.vez] || '—')}</b></span>${l.vez && A.vez[l.vez] ? NG.dicaTxt(A.vez[l.vez]) : ''}${prazo}
        ${l.em_espera && !d.pend ? `<span class="fc-pill pend">${IC.pausa}em espera${l.espera_revisar_em ? ` até ${esc(NG.fmtData(l.espera_revisar_em))}` : ''}</span>` : ''}`;
    }
    return { steps, curto, info: `${info}${alerta}`, reabrir, etapaNome: l.etapa_nome || '' };
  }
  function escadaHtml() {
    const E = escadaPartes();
    const A = NG.ajuda;
    if (!E) return `<div class="fc-tr fc-tr-esc">${trK('esc', 'Escada', A.tr_escada)}<span class="fc-tr-curto">sem leitura</span><div class="fc-es-l"><span class="apagado">sem leitura da escada para este lead</span></div></div>`;
    return `<div class="fc-tr fc-tr-esc${fc.tr === 'esc' ? ' on' : ''}">${trK('esc', 'Escada', A.tr_escada)}<span class="fc-tr-curto">${esc(E.curto)}</span><div class="fc-es-l">${E.steps}</div></div>`;
  }
  // OS na vertical, dentro do cartão Venda: os 5 passos de sempre; o clique abre o detalhe (e o operador) por cima dos cartões.
  function osLista(passos) {
    return `<div class="fc-os-v"><div class="fc-os-h"><span>Pedido na Nio</span>${NG.dicaTxt(NG.ajuda.tr_os)}</div>${trilhaPassos(passos).map((x) => {
      const o = fc.op[x.k] && fc.op[x.k].estado === 'rodando';
      const st = o ? 'run' : x.st;
      const ic = st === 'done' ? IC.ok : st === 'now' ? '<span class="fc-rdot"></span>' : st === 'wait' ? IC.pausa : st === 'run' ? IC.gira : '';
      return `<button type="button" class="fc-ov r-${st}${fc.etapa === x.k ? ' on' : ''}" data-f="fc-etapa" data-k="${x.k}" aria-expanded="${fc.etapa === x.k}">
        <span class="fc-ri">${ic}</span><b>${esc(x.nome)}</b><small title="${esc(x.d || '')}">${esc(o ? 'rodando operador…' : x.d || (st === 'now' ? 'agora' : '—'))}</small></button>`;
    }).join('')}</div>`;
  }
  // Dinheiro: uma linha discreta no pé do cartão Venda. Depois de instalada ela ganha cor e o clique abre os estados e as datas.
  function dinLinha() {
    const A = NG.ajuda;
    const bo = ehBO();
    const m = NG.fmtMoeda;
    const v = d.soConversa ? null : d.v;
    const x = d.soConversa ? null : d.din;
    if (!x) {
      const fora = v && v.status === 'saida';
      return `<div class="fc-din-w"><div class="fc-din-l"><span>Dinheiro</span><span class="fc-din-t">${fora ? 'fora da jornada — sem comissão'
        : `${bo && v && v.comissao_prevista != null ? `<b>${esc(m(v.comissao_prevista))}</b> na instalação` : 'nasce na instalação'}`}</span></div>${fora ? '' : NG.dicaTxt(`${A.tr_dinheiro} ${A.din_antes}`)}</div>`;
    }
    const estado = x.estado;
    const prox = estado === 'em_risco' ? (x.cancelada_apos_instalar_em ? 'cancelada depois de instalar' : `estorno até ${NG.fmtData(x.risco_ate)}`)
      : estado === 'firme' ? 'aguardando o extrato' : estado === 'no_extrato' ? `contestar até ${NG.fmtData(x.contestar_ate)}` : '';
    return `<div class="fc-din-w"><button type="button" class="fc-din-l${fc.etapa === 'din' ? ' on' : ''}" data-f="fc-etapa" data-k="din" aria-expanded="${fc.etapa === 'din'}" title="Ver os estados e as datas">
      <span>Dinheiro</span><span class="fc-pill ${DIN_CLS[estado] || 'mute'}">${esc(DIN_ROT[estado] || estado)}</span><span class="fc-din-t">${bo ? `<b>${esc(m(x.previsto_total))}</b>` : ''}${prox ? `${bo ? ' · ' : ''}${esc(prox)}` : ''}</span></button>${NG.dicaTxt(`${A.tr_dinheiro} ${A.din_estados[estado] || ''}`)}</div>`;
  }
  function dinDet() {
    const x = d.din;
    const bo = ehBO();
    const m = NG.fmtMoeda;
    const estado = x.estado;
    const fim = ['estornada', 'contestada'].includes(estado);
    const iAt = fim ? 3 : DIN_PASSOS.findIndex(([k]) => k === estado);
    const steps = DIN_PASSOS.map(([, rot], i) => {
      const st = i < iAt || estado === 'paga' ? 'done' : i === iAt ? (estado === 'estornada' ? 'stop' : 'now') : 'todo';
      return `<span class="fc-es s-${st}"><i>${st === 'done' ? IC.ok : st === 'stop' ? IC.x : ''}</i>${esc(rot)}</span>`;
    }).join('');
    return `<div class="fc-pop" role="dialog" aria-label="Dinheiro desta venda"><div class="fc-pop-h"><b>Dinheiro desta venda</b><small>${esc(DIN_ROT[estado] || '')}</small>
        <button type="button" class="fc-x" data-f="fc-etapa" data-k="din" aria-label="Fechar">${IC.x}</button></div>
      <div class="fc-es-l fc-es-din">${steps}</div>
      ${linhaDet('Ativada em', esc(NG.fmtData(x.ativada_em)))}
      ${bo ? linhaDet('Previsto', `${esc(m(x.prevista))} de comissão${Number(x.bonus_previsto || 0) ? ` + ${esc(m(x.bonus_previsto))} de bônus` : ''}`) : ''}
      ${bo ? linhaDet('No extrato', Number(x.no_extrato || 0) ? `${esc(m(x.no_extrato))}${Number(x.diferenca || 0) ? ` <span class="${Number(x.diferenca) < 0 ? 'bad-txt' : 'ok-txt'}">(${Number(x.diferenca) > 0 ? '+' : ''}${esc(m(x.diferenca))} contra o previsto)</span>` : ''}` : 'ainda não lançado') : ''}
      ${bo && Number(x.estornado || 0) ? linhaDet('Estornado', `<span class="bad-txt">${esc(m(x.estornado))}</span>`) : ''}
      ${bo && Number(x.multas || 0) ? linhaDet('Multas', `<span class="bad-txt">${esc(m(x.multas))}</span>`) : ''}
      ${bo && Number(x.pago || 0) ? linhaDet('Pago', esc(m(x.pago))) : ''}
      ${linhaDet('Estorno de 100 %', `até ${esc(NG.fmtData(x.risco_ate))} (cancelar e reativar)`)}
      ${linhaDet('Estorno parcial', `até ${esc(NG.fmtData(x.downgrade_ate))} (plano menor)`)}
      ${linhaDet('Contestar', `até ${esc(NG.fmtData(x.contestar_ate))}`)}
      ${linhaDet('M-10', `apura em ${esc(NG.fmtData(x.m10_em))}${bo && Number(x.bonus_m10_potencial || 0) ? ` · até ${esc(m(x.bonus_m10_potencial))}` : ''}`)}
      ${linhaDet('Documentos', esc(d.v && d.v.docs_dispensados_em ? 'dispensados (venda remota)' : x.docs_entregues_em ? `entregues ${NG.fmtData(x.docs_entregues_em)}` : `até ${NG.fmtData(x.docs_ate)}`))}
      <span class="fc-src">fonte: tabela de comissão (previsto) · extrato da Nio (real)</span></div>`;
  }
  // Detalhe de um passo da OS ou do dinheiro: abre por cima dos dois cartões (nada empurra nada).
  function etapaOver(passos) {
    if (fc.etapa === 'din') return d.din ? `<div class="fc-cards-over fc-etapa-over">${dinDet()}</div>` : '';
    const x = fc.etapa ? trilhaPassos(passos).find((y) => y.k === fc.etapa) : null;
    return x ? `<div class="fc-cards-over fc-etapa-over">${etapaDetalhe(x)}</div>` : '';
  }
  const trilhasHtml = () => `<div class="fc-trilhas">${escadaHtml()}</div>`;
  // Selo da conversa dentro da ficha (vinha no cabeçalho da gaveta): status no Chatwoot, janela de 24 h e etiquetas.
  const seloConv = (cv) => (!cv || !cv.chatwoot_conversation_id || !ehBO() ? ''
    : `<span class="fc-selo"><span class="fc-pill mute">${cv.chatwoot_status === 'resolved' ? 'Resolvida' : 'Aberta'}</span><span class="fc-pill mute">Janela ${esc(janelaTxt(cv))}</span>${(cv.chatwoot_etiquetas || []).slice(0, 3).map((e) => `<span class="fc-pill mute">${esc(e)}</span>`).join('')}${NG.dicaTxt(NG.ajuda.ficha_selo_conv)}</span>`);
  const auditarItem = () => (ehBO() && d.conversaId ? `<span class="fc-mlin"><button type="button" class="fc-mitem" data-f="auditar">🔎 Auditar esta conversa</button>${NG.dicaTxt(NG.ajuda.ficha_auditar)}</span>` : '');
  const pendHistHtml = () => {
    const hist = d.pendHist || [];
    if (!hist.length) return '';
    const nomeMot = (c) => ((d.motivos || []).find((x) => x.codigo === c) || {}).nome || c;
    return `<div class="fc-pend-hist"><span class="f-rot">Histórico de pendências ${NG.dicaTxt(NG.ajuda.pend_hist)}</span>${hist.slice(0, 6).map((h) => `<span><b>${esc(nomeMot(h.motivo))}</b> · ${esc(NG.fmtData(h.aberta_em))} → ${esc(NG.fmtData(h.encerrada_em))} · ${esc(NG.RESULTADO_PENDENCIA[h.resultado] || h.resultado)}${h.revisoes ? ` · adiada ${esc(h.revisoes)}×` : ''}${h.autor ? ` · ${esc(h.autor)}` : ''}</span>`).join('')}</div>`;
  };

  // ---------- cabeçalho ----------
  // 12/11 (Ricardo): o "Concluir" virou "✓ Nada a responder" — dispensa o aviso "Cliente escreveu · responder" quando foi só
  // despedida (0143: volta sozinho se o cliente escrever de novo) e abre o próximo. Ao lado, "📵 Silenciar" (conversa sem venda).
  // 18/11 (0296, ponderações 6 e 7): nº do lead (L-n, para citar um caso) e nº da conversa no Chatwoot, discretos ao lado do nome
  function idsCab() {
    const n = d && d.leadNum;
    const cw = d && d.convInfo && d.convInfo.chatwoot_conversation_id;
    const p = [n ? `<button type="button" class="fc-id" data-copiar="L-${esc(String(n))}" title="Número do lead (clique copia)">L-${esc(String(n))}</button>` : '',
      cw ? `<span class="fc-id" title="Conversa nº ${esc(String(cw))} no Chatwoot">#${esc(String(cw))}</span>` : ''].filter(Boolean);
    return p.length ? `<span class="fc-ids">${p.join('')}</span>` : '';
  }
  // 18/11 (0296, ponderação 5): post-it — anotação livre do lead. Não é estado: não mexe em situação, vez, Chatwoot nem cadência.
  function notaCab() {
    if (!ehBO()) return '';
    const t = d && d.nota && d.nota.texto ? String(d.nota.texto).trim() : '';
    // 18/11 (Ricardo: "o ícone da nota pode ficar só ícone, em algum canto"): ao lado do ⋯; amarelo quando há nota, o texto no balão
    if (!t) return '<button type="button" class="btn fc-bi fc-nota-ic" data-f="fc-nota" aria-label="Escrever um post-it" title="Post-it: anotação livre sobre este cliente (não muda nada no fluxo)">📝</button>';
    // 24/11 (Ricardo: "ao abri-la, a ficha sinalize que existe uma nota, seja abrindo a nota na tela ou pulsando o ícone"): ficha
    // aberta com post-it → o ícone pulsa e a nota aparece num balão logo abaixo, até "Ok, vi" ou Editar (só nesta abertura).
    const aviso = notaVista !== `${idAtual}|${t}`;
    const bt = `<button type="button" class="btn fc-bi fc-nota-ic tem${aviso ? ' pulsa' : ''}" data-f="fc-nota" aria-label="Post-it do lead" title="📝 ${esc(t)}
(clique para editar)">📝</button>`;
    return `<span class="fc-notaw">${bt}${aviso ? `<div class="fc-nota-balao" role="note"><b>📝 Post-it deste cliente</b><p>${esc(t)}</p>
      <div class="fc-nota-bts"><button type="button" class="btn" data-f="fc-nota">Editar</button><button type="button" class="btn primary" data-f="fc-nota-ok">Ok, vi</button></div></div>` : ''}</span>`;
  }
  function cabCheia(nome, chips, meta, menu, extra = '') {
    const pos = cheiaOpts.posicao ? cheiaOpts.posicao() : null;
    const naFila = !!cheiaOpts.posicao;   // fora da Live não há fila: só Voltar
    // 13/11 (Ricardo): a Saída ficava escondida (dentro do Próximo passo e do menu ⋯). Agora tem lugar fixo no topo da ficha,
    // com contorno vermelho, sempre que o cliente ainda pode sair: venda antes de instalar ou conversa em andamento.
    const vS = d && !d.soConversa ? d.v : null;
    // 15/11 (revisão dos fluxos, F6): vendedor só dá Saída da própria venda (é o que o lead_sair aceita) e não vê "Nada a responder".
    const minhaV = vS && [vS.vendedor_id, vS.criado_por].includes((NG.usuario || {}).id);
    const podeSair = vS
      ? (ehBO() || minhaV) && !vS.instalado_em && !['saida', '3_instalado', '4_ativo_provisorio', '5_comissao_firme'].includes(vS.status)
      // 16/11 (Ricardo, conversa 128): lead em Saída automática (ex.: sem cobertura) também abre a Saída — para gravar o motivo e o
      // retorno ("rever em 90 dias"). Antes o botão sumia e o Reabrir recusava (continua sem cobertura): não havia como gravar o retorno.
      : !!(d && d.soConversa && ehBO() && !(d.lead && ['instalada', 'teste_duplicada'].includes(d.lead.destino)));
    // 13/11 (0189, Ricardo: "não tenho opção de remover o Recusou"): quem está em Saída ganha o Reabrir no mesmo lugar fixo.
    const emSaida = vS ? vS.status === 'saida' : !!(d && d.soConversa && d.lead && d.lead.destino === 'saida');
    const btSaida = podeSair ? `<button type="button" class="fc-mitem fc-mi-bad" data-f="saida-form" title="${emSaida ? 'Já está em Saída: grave ou ajuste o motivo e a data de retorno' : 'Tirar este cliente da jornada: abre o formulário da Saída, com o motivo'}">${emSaida ? 'Saída… (motivo e retorno)' : 'Saída…'}</button>` : '';
    const btReabrir = emSaida && ehBO() && !silenciadaConv() ? `<button type="button" class="fc-mitem fc-mi-ok" data-f="reabrir" title="Tira este cliente da Saída (Recusou e Não contatar também): volta para o degrau onde parou e a Mari volta a responder">Reabrir</button>` : '';
    const btNada = ehBO() && (naFila || d.conversaId) ? `<button type="button" class="fc-mitem" data-f="fc-concluir" title="Não há o que responder (ex.: o cliente só se despediu)? Tira o aviso &quot;Cliente escreveu · responder&quot; do Live e abre o próximo. Se ele escrever de novo, volta.">✓ Nada a responder</button>` : '';
    // 24/11 (0379, agenda de retornos): o cliente pediu "me liga sexta às 15h" → dia e hora; a Mari chama (conversa com ela) ou o 🔔 aparece na Live
    const btRet = AGENDA_RETORNOS && ehBO() && d && d.conversaId && !emSaida ? '<button type="button" class="fc-mitem" data-f="fc-retorno" title="O cliente pediu para falar num dia e hora? Marque aqui. Conversa com a Mari: ela chama na hora. Com o time: o 🔔 aparece na Live 15 min antes; passou 1 h sem contato, vira atrasado.">📅 Retornar em…</button>' : '';
    const extraM = extra ? extra.replace(/class="btn"/g, 'class="fc-mitem"') : '';
    // 26/11 (0427, caso L-156 → L-397): o time registra ou corrige quem indicou este lead — é o vínculo que faz o Pix aparecer em Pagamentos
    const btInd = ehBO() && d && d.conversaId ? `<button type="button" class="fc-mitem" data-f="fc-indicado-por" title="Este cliente veio por indicação? Registre quem indicou (nº do lead ou WhatsApp). Antes de gravar, a tela mostra o que vai acontecer. Se ele instalar, entra o Pix de quem indicou em Pagamentos › Indicações.">🤝 ${fc.ind && fc.ind.por && fc.ind.por.indicador_nome ? 'Trocar quem indicou…' : 'Indicado por…'}</button>` : '';
    // 16/11 (0236): lead sem venda, em andamento → "Virar venda" (pedido aberto pelo time no portal)
    const btVirar = d && d.soConversa && ehBO() && !(d.lead && d.lead.destino && d.lead.destino !== 'em_andamento')
      ? '<button type="button" class="fc-mitem fc-mi-ok" data-f="virar-venda" title="Lead conduzido pelo time: abre a venda para gravar o nº do pedido / OS e a agenda">Virar venda</button>'
        + '<button type="button" class="fc-mitem" data-f="trocar-titular" title="Crédito negado e o pedido vai sair no CPF de um parente: vira venda já no nome do novo titular (0451)">Trocar o titular (vira venda)</button>'
        + '<button type="button" class="fc-mitem" data-f="gravar-cnpj" title="Pedido de empresa: CNPJ, CPF do sócio e tipo">Gravar CNPJ (empresa)</button>' : '';
    const menuT = menu.replace('<!--MENU-AG-->', `<div class="fc-mlab">Agir</div><!--AG-ITENS-->${btNada}${btRet}${btInd}${btReabrir}${btVirar}${extraM}${btSaida}`);
    return `<header class="fc-top">
      <button type="button" class="btn" data-f="fc-voltar" title="${naFila ? 'Volta para a fila (Esc)' : 'Fecha a ficha (Esc)'}">${IC.voltar}${naFila ? 'Fila' : 'Voltar'}</button>
      <div class="fc-tit fc-tit-linha"><div class="fc-l1">${botaoEstrela()}<h1>${esc(nome)}</h1>${idsCab()}</div>${chips || seloCluster() ? `<div class="fc-l2">${seloCluster()}${chips}</div>` : ''}<div class="fc-meta">${meta}${fc.ind && fc.ind.por && fc.ind.por.indicador_nome ? ` · <span class="fc-ind-por" title="Chegou por indicação (R$ 100 no Pix a quem indicou, se instalar)">🤝 indicado por ${esc(String(fc.ind.por.indicador_nome).split(/\s+/).slice(0, 2).join(' '))}</span>` : ''}</div><!--AGORA--></div>
      <div class="fc-nav">
        ${pos && pos.n ? `<span class="fc-pos">${pos.i ? `${pos.i} de ${pos.n} na sua vez` : `${pos.n} na sua vez`}</span>` : ''}
        <button type="button" class="btn fc-bi" data-f="fc-nav" data-dir="-1"${naFila ? '' : ' hidden'} aria-label="Cliente anterior da fila"${pos && pos.prev ? '' : ' disabled'}>${IC.cima}</button>
        <button type="button" class="btn fc-bi" data-f="fc-nav" data-dir="1"${naFila ? '' : ' hidden'} aria-label="Próximo cliente da fila"${pos && pos.next ? '' : ' disabled'}>${IC.baixo}</button>
        ${notaCab()}<div class="fc-menuw"><button type="button" class="btn fc-bi" data-f="fc-menu" aria-expanded="${fc.menu}" aria-label="Ações: Nada a responder, pendência, Saída…" title="Ações: Nada a responder, pendência, Reagendar, Saída…">${IC.mais}</button>
          ${fc.menu ? `<div class="fc-menu" role="menu">${menuT}</div>` : ''}</div>
      </div></header>`;
  }
  const chipCopia = (rot, val, cls = '') => (val ? `<span class="fc-chip ${cls}"><span>${esc(rot)} ${esc(val)}</span>${btCopiar(NG.soDigitos(val) || val, rot)}</span>` : '');

  // 17/12 (Ricardo: "eles pedem o código SA"): o número do agendamento na Nio, da leitura mais nova da OS da venda (osTrilha).
  // Copia inteiro, com o "SA-". Pedido antigo, refeito, tem outro SA: não vale.
  function chipSA(v) {
    const l = (d.osTrilha || []).find((x) => x.numero_ba && NG.soDigitos(x.pedido) === NG.soDigitos(v.nio_os));
    return v.nio_os && l ? `<span class="fc-chip os" title="Código do agendamento na Nio. Muda quando a instalação é reagendada."><span>${esc(l.numero_ba)}</span>${btCopiar(l.numero_ba, 'o código SA')}</span>` : esperaSA(v);
  }
  // 0559: a OS acabou de ser gravada e o robô a busca na Nio em ~1–2 min. A ficha aberta olha o banco de 15 em 15 s (até 6 min) e
  // troca só o chip — sem redesenhar, para não apagar o que a pessoa está digitando.
  let saEspera = null;
  function esperaSA(v) {
    if (!ehBO() || !v.nio_os || !v.nio_os_em || v.instalado_em || v.status === 'saida' || Date.now() - new Date(v.nio_os_em) > 10 * 60000) return '';
    if (!saEspera || saEspera.id !== v.id) {
      if (saEspera) clearInterval(saEspera.t);
      const eu = saEspera = { id: v.id, n: 0 };
      eu.t = setInterval(async () => {
        eu.n += 1;
        if (eu.n > 24 || !d || !d.v || d.v.id !== eu.id) { clearInterval(eu.t); if (saEspera === eu && eu.n <= 24) saEspera = null; const x = eu.n > 24 && document.querySelector('[data-sa-espera]'); if (x) x.remove(); return; }
        const r = await NG.sb.from('os_leituras').select('lido_em, status_agendamento, agendamento_data, janela, pedido, numero_ba').eq('venda_id', eu.id).not('numero_ba', 'is', null).order('lido_em', { ascending: false }).limit(1);
        if (r.error || !r.data || !r.data.length || !d || !d.v || d.v.id !== eu.id) return;
        if (NG.soDigitos(r.data[0].pedido) !== NG.soDigitos(d.v.nio_os)) return;
        clearInterval(eu.t); saEspera = null;
        d.osTrilha = [r.data[0], ...(d.osTrilha || [])];
        const x = document.querySelector('[data-sa-espera]');
        if (x) x.outerHTML = chipSA(d.v);
      }, 15000);
    }
    return saEspera.n > 24 ? '' : '<span class="fc-chip os" data-sa-espera title="O robô está buscando o código do agendamento na Nio."><span>SA: buscando na Nio…</span></span>';
  }

  // ---------- Agora + pendência ----------
  function agoraHtml(tom, k, t, s, botao, pendHtml, info) {
    return `<div class="fc-agora ag-${tom}">
      <div class="fc-ag-main"><div class="fc-ag-txt"><div class="fc-ag-k">${esc(k)}</div>${info ? `<div class="fc-ag-i">${info}</div>` : ''}<div class="fc-ag-t" title="${esc(t)}">${esc(t || '—')}</div><div class="fc-ag-s" title="${esc(s || '')}">${esc(s || '')}</div></div>${botao}</div>
      ${pendHtml}</div>`;
  }
  function pendLinha(v) {
    const pe = d.pend;
    if (!pe) {
      const pode = ehBO() && v && ['0_qualificado', '1_vendido', '2_aguardando_instalacao', '3_instalado'].includes(v.status);
      const nH = (d.pendHist || []).length;
      return `<div class="fc-ag-pend none"><span>Sem pendência</span><span class="fc-sp"></span>${nH ? `<button type="button" class="fc-link" data-f="fc-pend" aria-expanded="${fc.pend}">Histórico (${nH})</button>` : ''}${pode ? '<button type="button" class="fc-link" data-f="pend-abrir">⏸ Abrir pendência</button>' : ''}</div>`;
    }
    return `<div class="fc-ag-pend"><button type="button" class="fc-pendbt" data-f="fc-pend" aria-expanded="${fc.pend}"><span class="fc-pill pend">${IC.pausa}pendência</span>
      <span class="fc-pt">${esc([pe.nome, pe.descricao, `revisar ${pe.diaTxt}`].filter(Boolean).join(' · '))}</span><span class="fc-pmore">Detalhes</span></button></div>`;
  }
  function pendOver() {
    const pe = d.pend;
    if (!fc.pend) return '';
    if (!pe) {
      if (!(d.pendHist || []).length) return '';
      return `<div class="fc-pend-over alto" role="dialog" aria-label="Histórico de pendências"><div class="fc-po-h"><b>Pendência</b><span class="fc-pill mute">nenhuma aberta</span><span class="fc-sp"></span>
        <button type="button" class="fc-x" data-f="fc-pend" aria-label="Fechar">${IC.x}</button></div>${pendHistHtml()}</div>`;
    }
    const pode = ehBO();
    const dias = pe.desde ? Math.max(0, Math.round((new Date(`${NG.diaSP()}T12:00:00-03:00`) - new Date(`${NG.diaSP(pe.desde)}T12:00:00-03:00`)) / 86400000)) : null;
    const nomeMot = (c) => ((d.motivos || []).find((m) => m.codigo === c) || {}).nome || c;
    const h = (d.pendHist || [])[0];
    const antes = h ? ` · antes: ${nomeMot(h.motivo)}, ${NG.fmtData(h.aberta_em)} → ${NG.fmtData(h.encerrada_em)}, ${(NG.RESULTADO_PENDENCIA[h.resultado] || h.resultado).toLowerCase()}${h.autor ? ` (${h.autor})` : ''}` : '';
    return `<div class="fc-pend-over${(d.pendHist || []).length ? ' alto' : ''}" role="dialog" aria-label="Pendência">
      <div class="fc-po-h"><b>Pendência</b><span class="fc-pill pend">${pe.vencida ? 'revisar hoje' : 'em espera'}</span><span class="fc-pill mute">Mari pausada</span>${pe.revisoes >= 2 ? `<span class="fc-pill warn">adiada ${pe.revisoes}×</span>` : ''}<span class="fc-sp"></span>
        ${pode ? `<button type="button" class="btn btn-sm${pe.vencida ? ' btn-acc' : ''}" data-f="pend-encerrar">Encerrar</button><button type="button" class="btn btn-sm" data-f="pend-adiar">Adiar</button>${pe.saida_sugerida ? `<button type="button" class="btn btn-sm" data-f="pend-saida" title="Confirmado? Encerrar como ${esc(pe.saida_sugerida)}">Saída: ${esc(pe.saida_sugerida)}</button>` : ''}` : ''}
        <button type="button" class="fc-x" data-f="fc-pend" aria-label="Fechar">${IC.x}</button></div>
      <div class="fc-pend-grid">
        <div><span>Motivo</span><b title="${esc(pe.nome)}">${esc(pe.nome)}</b></div>
        <div><span>Descrição</span><b title="${esc(pe.descricao || '')}">${esc(pe.descricao || '—')}</b></div>
        <div><span>Quem destrava</span><b>${esc(pe.quemTxt || '—')}</b></div>
        <div><span>Desde</span><b>${esc(`${NG.fmtDataHora(pe.desde)}${dias != null ? ` · ${dias} d parada` : ''}`)}</b></div>
        <div><span>Revisar</span><b class="${pe.vencida ? 'bad-txt' : ''}">${esc(pe.diaTxt)}</b></div></div>
      <div class="fc-po-f"><span title="${esc(`Avise o cliente uma vez, à mão (texto pronto no guia)${antes}`)}">Avise o cliente uma vez, à mão (texto pronto no guia)${esc(antes)}</span><a href="guia.html#pendencias" target="_blank" rel="noopener">Como funciona ↗</a></div>
      ${pendHistHtml()}
    </div>`;
  }

  // ---------- cards Cliente e Venda ----------
  const di = (k, v, cp, cls = '') => `<div class="fc-di"><span class="fc-dk">${esc(k)}</span><span class="fc-dv ${v ? cls : 'ph'}" title="${esc(v || '')}">${esc(v || '—')}</span>${cp && v ? btCopiar(v, k) : '<span></span>'}</div>`;
  function conferencias(v) {
    return [
      ['sem_produto', 'Não era cliente Nio', v.trava_sem_produto_ativo, 'viab'],
      ['cancel30', 'Sem cancelamento nos últimos 30 dias', v.trava_sem_cancelamento_30d, 'viab'],
      ['area', 'Dentro da área de atuação', v.trava_area, 'cli'],
      ['cobertura', 'Cobertura Nio no endereço', v.trava_cobertura, 'viab'],
      ['cpf', 'CPF/CNPJ válido', v.trava_cpf_valido, 'cli'],
      ['contato', 'Endereço e telefone confirmados', v.trava_contato_confirmado, 'cli'],
    ];
  }
  function textoWa(v) {
    const L = (rot, val) => (val ? `${rot}: ${val}` : null);
    const end = [v.logradouro, v.numero, v.complemento].filter(Boolean).join(', ');
    const cli = [L('Nome', v.cliente_nome), L('CPF/CNPJ', v.cliente_cpf_cnpj ? fmtDoc(v.cliente_cpf_cnpj) : ''), L('CPF do sócio', v.cliente_cpf_socio ? fmtDoc(v.cliente_cpf_socio) : ''), L('WhatsApp', v.cliente_whatsapp ? fmtTel(v.cliente_whatsapp) : ''),
      L('E-mail', v.cliente_email), L('Endereço', end), L('Bairro', v.bairro), L('Cidade', [v.cidade, v.uf].filter(Boolean).join('/')), L('CEP', v.cep ? NG.fmtCep(v.cep) : ''), L('Referência', v.ponto_referencia)].filter(Boolean);
    const valorAd = d.adics.reduce((s, a) => s + Number((a.config_adicionais || {}).preco || 0) * a.qtd, 0);
    const ven = [L('Plano', d.nomeCurto || v.plano_nome), L('Mensalidade', v.valor_mensal != null ? NG.fmtMoeda(Number(v.valor_mensal) + valorAd) : ''), L('Pagamento', FORMAS[v.forma_pagamento]),
      L('Pedido PAP', v.nio_os || v.nio_pedido), L('Biometria', v.biometria_status ? (NG.BIOMETRIA[v.biometria_status] || '').split(' (')[0] : ''),
      L('Instalação', v.instalado_em ? `instalada ${NG.fmtData(v.instalado_em)}` : v.instalacao_agendada_para ? `${diaSemanaData(v.instalacao_agendada_para)} · ${NG.janela(v.instalacao_agendada_para)}` : '')].filter(Boolean);
    return `*Cliente*\n${cli.join('\n')}${ven.length ? `\n\n*Venda*\n${ven.join('\n')}` : ''}`;
  }
  function cardsVenda(v) {
    const m = NG.fmtMoeda;
    const valorAd = d.adics.reduce((s, a) => s + Number((a.config_adicionais || {}).preco || 0) * a.qtd, 0);
    const end = [v.logradouro, v.numero, v.complemento].filter(Boolean).join(', ');
    const cf = conferencias(v);
    const nOk = cf.filter((x) => x[2] === true).length;
    const confBt = `<button type="button" class="fc-confb ${nOk === 6 ? 'ok' : 'warn'}${fc.conf ? ' on' : ''}" data-f="fc-conf" title="Conferências do contrato">${nOk}/6 conferências</button>`;
    const selos = [v.trava_contato_confirmado === true ? ['ok', 'contato confirmado ✓'] : ['warn', 'contato a confirmar'], v.trava_area === true ? ['ok', 'área ✓'] : v.trava_area === false ? ['bad', 'fora da área'] : null,
      v.segmento ? ['mute', SEGMENTOS[v.segmento] || v.segmento] : null].filter(Boolean);
    const cli = `<div class="fc-card"><div class="fc-card-h"><h3>Cliente</h3><span class="fc-sp"></span>
        <button type="button" class="fc-wa" data-f="fc-wa" title="Copia Cliente e Venda prontos para colar no WhatsApp (sem comissão)">${IC.copiar}WhatsApp</button>
        <button type="button" class="fc-icb" data-f="fc-ver" data-q="cli" aria-label="Ver todos os dados do cliente" title="Ver tudo">${IC.expandir}</button></div>
      <div class="fc-dl">${di('Nome', v.cliente_nome, true)}${di('CPF/CNPJ', v.cliente_cpf_cnpj ? fmtDoc(v.cliente_cpf_cnpj) : '', true, 'mono')}${di('WhatsApp', v.cliente_whatsapp ? fmtTel(v.cliente_whatsapp) : '', true, 'mono')}
        ${di('E-mail', v.cliente_email, true)}${di('Endereço', end, true)}${di('Bairro · cidade', [v.bairro, v.cidade].filter(Boolean).join(' · '), true)}${di('CEP', v.cep ? NG.fmtCep(v.cep) : '', true, 'mono')}${di('Referência', v.ponto_referencia, true)}
        <div class="fc-cstat">${selos.map(([c, t]) => `<span class="fc-pill ${c}">${esc(t)}</span>`).join('')}</div></div></div>`;
    const travas = [v.trava_sem_produto_ativo === false && 'já é cliente Nio', v.trava_sem_cancelamento_30d === false && 'cancelou < 30 d', v.trava_area === false && 'fora da área', v.trava_cobertura === false && 'sem cobertura'].filter(Boolean);
    const comissao = !ehBO() || v.status === 'saida' ? '' : v.comissao_paga != null ? `paga ${m(v.comissao_paga)}${v.ciclo_pago ? ` · ciclo ${v.ciclo_pago}` : ''}`
      : v.comissao_prevista != null ? `${m(v.comissao_prevista)} prevista${cicloPrevisto(v.instalado_em || v.instalacao_agendada_para) ? ` · ciclo ${cicloPrevisto(v.instalado_em || v.instalacao_agendada_para)}` : ''}` : '';
    const estorno = Number(v.estorno_previsto || 0) ? `${m(v.estorno_previsto)} previsto` : travas.length ? `risco: ${travas.join(', ')}` : 'sem risco';
    const inst = v.instalado_em ? `instalada ${NG.fmtData(v.instalado_em)}` : v.instalacao_agendada_para ? `${dataCurta(v.instalacao_agendada_para)} · ${periodoTxt(v)}` : '';
    const resumo = `<div class="fc-dl fc-venda-v">${osLista(passosVenda(v))}${dinLinha()}
        ${ehBO() && (travas.length || Number(v.estorno_previsto || 0)) ? `<div class="fc-di"><span class="fc-dk">Estorno</span><span class="fc-dv"><span class="fc-pill bad">${esc(estorno)}</span></span><span></span></div>` : ''}</div>`;
    const confHtml = `<div class="fc-full"><div class="fc-conf-intro">Conferências do contrato — é o que evita estorno e multa.</div>${cf.map(([k, rot, val, onde]) => `<div class="fc-cf">
        <span class="fc-cf-ic ${val === true ? 'ok' : val === false ? 'bad' : ''}">${val === true ? IC.ok : val === false ? IC.x : ''}</span>
        <span>${esc(rot)}<small>${val === true ? 'conferido' : val === false ? 'não passou — ver antes de seguir' : 'não verificado'}</small></span>
        ${val === true ? '<span></span>' : `<button type="button" class="btn btn-sm" data-f="fc-conferir" data-onde="${onde}" data-c="${k}">Conferir</button>`}</div>`).join('')}</div>`;
    const ven = `<div class="fc-card"><div class="fc-card-h"><h3>Venda</h3>${fc.conf ? '<button type="button" class="fc-link" data-f="fc-conf">← Resumo</button>' : ''}<span class="fc-sp"></span>${confBt}
        <button type="button" class="fc-icb" data-f="fc-ver" data-q="venda" aria-label="Ver todos os dados da venda" title="Ver tudo">${IC.expandir}</button></div>
      ${fc.conf ? confHtml : resumo}</div>`;
    return cli + ven;
  }
  // "Ver tudo": as seções do antigo acordeão, em duas colunas, por cima dos dois cards. Editar abre no mesmo espaço.
  function verTudo(v) {
    if (!fc.ver) return '';
    const ids = fc.ver === 'cli' ? ['cliente', 'endereco'] : ['plano', 'pedido', 'instalacao', 'comissao'];
    const bl = blocos(v).filter((b) => ids.includes(b.id));
    const sec = bl.map((b) => {
      const editando = edicao === b.id && b.editar;
      let corpo = editando ? b.editar() : b.corpo();
      if (!editando && b.id === 'pedido') corpo = corpo.split('<div class="f-sub">Conferências do contrato</div>')[0];
      if (!editando && b.id === 'comissao') corpo += linhaFaturas(v);
      return `<section class="fc-sec f-bloco${editando ? ' editando' : ''}" data-bloco="${b.id}"><div class="fc-sec-h"><h4>${esc(b.titulo)}</h4>
        ${!editando && b.editar ? `<button type="button" class="fc-link" data-f="editar">${esc(b.rotuloEditar || 'Editar')}</button>` : ''}</div>${corpo}</section>`;
    }).join('');
    const cf = conferencias(v);
    const nOk = cf.filter((x) => x[2] === true).length;
    return `<div class="fc-cards-over" role="dialog" aria-label="Dados completos">
      <div class="fc-card-h"><h3>${fc.ver === 'cli' ? 'Cliente · dados completos' : 'Venda · dados completos'}</h3><span class="fc-sp"></span>
        ${fc.ver === 'cli' ? `<button type="button" class="fc-wa" data-f="fc-wa">${IC.copiar}WhatsApp</button>` : `<button type="button" class="fc-confb ${nOk === 6 ? 'ok' : 'warn'}" data-f="fc-conf">${nOk}/6 conferências</button>`}
        <button type="button" class="fc-x" data-f="fc-ver-x" aria-label="Voltar ao resumo">${IC.x}</button></div>
      <div class="fc-full2">${sec}</div></div>`;
  }
  // Painel de ações do próximo passo (por cima dos cards): o corpo de sempre — botões, formulário, "faz sozinho", atalhos.
  function passoOver(v, p) {
    const formCartao = formAtivo && FORMS_NO_CARTAO.includes(formAtivo);
    // 0194 (Ricardo, 14/11: "precisa ficar caçando o que fazer em cada etapa"): o passo da vez já abre com o formulário/botões
    // à vista, por cima dos cartões. Fechou no X → fica fechado nesta ficha; abrir um degrau, o histórico ou a pendência esconde.
    // 14/11 (ficha nova, regra "nada escondido"): o painel não abre mais sozinho por cima dos Dados — abre pelo botão da faixa AGORA.
    const sozinhoAberto = false && ehBO() && p.temAcao && !p.alertaConv && !fc.passoX && !fc.etapa && !fc.ver && !fc.pend && !fc.hist && v.status !== 'saida';
    const aberto = fc.passo || p.forcar || (!!formAtivo && formAtivo !== 'contato') || sozinhoAberto;
    if (!aberto) return '';
    const pend = formAtivo && formAtivo.startsWith('pend_');
    const extra = pend ? cartaoPendencia(v) : formCartao ? `<div class="f-form-solto">${FORMS[formAtivo](v)}</div>` : '';
    return `<div class="fc-cards-over fc-passo" role="dialog" aria-label="Próximo passo">
      <div class="fc-card-h"><h3>${esc(formAtivo === 'saida' ? TIT_SAIDA : p.alertaConv ? 'Conversa · agora' : NIVEL_ROT[p.nivel] || 'Próximo passo')}</h3><span class="fc-sp"></span><button type="button" class="fc-x" data-f="fc-passo-x" aria-label="Fechar">${IC.x}</button></div>
      <div class="fc-passo-corpo">
        ${v.status === 'saida' ? '' : NG.selosFicha(d.avisos, { ignorar: v.id })}${botaoLigarConversa(v)}
        ${extra || `${p.alertaConv ? `<div class="fc-passo-b"><b>${esc(p.jReal.o_que_fazer)}</b>${p.corpoConv}</div>` : ''}
        <div class="fc-passo-b">${formAtivo === 'saida' ? '' : `<b>${esc(p.texto || '—')}</b>`}${p.corpo}</div>${p.feito}
        ${cartaoConferencia(v)}${mostraCartoesPortal(v) ? cartaoPortal(v) : ''}`}
      </div></div>`;
  }

  // ---------- histórico ----------
  const KIND = { venda: 'Venda', conversa: 'Conversa', operador: 'Operadores', mari: 'Mari' };
  const KIND_EV = (t) => (t === 'contato' ? 'conversa' : ['dfv_consulta', 'portal_status', 'biometria_ged360', 'pedido_aberto_portal', 'portal_pedido_casado', 'biometria_validada', 'instalada_portal', 'osab', 'osab_venda_invalida', 'portal_dados_copiados'].includes(t) ? 'operador' : 'venda');
  function histItens() {
    const v = d.soConversa ? {} : d.v;
    const its = [];
    (d.eventos || []).forEach((e) => its.push({ em: e.criado_em, k: KIND_EV(e.tipo), html: eventoHtml(e, v) }));
    ((d.cad && d.cad.lista) || []).filter((t) => t.tags && t.tags.cadencia).forEach((t) => {
      const cod = t.tags.cadencia;
      its.push({ em: t.created_at, k: 'mari', html: `<div class="tl-item"><span class="tl-dot"></span><div class="tl-txt"><strong>Mari · lembrete ${esc(CAD_ROT[cod] && CAD_ROT[cod] !== cod ? `${CAD_ROT[cod]} (${cod})` : cod)}${t.tags.simulado ? ' (simulado)' : ''}</strong><span>${esc(NG.fmtDataHora(t.created_at))}${t.texto ? ` · ${esc(String(t.texto).slice(0, 160))}` : ''}</span></div></div>` });
    });
    const cvh = d.soConversa ? d.conv : d.convInfo;
    if (cvh && cvh.handoff_briefing && ehBO()) its.push({ em: cvh.handoff_em || new Date(0).toISOString(), k: 'mari', html: `<div class="tl-item"><span class="tl-dot"></span><div class="tl-txt"><strong>Mari · briefing do handoff${cvh.handoff_motivo ? ` (${esc(String(cvh.handoff_motivo).replace(/_/g, ' '))})` : ''} ${NG.dicaTxt(NG.ajuda.hist_briefing)}</strong><span>${cvh.handoff_em ? esc(NG.fmtDataHora(cvh.handoff_em)) : ''}</span><span class="fc-brief">${esc(cvh.handoff_briefing)}</span></div></div>` });
    (fc.erros || []).forEach((e) => its.push({ em: e.created_at, k: 'mari', html: `<div class="tl-item"><span class="tl-dot"></span><div class="tl-txt"><strong class="bad-txt">Erro da Mari${e.no_n8n ? ` · ${esc(e.no_n8n)}` : ''} ${NG.dicaTxt(NG.ajuda.hist_erros)}</strong><span>${esc(NG.fmtDataHora(e.created_at))} · ${esc(String(e.mensagem || '').slice(0, 240))}</span></div></div>` }));
    fc.leituras.forEach((l) => its.push({ em: l.em, k: 'operador', novo: true, html: `<div class="tl-item"><span class="tl-dot"></span><div class="tl-txt"><strong>Leitura · ${l.tipo === 'viab' ? 'viabilidade' : 'crédito'}: ${esc(l.rot)}</strong><span>${esc(NG.fmtDataHora(l.em))} · ${esc(l.det)} · operador · não gravado na venda</span></div></div>` }));
    return its.sort((a, b) => new Date(b.em) - new Date(a.em));
  }
  function histOver() {
    const its = histItens().filter((x) => fc.histF === 'tudo' || x.k === fc.histF);
    return `<div class="fc-hist${fc.hist ? ' open' : ''}" aria-hidden="${!fc.hist}">
      <div class="fc-colh"><h2>Histórico</h2><div class="fc-jchips">${[['tudo', 'Tudo'], ...Object.entries(KIND)].map(([k, t]) => `<button type="button" class="fc-jchip${fc.histF === k ? ' on' : ''}" data-f="fc-hf" data-h="${k}" aria-pressed="${fc.histF === k}">${esc(t)}</button>`).join('')}</div>
        <span class="fc-sp"></span><button type="button" class="fc-x" data-f="fc-hist" aria-label="Fechar o histórico">${IC.x}</button></div>
      <div class="fc-jlist">${fc.hist ? (its.map((x) => `<div class="fc-ji k-${x.k}${x.novo ? ' novo' : ''}"><span class="fc-jl">${esc(KIND[x.k])}</span>${x.html}</div>`).join('') || '<div class="apagado">Nada neste filtro.</div>') : ''}
        ${fc.hist && !d.soConversa ? proximosMarcos(d.v) : ''}</div></div>`;
  }

  // ---------- Lembretes da Mari (13/11, etapa 4a) ----------
  // Ricardo (13/11): "mostrar de forma visível os lembretes já enviados, o próximo (qual e quando) e por que está parada". SÓ
  // LEITURA: espelha a mari_cadencia_avaliar (0141 · 0114) com o que a ficha já carregou — a linha da v_mari_cadencia (o próximo e
  // o bloqueio) e os turnos da Mari com tags.cadencia (o que saiu). Nenhuma chamada nova; não grava nada nem muda a régua.
  // 0412: tempos da chave cadencia_janela_minutos (15 min · 2 h · 6 h · F4 desligado · ~20 h); a Mariana se apresenta no F2.
  const CAD_ROT = { P1: '1º contato', L15: '15 min', F1: '15 min', F2: '2 h', F3: '6 h', F4: '—', F5: '20 h', D3: 'D3', LIG: 'Ligar', D7: 'D7', D15: 'D15', FIM: 'Saída',
    BIO1: 'Biometria D+1', BIO3: 'Ligar D+3', INSTALACAO: 'Aviso da instalação', VESPERA: 'Véspera', RETORNO: 'Retorno combinado', POS: 'Pós-instalação', IND: 'Pedido de indicação', IND2: 'Insistir na indicação' };
  const CAD_O_QUE = { P1: 'template de 1º contato', F1: 'cutucada 15 min depois da última fala da Mari', F2: 'cutucada 2 h depois da última fala da Mari (a Mariana se apresenta)',
    F3: 'cutucada 6 h depois da última fala da Mari', F4: 'desligada desde 26/11 (0412)', F5: 'última chamada ~20 h depois da mensagem do cliente',
    D3: 'template de retomada no 3º dia', LIG: 'o vendedor liga entre o D3 e o D6 (a Mari não liga)', D7: 'template de retomada no 7º dia', D15: 'último template, no 15º dia',
    FIM: '48 h depois do D15 sem resposta, a conversa sem venda vai para Saída · Sem resposta', BIO1: 'lembrete da biometria no D+1 do pedido',
    BIO3: 'no D+3 sem biometria o time liga (nunca automático)', INSTALACAO: 'aviso assim que a instalação é agendada', VESPERA: 'lembrete na véspera da instalação',
    RETORNO: 'retorno no dia e hora que o cliente pediu', POS: 'agradece, indica o App Nio para suporte e pergunta se deu tudo certo (template nio_pos_instalacao)',
    IND: 'a quem respondeu "tudo certo": pede o nome e o WhatsApp de alguém — R$ 100 no Pix se o indicado instalar', IND2: 'sem indicação, a Mari insiste 1 vez (vizinho, parente, colega)' };
  const CAD_ACAO = { texto: 'mensagem livre (janela aberta)', template: 'template', ligar: 'ligação do time', encerrar: 'vai para Saída · Sem resposta' };
  const HMS = 3600000;
  // Horário do contrato para toque automático (0304, Ricardo 18/11: "9–21 seg–dom"): 9–21 todo dia. Brasília = UTC−3 fixo.
  // Aqui é só a estimativa do "quando"; o banco (mari_horario_toques) decide na hora.
  function cadHorario(ms) {
    let t = ms;
    for (let i = 0; i < 10; i++) {
      const l = new Date(t - 3 * HMS);
      const min = l.getUTCHours() * 60 + l.getUTCMinutes();
      const dia0 = Date.UTC(l.getUTCFullYear(), l.getUTCMonth(), l.getUTCDate()) + 3 * HMS;
      const [ab, fe] = [540, 1260];
      if (ab != null && min < ab) return dia0 + ab * 60000;
      if (ab != null && min < fe) return t;
      t = dia0 + 24 * HMS;
    }
    return ms;
  }
  const cadDia = (ms) => {
    const hoje = NG.diaSP();
    const dia = NG.diaSP(new Date(ms).toISOString());
    const amanha = NG.diaSP(new Date(Date.now() + 24 * HMS).toISOString());
    return dia === hoje ? 'hoje' : dia === amanha ? 'amanhã' : `${NG.fmtDiaSemana(new Date(ms).toISOString())} ${NG.fmtData(new Date(ms).toISOString())}`;
  };
  const cadQuando = (ms, soDia) => (ms == null ? '' : soDia ? cadDia(ms) : `${cadDia(ms)} ${NG.fmtHora(new Date(ms).toISOString())}`);
  const cadCurto = (ms) => {   // embaixo do passo: "13:20" hoje · "qua 13:20" na semana · "10/11 13:20" antes
    const iso = new Date(ms).toISOString();
    if (NG.diaSP(iso) === NG.diaSP()) return NG.fmtHora(iso);
    return Math.abs(Date.now() - ms) < 6 * 24 * HMS ? `${NG.fmtDiaSemana(iso)} ${NG.fmtHora(iso)}` : NG.fmtDataHora(iso);
  };

  function cadPlano() {
    if (!d || !ehBO()) return null;
    const conv = !!d.soConversa;
    const v = conv ? null : d.v;
    const c = conv ? d.conv : d.convInfo;
    if (!c || !c.id) return null;   // sem conversa no WhatsApp (rua, parceiro): a Mari não manda lembrete
    const A = NG.ajuda;
    const k = (d.cad && d.cad.k) || null;
    const lista = ((d.cad && d.cad.lista) || []).filter((t) => t.tags && t.tags.cadencia);
    const agora = Date.now();
    const ms = (x) => (x ? new Date(x).getTime() : null);
    const lead = d.lead || {};
    const dn = donoConversa(c);
    const proxCod = k && k.proximo_passo ? (k.proximo_passo === 'ENCERRAR' ? 'FIM' : k.proximo_passo === 'L15' ? 'F1' : k.proximo_passo) : null;
    const vInst = !!v && v.status === '2_aguardando_instalacao' && ms(v.instalacao_agendada_para) > agora;
    const fluxoVenda = !!(v || c.venda_id) && (c.status === 'handoff_realizado' || vInst);
    const L = ms(c.ultima_msg_lead_at);
    const P = { grupos: [], passos: [], anteriores: 0, titulo: '', sub: '', tom: 'ok', pill: 'andando', pillCls: 'ok', linha: '', acao: '', resumo: '' };
    let corte = 0;
    const mk = (cod, extra = {}) => ({ cod, rot: CAD_ROT[cod] || cod, st: 'fut', sub: '', em: null, texto: null, ...extra });

    if (fluxoVenda) {
      // Venda (0114 · 0032): biometria (BIO1 · BIO3) e instalação (aviso · véspera). Saem mesmo com a conversa com o time.
      P.titulo = 'venda';
      const bio = v && v.biometria_link_enviado_em && v.biometria_status !== 'validada' && v.status === '0_qualificado';
      const inst = v && v.instalacao_agendada_para && !v.instalado_em;
      if (bio) {
        const base = ms(v.biometria_link_enviado_em);
        corte = base - 60000;
        P.grupos.push({ rot: 'Biometria', dica: A.cad_venda, passos: [mk('BIO1', { prev: cadHorario(base + 24 * HMS) }), mk('BIO3', { prev: base + 72 * HMS })] });
      }
      if (inst) {
        corte = Math.max(corte, ms(v.instalacao_agendada_para) - 30 * 24 * HMS);
        P.grupos.push({ rot: 'Instalação', dica: A.cad_venda, passos: [mk('INSTALACAO'), mk('VESPERA')] });
      }
    } else if (c.status === 'ativo') {
      if (!L) {
        // Sem mensagem do cliente: só lead de formulário (Meta Ads, site, indicação) tem escada — P1 · D7 · D15.
        if (['meta_ads', 'site', 'indicacao'].includes(c.origem)) {
          const p1 = lista.find((t) => t.tags.cadencia === 'P1');
          const B = ms(p1 && p1.created_at) || ms(c.created_at);
          P.grupos.push({ rot: 'Retomada', dica: A.cad_retomada, passos: v ? [mk('P1')] : [mk('P1'), mk('D7', { prev: B + 7 * 24 * HMS }), mk('D15', { prev: B + 15 * 24 * HMS }), mk('FIM')] });
        }
      } else {
        const B = Math.max(L, ms(c.cadencia_retorno_em) || 0);
        corte = L;
        P.sub = `desde a mensagem do cliente, ${cadQuando(L)}`;
        P.grupos.push({ rot: 'Janela de 24 h', dica: A.cad_janela, janela: true, passos: ['F1', 'F2', 'F3', 'F5'].map((x) => mk(x)) });   // 0412: F4 desligado
        // Venda criada não recebe D3/D7/D15 (0050): segue pelo time.
        if (!v && !c.venda_id) {
          P.grupos.push({ rot: 'Retomada', dica: A.cad_retomada, passos: [mk('D3', { prev: B + 3 * 24 * HMS }), mk('LIG', { prev: B + 4 * 24 * HMS }), mk('D7', { prev: B + 7 * 24 * HMS }),
            mk('D15', { prev: B + 15 * 24 * HMS }), mk('FIM', { prev: B + 17 * 24 * HMS })] });
        }
        if (c.agendamento_retorno && ms(c.agendamento_retorno) > L) P.grupos.unshift({ rot: 'Combinado', dica: A.cad_retomada, passos: [mk('RETORNO', { prev: ms(c.agendamento_retorno) })] });
      }
    }
    // 18/11: a Retomada da 0274 (Saída Sem resposta / Recusou / cliente parou com o time) sai pela fila do NIOGEN
    // — turno com tags.backoffice = retomada, não tags.cadencia. Enquanto ela está no ar (retomada_desde sem retomada_fim_em), a
    // ficha mostra os passos dela no lugar da escada antiga, com o mesmo relógio da _retomada_tick (_retomada_quando, 0305): conta da
    // base (retomada_base = a última fala; na Retomada pelo time, abertura − 3 dias): D3 = base + 3 dias, D7 = base + 7 (≥ D3 + 4),
    // D15 = base + 15 (≥ D7 + 8), Saída 48 h depois do D15; o NIOGEN pede para ligar 1 dia depois do D3.
    const retAtiva = !!(c.retomada_desde && !c.retomada_fim_em);
    if (retAtiva) {
      const R0 = ms(c.retomada_desde);
      const DIA = 24 * HMS;
      const B = c.retomada_base ? ms(c.retomada_base) : R0 - 3 * DIA;
      const feitos = ((d.cad && d.cad.lista) || []).filter((t) => t.tags && t.tags.backoffice === 'retomada' && ms(t.created_at) >= R0 - 60000);
      const ordem = ['D3', 'D7', 'D15'];
      const iPasso = ordem.indexOf(c.retomada_passo || '');
      const feito = (i) => (iPasso >= i ? ms((feitos[i] || {}).created_at) || (iPasso === i ? ms(c.retomada_passo_em) : null) : null);
      const emD3 = feito(0), emD7 = feito(1);
      const pD3 = Math.max(B + 3 * DIA, R0), pD7 = Math.max(B + 7 * DIA, (emD3 || pD3) + 4 * DIA), pD15 = Math.max(B + 15 * DIA, (emD7 || pD7) + 8 * DIA);
      const rp = [mk('D3', { prev: pD3, ret: true }), mk('LIG', { prev: (emD3 || pD3) + DIA, ate: pD7, ret: true }), mk('D7', { prev: pD7, ret: true }),
        mk('D15', { prev: pD15, ret: true }), mk('FIM', { prev: (iPasso === 2 ? ms(c.retomada_passo_em) : pD15) + 48 * HMS, ret: true })];
      let proxMarcado = false;
      rp.forEach((p) => {
        if (p.cod === 'LIG') return;
        const i = ordem.indexOf(p.cod);
        if (i >= 0 && i <= iPasso) {
          const t = feitos[i];
          p.st = 'ok'; p.em = ms(t && t.created_at) || (i === iPasso ? ms(c.retomada_passo_em) : null); p.texto = t ? t.texto : null;
        } else if (!proxMarcado) { p.st = 'prox'; p.em = p.cod === 'FIM' ? p.prev : cadHorario(Math.max(p.prev, agora)); proxMarcado = true; }
      });
      P.grupos = P.grupos.filter((g) => g.rot !== 'Retomada');
      P.grupos.push({ rot: 'Retomada', dica: A.cad_retomada, passos: rp });
    }

    // O que saiu nesta rodada (depois da última mensagem do cliente; L15 = a cutucada de 15 min da abertura) e o que ficou para trás.
    const daRodada = lista.filter((t) => ms(t.created_at) > corte);
    P.anteriores = lista.length - daRodada.length;
    const saiu = (cod) => [...daRodada].reverse().find((t) => t.tags.cadencia === cod || (cod === 'F1' && t.tags.cadencia === 'L15'));
    const seq = P.grupos.flatMap((g) => g.passos);
    const iProx = seq.findIndex((p) => p.cod === proxCod);
    let iUlt = -1;
    seq.forEach((p, i) => {
      if (p.ret) return;   // Retomada (0274): estado já montado acima
      const t = saiu(p.cod);
      if (t) { p.st = 'ok'; p.em = ms(t.created_at); p.texto = t.texto; p.simulado = !!t.tags.simulado; iUlt = i; }
    });
    // Instalação e biometria: o banco marca o aviso na própria conversa (instalacao_avisada_para · bio_lembrete_em) — o turno pode ter vindo antes.
    seq.forEach((p) => {
      if (p.st === 'ok') return;
      if (p.cod === 'INSTALACAO' && v && c.instalacao_avisada_para && ms(c.instalacao_avisada_para) === ms(v.instalacao_agendada_para)) { p.st = 'ok'; p.em = ms(c.instalacao_avisada_em) || null; }
      if (p.cod === 'BIO1' && v && c.bio_lembrete_em && ms(c.bio_lembrete_em) >= ms(v.biometria_link_enviado_em)) { p.st = 'ok'; p.em = ms(c.bio_lembrete_em); }
    });
    seq.forEach((p, i) => {
      if (p.st === 'ok' || p.cod === 'LIG' || p.ret) return;
      if (i === iProx) {
        p.st = p.cod === 'BIO3' && k.ligar_sugerido ? 'agora' : 'prox';
        const quando = k.bloqueio === 'fora do horário' ? ms(k.proximo_em) : cadHorario(ms(k.proximo_em));
        p.em = ['BIO3', 'FIM', 'VESPERA'].includes(p.cod) ? ms(k.proximo_em) : quando;   // 0209: a véspera pode cair no domingo — vale a hora do banco
        p.texto = k.texto || null;
        if (/véspera passou|próxima demais/.test(k.bloqueio || '')) p.st = 'pul';
      } else if (i < Math.max(iProx, iUlt) || (['F1', 'F2', 'F3', 'F4', 'F5'].includes(p.cod) && L && agora >= L + 23 * HMS)) p.st = 'pul';
    });
    const lig = seq.find((p) => p.cod === 'LIG');
    if (lig) {
      const ligou = (d.contatos || []).find((x) => x.canal === 'ligacao' && ms(x.em) > lig.prev - 24 * HMS);
      const d3R = lig.ret && seq.find((p) => p.ret && p.cod === 'D3' && p.st === 'ok');
      const ligouR = lig.ret && c.retomada_ligacao_em && ms(c.retomada_ligacao_em) >= ms(c.retomada_passo_em);   // 07/12: retomada_ligacao (0315)
      if (ligou || ligouR) { lig.st = 'ok'; lig.em = ms(ligouR ? c.retomada_ligacao_em : ligou.em); } else if (k && k.ligar_sugerido) lig.st = 'agora';
      else if (lig.ret) lig.st = d3R && agora >= lig.prev ? (agora < (lig.ate || ms(c.retomada_desde) + 4 * 24 * HMS) ? 'agora' : 'pul') : 'fut';   // Retomada: liga entre D3 + 1 dia e o D7
      else if (agora > lig.prev + 2 * 24 * HMS) lig.st = 'pul';
    }
    seq.forEach((p) => {
      p.sub = p.st === 'ok' ? (p.em ? cadCurto(p.em) : 'saiu') : p.st === 'pul' ? 'não saiu' : p.st === 'agora' ? 'ligar agora' : p.st === 'prox' ? cadQuando(p.em) : p.prev ? `~${cadDia(cadHorario(p.prev))}` : '';
      p.tit = `${p.rot} · ${CAD_O_QUE[p.cod] || ''}${p.st === 'ok' ? (p.em ? ` · saiu ${NG.fmtDataHora(new Date(p.em).toISOString())}` : ' · saiu') : p.st === 'pul' ? ' · não saiu (passou a hora ou a janela fechou)' : p.st === 'prox' ? ` · próximo, ${cadQuando(p.em)}` : ''}`;
    });
    P.passos = seq;
    // 15/11 noite (Ricardo: "a cadência da Mari deve mostrar F1 F2 F3 D3 D7 D15 e por aí vai"): para a trilha do pé da ficha, a
    // cadência inteira — os passos desta rodada com o estado de agora; os outros com o que já saiu (histórico) ou "não se aplica agora".
    const hist = (cod) => [...lista].reverse().find((t) => t.tags.cadencia === cod || (cod === 'F1' && t.tags.cadencia === 'L15'));
    const todo = (cod) => {
      const ja = seq.find((x) => x.cod === cod);
      if (ja) return ja;
      const t = hist(cod);
      const q = mk(cod);
      if (t) { q.st = 'ok'; q.em = ms(t.created_at); q.texto = t.texto; q.sub = cadCurto(q.em); } else q.st = 'na';
      q.tit = `${q.rot} · ${CAD_O_QUE[cod] || ''}${t ? ` · saiu ${NG.fmtDataHora(t.created_at)}` : ' · não se aplica agora'}`;
      return q;
    };
    const extra = [...(hist('P1') ? ['P1'] : []), ...seq.filter((x) => ['P1', 'RETORNO'].includes(x.cod)).map((x) => x.cod)];
    P.todos = [
      { rot: 'Janela de 24 h', dica: A.cad_janela, passos: [...new Set([...extra, 'F1', 'F2', 'F3', 'F5'])].map(todo) },   // 0412: F4 desligado
      { rot: 'Retomada', dica: A.cad_retomada, passos: ['D3', 'LIG', 'D7', 'D15', 'FIM'].map(todo) },
      { rot: 'Biometria', dica: A.cad_venda, passos: ['BIO1', 'BIO3'].map(todo) },
      { rot: 'Instalação', dica: A.cad_venda, passos: ['INSTALACAO', 'VESPERA'].map(todo) },
      { rot: 'Pós-inst.', dica: 'Depois que instala: a Mari agradece, indica o App Nio e pergunta se deu tudo certo; a quem disse que sim, pede uma indicação (R$ 100 no Pix se o indicado instalar) e insiste 1 vez.', passos: posPassos() },
    ];

    // Por que está parada (o mesmo texto do banco, na língua de quem atende) — a ordem é a da mari_cadencia_avaliar.
    const comPessoa = dn.tipo === 'pessoa' || dn.tipo === 'time' || c.humano_atribuido || c.time_atribuido;
    const quem = dn.tipo === 'pessoa' ? (c.chatwoot_agente || 'alguém do time') : 'o time';
    const devolver = '<button type="button" class="btn btn-sm" data-momento="devolver_mari">Devolver para a Mari</button>';
    const b = k && k.bloqueio && k.bloqueio !== 'aguardando' ? k.bloqueio : '';
    const set = (tom, pill, linha, acao = '') => Object.assign(P, { tom, pill, pillCls: { ok: 'ok', warn: 'warn', bad: 'bad', fim: 'mute', pausa: 'pend', mute: 'mute' }[tom], linha, acao });
    const prox = seq[iProx];
    const proxTxt = prox ? `Próximo: <b>${esc(prox.rot)} · ${esc(cadQuando(prox.em))}</b>${k.acao && CAD_ACAO[k.acao] ? ` · ${esc(CAD_ACAO[k.acao])}` : ''}` : '';
    const verTexto = prox && prox.texto ? `<button type="button" class="fc-link" data-f="fc-cadp" data-c="${prox.cod}">Ver o texto</button>` : '';
    const emSaida = (v && v.status === 'saida') || lead.destino === 'saida' || lead.destino === 'teste_duplicada';
    const ligR = retAtiva && lig && lig.ret && lig.st === 'agora';
    const RL_BTS = '<button type="button" class="btn btn-sm" data-f="fc-rl" data-res="atendeu" title="O cliente atendeu: registra e abre a conversa para você anotar.">Atendeu</button>'
      + '<button type="button" class="btn btn-sm" data-f="fc-rl" data-res="nao_atendeu" title="Registra a tentativa. O D7 sai na data se ele não responder.">Não atendeu</button>'
      + '<button type="button" class="btn btn-sm btn-ghost" data-f="fc-rl" data-res="pular" title="Não vai ligar (com motivo). A Mari segue com o D7.">Pular</button>';
    const proxR = retAtiva ? seq.find((p) => p.ret && p.st === 'prox') : null;
    if (retAtiva && !c.nao_contatar) {
      // 18/11: a Retomada continua mandando mensagem mesmo com o lead em Saída — a ficha não pode dizer "encerrada".
      const ondeSaida = emSaida ? ` O lead está em Saída${lead.saida_nome ? ` · ${esc(lead.saida_nome)}` : ''}, mas a Retomada segue.` : '';
      const proxRTxt = proxR ? `Próximo: <b>${esc(proxR.rot)} · ${esc(proxR.cod === 'FIM' ? cadDia(proxR.em) : cadQuando(proxR.em))}</b>.` : '';
      // 07/12 (varredura): o resultado da ligação era dado na Live 1.0 (93 vezes em 7 dias); agora aqui, pela mesma porta (retomada_ligacao).
      if (ligR) set('warn', 'ligar', `Retomada: hora de ligar — o D3 saiu e o cliente não respondeu. A Mari não liga.${ondeSaida} ${proxRTxt}`, RL_BTS);
      else set('ok', 'retomada', `Retomada no ar (D3 → Ligar → D7 → D15).${ondeSaida} ${proxRTxt} Se o cliente responder, a Mari atende.`);
    } else if (emSaida) {
      const sr = lead.saida_motivo === 'sem_resposta';
      set('fim', 'encerrada', sr ? 'Terminou: o cliente não respondeu à cadência e o lead foi para Saída · Sem resposta. Se ele escrever, a conversa reabre.'
        : `Encerrada: o lead está em Saída${lead.saida_nome ? ` · ${esc(lead.saida_nome)}` : ''}. A Mari não manda lembrete.`);
    } else if (c.nao_contatar) set('fim', 'encerrada', 'Encerrada: o cliente pediu para não ser contatado. A Mari não volta a escrever.');
    else if (!['ativo', 'handoff_realizado'].includes(c.status)) set('fim', 'encerrada', 'Encerrada: a conversa foi encerrada pelo time. Se o cliente escrever, ela reabre.');
    else if (/humano atribu|time atribu/.test(b) || (!k && comPessoa && !fluxoVenda)) set('warn', 'parada', `Parada: a conversa está com ${esc(quem)}. A Mari não manda lembrete enquanto alguém do time estiver nela.`, devolver);
    else if (/resolvida/.test(b) || (!k && !fluxoVenda && (c.chatwoot_resolvida || c.chatwoot_status === 'resolved'))) set('warn', 'parada', 'Parada: a conversa foi resolvida no Chatwoot. Volta sozinha se o cliente escrever.');
    else if (/pendência/.test(b) || (!k && d.pend && !vInst)) set('pausa', 'pausada', `Pausada pela pendência${d.pend ? ` até ${esc(d.pend.diaTxt)}` : ''}. Os lembretes voltam quando ela for encerrada.`, d.pend ? '<button type="button" class="btn btn-sm" data-f="fc-pend">Ver a pendência</button>' : '');
    else if (/telefone de teste/.test(b)) set('mute', 'teste', 'Número de teste: os lembretes não saem.');
    else if (/template não aprovado|texto reprovado|limite do/.test(b)) set('bad', 'travada', `Travada: ${esc(b)}. ${prox ? `O ${esc(prox.rot)} não sai até resolver. ` : ''}Avise o responsável.`);
    else if (/D\+3 sem biometria/.test(b)) set('warn', 'ligar', 'D+3 sem biometria: ligue para o cliente — a Mari não liga.', v && d.conversaId ? '<button type="button" class="btn btn-sm" data-f="fc-reg">Registrar a ligação</button>' : '');
    else if (/venda criada/.test(b)) set('mute', 'com o time', 'A venda segue pelo time: D3, D7 e D15 não saem depois que a venda nasce.');
    else if (/time falou com o cliente hoje/.test(b)) set('ok', 'adiada', `Adiada: o time falou com o cliente hoje (🔥). ${proxTxt || 'O próximo sai no dia útil seguinte.'}`, verTexto);
    else if (/Mari respondendo/.test(b)) set('ok', 'respondendo', 'A Mari está respondendo agora.');
    else if (/aguardando a Mari/.test(b)) {
      const min = L ? Math.round((agora - L) / 60000) : 0;
      const timeFalou = d.ultTimeEm && L && ms(d.ultTimeEm) > L;   // o time respondeu depois do cliente: ninguém está sem resposta
      if (timeFalou) set('mute', 'com o time', `O time respondeu o cliente (${esc(cadQuando(ms(d.ultTimeEm)))}). Os lembretes voltam quando o cliente falar de novo.`);
      else if (min > 10) set('bad', 'sem resposta', `A Mari não respondeu a última mensagem do cliente (há ${esc(NG.haQuanto(c.ultima_msg_lead_at))}). Os lembretes só voltam depois da resposta. Responda você pela conversa.`, '<button type="button" class="btn btn-sm btn-acc" data-f="conversa">Responder</button>');
      else set('ok', 'respondendo', 'O cliente acabou de escrever: a Mari está respondendo.');
    }
    else if (/janela de 24 h fechada/.test(b)) set('mute', 'esperando', `A janela de 24 h fechou: as cutucadas não saem mais.${seq.some((p) => p.cod === 'D3') ? ' Segue no D3.' : ''}`);
    else if (/véspera passou|próxima demais/.test(b)) set('mute', 'sem lembrete', b.includes('véspera') ? 'A véspera passou: o lembrete diz "amanhã", então não sai mais.' : 'A instalação está perto demais para o lembrete da véspera.');
    else if (/C2\) saiu há menos/.test(b)) set('ok', 'andando', `O aviso do agendamento saiu há pouco: a véspera espera 12 h. ${proxTxt}`, verTexto);
    else if (/retorno agendado/.test(b)) set('ok', 'combinado', `Retorno combinado com o cliente: <b>${esc(cadQuando(ms(c.agendamento_retorno)))}</b>.`, verTexto);
    else if (prox && (prox.st === 'prox' || prox.st === 'agora')) set(prox.st === 'agora' ? 'warn' : 'ok', prox.st === 'agora' ? 'ligar' : b === 'fora do horário' ? 'esperando a hora' : 'andando', `${proxTxt}${b === 'fora do horário' ? ' · espera o horário do contrato' : ''}`, verTexto);
    else if (lig && lig.st === 'agora') set('warn', 'ligar', 'Hora de ligar: o D3 saiu e o cliente não respondeu. A Mari não liga.', v ? '<button type="button" class="btn btn-sm" data-f="fc-reg">Registrar a ligação</button>' : '');
    else if (fluxoVenda && !seq.length) {
      const e = (lead.etapa || '');
      set('mute', 'com o time', e === 'instalada' ? 'Instalada: sem lembrete da Mari. A régua de pagamento (D−2 · D0 · D+5) começa com a 1ª fatura — ainda falta o extrato da Nio.'
        : 'Nenhum lembrete agora: a venda está com o time. Os da biometria começam quando o pedido sai no portal; os da instalação, quando ela é agendada.');
    } else if (!seq.length) set('mute', 'sem cadência', 'Sem cadência: o cliente ainda não escreveu e o lead não veio de formulário.');
    else if (seq.every((p) => p.st === 'ok' || p.st === 'pul')) set('mute', 'terminou', 'Todos os lembretes desta rodada já saíram ou passaram.');
    else set('ok', 'andando', 'Nada marcado agora: o próximo lembrete aparece aqui quando o banco agendar.');
    // 07/12 (varredura): venda esperando o cliente com a janela de 24 h fechada — o que a Live 1.0 dava (venda_janela, 0324).
    const jfVenda = v && ['0_qualificado', '1_vendido'].includes(v.status) && !c.nao_contatar && L && agora - L > 24 * HMS
      && !(c.janela_acao_em && agora - ms(c.janela_acao_em) < 24 * HMS);
    if (jfVenda) {
      P.linha = `${P.linha} · <b>Janela de 24 h fechada</b>: ligue ou mande o template aprovado.`;
      P.acao = `${P.acao || ''}<button type="button" class="btn btn-sm" data-f="fc-jf" data-acao="atendeu" title="Registra que o cliente atendeu e abre a conversa.">Atendeu</button>`
        + '<button type="button" class="btn btn-sm" data-f="fc-jf" data-acao="nao_atendeu" title="Registra a ligação. Volta amanhã se ele seguir calado.">Não atendeu</button>'
        + '<button type="button" class="btn btn-sm" data-f="fc-jf" data-acao="template" title="Manda o template aprovado do degrau. Se ele responder, a janela abre de novo.">✉ Template</button>';
      if (P.tom === 'ok' || P.tom === 'mute') { P.tom = 'warn'; P.pill = 'janela fechada'; P.pillCls = 'warn'; }
    }
    if (d.casar && d.casar.length) {
      const p0 = d.casar[0];
      P.linha = `${P.linha} · Portal: pedido nº <b>${esc(p0.chave)}</b> (${esc(p0.rotulo || '')}${p0.nome ? ` · ${esc(p0.nome)}` : ''}) sem venda no NIOGEN — é desta venda?`;
      P.acao = `${P.acao || ''}<button type="button" class="btn btn-sm btn-acc" data-f="fc-casar" data-pedido="${esc(p0.chave)}" title="O status do portal passa a valer para esta venda.">Casar pedido</button>`;
      if (P.tom === 'ok' || P.tom === 'mute') { P.tom = 'warn'; P.pill = 'casar pedido'; P.pillCls = 'warn'; }
    }
    if (P.tom !== 'ok') seq.forEach((p) => { if (p.st === 'fut') p.sub = ''; });
    // Resumo de uma linha (faixa acima da caixa da conversa).
    const nOk = seq.filter((p) => p.st === 'ok').length;
    const prR = prox || proxR;
    P.resumo = P.tom === 'ok' && prR ? `Lembretes${nOk ? ` · ${nOk} enviado${nOk > 1 ? 's' : ''}` : ''} · próximo ${prR.rot} ${prR.cod === 'FIM' ? cadDia(prR.em) : cadQuando(prR.em)}`
      : `Lembretes · ${P.pill}${P.tom === 'warn' && /com /.test(P.linha) && comPessoa ? `: com ${quem}` : ''}`;
    return P;
  }
  // 07/12 (varredura, Ricardo: "Publicar após testes"): as três ações que só a Live 1.0 tinha — resultado da ligação da Retomada
  // (retomada_ligacao, 0315), ligação/template da venda com a janela fechada (venda_janela, 0324) e casar o pedido do portal
  // (portal_pedido_casar, 0105). Mesmas funções do banco; a ficha só chama.
  async function acaoLive1(a, b) {
    const cv = d && (d.soConversa ? d.conv : d.convInfo);
    let fn, arg, abrirConversa = false;
    if (a === 'fc-rl') {
      if (!cv || !cv.id) return;
      let motivo = null;
      if (b.dataset.res === 'pular') {
        const fd = await NG.modal(`<h3>Pular a ligação da Retomada</h3>
          <p>A Mari segue: se o cliente não responder, o D7 sai na data.</p>
          <label class="campo">Por quê?<select name="motivo" required><option value="">Escolha…</option><option>Telefone inválido</option><option>Já falei por mensagem</option><option>Não vale ligar</option><option>Outro</option></select></label>`);
        if (!fd) return;
        motivo = String(fd.get('motivo') || '') || null;
      }
      [fn, arg] = ['retomada_ligacao', { p_conversa: cv.id, p_resultado: b.dataset.res, p_motivo: motivo }];
      abrirConversa = b.dataset.res === 'atendeu';
    } else if (a === 'fc-jf') {
      if (!cv || !cv.id) return;
      if (b.dataset.acao === 'template') {
        const ok = await NG.modal(`<h3>Mandar o template</h3>
          <p>A janela de 24 h fechou: só sai mensagem aprovada pela Meta. Vai o template do degrau — <b>Lead qualificado</b>: retomada com o seu nome; <b>Pedido</b>: o lembrete da biometria.</p>
          <p class="apagado">Se ele responder, a janela abre de novo.</p>`);
        if (!ok) return;
      }
      [fn, arg] = ['venda_janela', { p_conversa: cv.id, p_acao: b.dataset.acao, p_motivo: null }];
      abrirConversa = b.dataset.acao === 'atendeu';
    } else {
      if (!d.v || !confirm(`Casar o pedido ${b.dataset.pedido} do portal com a venda de ${NG.primeiroNome(d.v.cliente_nome)}? O status do portal passa a valer para esta venda.`)) return;
      [fn, arg] = ['portal_pedido_casar', { p_pedido: b.dataset.pedido, p_venda: d.v.id }];
    }
    b.disabled = true;
    const { data, error } = await NG.sb.rpc(fn, arg);
    if (error) { NG.toast(NG.msgErro(error), 'bad'); if (b.isConnected) b.disabled = false; return; }
    NG.toast((data && (data.resumo || data.feito)) || 'Registrado', data && data.alerta ? 'bad' : 'ok');
    if (a === 'fc-casar' && d) d.casar = null;
    await recarregar();
    avisarOuvintes(null);
    if (abrirConversa) { fc.aba = 'conv'; render(); }
  }
  // Nunca derruba a ficha: se a leitura falhar, a faixa some e a ficha abre igual.
  function posPassos() {
    const po = fc.ind && fc.ind.pos;
    const ms = (x) => (x ? new Date(x).getTime() : null);
    const mk = (cod, st, em, sub) => ({ cod, rot: CAD_ROT[cod], st, em, sub: sub || (em && st === 'ok' ? cadCurto(em) : st === 'prox' && em ? cadQuando(em) : ''),
      tit: `${CAD_ROT[cod]} · ${CAD_O_QUE[cod]}${st === 'ok' && em ? ` · saiu ${NG.fmtDataHora(new Date(em).toISOString())}` : st === 'na' ? ' · ainda não instalou' : ''}`, texto: null });
    if (!po) return [mk('POS', 'na'), mk('IND', 'na'), mk('IND2', 'na')];
    const prob = ['insatisfeito', 'com_time'].includes(po.estado);
    const fim = ['sem_resposta', 'encerrada', 'expirada', 'sem_conversa'].includes(po.estado);
    return [
      po.enviada_em ? mk('POS', 'ok', ms(po.enviada_em)) : po.estado === 'agendada' ? mk('POS', 'prox', ms(po.enviar_em)) : mk('POS', 'pul', null, 'não saiu'),
      po.pediu_em ? mk('IND', 'ok', ms(po.pediu_em)) : prob ? mk('IND', 'pul', null, po.estado === 'insatisfeito' ? 'teve problema' : 'com o time') : fim ? mk('IND', 'pul', null, 'não saiu') : mk('IND', 'fut', null, po.enviada_em ? 'se responder "tudo certo"' : ''),
      po.insistiu_em ? mk('IND2', 'ok', ms(po.insistiu_em)) : po.pediu_em && !fim ? mk('IND2', 'fut', null, 'se não indicar') : mk('IND2', po.pediu_em || prob || fim ? 'pul' : 'fut', null, po.pediu_em || prob || fim ? 'não saiu' : ''),
    ];
  }
  function cadPlanoSeguro() { try { return cadPlano(); } catch (e) { console.warn('[ficha] lembretes da Mari', e); return null; } }
  function cadFaixa(P, solta, trilha) {
    if (!P) return '';
    const A = NG.ajuda;
    const ic = { ok: '✓', pul: '–', prox: '●', agora: '●', fut: '○', na: '' };
    const COD = { P1: 'P1', F1: 'F1', F2: 'F2', F3: 'F3', F4: 'F4', F5: 'F5', D3: 'D3', LIG: 'Ligar', D7: 'D7', D15: 'D15', FIM: 'Saída', BIO1: 'BIO1', BIO3: 'BIO3', INSTALACAO: 'Instal.', VESPERA: 'Véspera', RETORNO: 'Retorno', POS: 'Pós', IND: 'Indic.', IND2: 'Insist.' };
    const passo = (p) => `<button type="button" class="fc-cb-p s-${p.st}${fc.cadp === p.cod ? ' on' : ''}" data-f="fc-cadp" data-c="${p.cod}" title="${esc(p.tit)}" aria-pressed="${fc.cadp === p.cod}">
        <i aria-hidden="true">${ic[p.st]}</i><b>${esc(trilha ? COD[p.cod] || p.cod : p.rot)}</b><small>${esc(p.sub || ' ')}</small></button>`;
    const grupos = ((trilha && P.todos) || P.grupos).filter((g) => g.passos.length).map((g) => `<div class="fc-cb-g"${trilha ? ` style="--n:${g.passos.length}"` : ''}><div class="fc-cb-gk">${esc(g.rot)}${NG.dicaTxt(g.dica)}</div><div class="fc-cb-ps">${g.passos.map(passo).join('')}</div></div>`).join('');
    const sel = fc.cadp && ((trilha && P.todos ? P.todos.flatMap((g) => g.passos) : P.passos).find((p) => p.cod === fc.cadp));
    let pe;
    if (sel) {
      const quando = sel.st === 'ok' ? `saiu ${NG.fmtDataHora(new Date(sel.em).toISOString())}${sel.simulado ? ' (simulado)' : ''}` : sel.st === 'prox' ? `próximo, ${cadQuando(sel.em)}` : sel.st === 'pul' ? 'não saiu' : sel.st === 'na' ? 'não se aplica agora' : sel.prev ? `previsto ~${cadDia(sel.prev)}` : 'futuro';
      const txt = sel.texto ? `<q>${esc(String(sel.texto).slice(0, 600))}</q>` : `<span class="apagado">${esc(CAD_O_QUE[sel.cod] || '')}${sel.st === 'fut' ? ' · o texto depende da conversa na hora do envio' : ''}</span>`;
      pe = `<div class="fc-cb-f sel"><span><b>${esc(sel.rot)}</b> · ${esc(quando)}<br>${txt}</span><span class="fc-sp"></span><button type="button" class="fc-x" data-f="fc-cadp" data-c="${sel.cod}" aria-label="Fechar o texto">${IC.x}</button></div>`;
    } else {
      pe = `<div class="fc-cb-f t-${P.tom}"><span>${P.linha}</span><span class="fc-sp"></span>${P.acao}${P.anteriores ? `<button type="button" class="fc-link" data-f="fc-cadhist" title="${esc(A.cad_anteriores)}">${P.anteriores} antes</button>` : ''}</div>`;
    }
    // 14/11 (Ricardo: "Lembretes da Mari quebrou em duas linhas e empurrou os cards Cliente e Venda para baixo"): fechado por padrão —
    // só o cabeçalho e o resumo (próximo lembrete); "ver etapas" abre a régua inteira. Tocar num passo também abre.
    const aberto = trilha || fc.cadAberto || !!sel;
    if (trilha) {
      // 15/11 noite (Ricardo: "antes era uma trilha, com toda a cadência dela, e ao clicar abria um balão com o texto do template"):
      // no pé da ficha a cadência inteira fica à vista como trilha; o passo clicado abre um balão com o texto que saiu (ou sai).
      const bal = sel ? `<div class="fc-cb-bal" role="dialog" aria-label="Texto do lembrete">${pe.replace('class="fc-cb-f sel"', 'class="fc-cb-balc"')}</div>` : '';
      // sem o texto-resumo embaixo (Ricardo, 15/11 noite): o estado fica no selo; a ação (ex.: Devolver para a Mari) sobe para o cabeçalho
      return `<section class="fc-cb fc-cb-tri t-${P.tom}" aria-label="Lembretes da Mari"><div class="fc-cb-h"><h3${P.sub ? ` title="${esc(P.sub)}"` : ''}>Lembretes da Mari</h3>${NG.dicaTxt(A.cad_faixa)}<span class="fc-sp"></span>${P.acao}<span class="fc-pill ${P.pillCls}" title="${esc([P.sub, String(P.linha || '').replace(/<[^>]+>/g, '')].filter(Boolean).join(' · '))}">${esc(P.pill)}</span></div>
        ${grupos ? `<div class="fc-cb-st">${grupos}</div>` : ''}${bal}</section>`;
    }
    const tg = grupos ? `<button type="button" class="fc-link fc-cb-tg" data-f="fc-cadtg" aria-expanded="${aberto}">${aberto ? 'fechar ▴' : 'ver etapas ▾'}</button>` : '';
    return `<section class="fc-cb${solta ? ' solta' : ''}${aberto ? '' : ' fechado'} t-${P.tom}" aria-label="Lembretes da Mari"><div class="fc-cb-h"><h3>Lembretes da Mari</h3>${NG.dicaTxt(A.cad_faixa)}${P.sub ? `<span class="fc-cb-sub">${esc(P.sub)}</span>` : ''}<span class="fc-sp"></span>${tg}<span class="fc-pill ${P.pillCls}">${esc(P.pill)}</span></div>
      ${grupos && aberto ? `<div class="fc-cb-st">${grupos}</div>` : ''}${pe}</section>`;
  }

  // ---------- faixa da Mari (acima da caixa da conversa) ----------
  const PASSO_ROT_C ={ P1: '1º contato', F1: '+1 h', F2: '+4 h', D3: 'D3', D7: 'D7', D15: 'D15', L15: '15 min', BIO1: 'BIO1', BIO3: 'BIO3', INSTALACAO: 'INSTALACAO', VESPERA: 'VESPERA' };
  function mariFaixa() {
    const conv = !!d.soConversa;
    const v = conv ? null : d.v;
    const k = d.cad && d.cad.k;
    const env = Object.keys((d.cad && d.cad.enviados) || {});
    const dn = donoConversa(d.convInfo || d.conv);
    let txt;
    const cadP = cadPlanoSeguro();   // 13/11 (4a): o mesmo cálculo da faixa "Lembretes da Mari" da ficha
    if (cadP) txt = cadP.resumo;
    else if (v && v.status === 'saida') txt = 'Lembretes: nenhum (fora da jornada)';
    else if (d.pend) txt = `Lembretes pausados pela pendência até ${d.pend.diaTxt}`;
    else if (dn.tipo === 'pessoa' || dn.tipo === 'time') txt = `${env.length ? `Lembretes ${env.map((c) => `${PASSO_ROT_C[c] || c} ✓`).join(' · ')} · ` : ''}cadência parada: a conversa está com uma pessoa`;
    else if (k && k.proximo_passo && k.proximo_em) txt = `${env.length ? `${env.map((c) => `${PASSO_ROT_C[c] || c} ✓`).join(' · ')} · ` : ''}próximo ${PASSO_ROT_C[k.proximo_passo] || k.proximo_passo} ${NG.fmtDiaSemana(k.proximo_em)} ${NG.fmtHora(k.proximo_em)}`;
    else txt = env.length ? `Lembretes ${env.map((c) => `${PASSO_ROT_C[c] || c} ✓`).join(' · ')}` : 'Nenhum lembrete automático marcado';
    if (!conv) txt += ` · contatos ${NG.contatosTxt(d.lim.hoje, d.lim.mes, d.teto)}`;
    if (fc.reg && !conv) {
      return `<div class="fc-reg"><div class="fc-reg-h">Registrar contato com ${esc(NG.primeiroNome(v.cliente_nome))}
          <select data-fc-dir aria-label="Quem chamou"><option value="saida">nós chamamos</option><option value="entrada">o cliente chamou</option></select></div>
        <input type="text" data-fc-resumo maxlength="500" placeholder="Resumo (opcional)" aria-label="Resumo do contato">
        <span class="fc-chk"><label><input type="checkbox" data-fc-aut> O cliente pediu ou autorizou este contato</label>${NG.dicaTxt(NG.ajuda.contato_autorizou)}</span>
        <div class="fc-reg-bts"><button type="button" class="btn btn-sm" data-f="fc-contato" data-canal="ligacao">Ligação</button><button type="button" class="btn btn-sm" data-f="fc-contato" data-canal="whatsapp">WhatsApp</button>
          <button type="button" class="btn btn-sm" data-f="fc-contato" data-canal="presencial">Presencial</button><span class="fc-sp"></span><button type="button" class="fc-link" data-f="fc-reg">Cancelar</button></div>
        <small class="apagado">Fica no histórico e conta nos contatos do mês.</small></div>`;
    }
    if (fc.cad) {
      return `<div class="fc-reg fc-cad">${cadP ? cadFaixa(cadP, true) : conv ? `<div class="f-lembretes"><div class="f-lb-cab"><span class="f-rot">CADÊNCIA DO LEAD</span></div><span>${esc(txt)}</span></div>` : lembretes(v)}
        <div class="fc-reg-bts">${conv ? '' : '<button type="button" class="fc-link" data-f="fc-reg">Registrar contato</button>'}<span class="fc-sp"></span><button type="button" class="fc-link" data-f="fc-cad">Fechar</button></div></div>`;
    }
    return `<div class="fc-mstrip"><span class="fc-mdot" aria-hidden="true"></span><button type="button" class="fc-mtbtn" data-f="fc-cad" title="Ver cadência e lembretes">${esc(txt)}</button>
      ${conv || (v && v.status === 'saida') ? '' : '<button type="button" class="fc-link" data-f="fc-reg">Registrar contato</button>'}</div>`;
  }

  // ---------- desenho ----------
  // ======================================================================================================================
  // 14/11 — FICHA NOVA (protótipo aprovado pelo Ricardo: claude.ai/artifact/JH89gqH3rPLgGCgnscJCiT). Tela travada, sem rolagem:
  // faixa AGORA (uma frase + um botão) · Conversa | Jornada da venda (7 etapas na vertical, a da vez aberta no lugar) | Dados do
  // cliente (tudo à vista, lápis para corrigir, o que falta em amarelo, cadeado no que já foi para a Nio). A lógica é a de sempre.
  // ======================================================================================================================
  const ICL = { lapis: SVG('<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/>'),
    cadeado: SVG('<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>'), alerta: SVG('<path d="M12 7v6"/><path d="M12 17h.01"/>') };
  // 15/11 (Ricardo: "é interessante eu ter essa informação do DFV, de que já tem Nio nesse endereço ou qualquer outro retorno"):
  // a ficha lê a DFV ao vivo (API do Power BI, ~1 s) uma vez ao abrir, sem travar a tela. HC = clientes Nio na fachada;
  // HP livre = portas livres. Cliente Nio no endereço + nenhuma porta livre = recompra possível e explica "Critérios Antifraude".
  // 02/12: o endereço para os formulários da Nio — CEP e número (como o DFV) e também rua, bairro, cidade e UF do cliente,
  // da venda ou do ViaCEP gravado na conversa (endereco_cep); CEP e número caem para o ViaCEP quando a ficha não tem os dois.
  function endForms() {
    const v = d && !d.soConversa ? d.v : null;
    const c = (d && d.conv) || null;
    const ec = (c && c.endereco_cep && typeof c.endereco_cep === 'object') ? c.endereco_cep : {};
    const b = dfvEnd() || {};
    return { ...b,
      cep: b.cep || NG.soDigitos((v && v.cep) || (c && c.cep) || ec.cep || ''),
      numero: b.numero || String((v && v.numero) || (c && c.numero) || '').trim(),
      complemento: b.complemento || String((v && v.complemento) || (c && c.complemento) || '').trim(),
      rua: (v && v.logradouro) || ec.logradouro || '', bairro: (v && v.bairro) || ec.bairro || '',
      cidade: (v && v.cidade) || (c && c.cidade) || ec.localidade || '', uf: (v && v.uf) || (c && c.uf) || ec.uf || '' };
  }
  function dfvEnd() {
    const v = d && !d.soConversa ? d.v : null;
    const c = d && d.soConversa ? d.conv : null;
    const cep = NG.soDigitos(v ? v.cep : (c && c.cep) || '');
    const numero = String(v ? v.numero || '' : (c && c.numero) || '').trim();
    return cep.length === 8 && numero ? { cep, numero, complemento: String(v ? v.complemento || '' : (c && c.complemento) || '').trim() } : null;
  }
  // 16/11 (Ricardo: "falta o pedido de indicação da Mari… sem poluir a tela"): pós-instalação e indicações (0176), lidos depois
  // de a ficha aparecer — 1 rodada, 3 leituras em paralelo, só admin/backoffice. Vira um grupo na trilha dos Lembretes, o passo
  // "Indicações" na Jornada (só depois de instalar) e "indicado por" na linha do plano.
  const IND_SIT = { recebida: 'recebida', contatada: 'a Mari já falou', em_venda: 'virou venda', aguarda_nio: 'instalou · falta a Nio confirmar',
    aguarda_prazo: 'instalou · Pix no prazo', falta_pix: 'instalou · falta a chave Pix', a_pagar: 'Pix a pagar', pago: 'Pix pago', cancelado: 'prêmio cancelado',
    invalida: 'não vale', indicado_saiu: 'indicado saiu', erro: 'erro ao abrir a conversa' };
  const indLeituras = (vid, cid) => {
    const quem = [cid && `conversa_id.eq.${cid}`, vid && `venda_id.eq.${vid}`].filter(Boolean).join(',');
    return Promise.all([
      vid ? NG.sb.from('pos_instalacao').select('estado, enviar_em, enviada_em, respondeu_em, pediu_em, insistencias, insistiu_em').eq('venda_id', vid).maybeSingle() : null,
      vid ? NG.sb.from('v_indicacoes').select('id, criado_em, indicado_nome, indicado_cliente_nome, conversa_id, venda_id, situacao, premio_valor, premio_vence_em').eq('indicador_venda_id', vid).order('criado_em') : null,
      quem ? NG.sb.from('v_indicacoes').select('indicador_nome').or(quem).limit(1) : null,
    ]);
  };
  // 21/11 (4b b): a ficha da venda dispara estas leituras junto com a 1ª rodada (a conversa já conhecida); o carregarIndFicha usa.
  let indAdiant = null;
  function indAdiantar(vid, cid) {
    if (indAdiant && indAdiant.vid === vid && indAdiant.cid === (cid || null)) return;
    indAdiant = { vid, cid: cid || null, p: indLeituras(vid, cid) };
  }
  function carregarIndFicha() {
    if (!d || !ehBO()) { fc.ind = null; return; }
    const vid = d.soConversa ? (d.conv && d.conv.venda_id) || null : d.v.id;
    const cid = d.conversaId || null;
    const alvo = d;
    fc.ind = null;
    const ad = indAdiant && indAdiant.vid === vid && indAdiant.cid === cid ? indAdiant.p : null;
    indAdiant = null;
    (ad || indLeituras(vid, cid)).then(([rp, rm, rq]) => {
      if (d !== alvo) return;
      fc.ind = { pos: (rp && !rp.error && rp.data) || null, minhas: (rm && !rm.error && rm.data) || [], por: ((rq && !rq.error && rq.data) || [])[0] || null };
      if (fc.ind.pos || fc.ind.minhas.length || fc.ind.por) render();
    }, () => {});
  }
  function carregarDfvFicha() {
    const e = dfvEnd();
    if (!e) { fc.dfv = null; return; }
    const alvo = idAtual;
    fc.dfv = { estado: 'rodando' };
    NG.dfvAoVivo(e).then((r) => { if (idAtual === alvo && d) { fc.dfv = { estado: 'pronto', r }; render(); } },
      (err) => { if (idAtual === alvo && d) { fc.dfv = { estado: 'erro', erro: NG.msgErro(err) }; render(); } });
  }
  // {nio: n de clientes Nio na fachada, livre, total, fach, r} ou null
  function dfvLeitura() {
    const x = fc.dfv;
    if (!x || x.estado !== 'pronto' || !x.r || x.r.fonte === 'base_congelada') return null;
    const f = x.r.fachada || null;
    // a DFV às vezes traz mais clientes que portas (HC 2 · HP 1 · livre -1): porta livre nunca fica negativa
    return { r: x.r, f, nio: f ? Number(f.hcs || 0) : null, livre: f && f.hp_livre != null ? Math.max(0, Number(f.hp_livre)) : null, total: f && f.hps != null ? Number(f.hps) : null };
  }
  const nioTxt = (L) => `${L.nio > 0 ? `${L.nio} cliente${L.nio > 1 ? 's' : ''} Nio` : 'nenhum cliente Nio'} · ${L.livre == null ? '?' : L.livre === 0 ? 'sem porta livre' : `${L.livre} porta${L.livre > 1 ? 's' : ''} livre${L.livre > 1 ? 's' : ''}`}`;
  const dfvNioTxt = () => {
    const L = dfvLeitura();
    if (!L) return fc.dfv && fc.dfv.estado === 'rodando' ? 'consultando o mapa da Nio…' : null;
    if (!L.f) return 'número fora da lista de viáveis do CEP';
    return L.nio > 0 ? `JÁ TEM Nio: ${nioTxt(L)}` : nioTxt(L);
  };
  const dfvRisco = () => { const L = dfvLeitura(); return !!(L && L.f && L.nio > 0); };
  function dfvBloco() {
    const x = fc.dfv;
    if (x === null) return '<div class="fc2-dfv"><div class="fc2-dfv-h">Mapa da Nio (DFV)</div><span class="apagado">sem CEP e número para consultar</span></div>';
    if (!x || x.estado === 'rodando') return '<div class="fc2-dfv"><div class="fc2-dfv-h">Mapa da Nio (DFV)</div><span class="apagado">consultando… (uns 2 s)</span></div>';
    if (x.estado === 'erro') return `<div class="fc2-dfv"><div class="fc2-dfv-h">Mapa da Nio (DFV)</div><span class="apagado">não respondeu: ${esc(x.erro || '')}</span></div>`;
    const r = x.r || {};
    if (r.fonte === 'base_congelada') return '<div class="fc2-dfv"><div class="fc2-dfv-h">Mapa da Nio (DFV)</div><span class="apagado">painel ao vivo fora — só a base congelada de JF</span></div>';
    const L = dfvLeitura();
    const f = L && L.f;
    const kv = (k, val, cls = '') => `<span>${esc(k)}</span><b class="${cls}" title="${esc(String(val).replace(/<[^>]+>/g, ''))}">${val}</b>`;
    const tit = (t) => String(t || '').toLowerCase().replace(/(^|\s)\S/g, (m) => m.toUpperCase());
    const aviso = f && L.nio > 0
      ? `<div class="fc-aviso bad"><b>Já tem cliente Nio neste endereço.</b> Se for o próprio cliente ou alguém da casa, é <b>recompra</b> (estorno + multa de R$ 500) — e costuma ser o motivo do "Negado – Critérios Antifraude".</div>` : '';
    return `<div class="fc2-dfv"><div class="fc2-dfv-h">Mapa da Nio (DFV)<span class="apagado">${r.atualizado_painel ? ` · base de ${esc(r.atualizado_painel)}` : ''}</span></div>
      ${aviso}
      <div class="fc2-kv">
        ${kv('Este número', f ? `viável <small class="apagado">${esc(tit(f.logradouro))}, ${esc(f.numero || '')}${f.complemento ? ` ${esc(f.complemento)}` : ''}</small>` : `fora da lista (${esc(String(r.total_fachadas_no_cep || 0))} viáveis no CEP)`, f ? 'ok-txt' : 'warn-txt')}
        ${f ? kv('Clientes Nio', esc(nioTxt(L)), L.nio > 0 ? 'bad-txt' : '') : ''}
        ${f ? kv('Classificação', esc([f.classificacao, f.celula ? `célula ${String(f.celula).replace(/\s*SECUND[AÁ]RIA/i, '')}` : ''].filter(Boolean).join(' · ') || '—')) : ''}
        ${f && f.cd_cdo ? kv('CDO', `<span class="mono">${esc(f.cd_cdo)}</span>`) : ''}
        ${kv('Crédito no bairro', esc((f && f.faixa_credito) || r.faixa_credito_bairro || '—'))}
      </div></div>`;
  }
  // ---------- 15/11 (Ricardo: handoff objetivo, com a viabilidade e o crédito da Mari, gravado na ficha): quadro "Handoff da Mari" ----------
  // Logo abaixo do AGORA. Fechado: título + "👉 Fazer agora". Aberto: a nota inteira (a mesma do Chatwoot) e a hora.
  // Viabilidade, crédito e o "Fazer agora" da venda são refeitos com as colunas da conversa de AGORA — o crédito que chegou
  // depois do handoff já aparece. A tabela do "Fazer agora" é a mesma do n8n/mari/n07_extrair.js e da 0206 (mari_credito_gravar).
  const HO_FORMA = { BOLETO: 'boleto', CREDITO: 'cartão', DACC: 'débito em conta' };
  function handoffLinhas(cv, semPlano) {
    const vel = cv.nio_viab_velocidade ? ` até ${cv.nio_viab_velocidade}` : '';
    const dec = cv.cobertura_decisao || ({ viavel: 'viavel', sem_viabilidade: 'sem_cobertura', nao_encontrado: 'unidade_fora_lista' }[cv.nio_viab_resultado]) || null;
    const viab = { viavel: `✅ Viabilidade: VIÁVEL${vel} (portal)`, elegivel_200m: '⚠️ Viabilidade: só pelos 200 m (portal sem viabilidade, DFV com fachada viável)',
      unidade_fora_lista: '⚠️ Viabilidade: unidade fora da lista do portal', sem_cobertura: '❌ Viabilidade: SEM cobertura (portal e DFV)',
      indefinida: '❔ Viabilidade: o portal não decidiu' }[dec] || '❔ Viabilidade: não consultada';
    const fcod = (Array.isArray(cv.credito_formas) ? cv.credito_formas : []).map((f) => String(f).toUpperCase());
    const formas = fcod.map((f) => HO_FORMA[f] || f.toLowerCase());
    const cr = cv.credito_resultado || null;
    const n = Number(cv.credito_consultas || 0);
    const padrao = cv.credito_endereco === 'padrao' && /^aprovado/.test(cr || '');
    const CR = { aprovado_todas: 'APROVADO — todas as formas', aprovado_parcial: `APROVADO — ${formas.join(', ') || 'formas: ?'}`, aprovado_cartao: 'APROVADO SÓ NO CARTÃO',
      pendente: 'PENDENTE (a Nio responde em até 24 h)', negado: n >= 2 ? 'NEGADO nos 2 CPFs (titular e parente)' : 'NEGADO neste CPF',
      pedido_em_andamento: 'já existe PEDIDO NIO EM ANDAMENTO no CPF', pedido_endereco: 'já existe PEDIDO NIO EM ANDAMENTO no ENDEREÇO', nao_decidiu: 'o portal não decidiu' };
    const depois = cr && cv.credito_em && cv.handoff_em && new Date(cv.credito_em) > new Date(cv.handoff_em);
    const cred = cr ? `💳 Crédito: ${CR[cr] || cr}${padrao ? ' · ⚠ lido no endereço PADRÃO, não no do cliente' : ''}${depois ? ` · chegou depois do handoff (${NG.fmtDataHora(cv.credito_em)})` : ''}`
      : cv.credito_em ? '💳 Crédito: consulta automática em andamento' : dec !== 'viavel' ? '💳 Crédito: não consultado (a Mari só consulta depois de viável)' : '💳 Crédito: não consultado';
    const fp = cv.forma_pagamento || null;
    const fpCod = { boleto: 'BOLETO', cartao: 'CREDITO', debito: 'DACC' }[fp] || null;
    const fpTxt = { boleto: 'boleto', cartao: 'cartão', debito: 'débito em conta' }[fp] || null;
    let fazer;
    if (cv.nio_pedido_aberto === 'endereco' || cr === 'pedido_endereco') fazer = 'NÃO abrir outro pedido: já existe pedido Nio em andamento NO ENDEREÇO (vale até para outro CPF). Perguntar ao cliente de quem é; não for cancelar → Saída › Já tem pedido Nio no endereço.';
    else if (cv.nio_pedido_aberto === 'sim' || cr === 'pedido_em_andamento') fazer = 'NÃO abrir outro pedido: conferir no portal o pedido que já existe no CPF (recompra = multa R$ 500).';
    else if (dec === 'sem_cobertura') fazer = 'Conferir o CEP e o número com o cliente; se estiverem certos, encerrar pela Saída (sem cobertura).';
    else if (dec === 'elegivel_200m') fazer = 'Na Cobertura: conferir os 200 m no mapa e pedir a liberação ANTES de abrir o pedido.';
    else if (dec === 'unidade_fora_lista') fazer = 'Na Cobertura: escolher a unidade certa ou pedir o cadastro pelo formulário.';
    else if (dec !== 'viavel') fazer = 'Consultar a viabilidade (etapa Viabilidade) antes de tudo.';
    else if (padrao) fazer = 'Consultar o crédito de novo no endereço do cliente (etapa Crédito) antes de abrir o pedido.';
    else if (!cr && cv.credito_em) fazer = 'Aguardar o resultado do crédito e então abrir o pedido.';
    else if (!cr || cr === 'nao_decidiu') fazer = 'Consultar o crédito (etapa Crédito).';
    else if (cr === 'pendente') fazer = 'Aguardar a resposta da Nio (até 24 h) e avisar o cliente; não abrir o pedido antes.';
    else if (cr === 'negado_debito') fazer = 'Débito na Nio: ver no portal o valor da negociação e oferecer quitar hoje; pagou → consultar o crédito de novo e fazer o pedido. Não quis → outra pessoa da casa como titular.';
    else if (cr === 'negado') fazer = n >= 2 ? 'Ver com o cliente outra pessoa da casa como titular; sem saída, encerrar pela Saída.' : 'Oferecer outra pessoa da casa como titular (CPF do parente → 1 nova consulta).';
    else if (cr === 'aprovado_cartao' && fp !== 'cartao') fazer = 'Só o cartão foi liberado: confirmar se o cliente paga no cartão; se não, outra pessoa da casa como titular.';
    else if (cr === 'aprovado_parcial' && fpCod && !fcod.includes(fpCod)) fazer = `A forma escolhida (${fpTxt}) não foi liberada: combinar com o cliente uma das liberadas (${formas.join(', ')}).`;
    // 23/11 (L-259): sem plano escolhido não se abre pedido — a mesma trava do n8n/mari/n07_extrair.js.
    else if (semPlano) fazer = 'Combinar o plano com o cliente e gravar na ficha antes de abrir o pedido.';
    else fazer = `Abrir o pedido no portal${fpTxt ? ` no ${fpTxt}` : ''} e avisar o cliente do link da biometria que a Nio manda.`;
    return { viab, cred, fazer, dec, fpTxt };
  }
  function handoffHtml(cv) {
    // 15/11 (Ricardo: "pode fazer sim"): o quadro aparece em TODO lead com conversa da Mari — com handoff, "HANDOFF DA MARI"
    // (a nota dela); sem handoff, "RESUMO DA MARI" (viabilidade e crédito do que já foi consultado, e de quem é a vez).
    if (!cv || !ehBO()) return '';
    const tem = !!cv.handoff_briefing;
    const br = String(cv.handoff_briefing || '').trim();
    const linhas = br.split('\n').map((l) => l.trim()).filter(Boolean);
    const novo = tem && /^(🟢|🟡|⚪)/u.test(linhas[0] || '');
    const venda = cv.handoff_motivo === 'dados_completos';
    const v = d.soConversa ? null : d.v;
    // pedido já aberto (OS ou etapa adiante): o quadro vira registro — o "Fazer agora" de antes já foi feito.
    const passou = !!(v && (v.nio_os || ['2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio', '5_comissao_firme', 'saida'].includes(v.status)));
    const semPlano = !cv.plano_escolhido && !(v && (v.plano_id || v.plano_nome));
    const L = handoffLinhas(cv, semPlano);
    const salvo = (re) => (linhas.find((l) => re.test(l)) || '').trim();
    const dn = donoConversa(cv);
    const comMari = !tem && dn.tipo === 'mari';
    const nome = String((v && v.cliente_nome) || (cv.dados && cv.dados.nome) || cv.nome || cv.nome_contato || '').trim().split(/\s+/).slice(0, 2).join(' ');
    // 23/11 (Ricardo: "faz o título acompanhar o estado de agora"): na nota de venda, o título gravado na hora do handoff
    // ("falta plano", "falta cobertura") seguia igual depois de o time gravar o que faltava. O título de venda é refeito com o que
    // falta AGORA — a mesma regra do n8n/mari/n07_extrair.js: VENDA PRONTA só com cobertura viável e plano.
    const faltaAgora = [L.dec !== 'viavel' ? 'cobertura' : null, semPlano ? 'plano' : null].filter(Boolean);
    const tituloVenda = () => {
      const era = (linhas[0].match(/^(🟢 VENDA PRONTA|🟡 DADOS COLETADOS)(?: · (.*))?$/u) || [])[1];
      if (!era) return linhas[0];
      const quem = nome ? ` · ${nome}` : '';
      if (faltaAgora.length) return `🟡 DADOS COLETADOS${quem} · falta ${faltaAgora.join(' e ')}`;
      if (era === '🟢 VENDA PRONTA') return linhas[0];   // já era venda pronta e continua: fica a nota da Mari
      const pl = (v && (d.nomeCurto || v.plano_nome)) || '';   // lead sem venda: aqui só há o código do plano, que não vai para o título
      return `🟢 VENDA PRONTA${quem}${pl ? ` · ${pl}` : ''}${L.fpTxt ? ` · ${L.fpTxt}` : ''}`;
    };
    const titulo = novo ? (venda ? tituloVenda() : linhas[0]) : tem ? `Mari passou para o time · ${String(cv.handoff_motivo || 'handoff').replace(/_/g, ' ')}`
      : `${comMari ? 'Mari atendendo' : 'Sem handoff da Mari · com o time'}${nome ? ` · ${nome}` : ''}`;
    // venda (ou sem handoff com o time): viabilidade/crédito/fazer de agora; outro motivo: o "Fazer agora" que a Mari escreveu
    const fazer = comMari ? 'nada por enquanto — a Mari está conduzindo e passa para o time quando tiver os dados.'
      : (!tem || venda || !novo) ? L.fazer : (salvo(/^👉/).replace(/^👉\s*Fazer agora:\s*/, '') || L.fazer);
    // nota antiga (antes de 15/11): some o que o quadro já mostra de agora (1º PASSO, COBERTURA, DFV, CRÉDITO)
    const resto = !tem ? [] : novo ? linhas.slice(1).filter((l) => !/^(✅|⚠️ Viabilidade|❌|❔|💳|👉)/u.test(l))
      : linhas.filter((l) => !/^(1º PASSO|COBERTURA \(consulta|DFV \(pista\)|DFV:|💳 CRÉDITO)/u.test(l));
    // o alerta "sem plano escolhido" da nota some quando o plano já foi gravado (os outros alertas da linha ficam)
    const restoAgora = !(novo && venda) || semPlano ? resto
      : resto.map((l) => (/^⚠️/u.test(l) ? l.replace(/^⚠️\s*/u, '').split(' · ').filter((a) => a.trim() !== 'sem plano escolhido').join(' · ') : l))
        .map((l, i) => (/^⚠️/u.test(resto[i]) ? (l ? `⚠️ ${l}` : '') : l)).filter(Boolean);
    const aberto = !!fc.ho;
    const quando = cv.handoff_em ? NG.fmtDataHora(cv.handoff_em) : '';
    const rotulo = tem ? 'HANDOFF DA MARI' : 'RESUMO DA MARI';
    const sub = passou ? `pedido já aberto${quando ? ` · passou em ${quando}` : ''}` : `👉 ${fazer}`;
    // 15/11 noite (Ricardo): a faixa do topo saiu — o quadro abre pelo ícone robô/pessoa ao lado da caixa da mensagem,
    // por cima da conversa (fecha no X ou clicando fora).
    if (!aberto) return '';
    return `<section class="fc2-ho fc2-ho-pop on${passou || comMari ? ' passou' : ''}" aria-label="${rotulo === 'HANDOFF DA MARI' ? 'Handoff da Mari' : 'Resumo da Mari'}">
      <div class="fc2-ho-c" role="dialog" aria-label="${rotulo === 'HANDOFF DA MARI' ? 'Handoff da Mari' : 'Resumo da Mari'}"><button type="button" class="fc2-ho-x" data-f="fc2-ho" aria-label="Fechar">${IC.x}</button>
        <div class="fc2-ho-tt"><span class="fc2-ho-k">${rotulo}</span><b>${esc(titulo)}</b>${passou ? `<small>${esc(sub)}</small>` : ''}</div>
        <div class="fc2-ho-l">${esc(L.viab)}</div><div class="fc2-ho-l">${esc(L.cred)}</div>
        ${passou ? '' : `<div class="fc2-ho-l fz">👉 Fazer agora: ${esc(fazer)}</div>`}
        ${restoAgora.map((l) => `<div class="fc2-ho-l${/^⚠️/u.test(l) ? ' al' : ''}">${esc(l)}</div>`).join('')}
        <div class="fc2-ho-src">${tem ? `Passou para o time ${esc(quando)} · motivo: ${esc(String(cv.handoff_motivo || '—').replace(/_/g, ' '))} · a mesma nota foi no Chatwoot`
          : 'A Mari ainda não passou esta conversa para o time'} · viabilidade e crédito: como estão agora</div>
      </div></section>`;
  }
  // 15/11 noite (Ricardo: "coloque o conteúdo do Agora dentro do bloco que tem o nome do cliente e dê um destaque"): o AGORA
  // vai para o cabeçalho; clicar nele faz a ação da vez. Os botões (a ação, Abrir pendência, Reagendar…) viram itens do ⋯ (Agir).
  function bandHtml(tom, k, t, s, botao, chip) {
    const tpl = document.createElement('template');
    tpl.innerHTML = `${botao || ''}${chip || ''}`;
    const at = (el) => [...el.attributes].filter((x) => x.name.startsWith('data-')).map((x) => `${x.name}="${esc(x.value)}"`).join(' ');
    const rot = (el) => el.textContent.replace(/\s+/g, ' ').trim();
    const vistos = new Set();   // sem repetir (ex.: "Ações da venda" = a mesma ação) e sem o Reabrir (o ⋯ já tem)
    const bts = [...tpl.content.querySelectorAll('[data-f], [data-resolver]')].filter((el) => {
      const kk = at(el);
      if (el.dataset.f === 'reabrir' || vistos.has(kk)) return false;
      vistos.add(kk); return true;
    });
    const itens = bts.map((el) => `<button type="button" class="fc-mitem" ${at(el)}${el.title ? ` title="${esc(el.title)}"` : ''}>${esc(rot(el))}</button>`).join('');
    const pr = bts.find((el) => el.closest('.fc-ag-bts') && el.matches('.fc-ag-bt'));
    const pend = chip && /fc2-ag-pend/.test(chip) ? chip : '';   // pendência aberta / em espera: é estado, fica à vista
    const sub = [k, s].filter(Boolean).join(' · ');
    const html = `<div class="fc2-agora fc-hag ag-${tom}"${pr ? ` ${at(pr)} role="button" tabindex="0" title="${esc(`${rot(pr)} — clique para fazer`)}"` : ''} aria-label="O que fazer agora">
      <span class="fc2-ag-k">AGORA</span><div class="fc2-ag-t"><b title="${esc(t || '')}">${esc(t || '—')}</b><small title="${esc(sub)}">${esc(sub)}</small></div>${pend}${pr ? `<span class="fc-hag-bt" aria-hidden="true">${IC.seta}</span>` : ''}</div>`;
    return { html, itens };
  }
  // 15/11 noite (Ricardo: "no lugar da faixa do handoff, coloque a escada, em forma de trilha, na largura da tela toda"):
  // a escada do lead (config_lead) volta a ser a trilha do topo, como no layout de 12/11 — degraus feitos em verde, o atual
  // em amarelo, onde parou em vermelho (Saída), Pagamento no fim. Clicar num degrau abre o conteúdo dele na Jornada; o degrau
  // Instalação com OS da Nio também consulta a OS no portal (como antes). À direita: status · vez · prazo.
  const DEG_K = { atendimento: 'atend', pre_qualificado: 'atend', viabilidade: 'viab', qualificado: 'cred', instalacao: 'os', instalada: 'inst' };
  function escadaTrilha() {
    const l = d && d.lead;
    const etapas = ((d && d.leadCfg) || []).filter((x) => x.tipo === 'etapa');
    if (!l || !etapas.length) return '';
    const fora = l.destino === 'saida' || l.destino === 'teste_duplicada';
    // 19/11 (Ricardo: "Faz a escada mostrar o motivo da Saída"): o degrau vermelho dizia só o nome do degrau, e "✕ Viabilidade"
    // parecia "sem viabilidade" (Julia e Julio tinham viabilidade e saíram por outro motivo). Agora o motivo vai colado no degrau
    // onde parou ("✕ Viabilidade · Saída: Recusou"); à direita fica só o resto (volta, alerta), sem repetir o motivo.
    const E = escadaPartes(false, fora);
    const sNome = fora ? (l.saida_nome || (l.destino === 'teste_duplicada' ? 'Teste ou duplicada' : 'sem motivo')) : '';
    const sSub = fora && l.saida_sub && !String(l.saida_sub).toLowerCase().startsWith(sNome.toLowerCase()) ? l.saida_sub : '';
    const iAt = etapas.findIndex((e) => e.codigo === (fora ? l.etapa_parou || l.etapa : l.etapa));
    const deg = etapas.map((e, i) => {
      const st = l.destino === 'instalada' || i < iAt ? 'done' : i === iAt ? (fora ? 'stop' : 'now') : 'todo';
      const k = DEG_K[e.codigo] || 'atend';
      const os = e.codigo === 'instalacao' && temOsNio();
      const motivo = st === 'stop' ? `Saída: ${sNome}${sSub ? ` · ${sSub}` : ''}` : '';
      const dica = `${e.nome}${st === 'now' ? ' — o lead está aqui' : st === 'stop' ? ` — parou aqui. ${motivo}` : st === 'done' ? ' — feito' : ''}${e.ajuda ? `. ${e.ajuda}` : ''}${os ? ' Clique: consulta esta OS agora no portal da Nio (uns 15 s).' : ' Clique para ver o conteúdo deste degrau.'}`;
      return `<button type="button" class="fc-es s-${st}${fc.etapa === k && !fc.etapaX ? ' on' : ''}" data-f="fc2-deg" data-k="${k}"${os ? ' data-os="1"' : ''} title="${esc(dica)}"><i>${st === 'done' ? IC.ok : st === 'stop' ? IC.x : ''}</i>${esc(e.nome)}${motivo ? `<em class="fc-es-sai">${esc(motivo)}</em>` : ''}${os ? '<span class="fc-es-g" aria-hidden="true">⟳</span>' : ''}</button>`;
    });
    const pg = d && !d.soConversa && d.din ? d.din.estado : null;
    const stPg = pg === 'paga' ? 'done' : pg === 'estornada' ? 'stop' : pg ? 'now' : 'todo';
    deg.push(`<button type="button" class="fc-es s-${stPg}${fc.etapa === 'din' ? ' on' : ''}" data-f="fc2-deg" data-k="din" title="${esc(`Pagamento da comissão: ${pg ? (PG_TXT[pg] || pg) : 'nasce quando a Nio instala'}`)}"><i>${stPg === 'done' ? IC.ok : stPg === 'stop' ? IC.x : ''}</i>Pagamento</button>`);
    return `<section class="fc2-trilha" aria-label="Escada do lead"><span class="fc2-tri-k">ESCADA</span><div class="fc2-tri-l">${deg.join('')}</div>${E && E.info.trim() ? `<div class="fc2-tri-i">${E.info}</div>` : ''}</section>`;
  }
  // 15/11 noite (Ricardo: "A Escada e a Jornada são o mesmo conteúdo?" → "Sim"): a Escada (topo) diz ONDE o lead está; a Jornada
  // mostra O QUE foi feito, agrupada pelos degraus da Escada — cada grupo traz os passos que pertencem àquele degrau
  // (OS aberta = Pedido + Biometria). Degrau sem passo próprio (Pré-qualificado) mostra só o que ele quer dizer.
  const GRUPO_K = { atendimento: ['atend'], viabilidade: ['viab'], pre_qualificado: [], qualificado: ['cred'], instalacao: ['os', 'bio'], instalada: ['inst'] };
  const ST_TXT = { done: 'feito', now: 'o lead está aqui', stop: 'parou aqui', todo: '' };
  function jornadaGrupos(ks, itens) {
    const l = d && d.lead;
    const etapas = ((d && d.leadCfg) || []).filter((x) => x.tipo === 'etapa');
    if (!l || !etapas.length) return '';
    const fora = l.destino === 'saida' || l.destino === 'teste_duplicada';
    const iAt = etapas.findIndex((e) => e.codigo === (fora ? l.etapa_parou || l.etapa : l.etapa));
    const html = Object.fromEntries(ks.map((k, i) => [k, itens[i]]));
    const usados = new Set();
    const pg = d && !d.soConversa && d.din ? d.din.estado : null;
    const grupos = etapas.map((e, i) => ({ k: e.codigo, nome: e.nome, ajuda: e.ajuda, ks: GRUPO_K[e.codigo] || [],
      st: l.destino === 'instalada' || i < iAt ? 'done' : i === iAt ? (fora ? 'stop' : 'now') : 'todo' }));
    grupos.push({ k: 'pagamento', nome: 'Pagamento', ks: ['din'], st: pg === 'paga' ? 'done' : pg === 'estornada' ? 'stop' : pg ? 'now' : 'todo' });
    const out = grupos.map((g) => {
      const corpo = g.ks.filter((k) => html[k]).map((k) => { usados.add(k); return html[k]; }).join('');
      return `<div class="fc2-grp g-${g.st}" data-grp="${esc(g.k)}"><div class="fc2-grp-h"><span>${esc(g.nome)}</span>${ST_TXT[g.st] ? `<small>${esc(ST_TXT[g.st])}</small>` : ''}</div>
        ${corpo || `<div class="fc2-grp-v" title="${esc(g.ajuda || '')}">${esc(g.ajuda || 'sem passo próprio')}</div>`}</div>`;
    });
    const resto = ks.filter((k) => !usados.has(k) && html[k]).map((k) => html[k]).join('');
    return out.join('') + (resto ? `<div class="fc2-grp g-todo"><div class="fc2-grp-h"><span>Outros</span></div>${resto}</div>` : '');
  }
  // 20/11 (Ricardo: "as 7 etapas abram sempre recolhidas e distribuídas por todo o card da jornada, com a mesma largura. E ao clicar
  // na etapa, ela se expande do tamanho todo do bloco da jornada… as etapas podem ter as principais informações sem precisar clicar"):
  // as etapas ficam lado a lado, em colunas iguais (fc2-jl), cada uma com o status e o resumo do que importa (crédito, viabilidade,
  // biometria, OS, agenda). Nenhuma abre sozinha. Clicada, o detalhe cobre o bloco todo (fc2-jl-ab), com "← Jornada" para voltar.
  // Em tela estreita (≤ 900 px) as colunas viram a lista de antes, uma embaixo da outra.
  function resumoEtapa(k) {
    const v = d && !d.soConversa ? d.v : null;
    const c = d && d.soConversa ? (d.conv || {}) : null;
    const dt = (x) => (x ? NG.fmtData(x) : null);
    if (k === 'viab') {
      const o = v || c || {};
      return [o.nio_viab_velocidade ? `até ${o.nio_viab_velocidade}` : null, o.nio_viab_em ? `lida ${dt(o.nio_viab_em)}` : null];
    }
    if (k === 'cred') {
      if (c) return [c.credito_resultado ? (CRED_ROT[c.credito_resultado] || c.credito_resultado) : null, c.credito_em ? `lido ${dt(c.credito_em)}` : null];
      return [v.credito_em ? `gravado ${dt(v.credito_em)}` : null, v.forma_pagamento ? `pagamento: ${(FORMAS[v.forma_pagamento] || v.forma_pagamento).toLowerCase()}` : null];
    }
    if (k === 'os' && v) return [v.nio_os_em ? `aberta ${dt(v.nio_os_em)}` : null, v.nio_os && v.forma_pagamento ? `pagamento: ${(FORMAS[v.forma_pagamento] || v.forma_pagamento).toLowerCase()}` : null];
    return [];
  }
  // 20/11 (Ricardo: "dá uma organizada nas informações e 'colorida' nos cards que se abrem quando se clica num evento da trilha,
  // padronizando-os"): todo card de etapa sai no mesmo molde — "O que se sabe" (as linhas de dado num painel, o mapa da Nio, a
  // fonte) e "O que fazer" (o robô, os avisos, os botões) —, com a cor do estado. Feito sobre o HTML de cada etapa, sem mudar o que
  // cada uma mostra: os botões continuam os mesmos (data-f), só mudam de lugar.
  const ACAO_SEL = '.fc-op, .fc-op-bts, .fc-aviso, .fc2-det-bts, form, .fc-naovale, .fc-cb';
  function organizarDet(html) {
    const tpl = document.createElement('template');
    tpl.innerHTML = html || '';
    const base = tpl.content.querySelector('.fc-pop') || tpl.content;
    const filhos = [...base.childNodes].filter((n) => n.nodeType === 1 || String(n.textContent || '').trim());
    const info = [], acao = [];
    filhos.forEach((n) => {
      if (n.nodeType === 1 && n.classList.contains('fc-pop-h')) return;
      if (n.nodeType === 1 && (n.matches(ACAO_SEL) || n.querySelector('button, select, input'))) acao.push(n); else info.push(n);
    });
    const html1 = (ns) => ns.map((n) => (n.nodeType === 1 ? n.outerHTML : `<span>${esc(n.textContent.trim())}</span>`)).join('');
    // as linhas de dado (fc-dr) seguidas viram um painel; o resto (mapa, fonte, notas) segue embaixo
    let infoHtml = '', kv = [];
    const solta = () => { if (kv.length) { infoHtml += `<div class="fc2-dc-kv">${html1(kv)}</div>`; kv = []; } };
    info.forEach((n) => { if (n.nodeType === 1 && n.classList.contains('fc-dr')) kv.push(n); else { solta(); infoHtml += html1([n]); } });
    solta();
    const acaoHtml = html1(acao);
    if (!infoHtml && !acaoHtml) return html || '';
    return `<div class="fc2-dc${infoHtml && acaoHtml ? '' : ' so1'}">${infoHtml ? `<section class="fc2-dc-info"><h3>O que se sabe</h3>${infoHtml}</section>` : ''}${acaoHtml ? `<section class="fc2-dc-acao"><h3>O que fazer</h3>${acaoHtml}</section>` : ''}</div>`;
  }
  // 22/11 (Ricardo): os dados que a Mari já coletou, numa linha estreita logo abaixo da Jornada, sempre à vista (lead e venda).
  function coletaHtml(q) {
    const its = q && Array.isArray(q.itens) ? q.itens.filter((x) => x.obrigatorio !== false) : [];
    if (!its.length) return '';
    const CL = { validado: 'ok', coletado: 'meio', vazio: 'no' };
    return `<div class="fc2-coleta" aria-label="Dados coletados pela Mari"><b>Dados ${esc(q.itens_validados ?? 0)}/${esc(q.itens_total ?? 0)}</b>${its.map((it) => `<span class="f-item ${CL[it.estado] || 'no'}" title="${it.estado === 'validado' ? 'confirmado' : it.estado === 'vazio' ? 'falta' : 'coletado, falta confirmar'}">${it.estado === 'validado' ? '✓' : it.estado === 'vazio' ? '○' : '◐'} ${esc(it.nome)}</span>`).join('')}</div>`;
  }
  function jornadaHtml(passos, at) {
    const L = trilhaPassos(passos);
    const aberta = fc.etapa || null;
    const icone = (st) => (st === 'done' ? IC.ok : st === 'now' ? '<span class="fc-rdot"></span>' : st === 'wait' ? IC.pausa : st === 'run' ? IC.gira : st === 'warn' ? ICL.alerta : st === 'fail' ? IC.x : '');
    let detAberto = '';
    const linha = (k, nome, sub, st0, det, atual) => {
      const on = aberta === k;
      const subT = sub || '—';
      const info = resumoEtapa(k).filter((x) => x && !subT.toLowerCase().includes(String(x).toLowerCase()));
      const st = atual && st0 === 'wait' ? 'wait atual' : st0;   // 10/12: a etapa da vez que está esperando fica amarela (classe "atual")
      if (on) {
        detAberto = `<div class="fc2-jl-ab s-${st}"><div class="fc2-jl-abh"><button type="button" class="fc2-jl-volta" data-f="fc2-et" data-k="${k}" data-on="1" title="Voltar para as etapas">${IC.voltar}Jornada</button>
          <span class="fc2-et-ic">${icone(st0)}</span><b>${esc(nome)}</b><small title="${esc(subT)}">${esc(subT)}</small><span class="fc-sp"></span>
          <button type="button" class="fc-x" data-f="fc2-et" data-k="${k}" data-on="1" aria-label="Fechar a etapa">${IC.x}</button></div>
          <div class="fc2-det">${det ? (det.includes('fc-vf2-raiz') ? det : organizarDet(det)) : `<span class="apagado">${esc(subT)}</span>`}</div></div>`;
      }
      return `<div class="fc2-et s-${st}${on ? ' on' : ''}"><button type="button" class="fc2-et-b" data-f="fc2-et" data-k="${k}" data-on="${on ? 1 : 0}" aria-expanded="${on}">
        <span class="fc2-et-ic">${icone(st0)}</span><span class="fc2-et-t"><b>${esc(nome)}</b><small title="${esc(subT)}">${esc(subT)}</small>${info.map((x) => `<em>${esc(x)}</em>`).join('')}</span><span class="fc2-et-sx">${IC.baixo}</span></button></div>`;
    };
    // 10/12 (0521): o Atendimento segue a Escada — amarelo enquanto o lead está nele, vermelho se parou nele (Saída), feito depois.
    const pos = escadaPos();
    const atSt = !pos ? at.st : pos.ord === 1 ? (pos.fora ? 'fail' : 'now') : 'done';
    const itens = [linha('atend', 'Atendimento', pos && pos.ord === 1 && pos.fora ? `${at.d ? `${at.d} · ` : ''}parou aqui · Saída` : at.d, atSt, at.det)];
    L.forEach((x) => {
      const o = fc.op[x.k] && fc.op[x.k].estado === 'rodando';
      const st = o ? 'run' : (x.k === 'viab' && at.ruaConferir ? 'warn' : x.parouAqui ? 'fail' : x.st);
      const ANTES = { viab: pos && pos.ord === 1 ? 'depois do CEP do cliente' : 'consultar o endereço no portal', cred: 'depois da viabilidade', os: 'depois do crédito aprovado', bio: 'a Nio manda o link quando a OS abre', inst: 'agendada depois da biometria' };
      const sub = x.d && x.d !== '—' ? x.d : (ANTES[x.k] || '—');
      itens.push(linha(x.k, x.nome, o ? 'consultando o portal…' : (x.k === 'viab' && at.ruaConferir ? 'conferir: o portal consultou outra rua' : sub), st, etapaDetalhe(x), x.atual && !o));
    });
    const din = d && !d.soConversa ? d.din : null;
    const v = d && !d.soConversa ? d.v : null;
    const dinSub = din ? `${DIN_ROT[din.estado] || din.estado}${ehBO() && din.previsto_total != null ? ` · ${NG.fmtMoeda(din.previsto_total)}` : ''}`
      : v && v.status === 'saida' ? 'fora da jornada — sem comissão' : `${ehBO() && v && v.comissao_prevista != null ? `${NG.fmtMoeda(v.comissao_prevista)} previstos · ` : ''}nasce na instalação`;
    itens.push(linha('din', 'Pagamento da comissão', dinSub, din ? (din.estado === 'paga' ? 'done' : din.estado === 'estornada' ? 'warn' : 'wait') : 'todo', din ? dinDet() : ''));
    const ind = fc.ind;
    if (ind && (ind.pos || ind.minhas.length)) {
      const M = ind.minhas;
      const inst = M.filter((x) => ['aguarda_nio', 'aguarda_prazo', 'falta_pix', 'a_pagar', 'pago'].includes(x.situacao)).length;
      const aPagar = M.filter((x) => ['falta_pix', 'a_pagar'].includes(x.situacao)).reduce((t, x) => t + Number(x.premio_valor || 0), 0);
      const po = ind.pos;
      const sub = M.length ? `${M.length} indicado${M.length > 1 ? 's' : ''}${inst ? ` · ${inst} instal${inst > 1 ? 'aram' : 'ou'}` : ''}${aPagar ? ` · ${NG.fmtMoeda(aPagar)} de Pix a pagar` : ''}`
        : !po ? '—' : po.estado === 'agendada' ? 'a Mari agradece e pede indicação depois da instalação' : po.estado === 'insatisfeito' ? 'cliente teve problema: sem pedido de indicação'
        : po.pediu_em ? 'a Mari pediu indicação · ninguém indicado ainda' : 'aguardando o cliente dizer se deu tudo certo';
      const det = M.length ? M.map((x) => `<div class="fc-dr"><span>${esc(x.indicado_cliente_nome || x.indicado_nome || 'sem nome')}</span><b>${esc(IND_SIT[x.situacao] || x.situacao)}${x.venda_id || x.conversa_id ? ` · <a href="#${x.venda_id ? `venda=${esc(x.venda_id)}` : `conversa=${esc(x.conversa_id)}`}">abrir</a>` : ''}</b></div>`).join('')
        + '<span class="fc-src">Pix pago à mão pelo Ricardo · a tela Pagamentos mostra e registra</span>'
        : `<span class="apagado">${esc(sub)}. Quem o cliente indicar aparece aqui, com o que virou.</span>`;
      itens.push(linha('ind', 'Indicações', sub, inst ? 'done' : M.length || (po && po.pediu_em) ? 'now' : 'todo', det));
    }
    const feitas = L.filter((x) => x.st === 'done').length + (atSt === 'done' ? 1 : 0) + (din && din.estado === 'paga' ? 1 : 0);
    return { html: `<div class="fc2-lista fc2-jl${detAberto ? ' fc2-jl-on' : ''}" style="--n:${itens.length}">${itens.join('')}</div>${detAberto}`, feitas, total: L.length + 2, aberta: !!detAberto };
  }
  // Uma linha de dado: rótulo · valor (ou "falta" em amarelo) · cadeado/lápis · copiar.
  const dl = (rot, val, o = {}) => `<div class="fc2-f"><span class="fc2-fk">${esc(rot)}</span><span class="fc2-fv${val ? '' : ' falta'}${o.mono ? ' mono' : ''}" title="${esc(val || o.falta || 'falta')}">${esc(val || o.falta || 'falta')}</span>
    ${o.trava ? `<span class="fc2-tr" title="${esc(o.trava)}">${ICL.cadeado}</span>` : '<span></span>'}${val && o.cp !== false ? btCopiar(o.cpv || val, rot) : '<span></span>'}</div>`;
  const dlNio = () => { const t = dfvNioTxt(); return t ? `<div class="fc2-f"><span class="fc2-fk">Nio no endereço</span><span class="fc2-fv${dfvRisco() ? ' risco' : ''}" title="${esc(`${t} (mapa da Nio, DFV)`)}">${esc(t)}</span><span></span><span></span></div>` : ''; };
  const grupoH = (g, tit, pode, extra = '') => `<div class="fc2-sec"><span>${esc(tit)}</span>${extra}<span class="fc-sp"></span>${pode ? `<button type="button" class="fc2-ed" data-f="fc2-ed" data-g="${g}" aria-label="Corrigir ${esc(tit.toLowerCase())}">${ICL.lapis}corrigir</button>` : ''}</div>`;
  const inp = (rot, nome, val, o = {}) => `<label class="fc2-in${o.full ? ' full' : ''}"><span>${esc(rot)}</span><input name="${nome}" value="${esc(val || '')}"${o.tipo ? ` type="${o.tipo}"` : ''}${o.mode ? ` inputmode="${o.mode}"` : ''}${o.lista ? ` list="${o.lista}"` : ''}${o.ph ? ` placeholder="${esc(o.ph)}"` : ''}${o.auto ? ' autofocus' : ''}></label>`;
  const formBts = (rot) => `<div class="fc2-fbts"><button type="button" class="btn btn-sm" data-f="fc2-ed-x">Cancelar</button><button type="submit" class="btn btn-sm btn-acc fc2-salvar">${esc(rot)}</button></div>`;
  function dadosLeadHtml(c, P) {
    const x = convDados(c);
    const vc = c.endereco_cep || {};
    const pode = ehBO() && !P.silenciada;
    const plEsc = c.plano_escolhido ? (planosCache || []).find((pl) => pl.codigo === c.plano_escolhido) : null;
    const cartaoMenor = plEsc && plEsc.preco_cartao != null && Number(plEsc.preco_cartao) < Number(plEsc.preco);
    const planoNome = plEsc
      ? `${plEsc.nome_curto || plEsc.nome}${/nfid/.test(plEsc.variante || '') ? ' (sem fidelidade)' : ''} · ${c.forma_pagamento === 'cartao' && cartaoMenor ? `${NG.fmtMoeda(plEsc.preco_cartao)} no cartão` : NG.fmtMoeda(plEsc.preco)}${cartaoMenor && c.forma_pagamento !== 'cartao' ? ` (${NG.fmtMoeda(plEsc.preco_cartao)} no cartão)` : ''}`
      : (P.q.plano_nome || c.plano_escolhido);
    const forma = c.forma_pagamento ? (FORMAS[c.forma_pagamento] || c.forma_pagamento) : null;
    let n = 0;
    const conta = (v) => { if (!v) n += 1; return v; };
    const g = (id, tit, linhas, form) => `${grupoH(id, tit, pode && fc.edG !== id)}${fc.edG === id ? form : linhas}`;
    // 22/11 (caso L-219, Ricardo: "Corrige o nome do WhatsApp na ficha do lead"): o nome do perfil do WhatsApp aparecia como se
    // fosse o nome do titular já gravado ("nome salvo" na tela, vazio no banco). Agora: sem nome gravado = "falta", com o do
    // WhatsApp ao lado só como pista; o campo do formulário nasce vazio (a pista vai no placeholder).
    const nomeFalta = c.nome_contato ? `falta — no WhatsApp: ${c.nome_contato}` : 'falta — nome completo do titular';
    const contato = g('contato', 'Contato', dl('Nome do titular', conta(x.nome), { falta: nomeFalta }) + dl(NG.soDigitos(x.cpf || '').length === 14 ? 'CNPJ' : 'CPF', conta(x.cpf ? fmtDoc(x.cpf) : null), { mono: true, falta: 'falta — a Mari ainda não pediu', cpv: x.cpf })
      + (x.cpf_socio ? dl('CPF do sócio', fmtDoc(x.cpf_socio), { mono: true, cpv: x.cpf_socio }) : '')
      + dl('WhatsApp', c.telefone ? fmtTel(c.telefone) : null, { mono: true }) + dl('E-mail', conta(x.email)),
      `<form class="fc2-form" data-form="lead_corr" data-g="contato" novalidate>${inp('Nome completo do titular (como na Receita)', 'nome', x.nome, { full: true, auto: true, ph: c.nome_contato ? `no WhatsApp: ${c.nome_contato}` : '' })}${inp('CPF ou CNPJ', 'cpf', x.cpf ? fmtDoc(x.cpf) : '', { mode: 'numeric' })}${inp('E-mail', 'email', x.email, { tipo: 'email' })}
        <span class="fc2-nota">O WhatsApp é a própria conversa: não se troca aqui.</span>${formBts('Salvar')}</form>`);
    const ruas = [...new Set([convLogr(c), vc.logradouro].filter(Boolean))];
    const endereco = g('endereco', 'Endereço de instalação', dl('CEP', convCep(c) ? `${convCep(c)}${c.cidade ? ` · ${c.cidade}${c.uf ? `/${c.uf}` : ''}` : ''}` : conta(null), { mono: true, cpv: c.cep })
      + dl('Rua e número', conta(convRua(c))) + dl('Complemento', convComp(c), { falta: 'não informado' }) + dl('Bairro', vc.bairro, { falta: '—' }) + dl('Referência', x.referencia, { falta: 'falta (o portal exige)' })
      + dlNio(),
      `<form class="fc2-form" data-form="lead_corr" data-g="endereco" novalidate>${inp('CEP', 'cep', convCep(c) || '', { mode: 'numeric', auto: true })}${inp('Número', 'numero', c.numero)}
        ${inp('Rua', 'rua', convLogr(c), { full: true, lista: 'fc2-ruas', ph: 'a rua que o cliente confirmou' })}<datalist id="fc2-ruas">${ruas.map((r) => `<option value="${esc(r)}"></option>`).join('')}</datalist>
        ${inp('Complemento', 'complemento', c.complemento, { ph: 'Apto, bloco, casa A…' })}${inp('Referência', 'referencia', x.referencia)}
        <span class="fc2-nota">Salvar refaz a viabilidade sozinho (fila da Mari, até 2 min) e fica no histórico com o seu nome.</span>${formBts('Salvar e consultar')}</form>`);
    // 16/11 (Ricardo, caso Lígia): a lista vinha com Varejo, Empresas e "sem fidelidade" misturados (nomes repetidos) e sem o
    // valor do cartão. Agora: só o segmento do lead (varejo/empresas), por preço, com fidelidade primeiro e sem fidelidade à parte.
    const segLead = c.segmento === 'empresas' ? 'empresas' : 'varejo';
    const planos = (planosCache || []).filter((pl) => pl.codigo && (!c.cluster || pl.cluster === c.cluster) && (!pl.portfolio || pl.portfolio === segLead))
      .sort((a, b) => Number(a.preco) - Number(b.preco));
    const semFid = (pl) => /nfid/.test(pl.variante || '');
    const optPlano = (pl) => `<option value="${esc(pl.codigo)}"${pl.codigo === c.plano_escolhido ? ' selected' : ''}>${esc(pl.nome_curto || pl.nome)} · ${esc(NG.fmtMoeda(pl.preco))}${pl.preco_cartao != null && Number(pl.preco_cartao) < Number(pl.preco) ? ` · ${esc(NG.fmtMoeda(pl.preco_cartao))} no cartão` : ''}</option>`;
    const grupoPlanos = (rot, lista) => (lista.length ? `<optgroup label="${esc(rot)}">${lista.map(optPlano).join('')}</optgroup>` : '');
    const opcoesPlano = grupoPlanos('Com fidelidade', planos.filter((pl) => !semFid(pl))) + grupoPlanos('Sem fidelidade (taxa à vista na 1ª fatura)', planos.filter(semFid));
    const oferta = g('oferta', 'O que o cliente quer', dl('Plano', planoNome, { falta: 'não escolheu' }) + dl('Pagamento', conta(forma), { falta: 'falta escolher (boleto, cartão ou débito)', cp: false })
      + dl('Instalação', c.instalacao_preferencia, { falta: 'sem preferência', cp: false }) + dl('Operadora atual', x.operadora_atual, { falta: '—', cp: false }),
      `<form class="fc2-form" data-form="lead_corr" data-g="oferta" novalidate>
        <label class="fc2-in full"><span>Plano (tabela vigente${c.cluster ? `, faixa ${esc(c.cluster)}` : ''})</span><select name="plano"><option value="">— não escolheu —</option>${opcoesPlano}</select></label>
        <label class="fc2-in"><span>Pagamento</span><select name="forma"><option value="">— falta escolher —</option>${Object.entries(FORMAS).map(([k, tx]) => `<option value="${k}"${k === c.forma_pagamento ? ' selected' : ''}>${esc(tx)}</option>`).join('')}</select></label>
        ${inp('Instalação (preferência)', 'instalacao', c.instalacao_preferencia, { ph: 'manhã, tarde…' })}${formBts('Salvar')}</form>`);
    return { html: `${contato}${endereco}${oferta}`, faltam: n };
  }
  function dadosVendaHtml(v) {
    const bo = ehBO();
    const naNio = !!(v.nio_os || v.nio_pedido);
    const trava = naNio ? 'Já foi para a Nio no pedido: corrija também no portal' : '';
    const editavel = bo && v.status !== 'saida';
    const endEditavel = editavel && !naNio;
    const pl = (d.planos || []).find((x) => x.id === v.plano_id);
    const valorAd = d.adics.reduce((s, a) => s + Number((a.config_adicionais || {}).preco || 0) * a.qtd, 0);
    const plano = [d.nomeCurto || v.plano_nome, v.valor_mensal != null ? `${NG.fmtMoeda(Number(v.valor_mensal) + valorAd)}/mês` : null].filter(Boolean).join(' · ');
    const inst = v.instalado_em ? `instalada ${NG.fmtData(v.instalado_em)}` : v.instalacao_agendada_para ? `${dataCurta(v.instalacao_agendada_para)} · ${periodoTxt(v)}` : (v.instalacao_preferencia ? `prefere ${v.instalacao_preferencia}` : null);
    let n = 0;
    const conta = (x) => { if (!x) n += 1; return x; };
    const contato = `${grupoH('contato', 'Contato', editavel)}${v.contato_nome ? `${dl('Titular', v.cliente_nome, { trava })}${dl('Contato', `${v.contato_nome}${v.contato_relacao ? ` · ${v.contato_relacao} do titular` : ''}`, { cp: false })}` : dl('Nome', v.cliente_nome, { trava })}${dl('CPF/CNPJ', conta(v.cliente_cpf_cnpj ? fmtDoc(v.cliente_cpf_cnpj) : null), { mono: true, trava, cpv: v.cliente_cpf_cnpj })}${ehEmpresa(v) ? dl('CPF do sócio', conta(v.cliente_cpf_socio ? fmtDoc(v.cliente_cpf_socio) : null), { mono: true, falta: 'falta (o portal pede)', cpv: v.cliente_cpf_socio }) : ''}${faltaCnpj(v) && editavel ? btCnpj(v) : ''}
      ${dl('WhatsApp', v.cliente_whatsapp ? fmtTel(v.cliente_whatsapp) : null, { mono: true })}${dl('E-mail', conta(v.cliente_email))}`;
    const endLinhas = `${dl('CEP', v.cep ? `${NG.fmtCep(v.cep)}${v.cidade ? ` · ${v.cidade}${v.uf ? `/${v.uf}` : ''}` : ''}` : conta(null), { mono: true, trava, cpv: v.cep })}${dl('Rua e número', conta([v.logradouro, v.numero].filter(Boolean).join(', ')), { trava })}
      ${dl('Complemento', v.complemento, { falta: 'não informado', trava })}${dl('Bairro', v.bairro, { falta: '—' })}${dl('Referência', conta(v.ponto_referencia), { falta: 'falta (o portal exige)' })}${dlNio()}`;
    const endForm = `<form class="fc2-form" data-form="venda_end" novalidate>${inp('CEP', 'cep', v.cep ? NG.fmtCep(v.cep) : '', { mode: 'numeric', auto: true })}${inp('Número', 'numero', v.numero)}
      ${inp('Rua', 'logradouro', v.logradouro, { full: true })}${inp('Complemento', 'complemento', v.complemento)}${inp('Bairro', 'bairro', v.bairro)}${inp('Referência', 'referencia', v.ponto_referencia, { full: true })}
      <span class="fc2-nota">Mudar CEP, rua, número ou complemento apaga a viabilidade gravada: consulte de novo na etapa Viabilidade.</span>${formBts('Salvar')}</form>`;
    const endereco = `${grupoH('endereco', 'Endereço de instalação', endEditavel && fc.edG !== 'endereco', naNio ? `<span class="fc2-tr" title="${esc(trava)}">${ICL.cadeado}</span>` : '')}${fc.edG === 'endereco' ? endForm : endLinhas}`;
    const venda = `${grupoH('venda', 'Venda', editavel)}${dl('Plano', conta(plano), { cp: false })}${dl('Pagamento', conta(v.forma_pagamento ? `${FORMAS[v.forma_pagamento] || v.forma_pagamento}${v.vencimento_dia ? ` · vence dia ${v.vencimento_dia}` : ''}` : null), { cp: false })}
      ${dl('Instalação', inst, { falta: 'sem data', cp: false })}${pl === undefined && false ? '' : ''}`;
    return { html: `${contato}${endereco}${venda}`, faltam: n };
  }
  function confOver(v) {
    if (!fc.conf) return '';
    const cf = conferencias(v);
    return `<div class="fc-cards-over" role="dialog" aria-label="Conferências do contrato"><div class="fc-card-h"><h3>Conferências do contrato</h3><span class="fc-sp"></span><button type="button" class="fc-x" data-f="fc-conf" aria-label="Fechar">${IC.x}</button></div>
      <div class="fc-full"><div class="fc-conf-intro">É o que evita estorno e multa.</div>${cf.map(([k, rot, val, onde]) => `<div class="fc-cf">
        <span class="fc-cf-ic ${val === true ? 'ok' : val === false ? 'bad' : ''}">${val === true ? IC.ok : val === false ? IC.x : ''}</span>
        <span>${esc(rot)}<small>${val === true ? 'conferido' : val === false ? 'não passou — ver antes de seguir' : 'não verificado'}</small></span>
        ${val === true ? '<span></span>' : `<button type="button" class="btn btn-sm" data-f="fc-conferir" data-onde="${onde}" data-c="${k}">Conferir</button>`}</div>`).join('')}</div></div>`;
  }
  function renderCheia() {
    const vivo = raiz.querySelector('.fc-conv-host > .cvp-raiz');
    const focoAntes = document.activeElement;
    const devolverRolagem = guardarRolagemConv(vivo);
    const conv = !!d.soConversa;
    const cv = conv ? d.conv : d.convInfo;
    const dn = donoConversa(cv);
    const ehAdmin = (NG.usuario || {}).perfil === 'admin';
    let cab, trilha, agora, cards, over = '';
    let band = '', jor = null, dad = null, overs = '', coleta = '';   // ficha nova (14/11)
    let agBts = '';   // 17/11 (passo 6): os botões do passo, à vista no card Agora
    if (!conv) {
      const v = d.v;
      const pr = NG.proximoPasso(v, (d.contatos[0] || {}).em);
      if (!abertos) abertos = new Set();
      const p = passoPartes(v, pr);
      const etapa = d.jor ? d.jor.etapa : (NG.etapaDe(v).n || 0);
      document.title = tituloCom(v.cliente_nome);
      const atual = NG.etapaDe(v).id;
      // 15/11 noite (Ricardo: "organize os itens dos 3 pontinhos"): Agir (vem do AGORA e do topo) · Mover para · Ver em · Copiar e conferir
      const menu = `<!--MENU-AG-->${ehAdmin ? `<div class="fc-mlab">Mover para</div><div class="fc-mrow">${DESTINOS.filter(([st]) => NG.etapaDe(st).id !== atual).map(([st, n]) => `<button type="button" class="fc-mchip" data-f="mover" data-st="${st}">${esc(n)}</button>`).join('')}</div>` : ''}
        ${ehBO() && v.status !== 'saida' && !v.instalado_em ? `<div class="fc-mlab">Titular e portal</div><button type="button" class="fc-mitem" data-f="trocar-titular">Trocar o titular (CPF de parente)</button><button type="button" class="fc-mitem" data-f="gravar-cnpj" title="Pedido de empresa: CNPJ, CPF do sócio e tipo">Gravar CNPJ (empresa)</button><button type="button" class="fc-mitem" data-f="gravar-interesse">${v.nio_interesse ? `Interesse do portal · ${esc(v.nio_interesse)}` : 'Gravar o Interesse do portal'}</button><button type="button" class="fc-mitem" data-f="bio-ler">Consultar a biometria no GED360</button>` : ''}
        ${ehBO() && v.status !== 'saida' && !v.parceiro_indevida ? `<div class="fc-mlab">Parceiro PAP</div><button type="button" class="fc-mitem" data-f="trocar-parceiro" title="Venda que é de um parceiro PAP: passa para ele (ou troca o parceiro), com motivo">${v.origem === 'parceiro_pap' ? `Trocar parceiro (hoje: ${esc(v.parceiro_nome || '—')})` : 'É de parceiro…'}</button>` : ''}   <!-- 0495 -->
        <div class="fc-mlab">Ver em</div>
        ${d.conversaId ? `<a class="fc-mitem" href="mari.html?conversa=${esc(d.conversaId)}">Tela Mari</a>` : ''}
        <a class="fc-mitem" href="vendas.html?vista=quadro&amp;etapa=${esc(atual)}">Funil (Quadro)</a>
        <a class="fc-mitem" href="venda.html?id=${esc(v.id)}" target="_blank" rel="noopener">Página cheia ↗</a>
        ${d.chatwoot ? `<a class="fc-mitem" href="${esc(d.chatwoot)}" target="_blank" rel="noopener">Chatwoot ↗</a>` : ''}
        <div class="fc-mlab">Copiar e conferir</div>
        ${v.cliente_whatsapp ? '<button type="button" class="fc-mitem" data-f="copiar-tel">Copiar telefone</button>' : ''}${auditarItem()}`;
      const ref = v.origem_ref && !/^mari:/i.test(v.origem_ref) ? ` · ${v.origem_ref}` : '';
      const meta = [[d.nomeCurto || v.plano_nome, v.valor_mensal != null && Number(v.valor_mensal) ? NG.fmtMoeda(v.valor_mensal) : null, v.forma_pagamento ? FORMA_TXT[v.forma_pagamento] || v.forma_pagamento : null].filter(Boolean).join(' · '),
        v.contato_nome ? `contato: ${NG.primeiroNome(v.contato_nome)}${v.contato_relacao ? ` (${v.contato_relacao})` : ''}` : null,
        v.bairro, v.cidade, NG.origemTxt(v) + ref].filter(Boolean).map(esc).join(' · ') + seloMeta(d.meta);   // 0186: selo Meta
      // 17/11 (passo 6, Ricardo): cabeçalho em 3 linhas — nome grande · CPF e OS (copiar) e origem · plano, valor e cidade-UF.
      // O AGORA saiu do topo: virou o card no alto da Jornada. "Conversa com" fica na Jornada (degrau Atendimento) e no card.
      void meta;
      const l3V = [d.nomeCurto || v.plano_nome, v.valor_mensal != null && Number(v.valor_mensal) ? `${NG.fmtMoeda(v.valor_mensal)}/mês` : null,
        [v.cidade, v.uf].filter(Boolean).join('-')].filter(Boolean).map(esc).join(' · ') + seloNio(v) + seloFatura(d.faturas) + seloMeta(d.meta);
      cab = cabCheia(v.cliente_nome, `${chipCopia(docTam(v) === 14 ? 'CNPJ' : 'CPF', v.cliente_cpf_cnpj ? fmtDoc(v.cliente_cpf_cnpj) : '')}${chipCopia('OS', v.nio_os, 'os')}${chipSA(v)}<span class="fc-orig">Origem: <b>${esc(NG.origemTxt(v) + ref)}</b></span>`,
        l3V || 'plano: não escolheu', menu);
      trilha = trilhasHtml();
      const E = escadaPartes(true);
      const tom = p.alertaConv ? 'now' : TOM[p.nivel] || 'mute';
      const k = p.alertaConv ? 'Agora · conversa' : `${NIVEL_K[p.nivel] || 'Próximo passo'}${E ? '' : etapa ? ` · ${d.jor ? d.jor.etapa_nome : NG.etapaDe(v).nome}` : ''}`;
      const t = etapa === 0 ? `Saída · ${v.motivo_saida || 'sem motivo'}` : p.alertaConv ? p.jReal.o_que_fazer : p.texto;
      const s = etapa === 0 ? (v.interesse_futuro_em ? `Volta em ${NG.fmtDiaISO(v.interesse_futuro_em)}` : '') : p.alertaConv ? `Depois: ${p.texto || '—'}`
        : feitoUltimo ? feitoUltimo.resumo : p.nota || (p.sozinho ? `O NIOGEN faz sozinho: ${p.sozinho}` : '');
      const responder = p.alertaConv && p.jReal.botao === 'responder' && d.conversaId;
      const rot = responder ? 'Responder' : p.temAcao && p.rotuloAcao ? p.rotuloAcao : p.temAcao ? 'Fazer' : 'Ações';
      const botao = `<div class="fc-ag-bts"><button type="button" class="btn${responder || (p.temAcao && ['now', 'today'].includes(tom)) ? ' btn-acc' : ''} fc-ag-bt" data-f="${responder ? 'conversa' : 'fc-passo'}">${esc(rot.length > 26 ? 'Fazer' : rot)}${IC.seta}</button>
        ${responder ? '<button type="button" class="fc-link" data-f="fc-passo" title="Próximo passo da venda e atalhos (pendência, devolver para a Mari, saída…)">Ações da venda</button>' : ''}${E ? E.reabrir : ''}</div>`;
      agora = `<div class="fc-agora-w">${agoraHtml(tom, k, t, s, botao, pendLinha(v), E ? E.info : '')}${pendOver()}</div>`;
      cards = `<div class="fc-cards">${cardsVenda(v)}${verTudo(v)}${passoOver(v, p)}${etapaOver(passosVenda(v))}</div>`;
      agBts = botoesDoPasso(`${E && E.reabrir ? E.reabrir : ''}${p.alertaConv ? p.corpoConv || '' : ''}${p.corpo || ''}`);   // em Saída, Reabrir vem 1º
      const pe = d.pend;
      const chipV = pe ? `<button type="button" class="fc2-ag-pend" data-f="fc-pend" title="${esc([pe.nome, pe.descricao].filter(Boolean).join(' · '))}">${IC.pausa}pendência · revisar ${esc(pe.diaTxt)}</button>`
        : (ehBO() && ['0_qualificado', '1_vendido', '2_aguardando_instalacao', '3_instalado'].includes(v.status) ? '<button type="button" class="fc2-ag-link" data-f="pend-abrir">⏸ Abrir pendência</button>' : '');
      band = bandHtml(tom, E ? E.curto : k, t, s, botao, chipV);
      jor = jornadaHtml(passosVenda(v), { st: 'done', d: `${E ? E.etapaNome : 'venda'} · conversa com ${dn.tipo === 'mari' ? 'a Mari' : dn.tipo === 'time' ? 'o time' : dn.tipo === 'pessoa' ? 'uma pessoa do time' : '—'}`,
        det: `<div class="fc2-det-bts"><button type="button" class="btn btn-sm" data-f="fc-passo">Ações da venda (pendência, devolver, Saída…)</button></div>` });
      dad = dadosVendaHtml(v);
      coleta = coletaHtml(d.q);
      overs = `${verTudo(v)}${passoOver(v, p)}${confOver(v)}${fc.pend ? `<div class="fc2-pendw">${pendOver()}</div>` : ''}`;
    } else {
      const P = conversaPartes();
      const c = P.c;
      const x = (c.dados && typeof c.dados === 'object') ? c.dados : {};
      document.title = tituloCom(c.nome);
      const menu = `<!--MENU-AG--><div class="fc-mlab">Ver em</div><a class="fc-mitem" href="mari.html?conversa=${esc(c.id)}">Tela Mari</a>
        ${d.chatwoot ? `<a class="fc-mitem" href="${esc(d.chatwoot)}" target="_blank" rel="noopener">Chatwoot ↗</a>` : ''}
        <div class="fc-mlab">Copiar e conferir</div>${c.telefone ? `<button type="button" class="fc-mitem" data-copiar="${esc(fmtTel(c.telefone))}">Copiar telefone</button>` : ''}${auditarItem()}`;
      const plC = c.plano_escolhido ? (planosCache || []).find((pl) => pl.codigo === c.plano_escolhido) : null;
      const precoC = plC ? (['cartao', 'CREDITO'].includes(c.forma_pagamento) && plC.preco_cartao ? plC.preco_cartao : plC.preco) : null;
      const planoLinha = [plC ? plC.nome_curto || plC.nome : P.q.plano_nome || c.plano_escolhido, precoC != null ? NG.fmtMoeda(precoC) : null,
        c.forma_pagamento ? FORMA_TXT[c.forma_pagamento] || FORMAS[c.forma_pagamento] || c.forma_pagamento : null].filter(Boolean).join(' · ');
      cab = cabCheia(c.nome, `${chipCopia(NG.soDigitos(x.cpf || '').length === 14 ? 'CNPJ' : 'CPF', x.cpf ? fmtDoc(x.cpf) : '')}<span class="fc-orig">Origem: <b>${esc(c.origem && c.origem !== 'mari' ? NG.origemTxt(c) : 'Mari (direto)')}</b></span>`,
        [planoLinha || 'plano: não escolheu', [c.cidade, c.uf].filter(Boolean).join('-')].filter(Boolean).map(esc).join(' · '), menu,
        ehBO() && !P.silenciada && !c.nao_contatar ? '<button type="button" class="btn" data-csaida="suporte_nio" title="Cliente só perturbando ou pedindo suporte da Nio: não é venda. A Mari cala e ele não volta para o Live (desfaz por Reativar).">📵 Silenciar</button>' : '');
      trilha = trilhasHtml();
      const E = escadaPartes(false);
      const tom = P.silenciada ? 'mute' : TOM[P.nivel] || 'wait';
      const botao = `<div class="fc-ag-bts"><button type="button" class="btn${tom === 'now' ? ' btn-acc' : ''} fc-ag-bt" data-f="fc-passo">${dn.tipo === 'mari' && !c.nao_contatar && ehBO() && !P.silenciada ? 'Assumir' : 'Ações'}${IC.seta}</button>${E ? E.reabrir : ''}</div>`;
      const pendH = P.emEspera ? `<div class="fc-ag-pend"><span class="fc-pill pend">${IC.pausa}em espera</span><span class="fc-pt">até ${esc(NG.fmtData(c.espera_ate))} · ${esc(c.espera_motivo || '')}</span></div>` : '<div class="fc-ag-pend none"><span>Sem pendência</span></div>';
      agora = `<div class="fc-agora-w">${agoraHtml(tom, `${P.silenciada ? 'Silenciada' : NIVEL_K[P.nivel] || 'Conversa'} · conversa sem venda`, P.silenciada ? 'Cliente Nio · suporte — fora do Live' : (P.j.o_que_fazer || 'Mari atendendo'),
        feitoUltimo ? feitoUltimo.resumo : `Dados coletados pela Mari ${P.q.itens_validados ?? 0}/${P.q.itens_total ?? 0}`, botao, pendH, E ? E.info : '')}</div>`;
      agBts = botoesDoPasso(`${E && E.reabrir ? E.reabrir : ''}${P.corpoPasso || ''}`);
      const L = dadosConversaLista(c);
      const travas = P.travasC;
      const abertoP = fc.passo || formAtivo === 'conv_espera' || formAtivo === 'saida';
      cards = `<div class="fc-cards"><div class="fc-card"><div class="fc-card-h"><h3>Cliente</h3><span class="fc-sp"></span><span class="apagado">coletado pela Mari</span></div>
          <div class="fc-dl">${L.length ? L.map(([kk, val]) => di(kk, String(val), true)).join('') : '<div class="apagado fc-pad">A Mari ainda não coletou dados deste cliente.</div>'}</div></div>
        <div class="fc-card"><div class="fc-card-h"><h3>Venda</h3><span class="fc-sp"></span><span class="fc-pill mute">ainda sem venda</span></div>
          <div class="fc-dl fc-venda-v">${osLista(P.passosConv)}${dinLinha()}
            ${P.itens.length ? `<div class="f-itens fc-itens-v">${P.itens.map((it) => `<span class="f-item ${P.ESTADO[it.estado] || 'no'}">${it.estado === 'validado' ? '✓' : it.estado === 'vazio' ? '○' : '◐'} ${esc(it.nome)}</span>`).join('')}</div>` : ''}
            ${travas.length ? `<div class="fc-di"><span class="fc-dk">Estorno</span><span class="fc-dv"><span class="fc-pill bad">${esc(`risco: ${travas.join(', ')}`)}</span></span><span></span></div>` : ''}</div></div>
        ${abertoP ? `<div class="fc-cards-over fc-passo" role="dialog" aria-label="Ações"><div class="fc-card-h"><h3>${esc(formAtivo === 'saida' ? TIT_SAIDA : NIVEL_ROT[P.nivel] || 'Próximo passo')}</h3><span class="fc-sp"></span><button type="button" class="fc-x" data-f="fc-passo-x" aria-label="Fechar">${IC.x}</button></div>
          <div class="fc-passo-corpo"><div class="fc-passo-b">${formAtivo === 'saida' ? '' : `<b>${esc(P.j.o_que_fazer || 'Mari atendendo')}</b>`}${P.corpoPasso}</div>${P.feito}</div></div>` : ''}${etapaOver(P.passosConv)}</div>`;
      const rc = c.rua_conferir_em && c.rua_conferir ? c.rua_conferir : null;
      const chipC = P.emEspera ? `<span class="fc2-ag-pend">${IC.pausa}em espera até ${esc(NG.fmtData(c.espera_ate))}</span>` : '';
      band = rc && ehBO()
        ? bandHtml('today', 'vez do time · prazo 4 h', rc.motivo === 'rua_divergente' ? 'O portal consultou outra rua e não decidiu' : 'O portal disse "sem viabilidade", mas o mapa da Nio tem esta casa como viável',
          `Cliente: ${rc.esperada || convLogr(c) || '?'} · portal: ${String(rc.portal || '?').split(',')[0]}. Consulte de novo — o robô agora escolhe a rua do cliente.`,
          '<div class="fc-ag-bts"><button type="button" class="btn btn-acc fc-ag-bt" data-f="fc2-abre" data-k="viab">Consultar viabilidade</button></div>', chipC)
        : bandHtml(tom, P.silenciada ? 'silenciada' : (E ? E.curto : 'conversa sem venda'), P.silenciada ? 'Cliente Nio · suporte — fora do Live' : (P.j.o_que_fazer || 'Mari atendendo'),
          feitoUltimo ? feitoUltimo.resumo : `Dados coletados pela Mari: ${P.q.itens_validados ?? 0} de ${P.q.itens_total ?? 0}`, botao, chipC);
      const itensH = P.itens.length ? `<div class="f-itens fc-itens-v">${P.itens.map((it) => `<span class="f-item ${P.ESTADO[it.estado] || 'no'}">${it.estado === 'validado' ? '✓' : it.estado === 'vazio' ? '○' : '◐'} ${esc(it.nome)}</span>`).join('')}</div>` : '';
      coleta = coletaHtml(P.q);
      jor = jornadaHtml(P.passosConv, { st: P.nivel === 'agora' ? 'now' : 'done', ruaConferir: !!rc, abrir: rc ? 'viab' : null,
        d: `${dn.tipo === 'mari' ? 'Mari atendendo' : dn.tipo === 'time' ? 'com o time' : dn.tipo === 'pessoa' ? 'com uma pessoa do time' : 'conversa'} · dados ${P.q.itens_validados ?? 0}/${P.q.itens_total ?? 0}`,
        det: `${itensH}<div class="fc2-det-bts"><button type="button" class="btn btn-sm" data-f="fc-passo">Ações da conversa (assumir, espera, Saída…)</button></div>` });
      dad = dadosLeadHtml(c, P);
      overs = abertoP ? `<div class="fc-cards-over fc-passo" role="dialog" aria-label="Ações"><div class="fc-card-h"><h3>${esc(formAtivo === 'saida' ? TIT_SAIDA : NIVEL_ROT[P.nivel] || 'Próximo passo')}</h3><span class="fc-sp"></span><button type="button" class="fc-x" data-f="fc-passo-x" aria-label="Fechar">${IC.x}</button></div>
          <div class="fc-passo-corpo"><div class="fc-passo-b">${formAtivo === 'saida' ? '' : `<b>${esc(P.j.o_que_fazer || 'Mari atendendo')}</b>`}${P.corpoPasso}</div>${P.feito}</div></div>` : '';
    }
    const etapaNome = (d.lead && d.lead.etapa_nome) || (d.jor ? d.jor.etapa_nome : '');
    const temConv = !!d.conversaId;
    const cadB = cadFaixa(cadPlanoSeguro(), false, true);   // 13/11 (4a): Lembretes da Mari, sempre à vista
    const abaT = (a, rot) => `<button type="button" role="tab" class="${fc.aba === a ? 'on' : ''}" data-f="fc-aba" data-a="${a}" aria-selected="${fc.aba === a}">${rot}</button>`;
    const souLead = !!d.soConversa;
    // 15/11 noite (Ricardo): Conversa | Jornada meio a meio; Dados do cliente recolhido numa faixa na altura toda, que abre
    // para a esquerda (por cima da Jornada) ao clicar — e abre sozinho quando um formulário, Ver tudo ou o Histórico é dele.
    // A escada virou a trilha do topo (no lugar da faixa do handoff, que agora abre pelo ícone robô/pessoa da conversa) e
    // os Lembretes da Mari ficam no pé, na largura da Jornada e dos Dados.
    const hist = histOver();
    const dadosOn = !!(fc.dados || fc.edG || fc.hist || /\S/.test(overs));
    const faltaPill = dad && dad.faltam ? `<span class="fc-pill warn">faltam ${dad.faltam}</span>` : '<span class="fc-pill ok">completos</span>';
    raiz.innerHTML = `<div class="fc fc2">
      ${cab.replace('<!--AGORA-->', '').replace('<!--AG-ITENS-->', band ? band.itens : '')}${escadaTrilha()}
      <div class="fc-abas fc2-abas" role="tablist" aria-label="O que mostrar">${abaT('conv', 'Conversa')}${abaT('jor', 'Jornada')}${abaT('ficha', 'Dados')}</div>
      <div class="fc2-grid aba-${fc.aba}${dadosOn ? ' dados-on' : ''}">
        <section class="fc-col fc-col-conv" aria-label="Conversa">${handoffHtml(conv ? d.conv : d.convInfo)}${temConv ? '<div class="fc-conv-host"></div>'
          : `<div class="fc-colh"><h2>Conversa</h2></div><div class="fc-semconv"><p>Sem conversa no WhatsApp (venda de rua ou parceiro).</p>
              <p class="apagado">Contatos ${esc(NG.contatosTxt(d.lim.hoje, d.lim.mes, d.teto))}${d.contatos[0] ? ` · último ${esc(NG.quando(d.contatos[0].em))}` : ''}</p>
              ${!conv && d.v.status !== 'saida' ? (formAtivo === 'contato' ? FORMS.contato(d.v) : '<button type="button" class="btn" data-resolver="contato">Registrar contato</button>') : ''}</div>`}</section>
        <section class="fc2-col fc2-jor${jor && jor.aberta ? ' et-on' : ''}" aria-label="Jornada da venda">
          ${band ? `<div class="fc2-agcard" aria-label="Agora">${band.html}${gedLinha()}${agBts || btSaidaAg() ? `<div class="fc2-agb">${agBts}${btSaidaAg()}</div>` : ''}<p class="fc-efeito"></p></div>` : ''}
          <div class="fc2-colh"><h2>Jornada da venda</h2><span class="fc-sp"></span><span class="fc2-cont">${jor ? `${jor.feitas} de ${jor.total}` : ''}</span></div>
          ${jor ? jor.html : ''}${jor && !jor.aberta ? coleta : ''}
        </section>
        <section class="fc2-col fc2-dados${dadosOn ? ' on' : ''}" aria-label="Dados do cliente">
          ${window.NGConsultaAbrir ? `<button type="button" class="fc2-lupa" data-f="fc2-consulta" onpointerenter="window.NGConsultaPreparar && window.NGConsultaPreparar()" title="Consulta deste cliente: cobertura (viabilidade e crédito), OS e GED360" aria-label="Abrir a Consulta deste cliente">⌕</button>` : ''}
          <button type="button" class="fc2-rail" data-f="fc2-dados" aria-expanded="${dadosOn}" title="${dadosOn ? 'Recolher os dados do cliente' : 'Abrir os dados do cliente'}"><span class="fc2-rail-sx">${dadosOn ? '›' : '‹'}</span><span class="fc2-rail-t">Dados do cliente</span>${dad && dad.faltam ? `<span class="fc2-rail-n" title="faltam ${dad.faltam}">${dad.faltam}</span>` : '<span class="fc2-rail-ok">✓</span>'}</button>
          <div class="fc2-pan">
          <div class="fc2-colh"><h2>Dados do cliente</h2><span class="fc-sp"></span>${faltaPill}<button type="button" class="fc-x fc2-pan-x" data-f="fc2-dados" aria-label="Recolher os dados">${IC.x}</button></div>
          <div class="fc2-dl">${dad ? dad.html : ''}</div>
          <div class="fc2-pe">${souLead ? '<span class="apagado">coletado pela Mari · o lápis corrige</span>'
            : `<button type="button" class="fc-wa" data-f="fc-wa" title="Copia Cliente e Venda prontos para colar no WhatsApp">${IC.copiar}WhatsApp</button><button type="button" class="fc-confb ${conferencias(d.v).filter((x) => x[2] === true).length === 6 ? 'ok' : 'warn'}" data-f="fc-conf">${conferencias(d.v).filter((x) => x[2] === true).length}/6 conferências</button><button type="button" class="fc-link" data-f="fc-ver" data-q="venda">Ver tudo</button>`}
            <span class="fc-sp"></span><button type="button" class="btn btn-sm" data-f="fc-hist" aria-expanded="${fc.hist}">${IC.hist}Histórico</button></div>
          ${overs}${hist}
          </div>
          ${dadosOn ? '<div class="fc2-veu" data-f="fc2-dados" aria-expanded="true" title="Fechar os dados do cliente"></div>' : ''}
        </section>
        ${cadB ? `<section class="fc2-regua" aria-label="Lembretes da Mari">${cadB}</section>` : ''}
      </div>${over}</div>`;
    // A conversa não perde o rascunho nem o cursor: o mesmo nó volta para o lugar.
    const host = raiz.querySelector('.fc-conv-host');
    if (host) {
      if (vivo && cvCheia && cvCheia.id === d.conversaId) {
        host.appendChild(vivo);
        devolverRolagem();
        if (focoAntes && vivo.contains(focoAntes)) focoAntes.focus({ preventScroll: true });
      } else {
        if (cvCheia) cvCheia.destruir();
        cvCheia = NGConversa.montar(host, { conversaId: d.conversaId, nome: conv ? d.conv.nome : d.v.cliente_nome, cheia: true,
          oportunidade: cheiaOpts.oportunidade || null, gravar: gravarDoChat(), aoMudar: (r) => recarregar({ quieto: !!(r && r.eco) }) });
        cheiaOpts.oportunidade = null;
      }
      cvCheia.mari(mariFaixa(), fc.reg || fc.cad);
      const qi = host.querySelector('[data-quem]');
      const cvH = conv ? d.conv : d.convInfo;
      if (qi && cvH && ehBO()) {
        qi.dataset.f = 'fc2-ho';
        qi.setAttribute('role', 'button');
        qi.tabIndex = 0;
        qi.dataset.ho = cvH.handoff_briefing ? 'handoff' : 'resumo';
        qi.setAttribute('aria-expanded', String(!!fc.ho));
        qi.title = `${String(qi.title || '').replace(/ · Clique:.*$/, '')} · Clique: ${cvH.handoff_briefing ? 'handoff' : 'resumo'} da Mari`;
      }
    } else if (cvCheia) { cvCheia.destruir(); cvCheia = null; }
    const bal = raiz.querySelector('.fc2-regua .fc-cb-bal');
    const pOn = raiz.querySelector('.fc2-regua .fc-cb-p.on');
    if (bal && pOn) {
      const R = raiz.querySelector('.fc2-regua').getBoundingClientRect();
      const B = pOn.getBoundingClientRect();
      const w = Math.min(420, R.width - 16);
      const x = Math.max(8, Math.min(B.left + B.width / 2 - R.left - w / 2, R.width - w - 8));
      bal.style.width = `${w}px`; bal.style.left = `${x}px`;
      bal.style.setProperty('--seta', `${Math.max(14, Math.min(w - 14, B.left + B.width / 2 - R.left - x))}px`);
    }
    ligarDfvSeEditando();
    if (fc.rolarEt) { fc.rolarEt = false; const eo = raiz.querySelector('.fc2-jl-ab'); if (eo) eo.scrollTop = 0; }
    if (fc.ind === undefined) carregarIndFicha();
    if (fc.dfv === undefined) carregarDfvFicha();   // 15/11: mapa da Nio (DFV) da ficha, 1 vez por cliente aberto
    const f = raiz.querySelector('[data-form] [autofocus]');
    if (f && (formAtivo || edicao || fc.edG)) f.focus({ preventScroll: true });
  }
  function dadosConversaLista(c) {
    const x = (c.dados && typeof c.dados === 'object') ? c.dados : {};
    return [
      ['Nome', x.nome || c.nome_contato], ['WhatsApp', c.telefone ? fmtTel(c.telefone) : x.telefone], ['CPF', x.cpf ? fmtDoc(x.cpf) : null], ['E-mail', x.email],
      ['CEP', convCep(c)], ['Endereço', convRua(c)], ['Complemento', convComp(c)],
      ['Referência', x.referencia], ['Cidade', c.cidade], ['Operadora atual', x.operadora_atual], ['Plano escolhido', c.plano_escolhido],
    ].filter(([, val]) => val != null && String(val).trim() !== '');
  }

  // 0143: "Nada a responder" grava a dispensa (conta como resposta nossa: o aviso sai do Live) e abre o próximo da fila.
  async function dispensarAviso(bt) {
    if (d && d.conversaId) {
      if (bt) bt.disabled = true;
      const { data, error } = await NG.sb.rpc('backoffice_conversa_dispensar', { p_conversa: d.conversaId });
      if (error) { NG.toast(NG.msgErro(error), 'bad'); if (bt && bt.isConnected) bt.disabled = false; return; }
      avisarOuvintes(data);
    }
    if (cheiaOpts.aoConcluir) cheiaOpts.aoConcluir();
    else { NG.toast('Aviso dispensado', 'ok'); await recarregar(); }
  }
  // ---------- cliques da tela cheia (as ações de sempre seguem no ligar(); aqui só o que é da tela) ----------
  function cliqueCheia(ev) {
    if (modo !== 'cheia' || !d) return;
    let mudou = false;
    if (fc.menu && (!ev.target.closest('.fc-menuw, .dica-pop') || ev.target.closest('.fc-menu .fc-mitem, .fc-menu .fc-mchip'))) { fc.menu = false; mudou = true; }
    if (fc.ho && !ev.target.closest('.fc2-ho, .cvp-quem-ico')) { fc.ho = false; mudou = true; }   // 15/11: o quadro da Mari aberto fecha ao clicar fora   // 14/11: a etapa aberta da Jornada fica aberta
    const rp = ev.target.closest('[data-resolver]');
    if (rp) {
      const q = rp.dataset.resolver;
      if (q === 'pendencia') { fc.pend = true; fc.passo = false; formAtivo = null; render(); return; }
      if (q === 'dfv') { fc.ver = 'cli'; fc.passo = false; render(); return; }
      if (q === 'contato' && d.conversaId) { formAtivo = null; fc.reg = true; fc.passo = false; render(); return; }
    }
    const b = ev.target.closest('[data-f]');
    const a = b ? b.dataset.f : '';
    // 05/12: os botões da gaveta Viabilidade (Copiar o diagnóstico, Enviei à Nio, A Nio respondeu, +2 dias, Abrir pendência) e o
    // "Ligar a conversa" não têm o prefixo fc- e morriam no filtro abaixo — nenhum clique deles fazia nada
    const FC_SEM_PREFIXO = ['vf-diag', 'lib-acao', 'ligar-conv'];
    if (!a.startsWith('fc-') && !a.startsWith('fc2-') && !FC_SEM_PREFIXO.includes(a)) {   // 14/11: fc2-* = ficha nova (corrigir, etapas da Jornada, Consultar viabilidade)
      if (['pend-abrir', 'pend-adiar', 'pend-encerrar', 'pend-saida', 'viab-form', 'ref-form', 'saida-form', 'ir-conferencia', 'pend-viab', 'pend-conf', 'trocar-parceiro'].includes(a)) { fc.pend = false; fc.etapa = null; fc.passo = true; fc.aba = 'ficha'; render(); return; }   // celular: o formulário abre na aba Ficha
      if (a === 'trocar-plano') { fc.ver = 'venda'; fc.passo = false; render(); return; }
      if (a === 'cancelar' && !(b && b.closest('.f-bloco'))) { fc.passo = false; render(); return; }
      if (a === 'mover') { fc.menu = false; fc.passo = true; fc.aba = 'ficha'; mudou = true; }   // celular: o formulário (Saída, OS, data) abre na aba Ficha
      if (a === 'auditar') { fc.menu = false; mudou = true; }
      if (a === 'conversa' && fc.aba !== 'conv') { fc.aba = 'conv'; mudou = true; }   // celular: Responder leva para a aba Conversa
      if (mudou) render();
      return;
    }
    ev.stopPropagation();
    if (a === 'fc-voltar') { fecharCheia(); return; }
    if (a === 'fc-concluir') { dispensarAviso(b); return; }
    if (a === 'fc-nav') { if (cheiaOpts.aoNavegar) cheiaOpts.aoNavegar(Number(b.dataset.dir)); return; }
    if (a === 'fc-menu') { fc.menu = !fc.menu; render(); return; }
    if (a === 'fc2-ho') { fc.ho = !fc.ho; render(); return; }
    // 15/11 noite: degrau da trilha do topo → abre o conteúdo dele na Jornada; Instalação com OS também consulta a OS no portal
    if (a === 'fc2-deg') {
      const k = b.dataset.k;
      if (b.dataset.os === '1') abrirOsModal();
      if (fc.etapa === k && !fc.etapaX && b.dataset.os !== '1') { fc.etapa = null; fc.etapaX = true; } else { fc.etapa = k; fc.etapaX = false; }
      fc.passo = false; fc.ver = null; fc.conf = false; fc.pend = false; fc.dados = false; fc.rolarEt = true;
      if (fc.aba !== 'jor' && window.matchMedia('(max-width: 900px)').matches) fc.aba = 'jor';
      render(); return;
    }
    if (a === 'fc2-consulta') {   // 22/11 (Ricardo): lupa acima do "Dados do cliente" — a Consulta central já neste cliente
      if (window.NGConsultaAbrir) window.NGConsultaAbrir({ conversa_id: d.conversaId || null, venda_id: d.soConversa ? null : ((d.v || {}).id || null), nome: d.soConversa ? ((d.conv || {}).nome || 'Cliente') : ((d.v || {}).cliente_nome || 'Cliente') });
      return;
    }
    if (a === 'fc2-dados') {   // 15/11 noite: faixa recolhida dos Dados do cliente — abre para a esquerda / recolhe
      const aberto = b.getAttribute('aria-expanded') === 'true';
      fc.dados = !aberto;
      if (aberto) { fc.passo = false; fc.passoX = true; fc.ver = null; fc.conf = false; fc.pend = false; fc.hist = false; fc.edG = null; if (formAtivo === 'conv_espera') convEsperaFechado = true; formAtivo = null; }
      render(); return;
    }   // 15/11: quadro "Handoff da Mari"
    if (a === 'fc-etapa') { const k = b.dataset.k; fc.etapa = fc.etapa === k || b.closest('.fc-pop') ? null : k; fc.etapaX = !fc.etapa; if (fc.etapa) { fc.passo = false; fc.ver = null; fc.conf = false; fc.pend = false; } render(); return; }
    if (a === 'fc-op') { rodarOp(b.dataset.t); return; }
    if (a === 'ligar-conv') { b.disabled = true; ligarConversa(b.dataset.conv).finally(() => { if (b.isConnected) b.disabled = false; }); return; }
    if (a === 'vf-diag') { copiar(b.dataset.txt || '', 'Diagnóstico copiado.'); return; }
    if (a === 'lib-acao') { b.disabled = true; const sel = b.closest('.fc-pnio') && b.closest('.fc-pnio').querySelector('[data-pnio-tipo]'); liberacaoAcao(b.dataset.acao, sel ? sel.value : undefined).finally(() => { if (b.isConnected) b.disabled = false; }); return; }
    if (a === 'fc-os-ler') { abrirOsModal(); return; }
    if (a === 'cred-faltou') {   // 09/12 (L-1276): crédito que faltou depois da OS (a porta aceita uma vez só, 0490)
      b.disabled = true;
      rodarMomento('credito', { resultado: d.v.forma_pagamento === 'cartao' ? 'so_cartao' : 'aprovado', origem: 'ficha' })
        .then((x) => { if (!x && b.isConnected) b.disabled = false; });
      return;
    }
    if (a === 'fc-op-reg') {
      const r = b.dataset.r;
      if (b.dataset.t === 'viab') {
        if (r !== 'viavel' && !window.confirm('Registrar na venda: o portal respondeu sem viabilidade?\n\nAntes de encerrar, tente variações de CEP, rua e número.')) return;
        b.disabled = true;
        rodarMomento('viabilidade', { resultado: r }).then((x) => { if (!x && b.isConnected) b.disabled = false; });
        return;
      }
      credPreset = r; formAtivo = 'credito'; fc.etapa = null; fc.passo = true; render(); return;
    }
    if (a === 'fc-pend') { fc.pend = !fc.pend; render(); return; }
    if (a === 'fc-passo') { fc.passo = true; fc.passoX = false; fc.ver = null; fc.pend = false; fc.etapa = null; render(); return; }
    if (a === 'fc-form' && FORMS[b.dataset.form]) {   // 17/11: botão do cartão da jornada abre o formulário no painel de ações
      formAtivo = b.dataset.form; fc.passo = true; fc.passoX = false; fc.ver = null; fc.pend = false; fc.etapa = null; render();
      if (b.dataset.agenda) { const det = raiz.querySelector(`[data-form="${formAtivo}"] .f-agenda-mao`); if (det) det.open = true; }
      return;
    }
    if (a === 'fc-passo-x') { fc.passo = false; fc.passoX = true; if (formAtivo === 'conv_espera') convEsperaFechado = true; formAtivo = null; passoAberto = new Set(); render(); return; }
    if (a === 'fc-ver') { fc.ver = b.dataset.q; fc.passo = false; fc.conf = false; fc.etapa = null; render(); return; }
    if (a === 'fc-ver-x') { fc.ver = null; edicao = null; render(); return; }
    if (a === 'fc-conf') { fc.conf = !fc.conf; if (fc.ver) fc.ver = null; render(); return; }
    if (a === 'fc-conferir') {
      const onde = b.dataset.onde;
      fc.conf = false;
      if (onde === 'cli') { fc.ver = 'cli'; edicao = b.dataset.c === 'contato' ? 'cliente' : null; } else fc.etapa = 'viab';
      render(); return;
    }
    if (a === 'fc-wa') { copiar(textoWa(d.v), 'Cliente e venda copiados — cole no WhatsApp'); return; }
    if (a === 'fc-hist') {
      fc.hist = !fc.hist;
      // Erros da Mari: só quando o Histórico abre (não pesa a abertura da ficha).
      if (fc.hist && fc.erros == null && ehBO() && d.conversaId) {
        fc.erros = [];
        const alvo = idAtual;
        NG.sb.from('mari_erros').select('id, no_n8n, mensagem, created_at').eq('conversa_id', d.conversaId).order('created_at', { ascending: false }).limit(20)
          .then((r) => { if (!r.error && (r.data || []).length && idAtual === alvo && d) { fc.erros = r.data; render(); } }, () => {});
      }
      render(); return;
    }
    if (a === 'fc-tr') { fc.tr = fc.tr === b.dataset.k ? null : b.dataset.k; render(); return; }
    if (a === 'fc-aba') { fc.aba = b.dataset.a; render(); return; }
    if (a === 'fc-hf') { fc.histF = b.dataset.h; render(); return; }
    if (a === 'fc-reg') { fc.reg = !fc.reg; fc.cad = false; if (fc.reg) fc.aba = 'conv'; render(); if (fc.reg) { const i = raiz.querySelector('[data-fc-resumo]'); if (i) i.focus(); } return; }
    if (a === 'fc-cad') { fc.cad = !fc.cad; fc.reg = false; render(); return; }
    if (a === 'fc-rl' || a === 'fc-jf' || a === 'fc-casar') { acaoLive1(a, b).catch((e) => NG.toast(e.message || String(e), 'bad')); return; }   // 07/12: ações que eram da Live 1.0
    if (a === 'fc-cadp') { fc.cadp = fc.cadp === b.dataset.c ? null : b.dataset.c; render(); return; }
    if (a === 'fc2-et') { const k = b.dataset.k; if (b.dataset.on === '1') { fc.etapa = null; fc.etapaX = true; } else { fc.etapa = k; fc.etapaX = false; } fc.passo = false; fc.ver = null; fc.conf = false; fc.pend = false; if (fc.aba !== 'jor' && window.matchMedia('(max-width: 900px)').matches) fc.aba = 'jor'; render(); return; }
    if (a === 'fc2-abre') { fc.etapa = b.dataset.k; fc.etapaX = false; fc.passo = false; fc.ver = null; fc.aba = 'jor'; render(); return; }
    if (a === 'fc2-ed') {
      fc.edG = b.dataset.g; fc.passo = false; fc.ver = null; fc.conf = false;
      if (d.soConversa && fc.edG === 'oferta' && !planosCache) {
        NG.sb.from('config_planos').select('id, codigo, nome, nome_curto, preco, preco_cartao, cluster, portfolio, variante, forma_pagamento_permitida').eq('ativo', true).order('preco')
          .then((r) => { if (!r.error) { planosCache = r.data || []; render(); } }, () => {});
      }
      if (!d.soConversa && fc.edG === 'contato') { fc.edG = null; fc.ver = 'cli'; edicao = 'cliente'; }
      if (!d.soConversa && fc.edG === 'venda') { fc.edG = null; fc.ver = 'venda'; edicao = 'plano'; }
      render(); return;
    }
    if (a === 'fc2-ed-x') { fc.edG = null; render(); return; }
    if (a === 'fc-cadtg') { fc.cadAberto = !(fc.cadAberto || fc.cadp); fc.cadp = null; render(); return; }
    if (a === 'fc-cadhist') { fc.hist = true; fc.histF = 'mari'; render(); return; }
    if (a === 'fc-contato') {
      const fd = new FormData();
      fd.set('canal', b.dataset.canal);
      fd.set('direcao', (raiz.querySelector('[data-fc-dir]') || {}).value || 'saida');
      fd.set('resumo', (raiz.querySelector('[data-fc-resumo]') || {}).value || '');
      if ((raiz.querySelector('[data-fc-aut]') || {}).checked) fd.set('autorizado', 'on');
      b.disabled = true;
      SALVAR.contato(fd).then((ok) => { if (ok) { fc.reg = false; render(); } else if (b.isConnected) b.disabled = false; });
    }
  }
  // Esc: fecha a camada de cima (detalhe, menu, pendência, ver tudo, ações, histórico, registro); sem camada, volta para a fila.
  window.addEventListener('keydown', (ev) => {
    if (ev.key !== 'Escape' || modo !== 'cheia' || !d || ev.defaultPrevented || document.querySelector('dialog[open], .dica-pop')) return;
    const camadas = ['etapa', 'menu', 'pend', 'passo', 'ver', 'conf', 'hist', 'reg', 'cad'];
    const c = camadas.find((k) => fc[k]);
    if (c) { fc[c] = c === 'etapa' || c === 'ver' ? null : false; if (c === 'passo') formAtivo = null; if (c === 'ver') edicao = null; render(); ev.preventDefault(); return; }
    if (ev.target && ev.target.matches && ev.target.matches('textarea, input, select')) return;
    fecharCheia();
  });
  function fecharCheia() {
    const eraGlobal = !!globalEl && raiz === globalEl;
    idAtual = null; d = null; notaVista = null;
    if (cvCheia) { cvCheia.destruir(); cvCheia = null; }
    fc = novoFc();
    if (raiz) raiz.innerHTML = '';
    if (eraGlobal) {
      globalEl.classList.remove('open');
      document.body.classList.remove('fc-global-on');
      document.title = tituloOriginal;
      if (paginaVolta) { location.href = paginaVolta; return; }
    }
    if (idDoHash()) { if (empurrou) { empurrou = false; history.back(); } else history.replaceState(history.state, '', semHash()); }
    ouvintesFechar.forEach((f) => { try { f(); } catch (e) { /* */ } });
  }
  let cheiaEl = null;
  function usarCheia() {
    if (!cheiaEl || (modo === 'cheia' && raiz === cheiaEl)) return;
    if (idAtual) { if (modo === 'cheia') fecharCheia(); else if (gav && gav.classList.contains('aberta')) NG.gaveta.fechar(); }
    modo = 'cheia';
    raiz = cheiaEl;
    cheiaOpts = liveOpts || {};
  }
  // 13/11 (etapa 4a): FICHA ÚNICA — a mesma tela cheia, por cima de qualquer tela (Leads, Vendas, Painel, Mari, Quadro da Live,
  // celular…). Um elemento só no body; fora da Live não há fila, então o cabeçalho mostra "Voltar" no lugar de "Fila" e ↑ ↓.
  function usarGlobal() {
    if (!globalEl) {
      globalEl = document.createElement('div');
      globalEl.className = 'fc-global';
      globalEl.id = 'ficha-unica';
      globalEl.setAttribute('aria-label', 'Ficha do cliente');
      document.body.appendChild(globalEl);
      ligar(globalEl);
      globalEl.addEventListener('click', cliqueCheia);
    }
    modo = 'cheia';
    raiz = globalEl;
    cheiaOpts = {};
  }
  // Menu ⋯ e detalhe da etapa fecham com clique fora (inclusive fora da tela do cliente).
  document.addEventListener('click', (ev) => {
    if (modo === 'cheia' && raiz && d && (fc.menu || fc.etapa) && !raiz.contains(ev.target) && !ev.target.closest('.dica-pop')) { fc.menu = false; fc.etapa = null; render(); }
  });
  function cheia(el, opts) {
    modo = 'cheia';
    cheiaEl = el;
    raiz = el;
    ligar(raiz);
    raiz.addEventListener('click', cliqueCheia);
    cheiaOpts = opts || {};
    liveOpts = cheiaOpts;
  }

  window.NGFicha = {
    abrir,
    abrirConversa: abrirConversaFicha,
    lado, usarGaveta, usarLado,
    // 12/11: tela cheia do Live (fila.html). opts = { posicao(), aoNavegar(dir), aoConcluir() }; NGFicha.fecharCheia() fecha.
    cheia, usarCheia, get modo() { return modo === 'cheia' && globalEl && raiz === globalEl ? 'gaveta' : modo; },
    get unica() { return !fichaAntiga(); }, fecharCheia: () => { if (modo === 'cheia' && idAtual) fecharCheia(); },
    set oportunidadeCheia(op) { cheiaOpts.oportunidade = op; },
    // 14/11 (Ricardo: "quando se clica em Viabilidade, o que se abre é confuso"): quem abre a ficha pode pedir uma etapa aberta
    // (Live › Conferir "Portal: outra rua" → o painel de viabilidade já aberto).
    set etapaInicial(k) { cheiaOpts.etapa = k || null; },
    redesenhar() { if (d) render(); },
    // A tela abre a conversa no lugar dela (Live: no espaço da lista). fn({conversaId, nome, aoMudar}); null desliga.
    aoConversa(fn) { hostConversa = fn; },
    aoFechar(fn) { ouvintesFechar.push(fn); },
    recarregar: (op) => recarregar(op),
    // 10/11 (modo foco do Live): fn = "← Lista" no cabeçalho (null tira) · largo(true) = ficha em 2 colunas, dados à direita.
    aoVoltar(fn) { voltarFn = fn; if (d) render(); },
    largo(on) { largo = !!on; if (largo) detalhes = true; if (d) render(); },
    get atual() { return idAtual; },
    pagina,
    // Ouvinte chamado depois de cada gravação (a tela recarrega a lista).
    aoMudar(fn) { ouvintes.push(fn); },
    // Chamar depois do login: abre a ficha se a URL já vier com #venda=<id>.
    iniciar() { if (idDoHash()) { empurrou = false; mostrar(idDoHash()); } },
    get conversaAtual() { return d ? d.conversaId : null; },
    get aberta() { return !!idAtual; },
  };
})();
