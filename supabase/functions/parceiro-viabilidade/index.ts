// NIOGEN | supabase/functions/parceiro-viabilidade/index.ts | 05/12/2026 — Claude Code / Opus 5.5 · migration 0499
// "Ver se tem Nio" do Pocket do Parceiro (Ricardo, 05/12: viabilidade pela API do DFV, sem o portal; sem fachada e fora da mancha =
// inviável; 200 m ou dentro da mancha = o backoffice confirma; localização do celular não — muitos parceiros vendem pela internet).
// POST { cep, numero, complemento?, cidade, uf, bairro? } com o JWT do parceiro:
//   1. confere que quem chama é parceiro ATIVO (o login do JWT por auth.getUser → parceiros.auth_user_id, status ativo);
//   1b. 0500: confere o limite de endereços por dia (parceiro_viab_cota) — passou, devolve {limite_excedido} sem ir ao DFV;
//   2. pergunta ao DFV pela dfv-consulta (a mesma da tela e da Mari; chamada server-to-server com a service role) — sai só CEP,
//      número, complemento, cidade e UF;
//   3. só quando o CEP não tem nenhuma fachada viável: o ponto do CEP (AwesomeAPI, centro do logradouro — o mesmo 1º geocodificador
//      do n8n da mancha; só o CEP sai do NIOGEN), para a mancha da Nio;
//   4. grava a consulta (parceiro_viab_registrar, service role — a regra do veredito fica no banco) e devolve
//      parceiro_consultar_endereco com o JWT do parceiro (atendimento, área e o veredito gravado).
// Qualquer falha no DFV ou no ponto vira "amarelo" (o backoffice confirma) — nunca um "não" por falta de resposta.
// Deploy: `npx supabase functions deploy parceiro-viabilidade --yes` (com verificação de JWT: o parceiro chama logado).
import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (corpo: unknown, status = 200) =>
  new Response(JSON.stringify(corpo), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
const so = (s: unknown) => String(s ?? '').replace(/\D/g, '');

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'Use POST.' }, 405);
  const t0 = Date.now();
  try {
    const url = Deno.env.get('SUPABASE_URL')!;
    const anon = Deno.env.get('SUPABASE_ANON_KEY')!;
    const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const quem = createClient(url, anon, {
      global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const adm = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });

    // quem é: o login do JWT (auth.getUser confere a assinatura) → o parceiro ATIVO desse login, lido com a service role
    // (parceiro_ativo_ou_erro não é executável por authenticated desde a 0362 — só dentro das funções do Pocket)
    const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
    const { data: u, error: eU } = await quem.auth.getUser(token);
    if (eU || !u?.user?.id) return json({ error: 'Entre pelo seu link do Pocket.' }, 403);
    const { data: par, error: eP } = await adm.from('parceiros').select('id, status').eq('auth_user_id', u.user.id).maybeSingle();
    if (eP || !par?.id) return json({ error: 'Acesso só para parceiros.' }, 403);
    if (par.status !== 'ativo') return json({ error: 'Seu cadastro ainda não está ativo.' }, 403);

    const b = await req.json().catch(() => ({}));
    const cep = so(b.cep);
    const numero = String(b.numero ?? '').trim().slice(0, 20);
    const complemento = String(b.complemento ?? '').trim().slice(0, 60);
    const cidade = String(b.cidade ?? '').trim().slice(0, 80);
    const uf = String(b.uf ?? '').trim().toUpperCase().slice(0, 2);
    const bairro = String(b.bairro ?? '').trim().slice(0, 80);
    if (cep.length !== 8 || !numero) return json({ error: 'Informe CEP e número.' }, 400);

    // 0500: limite de endereços por dia (repetir o mesmo endereço não gasta) — passou, nem pergunta ao DFV
    const { data: cota, error: eQ } = await adm.rpc('parceiro_viab_cota', { p_parceiro: par.id, p_cep: cep, p_numero: numero });
    if (!eQ && cota && cota.pode === false) {
      console.log(JSON.stringify({ parceiro: par.id, limite: cota.limite, usadas: cota.usadas }));
      return json({ limite_excedido: true, cota: { usadas: cota.usadas, limite: cota.limite },
        mensagem: `Você já consultou ${cota.limite} endereços hoje, o limite do dia. Amanhã libera de novo. Se for um cliente de verdade, fale com a gente.` });
    }

    // 2. DFV (resumo — nunca a lista de fachadas do CEP)
    let dfv: Record<string, unknown> | null = null;
    let erroDfv = '';
    try {
      const r = await fetch(`${url}/functions/v1/dfv-consulta`, {
        method: 'POST',
        headers: { apikey: service, Authorization: `Bearer ${service}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ cep, numero, complemento, uf, municipio: cidade }),
        signal: AbortSignal.timeout(20000),
      });
      const d = await r.json().catch(() => null);
      if (r.ok && d && typeof d.viabilidade === 'string') {
        const viz = d.regra_200m?.vizinha_mais_proxima ?? null;
        dfv = {
          fonte: d.fonte ?? null, regiao: d.regiao ?? null, atualizado_painel: d.atualizado_painel ?? null,
          viabilidade: d.viabilidade, match: d.match ?? null, total_fachadas_no_cep: Number(d.total_fachadas_no_cep ?? 0),
          logradouro: d.logradouro ?? null, bairro: d.bairro ?? null, classificacao: d.classificacao ?? null,
          vizinha: viz ? { numero: viz.numero ?? null, logradouro: viz.logradouro ?? null } : null,
        };
      } else erroDfv = d?.error ? String(d.error).slice(0, 160) : `dfv-consulta ${r.status}${d?.fonte ? ` (${d.fonte})` : ''}`;
    } catch (e) {
      erroDfv = String((e as Error)?.message ?? e).slice(0, 160);
    }

    // 3. ponto do CEP, só quando o CEP não tem fachada viável (a mancha decide entre vermelho e amarelo)
    let geo: Record<string, unknown> | null = null;
    if (dfv && dfv.viabilidade !== 'viavel' && Number(dfv.total_fachadas_no_cep) === 0) {
      try {
        const w = await fetch(`https://cep.awesomeapi.com.br/json/${cep}`, { signal: AbortSignal.timeout(8000) })
          .then((r) => (r.ok ? r.json() : null));
        if (w && w.lat && w.lng) geo = { lat: Number(w.lat), lon: Number(w.lng), origem: 'cep', fonte: 'awesomeapi' };
      } catch { /* sem ponto: amarelo */ }
    }

    // 4. grava (o veredito é do banco) e devolve a consulta do Pocket
    const { data: reg, error: eR } = await adm.rpc('parceiro_viab_registrar', {
      p_parceiro: par.id, p_cep: cep, p_numero: numero, p_complemento: complemento || null,
      p_dfv: dfv ?? (erroDfv ? { erro: erroDfv } : null), p_geo: geo,
    });
    const { data: cons, error: eC } = await quem.rpc('parceiro_consultar_endereco', {
      p_cep: cep, p_numero: numero, p_complemento: complemento || null, p_cidade: cidade, p_uf: uf || 'MG', p_bairro: bairro || null,
    });
    if (eC) { console.log(JSON.stringify({ parceiro: par.id, erro_consulta: eC.message })); return json({ error: eC.message }, 400); }
    console.log(JSON.stringify({ parceiro: par.id, veredito: cons?.veredito, motivo: cons?.motivo, dfv: dfv?.fonte ?? null,
      geo: !!geo, erro_dfv: erroDfv || undefined, erro_registro: eR?.message, ms: Date.now() - t0 }));
    return json({ ...cons, cota: reg?.cota ?? null });
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 500);
  }
});
