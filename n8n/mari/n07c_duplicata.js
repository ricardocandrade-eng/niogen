// NIOGEN | n8n/mari/n07c_duplicata.js — nó "7c · Anti-duplicata" do mari_principal (04/11/2026)
// Padrão Renata (no7b): antes de responder, confere se o lead mandou mensagem nova enquanto o Claude
// pensava (turnos pendentes no banco — lidos pelo nó 7b). Se sim, esta resposta é descartada, as mensagens
// voltam para a fila (mari_abortar) e a execução mais nova responde tudo junto.
// 04/12/2026 (0485, pós-venda 1/4 — Ricardo: receio de "os dois falarem ao mesmo tempo"): o 7b lê mari_conferir_envio, que
// devolve também uma linha papel = 'humano_falou' quando uma pessoa do time falou (ou assumiu no Chatwoot) depois da mensagem que
// a Mari está respondendo. Aí a resposta é descartada com motivo (mari_abortar grava em mari_descartes) e as mensagens NÃO voltam
// para a fila — a pessoa já está respondendo. Mensagem nova do cliente continua tendo prioridade (comportamento de antes).
const ex = (n) => { try { return $(n).isExecuted; } catch (e) { return false; } };
const r = ex('7r · Extrair (correção)') ? $('7r · Extrair (correção)').first().json : $('7 · Extrair').first().json;
const itens = $input.all().map((i) => i.json || {});
const pendentes = itens.filter((j) => j.id !== undefined && j.id !== null && (j.papel === undefined || j.papel === 'lead')).length;
const humanoFalou = itens.some((j) => j.papel === 'humano_falou');
const motivo = pendentes > 0 ? null : (humanoFalou ? 'humano_falou' : null);
return [{ json: { ...r, abortar: pendentes > 0 || humanoFalou, abortarMotivo: motivo, pendentesNovas: pendentes } }];
