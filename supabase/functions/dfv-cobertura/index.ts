// NIOGEN | supabase/functions/dfv-cobertura/index.ts | 30/11/2026 — Claude Code (Opus 5.5) · migration 0453
// MAPA DE COBERTURA DO DFV, atualizado sozinho. Só leitura no DFV da Nio (API do Power BI, a mesma da dfv-consulta — regra 5).
// Chamada pelo pg_cron 'dfv_cobertura' a cada 5 min das 0h às 3h59 de Brasília. Cada chamada:
//   1. pede ao banco as cidades vencidas (dfv_cobertura_fila: config_area sem medida ou medida há mais de dias_refazer, até `lote`);
//   2. para cada cidade, UMA consulta agregada ao DFV (BASE_HP_F, Where MUNICIPIO + UF, agrupada por BAIRRO × CEP, com SOMA de
//      HP_TOT, HP_LIVRE e HC_TOT e o máximo de dt_dfv_particao) — se o nome da GDP não achar nada, tenta sem acento e com acento;
//      pausa de pausa_ms (≥ 1,5 s) entre chamadas;
//   3. domicílios do Censo 2022 (IBGE SIDRA, tabela 4712, variável 381) quando a cidade ainda não tem;
//   4. grava pela dfv_cobertura_gravar (uma cidade por vez: cidade + prefixos de CEP com porta livre). Erro → grava o erro e segue.
// Para no orcamento_s (110 s) para caber no tempo da edge function; o resto fica para a rodada seguinte.
// Corpo opcional: {"area_ids": [..], "forcar": true} — forçar (medir de novo uma cidade em dia) só com o JWT de um admin.
// Sem dado de cliente na entrada nem na saída (só contagens). A configuração da API do DFV é a mesma da dfv-consulta.
// Deploy com --no-verify-jwt (como o ferramentas-vigia): chamada a mais, sem admin, só mede cidade vencida — a mesma da madrugada.
import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (corpo: unknown, status = 200) =>
  new Response(JSON.stringify(corpo), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
const dormir = (ms: number) => new Promise((r) => setTimeout(r, ms));

type Regiao = { cod: string; chave: string; model: number };
type CfgApi = { cluster: string; entidade?: string; regioes: Regiao[] };
type Cidade = { area_id: number; uf: string; cidade: string; municipio: string; cod_ibge: number | null; domicilios: number | null };
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'Use POST.' }, 405);
  const t0 = Date.now();
  try {
    const url = Deno.env.get('SUPABASE_URL')!;
    const sb = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
    const b = await req.json().catch(() => ({}));
    const areaIds = Array.isArray(b.area_ids) ? b.area_ids.map(Number).filter((n: number) => n > 0).slice(0, 60) : null;

    // forçar só com admin logado (o JWT de quem chamou)
    let forcar = false;
    if (b.forcar === true && areaIds?.length) {
      const quem = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
        global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
      });
      const { data: perfil } = await quem.rpc('meu_perfil');
      if (perfil !== 'admin') return json({ error: 'Medir de novo uma cidade em dia é só do admin.' }, 403);
      forcar = true;
    }

    const [{ data: fila, error: eFila }, { data: cfgRow }] = await Promise.all([
      sb.rpc('dfv_cobertura_fila', { p_lote: null, p_area_ids: areaIds, p_forcar: forcar }),
      sb.from('config_regras').select('valor').eq('chave', 'dfv_api').maybeSingle(),
    ]);
    if (eFila) return json({ error: eFila.message }, 500);
    const cidades = (fila?.cidades ?? []) as Cidade[];
    if (!cidades.length) return json({ ok: true, cidades: 0, ms: Date.now() - t0, nota: fila?.desligado ? 'desligado' : 'nada vencido' });
    const api = cfgRow?.valor as CfgApi | null;
    if (!api?.cluster || !api.regioes?.length) return json({ error: 'config_regras.dfv_api sem cluster/regiões' }, 500);
    const pausa = Math.max(1500, Number(fila.cfg?.pausa_ms) || 1500);
    const janela = Number(fila.cfg?.janela) || 30000;
    const orcamento = (Number(fila.cfg?.orcamento_s) || 110) * 1000;
    const regUf = (fila.cfg?.regiao_por_uf ?? {}) as Record<string, string>;

    const feitas: unknown[] = [];
    let primeira = true;
    for (const c of cidades) {
      if (Date.now() - t0 > orcamento) { feitas.push({ area_id: c.area_id, adiada: true }); continue; }
      let r: Linha;
      try {
        const reg = api.regioes.find((x) => x.cod === regUf[c.uf]);
        if (!reg) throw new Error(`UF ${c.uf} sem região do DFV em dfv_cobertura.regiao_por_uf`);
        let linhas: Linha[] = [];
        let usado: string | null = null;
        for (const nome of nomes(c)) {
          if (!primeira) await dormir(pausa);
          primeira = false;
          linhas = await agregado(api, reg, nome, c.uf, janela);
          usado = nome;
          if (linhas.length) break;
        }
        const m = medir(linhas);
        let dom = c.domicilios;
        if (m.portas > 0 && !dom && c.cod_ibge) dom = await domicilios(c.cod_ibge);
        r = { area_id: c.area_id, municipio_dfv: linhas.length ? usado : null, particao: m.particao, bairros: m.bairros,
              portas: m.portas, livres: m.livres, ja_nio: m.ja_nio, domicilios: dom, prefixos: m.prefixos, fonte: 'api' };
      } catch (e) {
        r = { area_id: c.area_id, erro: String((e as Error)?.message ?? e).slice(0, 300) };
      }
      const { data: g, error: eg } = await sb.rpc('dfv_cobertura_gravar', { p: r });
      feitas.push(eg ? { area_id: c.area_id, erro: eg.message } : g);
    }
    // só contagens na saída
    return json({ ok: true, cidades: cidades.length, gravadas: feitas.filter((x) => (x as Linha)?.ok).length,
                  erros: feitas.filter((x) => (x as Linha)?.erro).length, adiadas: feitas.filter((x) => (x as Linha)?.adiada).length,
                  resultado: feitas, ms: Date.now() - t0 });
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 500);
  }
});

