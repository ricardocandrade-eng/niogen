// NIOGEN | tests/fpd_formatos.js | 06/12/2026 — Claude Code (docs/Prompt_madrugada_frentes_estabilidade_051226_2347.md, bloco 4) [P013]
// Testa o importador do FPD do e-mail (docs/assets/fpd.js) como peça isolada (regra 15):
//   1. 'email'   — arquivo MONTADO AQUI com o layout do 1º real (30/11): abas 'Planilha1' (resumo) + 'BASE_PRE_FPD_ABERTO'
//                  (36 colunas, datas e números como TEXTO). Dados inventados: nenhum dado real da Nio entra no repo.
//   2. 'exemplo' — contra referencia-nio/FPD_PP_28-09.xlsx (fora do repo): aba 'Export', colunas com o nome antigo, datas de verdade.
//   3. opcional  — o arquivo real, só para conferir a leitura (nada é copiado): FPD_REAL=C:\caminho\arquivo.xlsx
// Uso:  set NODE_PATH=<pasta com node_modules/xlsx>   (npm i https://cdn.sheetjs.com/xlsx-0.20.3/xlsx-0.20.3.tgz)
//       set FPD_REF=C:\...\referencia-nio\FPD_PP_28-09.xlsx   (sem ela, o caso 2 é pulado e avisa — não deixa vermelho)
//       node tests/fpd_formatos.js     → "VERDE" e código 0, ou a lista do que falhou e código 1.
'use strict';
const fs = require('fs');
const path = require('path');
const XLSX = require('xlsx');
global.XLSX = XLSX;
const { ler, situacao, dataISO } = require(path.join(__dirname, '..', 'docs', 'assets', 'fpd.js'));

const falhas = [];
const ok = (cond, nome) => { console.log((cond ? '  ok   ' : '  FALHOU ') + nome); if (!cond) falhas.push(nome); };
const buf = (wb) => XLSX.write(wb, { type: 'array', bookType: 'xlsx' });

// ------------------------------------------------------------------ 1. formato do e-mail (montado aqui)
console.log('1. FPD do e-mail (aba BASE_PRE_FPD_ABERTO + Planilha1)');
const CAB = ['NR_INFO_FATURAMENTO', 'ID_CONTRATO', 'TP_CLIENTE', 'NR_FATURA', 'MES_EMISSAO', 'DT_GERACAO_FATURA', 'REF_VENCTO', 'DT_VENC_ORIG',
  'MES_PGTO', 'DT_PAGAMENTO', 'NR_DIAS_ATRASO', 'DS_STATUS_FATURA', 'dt_ativacao_particao', 'nr_ordem', 'NM_SEG', 'flg_mei', 'ds_pgto',
  'LOCALIDADE', 'sg_uf', 'nm_bairro', 'tp_cdo', 'cd_sap_original', 'cd_tr_vdd_original', 'FLG_FPD', 'EMITIDAS', 'nm_diretoria', 'nm_regional',
  'cd_rede', 'gp_canal', 'GERENCIA', 'nm_gc', 'APELIDO', 'REDE', 'SITUACAO_FATURA_MENSAL', 'FAIXA', 'INDICADOR'];
const linha = (o) => CAB.map((c) => (o[c] === undefined ? null : o[c]));
const base = { TP_CLIENTE: 'PF', MES_EMISSAO: 202611, DT_GERACAO_FATURA: '2026-11-01 00:00:00', REF_VENCTO: 202611, DT_VENC_ORIG: '2026-11-10 00:00:00',
  dt_ativacao_particao: '2026-10-20 00:00:00', NM_SEG: 'Varejo', ds_pgto: 'Boleto Digital', LOCALIDADE: 'CIDADE TESTE', sg_uf: 'MG',
  nm_bairro: 'BAIRRO TESTE', tp_cdo: 'CDO TESTE', cd_sap_original: 1, cd_tr_vdd_original: 'TT000000', EMITIDAS: 1, nm_diretoria: 'TESTE',
  nm_regional: 'TESTE', cd_rede: 1, gp_canal: 'PAP', GERENCIA: 'TT', nm_gc: 'TESTE', APELIDO: 'PARCEIRO TESTE', REDE: 'PARCEIRO TESTE', INDICADOR: 'FPD' };
