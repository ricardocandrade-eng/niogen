// NIOGEN | tests/semnome.test.js — o nome do dono da conta não aparece nas telas, e nome/fala de cliente não mudam
const a = require('assert'); const { limpar } = require('../docs/assets/semnome.js');
const N = 'Ricardo Andrade';
const t = (x, y) => a.strictEqual(limpar({ tipo: 'nota', status: 'feita', payload: { content: x } }).payload.content, y);
t(`👤 Assumida no NIOGEN por ${N} às 11:21.`, '👤 Assumida no NIOGEN pelo time às 11:21.');
t(`↩ Devolvida para a Mari por ${N} às 10:00 — a Mari segue`, '↩ Devolvida para a Mari pelo time às 10:00 — a Mari segue');
t(`⛔ Saída · Recusou — ${N}, 12/12 10:00.`, '⛔ Saída · Recusou — time, 12/12 10:00.');
t('📞 Retomada: ligação de Ricardo às 10:00 — não atendeu.', '📞 Retomada: ligação do time às 10:00 — não atendeu.');
t('📞 Retomada: ligação pulada por Ricardo (Não vale ligar).', '📞 Retomada: ligação pulada pelo time (Não vale ligar).');
t('🔥 Esquentada por Ricardo às 10:00', '🔥 Esquentada pelo time às 10:00');
t(`a conversa volta para ${N}.`, 'a conversa volta para o time.');
a.strictEqual(limpar({ papel: 'sistema', texto: '[📞 Retomada · não atendeu — Ricardo]' }).texto, '[📞 Retomada · não atendeu — time]');
a.strictEqual(limpar({ papel: 'sistema', texto: '[reaberta — o time falou com o cliente (Ricardo Andrade)]' }).texto, '[reaberta — o time falou com o cliente (time)]');
a.strictEqual(limpar({ message: 'Dúvida: fale com o Ricardo.' }).message, 'Dúvida: fale com o responsável.');
a.strictEqual(limpar({ x: 'estado novo → avisar o Ricardo para traduzir' }).x, 'estado novo → avisar o responsável para traduzir');
a.strictEqual(limpar({ dono_nome: N }).dono_nome, 'Time'); a.strictEqual(limpar({ por: 'Ricardo' }).por, 'Time');
a.strictEqual(limpar({ nome: N, perfil: 'admin', chatwoot_agente_nome: N }).nome, 'Time');
a.strictEqual(limpar({ nome: N, perfil: 'admin', chatwoot_agente_nome: N }).chatwoot_agente_nome, N);
a.strictEqual(limpar({ markdown: 'avise o Ricardo. **Quem paga é o Ricardo**' }).markdown, 'avise o responsável. **Quem paga é o responsável**');
a.strictEqual(limpar({ motivo: 'Ricardo 04/12: "Ligue"' }).motivo, '04/12: "Ligue"');
// não muda: cliente chamado Ricardo e mensagem por enviar
const igual = (o) => a.deepStrictEqual(limpar(o), o);
igual({ papel: 'lead', texto: 'Aqui é Ricardo, quero o plano' }); igual({ papel: 'mari', texto: 'Oi, Ricardo! Seu plano' }); igual({ nome: 'Ricardo😁' });
igual({ cliente_nome: N, rua: 'Rua Doutor Ricardo Fortini' }); igual({ tipo: 'mensagem', status: 'bloqueada', payload: { content: 'Aqui é Ricardo' } }); igual({ resumo: 'Ricardo fechou o plano' });
a.strictEqual(limpar({ papel: 'humano', texto: 'Oi! Aqui é Ricardo, que está cuidando' }).texto, 'Oi! Aqui é [atendente], que está cuidando');
console.log('ok');