const semAcento = (s: string) => s.normalize('NFKD').replace(/[̀-ͯ]/g, '');
function nomes(c: Cidade): string[] {
  const base = c.cidade.replace(/\s*\(.*\)|,.*$/g, '').trim().toUpperCase();
  return [...new Set([c.municipio, semAcento(base), base].filter(Boolean))];
}

// Linhas BAIRRO × CEP → números da cidade e prefixos de 5 dígitos. Um CEP em dois bairros soma antes (como no estudo de 30/11).
function medir(linhas: Linha[]) {
  const n = (v: unknown) => Number(v) || 0;
  const porCep = new Map<string, { hp: number; livre: number; hc: number }>();
  const bairros = new Set<string>();
  let portas = 0, livres = 0, ja = 0, part = 0;
  for (const l of linhas) {
    portas += n(l.hp); livres += n(l.livre); ja += n(l.hc);
    part = Math.max(part, n(l.part));
    if (l.bairro) bairros.add(String(l.bairro).trim());
    const cep = String(l.cep ?? '').replace(/\D/g, '');
    if (cep.length !== 8) continue;
    const x = porCep.get(cep) ?? { hp: 0, livre: 0, hc: 0 };
    x.hp += n(l.hp); x.livre += n(l.livre); x.hc += n(l.hc);
    porCep.set(cep, x);
  }
  const pre = new Map<string, { livres: number; ceps: number; soma: number }>();
  for (const [cep, x] of porCep) {
    if (x.livre <= 0) continue;
    const p = pre.get(cep.slice(0, 5)) ?? { livres: 0, ceps: 0, soma: 0 };
    p.livres += x.livre; p.ceps += 1; p.soma += x.hp > 0 ? x.hc / x.hp : 0;
    pre.set(cep.slice(0, 5), p);
  }
  const d = part ? new Date(part) : null;
  return {
    portas, livres, ja_nio: ja, bairros: bairros.size,
    particao: d ? d.toISOString().slice(0, 10) : null,
    prefixos: [...pre].map(([prefixo, p]) => ({ prefixo, livres: p.livres, ceps: p.ceps, ocup: Math.round((p.soma / p.ceps) * 1000) / 1000 })),
  };
}