const dados = [
  CAB,
  // paga em dia — tudo como texto/número, do jeito que o e-mail manda
  linha({ ...base, NR_INFO_FATURAMENTO: 90000000001, ID_CONTRATO: 9000001, NR_FATURA: 80000000001, nr_ordem: 70000001, MES_PGTO: 202611,
    DT_PAGAMENTO: '2026-11-08 00:00:00', NR_DIAS_ATRASO: 0, DS_STATUS_FATURA: 'Paga_aguardando_repasse', FLG_FPD: 0, SITUACAO_FATURA_MENSAL: 'FECHADA', FAIXA: '0 A 15 DIAS' }),
  // paga, com os números vindo como TEXTO
  linha({ ...base, NR_INFO_FATURAMENTO: '90000000002', ID_CONTRATO: '9000002', NR_FATURA: '80000000002', nr_ordem: '70000002', MES_EMISSAO: '202611',
    REF_VENCTO: '202611', MES_PGTO: '202611', DT_PAGAMENTO: '2026-11-12 00:00:00', NR_DIAS_ATRASO: '2', DS_STATUS_FATURA: 'Paga', FLG_FPD: '0',
    SITUACAO_FATURA_MENSAL: 'FECHADA', FAIXA: '0 A 15 DIAS' }),
  // em aberto, 20 dias de atraso
  linha({ ...base, NR_INFO_FATURAMENTO: 90000000003, ID_CONTRATO: 9000003, NR_FATURA: 80000000003, nr_ordem: 70000003, NR_DIAS_ATRASO: 20,
    DS_STATUS_FATURA: 'Aguardando_arrecadacao', FLG_FPD: 1, SITUACAO_FATURA_MENSAL: 'ABERTA', FAIXA: '15 A 30 DIAS' }),
  // em aberto, 12 dias
  linha({ ...base, NR_INFO_FATURAMENTO: 90000000004, ID_CONTRATO: 9000004, NR_FATURA: 80000000004, nr_ordem: 70000004, NR_DIAS_ATRASO: 12,
    DS_STATUS_FATURA: 'Aguardando_arrecadacao', FLG_FPD: 1, SITUACAO_FATURA_MENSAL: 'ABERTA', FAIXA: '0 A 15 DIAS', INDICADOR: 'SPD' }),
  // a mesma fatura 3 repetida, agora paga: vale a que tem pagamento
  linha({ ...base, NR_INFO_FATURAMENTO: 90000000003, ID_CONTRATO: 9000003, NR_FATURA: 80000000003, nr_ordem: 70000003, MES_PGTO: 202611,
    DT_PAGAMENTO: '2026-11-30 00:00:00', NR_DIAS_ATRASO: 20, DS_STATUS_FATURA: 'Paga', FLG_FPD: 1, SITUACAO_FATURA_MENSAL: 'FECHADA', FAIXA: '15 A 30 DIAS' }),
  // sem número de fatura: não entra
  linha({ ...base, ID_CONTRATO: 9000005, nr_ordem: 70000005, DS_STATUS_FATURA: 'Paga' }),
  [],
];
const resumo = (total, pagas, pct, f1015 = '0', f1530 = '0') => [['MÊS FATURA', '202611'], ['FATURA PAGA', String(pagas)], ['TOTAL FATURA', String(total)],
  ['% ABERTO', pct], ['10 a 15 Dias:', f1015], ['15 a 30 Dias:', f1530], ['30 a 45 Dias:', '0'], ['45 a 55 Dias:', '0'], ['55 a 60 Dias:', '0'], ['>= a 61 Dias:', '0']];
const montar = (res, linhas = dados, abaBase = 'BASE_PRE_FPD_ABERTO') => {
  const wb = XLSX.utils.book_new();
  if (res) XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet(res), 'Planilha1');   // o resumo vem ANTES da base, como no real
  XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet(linhas), abaBase);
  return buf(wb);
};

