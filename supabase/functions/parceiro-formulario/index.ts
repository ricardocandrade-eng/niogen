// NIOGEN | supabase/functions/parceiro-formulario/index.ts | 14/12/2026 — Claude Code · migration 0535
// O link SÓ DE FORMULÁRIO do parceiro (docs/parceiro/venda.html?f=<chave>), que ele manda para os vendedores dele (Ricardo, 14/12:
// "esse só de formulário para receber as vendas"). Quem abre não tem login e não vê comissão, vendas nem o nome do parceiro.
// POST { chave, acao, ... }:
//   abrir                                            → { ok }            (confere a chave e conta a abertura)
//   consultar { cep, numero, complemento, cidade, uf, bairro } → { pode_seguir, cobertura, mensagem }
//   planos    { cidade, uf, bairro }                 → { planos: [...] } (sem comissão)
//   enviar    { p: {...} }                           → { mensagem }      (a venda entra no nome do parceiro)
// A regra toda fica no banco (parceiro_form_*, só service role), que usa as mesmas funções do Pocket. Aqui não se decide nada.
// consultar: a pergunta ao DFV e o ponto do CEP são os da parceiro-viabilidade (que exige o login do parceiro); mudou lá, mudar aqui.
// O limite de consultas é próprio (consultas_por_dia_form). Acabou, ou o DFV não respondeu → "a confirmar": nunca trava a venda.
// DEPLOY: `npx supabase functions deploy parceiro-formulario --no-verify-jwt` — quem chama não tem login; a porta é a chave.
import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (corpo: unknown, status = 200) =>
  new Response(JSON.stringify(corpo), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
const so = (s: unknown) => String(s ?? '').replace(/\D/g, '');
const txt = (s: unknown, n: number) => String(s ?? '').trim().slice(0, n);
// erro do banco: a frase escrita para o usuário (P0001) passa; qualquer outra vira texto neutro e fica só no log
const falha = (acao: string, e: { code?: string; message: string }) => {
  console.log(JSON.stringify({ acao, erro: e.message, codigo: e.code }));
  return e.code === 'P0001' ? json({ error: e.message }, 400) : json({ error: 'Algo deu errado. Tente de novo.' }, 500);
};

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'Use POST.' }, 405);
  try {
    const url = Deno.env.get('SUPABASE_URL')!;
    const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const adm = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });

    const bruto = await req.text();
    if (bruto.length > 20000) return json({ error: 'Pedido grande demais.' }, 413);
    let b: Record<string, unknown> = {};
    try { b = JSON.parse(bruto) ?? {}; } catch { /* segue vazio: cai no link inválido */ }

    const chave = txt(b.chave, 64).toLowerCase();
    const invalido = () => json({ error: 'Este link não vale mais.', codigo: 'link_invalido' }, 403);
    if (!/^[0-9a-f]{64}$/.test(chave)) return invalido();
    const { data: par, error: eQ } = await adm.rpc('parceiro_form_quem', { p_chave: chave, p_conta: b.acao === 'abrir' });
    if (eQ) return falha('quem', eQ);
    if (!par) return invalido();

    if (b.acao === 'abrir') return json({ ok: true });

    const cidade = txt(b.cidade, 80);
    const uf = txt(b.uf, 2).toUpperCase() || 'MG';
    const bairro = txt(b.bairro, 80) || null;

    if (b.acao === 'planos') {
      const { data, error } = await adm.rpc('parceiro_form_planos', { p_chave: chave, p_cidade: cidade, p_uf: uf, p_bairro: bairro });
      return error ? falha('planos', error) : json({ planos: data });
    }

    if (b.acao === 'enviar') {
      if (!b.p || typeof b.p !== 'object' || Array.isArray(b.p)) return json({ error: 'Faltam os dados da venda.' }, 400);
      const { data, error } = await adm.rpc('parceiro_form_enviar', { p_chave: chave, p: b.p });
      if (error) return falha('enviar', error);
      console.log(JSON.stringify({ parceiro: par, acao: 'enviar', ok: true }));
      return json(data);
    }

    if (b.acao === 'consultar') {
      const cep = so(b.cep);
      const numero = txt(b.numero, 20);
      const complemento = txt(b.complemento, 60);
      if (cep.length !== 8 || !numero) return json({ error: 'Informe CEP e número.' }, 400);
      const { data: cota } = await adm.rpc('parceiro_viab_cota', { p_parceiro: par, p_cep: cep, p_numero: numero, p_form: true });
      if (cota?.pode) {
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
          } else erroDfv = d?.error ? String(d.error).slice(0, 160) : `dfv-consulta ${r.status}`;
        } catch (e) {
          erroDfv = String((e as Error)?.message ?? e).slice(0, 160);
        }
        // ponto do CEP, só quando o CEP não tem fachada viável (a mancha decide entre "não" e "a confirmar")
        let geo: Record<string, unknown> | null = null;
        if (dfv && dfv.viabilidade !== 'viavel' && Number(dfv.total_fachadas_no_cep) === 0) {
          try {
            const w = await fetch(`https://cep.awesomeapi.com.br/json/${cep}`, { signal: AbortSignal.timeout(8000) })
              .then((r) => (r.ok ? r.json() : null));
            if (w && w.lat && w.lng) geo = { lat: Number(w.lat), lon: Number(w.lng), origem: 'cep', fonte: 'awesomeapi' };
          } catch { /* sem ponto: a confirmar */ }
        }
        const { error: eR } = await adm.rpc('parceiro_viab_registrar', {
          p_parceiro: par, p_cep: cep, p_numero: numero, p_complemento: complemento || null,
          p_dfv: dfv ?? (erroDfv ? { erro: erroDfv } : null), p_geo: geo, p_form: true,
        });
        if (eR || erroDfv) console.log(JSON.stringify({ parceiro: par, acao: 'consultar', erro_registro: eR?.message, erro_dfv: erroDfv || undefined }));
      }
      const { data, error } = await adm.rpc('parceiro_form_consultar', {
        p_chave: chave, p_cep: cep, p_numero: numero, p_complemento: complemento || null, p_cidade: cidade, p_uf: uf, p_bairro: bairro,
      });
      return error ? falha('consultar', error) : json(data);
    }

    return json({ error: 'Ação desconhecida.' }, 400);
  } catch (e) {
    console.log(JSON.stringify({ erro: String((e as Error)?.message ?? e) }));
    return json({ error: 'Algo deu errado. Tente de novo.' }, 500);
  }
});
