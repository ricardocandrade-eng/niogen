/* NIOGEN | docs/assets/fpd.js | 06/12/2026 — Claude Code (docs/Prompt_madrugada_frentes_estabilidade_051226_2347.md, bloco 4) [P013]
 * Leitura do FPD que a Nio manda por e-mail ("FATURAS_ABERTAS_PRE-FIBRA-FPD-…xlsx") — o único arquivo que traz FATURA PAGA
 * (DS_STATUS_FATURA, MES_PGTO, DT_PAGAMENTO, FLG_FPD, FAIXA, INDICADOR): a metade que falta do M-10 e do FPD/SPD/TPD.
 * Peça isolada (regra 15), no padrão do osab.js: reconhece o arquivo pelas colunas, não pelo nome, e devolve as linhas já no
 * formato de public.fpd_importar() (migration 0505 — NÃO aplicada em 06/12/2026).
 *
 * Três regras deste leitor:
 *   1. A ABA É FIXA PELO NOME. Lê só 'BASE_PRE_FPD_ABERTO' (e-mail) ou 'Export' (o exemplo de referencia-nio). Nunca varre o
 *      arquivo: em 30/11 o leitor genérico guardou 9 linhas de lixo da 'Planilha1' junto com as 2 faturas.
 *   2. DATA E NÚMERO VÊM COMO TEXTO no e-mail ('2026-11-10 00:00:00', '202611') e como data/serial no exemplo: os dois viram
 *      'AAAA-MM-DD' e 'AAAAMM', sem passar pelo fuso do navegador.
 *   3. A 'Planilha1' É SÓ CONFERÊNCIA: total × pagas × % aberto × faixas do resumo contra o que as linhas dizem. Divergência não
 *      apaga nada; vai junto para o banco, que mostra na conferência diária.
 * O arquivo não traz valor em R$, CPF nem nome. Inadimplência NÃO estorna comissão (contrato): nada aqui mexe em venda.
 * Teste: node tests/fpd_formatos.js
 */