const p = ler(montar(resumo(4, 3, '25,00%', '1', '0')));
ok(!p.erro, 'lê sem erro' + (p.erro ? ': ' + p.erro : ''));
ok(p.formato === 'email' && p.aba === 'BASE_PRE_FPD_ABERTO', "formato 'email', aba fixada pelo nome");
ok(p.lidas === 6 && p.semChave === 1 && p.duplicadas === 1 && p.linhas.length === 4, `6 lidas, 1 sem chave, 1 repetida, 4 faturas (leu ${p.lidas}/${p.semChave}/${p.duplicadas}/${p.linhas.length})`);
ok(p.linhas.every((l) => !('MÊS FATURA' in l.bruto)), 'nenhuma linha da Planilha1 vira fatura');
const por = Object.fromEntries(p.linhas.map((l) => [l.nr_fatura, l]));
const a = por['80000000001'];
ok(a && a.id_contrato === '9000001' && a.nr_ordem === '70000001', 'chaves como texto (fatura, contrato, ordem)');
ok(a.dt_pagamento === '2026-11-08' && a.dt_vencimento === '2026-11-10' && a.dt_geracao === '2026-11-01' && a.dt_ativacao === '2026-10-20', 'data em texto vira AAAA-MM-DD');
ok(a.mes_emissao === '202611' && a.ref_vencto === '202611' && a.mes_pgto === '202611', 'mês em número vira AAAAMM');
ok(a.situacao === 'paga' && a.status_fatura === 'Paga_aguardando_repasse' && a.flg_fpd === 0, 'Paga_aguardando_repasse conta como paga; FLG_FPD da Nio guardado');
const b = por['80000000002'];
ok(b && b.dias_atraso === 2 && b.flg_fpd === 0 && b.mes_pgto === '202611' && b.id_contrato === '9000002', 'números que vêm como texto são convertidos');
ok(por['80000000003'].situacao === 'paga' && por['80000000003'].dt_pagamento === '2026-11-30', 'fatura repetida: vale a linha com pagamento');
ok(por['80000000004'].situacao === 'em_aberto' && por['80000000004'].indicador === 'SPD' && por['80000000004'].dt_pagamento === null, 'em aberto sem data de pagamento; indicador SPD');
ok(a.localidade === 'CIDADE TESTE' && a.segmento === 'Varejo' && a.situacao_mensal === 'FECHADA', 'colunas renomeadas (LOCALIDADE, NM_SEG, SITUACAO_FATURA_MENSAL) lidas');
ok(a.bruto.NR_FATURA === 80000000001 && a.bruto.APELIDO === 'PARCEIRO TESTE', 'bruto guarda a linha como veio');
ok(p.desconhecidas.length === 0, 'nenhuma coluna desconhecida');
ok(p.resumo && p.resumo.mes === '202611' && p.resumo.total === 4 && p.resumo.pagas === 3 && p.resumo.pct_aberto === 25, 'Planilha1 lida como resumo (texto → número, "25,00%" → 25)');
ok(p.conferencia.tem_resumo && p.conferencia.ok === true, 'conferência: total × pagas × % aberto × faixas batem — ' + JSON.stringify(p.conferencia.itens.filter((i) => i.ok === false)));
ok(p.conferencia.itens.find((i) => i.nome === 'em aberto 10 a 15 dias').calculado === 1, 'faixa 10 a 15 dias contada pelas linhas em aberto');

// resumo que não bate: a leitura continua e a divergência aparece
const d = ler(montar(resumo(9, 3, '25,00%')));
ok(!d.erro && d.linhas.length === 4 && d.conferencia.ok === false, 'resumo divergente não barra a leitura; conferência = false');
ok(d.conferencia.itens.find((i) => i.nome === 'total de faturas').ok === false, 'a divergência aponta o item (total 9 × 4)');
// sem a Planilha1: lê, sem conferência
const s = ler(montar(null));
ok(!s.erro && s.linhas.length === 4 && s.conferencia.tem_resumo === false && s.conferencia.ok === null, 'sem a Planilha1: lê e avisa que não há resumo');
// base com outro nome de aba: recusa, não sai procurando
ok(!!ler(montar(resumo(4, 3, '25,00%'), dados, 'Plan2')).erro, 'aba da base com outro nome é recusada (nunca varre o arquivo)');
// aba certa sem as colunas
ok(!!ler(montar(null, [['A', 'B'], [1, 2]])).erro, 'aba certa sem as colunas é recusada');