// ====================================================================== API do Power BI (só leitura)
async function agregado(api: CfgApi, reg: Regiao, municipio: string, uf: string, janela: number): Promise<Linha[]> {
  const ent = api.entidade || 'BASE_HP_F';
  const col = (c: string) => ({ Column: { Expression: { SourceRef: { Source: 'b' } }, Property: c } });
  const agg = (c: string, f: number) => ({ Aggregation: { Expression: col(c), Function: f } });   // 0 soma · 4 máximo
  const igual = (c: string, v: string) => ({ Condition: { Comparison: { ComparisonKind: 0, Left: col(c),
    Right: { Literal: { Value: `'${v.replace(/'/g, "''")}'` } } } } });
  const sel = [{ ...col('BAIRRO'), Name: 'bairro' }, { ...col('CEP'), Name: 'cep' }, { ...agg('HP_TOT', 0), Name: 'hp' },
    { ...agg('HP_LIVRE', 0), Name: 'livre' }, { ...agg('HC_TOT', 0), Name: 'hc' }, { ...agg('dt_dfv_particao', 4), Name: 'part' }];
  const corpo = {
    version: '1.0.0',
    queries: [{ Query: { Commands: [{ SemanticQueryDataShapeCommand: {
      Query: { Version: 2, From: [{ Name: 'b', Entity: ent, Type: 0 }], Select: sel, Where: [igual('MUNICIPIO', municipio), igual('UF', uf)] },
      Binding: { Primary: { Groupings: [{ Projections: sel.map((_, i) => i) }] },
        DataReduction: { DataVolume: 4, Primary: { Window: { Count: janela } } }, Version: 1 },
    } }] } }],
    cancelQueries: [], modelId: reg.model,
  };
  const r = await fetch(`${api.cluster.replace(/\/+$/, '')}/public/reports/querydata?synchronous=true`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json;charset=UTF-8', Accept: 'application/json', 'X-PowerBI-ResourceKey': reg.chave,
      Origin: 'https://app.powerbi.com', Referer: 'https://app.powerbi.com/',
      ActivityId: crypto.randomUUID(), RequestId: crypto.randomUUID(),
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    },
    body: JSON.stringify(corpo),
    signal: AbortSignal.timeout(45000),
  });
  if (!r.ok) throw new Error(`Power BI respondeu ${r.status}`);
  const d = await r.json();
  const data = d?.results?.[0]?.result?.data;
  const erro = JSON.stringify(data?.dsr?.DataShapes ?? '').match(/"code":"([^"]+)"/);
  if (erro) throw new Error(`Power BI recusou a consulta (${erro[1]})`);
  if (!data?.dsr?.DS) throw new Error('Power BI sem dados na resposta');
  if (data.dsr.DS[0]?.RT) throw new Error(`resposta cortada em ${janela} linhas — aumentar dfv_cobertura.janela`);
  return decodificar(data);
}

// Resposta querydata → linhas {coluna: valor}. Formato DSR v2 — o mesmo decodificador da dfv-consulta.
// deno-lint-ignore no-explicit-any
function decodificar(data: any): Linha[] {
  const nome: Record<string, string> = {};
  for (const s of data.descriptor?.Select ?? []) nome[s.Value] = s.Name;
  const ds = data.dsr.DS[0];
  const dicts = ds.ValueDicts ?? {};
  const linhas: Linha[] = [];
  // deno-lint-ignore no-explicit-any
  const dm = (rows: any[], pai: Linha) => {
    // deno-lint-ignore no-explicit-any
    let esquema: any[] | null = null;
    // deno-lint-ignore no-explicit-any
    let ant: any[] = [];
    for (const r of rows) {
      if (r.S) { esquema = r.S; ant = new Array(r.S.length).fill(null); }
      if (!esquema) continue;
      const rep = r.R ?? 0, nul = r['Ø'] ?? 0;
      const c = [...(r.C ?? [])];
      // deno-lint-ignore no-explicit-any
      const atual: any[] = esquema.map((col, i) => {
        // deno-lint-ignore no-explicit-any
        let v: any;
        if (col.N in r) v = r[col.N];
        else if ((rep >> i) & 1) v = ant[i];
        else if ((nul >> i) & 1) v = null;
        else v = c.length ? c.shift() : null;
        if (col.DN && typeof v === 'number') v = dicts[col.DN][v];
        return v;
      });
      ant = atual;
      const vals: Linha = { ...pai };
      esquema.forEach((col, i) => { vals[nome[col.N] ?? col.N] = atual[i]; });
      if (r.M) {
        // deno-lint-ignore no-explicit-any
        for (const filho of r.M) for (const sub of Object.values(filho)) dm(sub as any[], vals);
      } else linhas.push(vals);
    }
  };
  for (const ph of ds.PH ?? []) for (const rows of Object.values(ph)) dm(rows as unknown[], {});
  return linhas;
}

// ====================================================================== IBGE SIDRA (público)
async function domicilios(cod: number): Promise<number | null> {
  try {
    const r = await fetch(`https://apisidra.ibge.gov.br/values/t/4712/n6/${cod}/v/381/p/2022`, { signal: AbortSignal.timeout(15000) });
    if (!r.ok) return null;
    const d = await r.json();
    const v = Number(d?.[1]?.V);
    return Number.isFinite(v) && v > 0 ? v : null;
  } catch {
    return null;
  }
}
