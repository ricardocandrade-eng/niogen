// NIOGEN | n8n/mari/n11_saida.js — nó "11 · Saída" do mari_principal (04/11/2026)
// Ponto único de saída de todos os caminhos. Monta o corpo devolvido pela rota de teste
// (modo 'teste') ou a mensagem a enviar pelo Chatwoot (modo 'chatwoot').
const ex = (n) => { try { return $(n).isExecuted; } catch (e) { return false; } };
const j = $input.first().json || {};
const e = ex('2 · Entrada') ? ($('2 · Entrada').first().json || {}) : {};

let saida;
if (j.saida) {
  saida = j.saida;
} else if (ex('2r · Supabase registrar calado')) {
  saida = { ...(($('2h · Guard humano').first().json || {}).saida || { silencio: true }), registrado: j.ignorado === false };
} else if (ex('10b · Supabase salvar turno')) {
  const s = $('10 · Salvar turno').first().json;
  const r = s.r || {};
  const h = ex('9 · Handoff') ? $('9 · Handoff').first().json : null;
  saida = {
    resposta: r.texto,
    conversa_id: r.conversaId,
    etapa: r.handoff ? 'handoff' : (r.upd && r.upd.etapa) || null,
    handoff: r.handoff ? { motivo: r.handoff.motivo, ...(h || {}) } : null,
    tags: r.tags || {},
    upd: r.upd || {},
    modelo: r.modelo,
    tokens_in: r.tokensIn, tokens_out: r.tokensOut, latencia_ms: r.latenciaMs,
    // @ensaio-inicio
    uso: r.uso || null,   // 07/11: usage separado + corte de histórico medido (só no ensaio, rota de teste)
    // @ensaio-fim
    corrigido: r.violacoesCorrigidas || null,
    erro: r.erro ? r.erro.mensagem : null,
    prompt: r.promptVersao || null,
    // Balões (v3, "||"): o envio pelo Chatwoot manda um por vez, com o atraso antes de cada um
    // (≈ 1 s a cada 60 caracteres, mínimo 2 s, máximo 6 s — proposta de tom §5).
    // Teste real 07/11 23h09 (conversa #1): com interativo, a pergunta inteira vira o corpo dos botões e não sobra balão.
    // O fallback para r.texto mandava o histórico ("…\n\n[botões: Sim / Não]") como texto público pelo Chatwoot —
    // o cliente via a marca e a pergunta duas vezes. Com interativo, balões vazios = só a mensagem interativa.
    baloes: (Array.isArray(r.baloes) && r.baloes.length ? r.baloes : (r.interativo ? [] : (r.texto ? [r.texto] : []))),
    emoji_ajustes: r.emojiAjustes || null,
    interativo: r.interativo || null,   // v7: carrossel/botões (enviado pela Graph API depois dos balões)
  };
  // 24/11 (Ricardo: "'Digitando' de 5 s"): do 2º balão em diante, 5 s de "digitando" (12u + 12w) antes de cada um.
  saida.atrasos = saida.baloes.map((b, i) => (i > 0 ? 5 : Math.min(6, Math.max(2, Math.round(b.length / 60)))));
  // 07/11 (conversa #1, "Sim" que chegou 0,3 s depois da checagem): o "digitando" do 1º balão agora acontece ANTES da
  // checagem de mensagem nova (7w · Espera 1º balão → 7b → 7c). Aqui ele vira quase zero para não esperar duas vezes.
  if (ex('7w · Espera 1º balão') && saida.atrasos.length) saida.atrasos[0] = 0.3;
} else if (ex('7f · Supabase abortar')) {
  // 04/12/2026 (0485): também quando uma pessoa do time falou ou assumiu no meio-tempo (7c · abortarMotivo = humano_falou)
  const m = ex('7c · Anti-duplicata') ? ($('7c · Anti-duplicata').first().json || {}).abortarMotivo : null;
  saida = m === 'humano_falou'
    ? { abortado: true, motivo: 'uma pessoa do time falou ou assumiu durante a resposta — a Mari não envia (humano_falou)' }
    : { abortado: true, motivo: 'mensagem nova chegou durante a resposta — a execução mais nova responde' };
} else if (j.esgotado) {
  saida = { erro: 'conversa ocupada por mais de 45 s (lock)' };
} else if (j.silencio === true && j.conversa_id) {
  saida = { silencio: true, status: j.status, conversa_id: j.conversa_id, motivo: 'conversa em handoff — o humano conduz' };
} else if (j.resultado) {
  saida = { resultado: j.resultado, status: j.status || null };
} else {
  saida = { erro: 'saída não identificada' };
}

// Quem decide o caminho de saída é o GATILHO, não o modo: execução da rota de teste sempre responde
// pelo 12t (inclusive os comandos admin com o modo em 'chatwoot'); execução do Chatwoot envia pelo 12c.
return [{ json: {
  modo: ex('1 · Webhook Mari teste') ? 'teste' : 'chatwoot',
  saida,
  // Modo chatwoot com interativo e sem balão: resposta vazia → o 11c pula os balões e vai direto ao 12x (botões).
  // A rota de teste continua devolvendo saida.resposta inteira (o 12t responde com saida).
  resposta: (saida.interativo && Array.isArray(saida.baloes) && !saida.baloes.length) ? '' : (saida.resposta || ''),
  baloes: saida.baloes || (saida.resposta ? [saida.resposta] : []),
  atrasos: saida.atrasos || (saida.resposta ? [2] : []),
  chatwootConversationId: e.chatwootConversationId || null,
  config: e.config || {},
  // v7: quem recebe a mensagem interativa — WhatsApp real (modo chatwoot) ou o celular liberado no ensaio ("tel real").
  interativo: saida.interativo || null,
  telefone: e.telefone || null,
  wamid: e.wamid || null,   // 0381: "digitando" (12q) antes da 2ª parte da abertura B4
  enviarInterativo: !!saida.interativo && (e.modo === 'chatwoot' || e.enviarReal === true),
} }];