// regras soltas
ok(situacao('Paga') === 'paga' && situacao('Aguardando_arrecadacao') === 'em_aberto' && situacao('Cancelada') === 'sem_cobranca' && situacao('Novo_status') === 'outra' && situacao(null) === 'outra', 'situação por status (paga · em_aberto · sem_cobranca · outra)');
ok(dataISO(46336) === '2026-11-10' && dataISO('10/11/2026') === '2026-11-10' && dataISO('2026-11-10T08:00:00') === '2026-11-10' && dataISO('lixo') === null && dataISO(202611) === null, 'datas: serial, DD/MM/AAAA, ISO; lixo e AAAAMM não viram data');

// ------------------------------------------------------------------ 2. exemplo de referencia-nio (colunas com o nome antigo)
console.log('2. FPD de exemplo (referencia-nio, aba Export)');
const ref = process.env.FPD_REF;
if (ref && fs.existsSync(ref)) {
  const r = ler(fs.readFileSync(ref));
  ok(!r.erro, 'lê sem erro' + (r.erro ? ': ' + r.erro : ''));
  ok(r.formato === 'exemplo' && r.aba === 'Export', "formato 'exemplo'");
  ok(r.lidas === 27510, `27.510 linhas lidas (leu ${r.lidas})`);
  ok(r.conferencia.tem_resumo === false, 'o exemplo não tem Planilha1');
  console.log(`  ${r.linhas.length} fatura(s) distinta(s) · sem chave ${r.semChave} · repetidas ${r.duplicadas} (o exemplo é anonimizado)`);
  console.log('  situações: ' + JSON.stringify(r.porSituacao) + ' · indicador: ' + JSON.stringify(r.porIndicador));
} else {
  console.log('  (FPD_REF não informado ou não existe: caso 2 PULADO)');
}

// ------------------------------------------------------------------ 3. arquivo real (opcional, só o resumo)
const real = process.env.FPD_REAL;
if (real && fs.existsSync(real)) {
  console.log('3. Arquivo real (só o resumo; nenhum dado é copiado)');
  const r = ler(fs.readFileSync(real));
  ok(!r.erro, 'lê sem erro' + (r.erro ? ': ' + r.erro : ''));
  if (!r.erro) {
    console.log(`  formato ${r.formato} · aba ${r.aba} · ${r.lidas} linha(s) · ${r.linhas.length} fatura(s) · sem chave ${r.semChave} · repetidas ${r.duplicadas}`);
    console.log('  situações: ' + JSON.stringify(r.porSituacao) + ' · indicador: ' + JSON.stringify(r.porIndicador));
    console.log('  meses de vencimento: ' + JSON.stringify(r.linhas.reduce((m, l) => { m[l.ref_vencto || '(vazio)'] = (m[l.ref_vencto || '(vazio)'] || 0) + 1; return m; }, {})));
    console.log('  colunas desconhecidas: ' + (r.desconhecidas.join(', ') || 'nenhuma'));
    console.log('  resumo do arquivo: ' + JSON.stringify(r.resumo));
    console.log('  conferência: ' + (r.conferencia.ok ? 'BATE' : 'NÃO BATE') + ' — ' + JSON.stringify(r.conferencia.itens));
    console.log('  datas e chaves preenchidas: ' + JSON.stringify({
      com_vencimento: r.linhas.filter((l) => l.dt_vencimento).length, com_pagamento: r.linhas.filter((l) => l.dt_pagamento).length,
      com_contrato: r.linhas.filter((l) => l.id_contrato).length, com_ordem: r.linhas.filter((l) => l.nr_ordem).length }));
  }
}

console.log();
if (falhas.length) { console.log(`VERMELHO — ${falhas.length} falha(s)`); process.exit(1); }
console.log('VERDE — importador do FPD do e-mail conferido');
