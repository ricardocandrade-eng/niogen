// NIOGEN | supabase/functions/parceiro-acesso/index.ts | 10/11/2026 — Claude Code (docs/Prompt_pocket_parceiro_101126_2025.md)
// 05/12/2026 (0497, Ricardo: "Sim, link fixo"): o acesso deixa de ser um link de uso único de 1 h e vira um LINK FIXO por parceiro.
// Dois usos:
//  A) ADMIN logado, { parceiro_id [, trocar, motivo] } — botões da gaveta do parceiro (parceiros.html):
//     1. confere que quem chama é admin (meu_perfil() com o JWT dele);
//     2. cria (uma vez) o login do Pocket do parceiro — e-mail técnico, nunca usado para enviar nada; app_metadata.tipo = 'parceiro'
//        (o trigger _usuario_novo não cria linha em `usuarios`, então o parceiro nunca enxerga o NIOGEN);
//     3. vincula parceiros.auth_user_id (RPC parceiro_vincular_login, só service role);
//     4. devolve a chave do link fixo (parceiro_link_garantir, ou parceiro_link_trocar com motivo), chamada COM O JWT do admin
//        (fica o autor). A tela monta …/parceiro/?c=<chave> e abre o WhatsApp.
//  B) POCKET, sem login, { chave } — o parceiro abriu o link fixo:
//     confere a chave (parceiro_link_usar: link ativo e parceiro ativo; conta o uso) e gera na hora um magic link de uso único,
//     devolvendo SÓ o token_hash, que o próprio Pocket troca pela sessão (verifyOtp). O parceiro nunca vê esse token.
// A service role vem do ambiente da função (Supabase); nada de segredo no front, no repo ou no Drive.
// DEPLOY: `npx supabase functions deploy parceiro-acesso --no-verify-jwt` — o Pocket chama sem login e a chave pública do projeto
// (sb_publishable_…) não é JWT; o gateway recusaria. A porta fica no código: admin por meu_perfil() com o JWT dele; Pocket pela chave.
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2.45.4';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (corpo: unknown, status = 200) =>
  new Response(JSON.stringify(corpo), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });

// login técnico do parceiro no Supabase Auth: cria uma vez e vincula. Devolve o e-mail do login.
async function garantirLogin(adm: SupabaseClient, p: { id: string; nome: string; auth_user_id: string | null }) {
  let uid: string | null = p.auth_user_id;
  let email = `parceiro-${p.id}@parceiros.niogen.app`;
  if (uid) {
    const { data: u, error: eU } = await adm.auth.admin.getUserById(uid);
    if (eU || !u?.user) uid = null;
    else email = u.user.email ?? email;
  }
  if (!uid) {
    const { data: cu, error: eC } = await adm.auth.admin.createUser({
      email, email_confirm: true, app_metadata: { tipo: 'parceiro', parceiro_id: p.id }, user_metadata: { nome: p.nome },
    });
    if (eC || !cu?.user) throw new Error(`Não criou o login: ${eC?.message ?? 'erro'}`);
    uid = cu.user.id;
  }
  if (uid !== p.auth_user_id) {
    const { error: eV } = await adm.rpc('parceiro_vincular_login', { p_parceiro: p.id, p_auth: uid });
    if (eV) throw new Error(`Não vinculou o login: ${eV.message}`);
  }
  return email;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'Use POST.' }, 405);
  try {
    const url = Deno.env.get('SUPABASE_URL')!;
    const anon = Deno.env.get('SUPABASE_ANON_KEY')!;
    const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const adm = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
    const corpo = await req.json().catch(() => ({}));

    // B) Pocket: entrar pelo link fixo
    if (typeof corpo.chave === 'string') {
      const chave = corpo.chave.trim().toLowerCase();
      if (!/^[0-9a-f]{64}$/.test(chave)) return json({ error: 'Link inválido.', codigo: 'link_invalido' }, 403);
      const { data: pid, error: eU } = await adm.rpc('parceiro_link_usar', { p_chave: chave });
      if (eU) return json({ error: eU.message }, 500);
      if (!pid) return json({ error: 'Este link não vale mais.', codigo: 'link_invalido' }, 403);
      const { data: p, error: eP } = await adm.from('parceiros').select('id, nome, auth_user_id').eq('id', pid).maybeSingle();
      if (eP || !p) return json({ error: eP?.message ?? 'Parceiro não encontrado.' }, 500);
      const email = await garantirLogin(adm, p);
      const { data: lk, error: eL } = await adm.auth.admin.generateLink({ type: 'magiclink', email });
      if (eL || !lk?.properties?.hashed_token) return json({ error: `Não gerou o acesso: ${eL?.message ?? 'erro'}` }, 500);
      return json({ token_hash: lk.properties.hashed_token });
    }

    // A) Admin: gerar / trocar o link fixo
    const quem = createClient(url, anon, { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } } });
    const { data: perfil, error: ePerfil } = await quem.rpc('meu_perfil');
    if (ePerfil || perfil !== 'admin') return json({ error: 'Só o admin envia o acesso do parceiro.' }, 403);

    const { parceiro_id, trocar, motivo } = corpo;
    if (!parceiro_id || !/^[0-9a-f-]{36}$/i.test(parceiro_id)) return json({ error: 'Parceiro inválido.' }, 400);
    const { data: p, error: eP } = await adm.from('parceiros').select('id, nome, whatsapp, status, auth_user_id').eq('id', parceiro_id).maybeSingle();
    if (eP) return json({ error: eP.message }, 500);
    if (!p) return json({ error: 'Parceiro não encontrado.' }, 404);
    if (p.status !== 'ativo') return json({ error: 'Aprove o parceiro antes de enviar o acesso.' }, 400);

    await garantirLogin(adm, p);
    const { data: link, error: eK } = trocar
      ? await quem.rpc('parceiro_link_trocar', { p_parceiro: p.id, p_motivo: String(motivo ?? '') })
      : await quem.rpc('parceiro_link_garantir', { p_parceiro: p.id });
    if (eK || !link?.chave) return json({ error: eK?.message ?? 'Não gerou o link.' }, 400);
    return json({ link, whatsapp: p.whatsapp, nome: p.nome });
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 500);
  }
});