(function () {
  'use strict';

  const ABAS = ['BASE_PRE_FPD_ABERTO', 'Export'];          // em ordem; nenhuma outra aba é lida como base
  const ABA_RESUMO = 'Planilha1';
  // O que os dois formatos têm de igual: é por isto que o arquivo é reconhecido.
  const OBRIGATORIAS = ['ID_CONTRATO', 'NR_FATURA', 'DS_STATUS_FATURA', 'DT_VENC_ORIG', 'DT_PAGAMENTO', 'nr_ordem', 'FLG_FPD', 'INDICADOR'];
  // As 5 colunas que mudaram de nome entre o exemplo (28/09) e o e-mail (30/11): [campo, nome no e-mail, nome no exemplo].
  const RENOMEADAS = [
    ['ref_vencto', 'REF_VENCTO', 'MES_VENC'],
    ['segmento', 'NM_SEG', 'nm_seg'],
    ['localidade', 'LOCALIDADE', 'nm_municipio'],
    ['apelido', 'APELIDO', 'nm_pdv_rel'],
    ['situacao_mensal', 'SITUACAO_FATURA_MENSAL', 'DS_SIT_FATURA'],
  ];

  const pad = (n, w = 2) => String(n).padStart(w, '0');

  // Data: serial do Excel, Date, 'AAAA-MM-DD[ HH:MM:SS]' ou 'DD/MM/AAAA' → 'AAAA-MM-DD'. Sem fuso: é data de calendário da Nio.
  function dataISO(v) {
    if (v == null || v === '') return null;
    if (v instanceof Date && !isNaN(v)) return `${v.getUTCFullYear()}-${pad(v.getUTCMonth() + 1)}-${pad(v.getUTCDate())}`;
    if (typeof v === 'number' && isFinite(v)) {
      if (v < 20000 || v > 80000) return null;             // não é serial de data plausível (1954–2119)
      const d = new Date(Math.round((v - 25569) * 86400000));
      return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
    }
    const s = String(v).trim();
    let m = s.match(/^(\d{4})-(\d{2})-(\d{2})(?:[ T]\d{1,2}:\d{2}(?::\d{2})?(?:\.\d+)?)?$/);
    if (m) return `${m[1]}-${m[2]}-${m[3]}`;
    m = s.match(/^(\d{2})\/(\d{2})\/(\d{4})(?:[ T]\d{1,2}:\d{2}(?::\d{2})?)?$/);
    if (m) return `${m[3]}-${m[2]}-${m[1]}`;
    return null;
  }
  const texto = (v) => {
    if (v == null) return null;
    const s = String(v).trim();
    return s === '' ? null : s;
  };
  // Identificador (fatura, contrato, ordem): número ou texto → só o texto, sem '.0' nem notação científica.
  const ident = (v) => {
    if (v == null || v === '') return null;
    if (typeof v === 'number' && isFinite(v)) return String(Math.round(v));
    const s = String(v).trim().replace(/\.0+$/, '');
    return s === '' ? null : s;
  };
  // Inteiro que pode vir como texto ('0', ' 12 ', '12,0').
  const inteiro = (v) => {
    if (v == null || v === '') return null;
    if (typeof v === 'number' && isFinite(v)) return Math.round(v);
    const s = String(v).trim().replace(/\./g, '').replace(',', '.');
    return /^-?\d+(\.\d+)?$/.test(s) ? Math.round(parseFloat(s)) : null;
  };
  // Mês de referência: 202611 (número ou texto) → '202611'.
  const anomes = (v) => { const s = ident(v); return s && /^20\d{2}(0[1-9]|1[0-2])$/.test(s) ? s : null; };
  // '0,00%' · '12,5%' · 0.125 → número em pontos percentuais.
  const percentual = (v) => {
    if (v == null || v === '') return null;
    if (typeof v === 'number' && isFinite(v)) return Math.round((v <= 1 ? v * 100 : v) * 100) / 100;
    const s = String(v).trim().replace('%', '').replace(/\./g, '').replace(',', '.');
    return /^-?\d+(\.\d+)?$/.test(s) ? Math.round(parseFloat(s) * 100) / 100 : null;
  };
  const semAcento = (s) => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase().replace(/\s+/g, ' ').trim();

  // A mesma regra de public.nio_fpd_situacao() (0505). Mudou lá, muda aqui.            -- CONFERIR com o Rogério (ver a migration)
  function situacao(status) {
    const s = semAcento(status).replace(/ /g, '_');
    if (!s) return 'outra';
    if (s === 'PAGA' || s === 'PAGA_AGUARDANDO_REPASSE') return 'paga';
    if (s === 'AGUARDANDO_ARRECADACAO' || s === 'EMITIDA') return 'em_aberto';
    if (['ZERADA', 'CANCELADA', 'AJUSTADA', 'ERRO_NAO_RECOBRAVEL', 'BAIXA_POR_ACORDO'].includes(s)) return 'sem_cobranca';
    return 'outra';
  }

  // Faixas do resumo ('10 a 15 Dias:' … '>= a 61 Dias:') contadas pelos dias de atraso das faturas EM ABERTO.   -- CONFERIR os limites
  const FAIXAS = [['10 a 15', 10, 14], ['15 a 30', 15, 29], ['30 a 45', 30, 44], ['45 a 55', 45, 54], ['55 a 60', 55, 60], ['>= 61', 61, 1e9]];
  const chaveFaixa = (rotulo) => {
    const s = semAcento(rotulo).replace(/DIAS?:?/g, '').replace(/\s+/g, ' ').trim();
    if (/^>=? ?A? ?61$/.test(s) || /^>=? ?61$/.test(s)) return '>= 61';
    const m = s.match(/^(\d+) A (\d+)$/);
    return m ? `${m[1]} a ${m[2]}` : null;
  };

  function lerResumo(wb) {
    const ws = wb.Sheets[ABA_RESUMO];
    if (!ws) return null;
    const linhas = XLSX.utils.sheet_to_json(ws, { header: 1, raw: true, defval: null, blankrows: false });
    const r = { aba: ABA_RESUMO, mes: null, pagas: null, total: null, pct_aberto: null, faixas: {} };
    for (const row of linhas.slice(0, 40)) {
      const k = semAcento(row && row[0]);
      const v = row ? row[1] : null;
      if (!k) continue;
      if (k.startsWith('MES FATURA')) r.mes = anomes(v);
      else if (k.startsWith('FATURA PAGA')) r.pagas = inteiro(v);
      else if (k.startsWith('TOTAL FATURA')) r.total = inteiro(v);
      else if (k.startsWith('% ABERTO')) r.pct_aberto = percentual(v);
      else { const f = chaveFaixa(row[0]); if (f) r.faixas[f] = inteiro(v); }
    }
    return r.total == null && r.pagas == null ? null : r;
  }

  // Resumo do arquivo × o que as linhas dizem. Não barra nada: devolve item a item para a tela e para o banco.
  function conferir(resumo, linhas) {
    if (!resumo) return { tem_resumo: false, ok: null, itens: [] };
    // Mês do resumo: bate com REF_VENCTO; se nenhuma linha casar, tenta MES_EMISSAO.                              -- CONFERIR qual dos dois
    let campo = 'ref_vencto';
    let doMes = resumo.mes ? linhas.filter((l) => l.ref_vencto === resumo.mes) : linhas;
    if (resumo.mes && !doMes.length) { campo = 'mes_emissao'; doMes = linhas.filter((l) => l.mes_emissao === resumo.mes); }
    const total = doMes.length;
    const pagas = doMes.filter((l) => l.situacao === 'paga').length;
    const pct = total ? Math.round(((total - pagas) / total) * 10000) / 100 : 0;
    const itens = [];
    const item = (nome, arquivo, calculado) => itens.push({ nome, arquivo, calculado, ok: arquivo == null ? null : arquivo === calculado });
    item('total de faturas', resumo.total, total);
    item('faturas pagas', resumo.pagas, pagas);
    item('% em aberto', resumo.pct_aberto, pct);
    for (const [rot, de, ate] of FAIXAS) {
      if (!(rot in resumo.faixas)) continue;
      item(`em aberto ${rot} dias`, resumo.faixas[rot],
        doMes.filter((l) => l.situacao === 'em_aberto' && l.dias_atraso != null && l.dias_atraso >= de && l.dias_atraso <= ate).length);
    }
    return { tem_resumo: true, mes: resumo.mes, campo_mes: campo, ok: itens.every((i) => i.ok !== false), itens };
  }

  // Lê o workbook (ArrayBuffer) e devolve as linhas já no formato de public.fpd_importar().
  function ler(buffer) {
    const wb = XLSX.read(buffer, { type: 'array', cellDates: false });
    const nome = ABAS.find((n) => wb.SheetNames.includes(n));
    if (!nome) return { erro: `Não parece o FPD do e-mail: não achei a aba ${ABAS.join(' nem ')}.` };
    const tudo = XLSX.utils.sheet_to_json(wb.Sheets[nome], { header: 1, raw: true, defval: null, blankrows: false });
    let cabI = -1;
    let cab = [];
    let faltam = OBRIGATORIAS;
    for (let i = 0; i < Math.min(tudo.length, 20); i++) {
      const c = (tudo[i] || []).map((x) => (x == null ? '' : String(x).trim()));
      const f = OBRIGATORIAS.filter((o) => !c.includes(o));
      if (f.length < faltam.length || cabI < 0) { cabI = i; cab = c; faltam = f; }
      if (!f.length) break;
    }
    if (faltam.length) return { erro: `Não parece o FPD do e-mail: na aba ${nome} faltam as colunas ${faltam.join(', ')}.` };

    const idx = Object.fromEntries(cab.map((c, i) => [c, i]));
    const col = (row, n) => (idx[n] == null ? null : row[idx[n]]);
    // Formato pelas colunas renomeadas: 'email' (REF_VENCTO…) ou 'exemplo' (MES_VENC…).
    const formato = idx.REF_VENCTO != null ? 'email' : idx.MES_VENC != null ? 'exemplo' : null;
    if (!formato) return { erro: `FPD: a aba ${nome} não tem REF_VENCTO nem MES_VENC — layout novo, avisar o Claude Code.` };
    const ren = Object.fromEntries(RENOMEADAS.map(([campo, noEmail, noExemplo]) => [campo, formato === 'email' ? noEmail : noExemplo]));
    const desconhecidas = cab.filter((c) => c && !CONHECIDAS.has(c));

    const porFatura = new Map();
    let lidas = 0;
    let semChave = 0;
    const porSituacao = {};
    const porIndicador = {};
    for (const row of tudo.slice(cabI + 1)) {
      if (!row || row.every((c) => c == null || c === '')) continue;
      lidas++;
      const nr_fatura = ident(col(row, 'NR_FATURA'));
      const id_contrato = ident(col(row, 'ID_CONTRATO'));
      const nr_ordem = ident(col(row, 'nr_ordem'));
      if (!nr_fatura || (!id_contrato && !nr_ordem)) { semChave++; continue; }
      const status = texto(col(row, 'DS_STATUS_FATURA'));
      const o = {
        nr_fatura,
        id_contrato,
        nr_ordem,
        nr_info_faturamento: ident(col(row, 'NR_INFO_FATURAMENTO')),
        indicador: texto(col(row, 'INDICADOR')),                 // FPD | SPD | TPD (1ª, 2ª ou 3ª fatura)
        tp_cliente: texto(col(row, 'TP_CLIENTE')),
        mes_emissao: anomes(col(row, 'MES_EMISSAO')),
        dt_geracao: dataISO(col(row, 'DT_GERACAO_FATURA')),
        ref_vencto: anomes(col(row, ren.ref_vencto)),
        dt_vencimento: dataISO(col(row, 'DT_VENC_ORIG')),
        mes_pgto: anomes(col(row, 'MES_PGTO')),
        dt_pagamento: dataISO(col(row, 'DT_PAGAMENTO')),
        dias_atraso: inteiro(col(row, 'NR_DIAS_ATRASO')),
        status_fatura: status,
        situacao: situacao(status),
        situacao_mensal: texto(col(row, ren.situacao_mensal)),
        flg_fpd: inteiro(col(row, 'FLG_FPD')),
        faixa: texto(col(row, 'FAIXA')),
        dt_ativacao: dataISO(col(row, 'dt_ativacao_particao')),
        forma_pgto: texto(col(row, 'ds_pgto')),
        segmento: texto(col(row, ren.segmento)),
        flg_mei: texto(col(row, 'flg_mei')),
        localidade: texto(col(row, ren.localidade)),
        uf: texto(col(row, 'sg_uf')),
        matricula_vendedor: texto(col(row, 'cd_tr_vdd_original')),
      };
      // bruto: a linha como veio (só no Supabase), com o nome de coluna do arquivo.
      o.bruto = Object.fromEntries(cab.map((c, i) => [c, row[i] == null ? null : row[i]]).filter(([c, v]) => c && v != null));
      porSituacao[o.situacao] = (porSituacao[o.situacao] || 0) + 1;
      porIndicador[o.indicador || '(vazio)'] = (porIndicador[o.indicador || '(vazio)'] || 0) + 1;
      // Fatura repetida no mesmo arquivo: fica a que tem pagamento; empate, a última linha.
      const atual = porFatura.get(nr_fatura);
      if (!atual || !(atual.dt_pagamento && !o.dt_pagamento)) porFatura.set(nr_fatura, o);
    }
    const linhas = [...porFatura.values()];
    const resumo = lerResumo(wb);
    return {
      formato,
      aba: nome,
      lidas,
      semChave,
      duplicadas: lidas - semChave - linhas.length,
      linhas,
      porSituacao,
      porIndicador,
      desconhecidas,
      resumo,
      conferencia: conferir(resumo, linhas),
    };
  }

  const CONHECIDAS = new Set(['NR_INFO_FATURAMENTO', 'ID_CONTRATO', 'TP_CLIENTE', 'NR_FATURA', 'MES_EMISSAO', 'DT_GERACAO_FATURA',
    'REF_VENCTO', 'MES_VENC', 'DT_VENC_ORIG', 'MES_PGTO', 'DT_PAGAMENTO', 'NR_DIAS_ATRASO', 'DS_STATUS_FATURA', 'dt_ativacao_particao',
    'nr_ordem', 'NM_SEG', 'nm_seg', 'flg_mei', 'ds_pgto', 'LOCALIDADE', 'nm_municipio', 'sg_uf', 'nm_bairro', 'tp_cdo', 'cd_sap_original',
    'cd_tr_vdd_original', 'FLG_FPD', 'EMITIDAS', 'nm_diretoria', 'nm_regional', 'cd_rede', 'gp_canal', 'GERENCIA', 'nm_gc', 'APELIDO',
    'nm_pdv_rel', 'REDE', 'SITUACAO_FATURA_MENSAL', 'DS_SIT_FATURA', 'FAIXA', 'INDICADOR']);

  const api = { ABAS, ABA_RESUMO, OBRIGATORIAS, ler, situacao, conferir, dataISO };
  if (typeof window !== 'undefined') window.NGFpd = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;   // node tests/fpd_formatos.js
})();
