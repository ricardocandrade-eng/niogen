#!/usr/bin/env python3
# NIOGEN | n8n/deploy_mancha_nio.py | 04/12/2026 — Claude Code / Opus 5.5 (P169, migration 0492)
# Workflow n8n "mancha_nio": importa a MANCHA da Nio (polígonos das células da rede, status de venda livre · semi · bloqueada)
# do CSV público por UF — https://raw.githubusercontent.com/timercs/kmz/main/csv/<UF>.csv (Time de Performance Canais da Nio;
# o mesmo dado do mapa ocup.html, lido direto do CSV, sem raspar a tela).
#
#  Importação: SAIU DO n8n (0494, 04/12 22h35). A 1ª carga por aqui (CSV de MG, 7,4 MB) derrubou o n8n por memória — o mesmo
#   n8n da Mari. Agora o banco baixa o CSV (pg_net) e lê (mancha_csv_carregar): pg_cron mancha_baixar às 3h20 e mancha_processar
#   a cada 2 min das 3h22 às 4h58 (Brasília). Carga avulsa, pelo SQL (CLI do Supabase):
#   select public.mancha_baixar(array['MG']);  e, alguns segundos depois,  select public.mancha_processar();  (uma UF por chamada).
#  Resgate (rota /niogen-mancha-nio-resgate, uma vez — P169 item 9): mancha_resgate_candidatos (Saída sem cobertura dos últimos
#   60 dias com CEP e número) → coordenada pelo CEP no OpenStreetMap (1 por segundo; só o CEP sai daqui — nunca nome, telefone
#   ou CPF) → mancha_resgate_gravar (célula livre = tarefa 🔥 "Dentro da mancha da Nio" no Conferir/Live 2.0; não reabre).
#
# Credenciais (só nomes): "Supabase Nio (service role)", "MARI_TESTE_SECRET" (rotas de teste). Chave do n8n: N8N_API_KEY_NIO.
# Uso: python n8n/deploy_mancha_nio.py build | criar | estrutura | ativar | desativar | exportar | resgate

import datetime
import json
import os
import sys
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import deploy_mari as dm   # noqa: E402

AQUI = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(AQUI)
WF_NOME = 'mancha_nio'
ID_KEY = f'{WF_NOME}_workflow_id'
EXPORT = os.path.join(AQUI, f'{WF_NOME}.json')
ROTA_RESGATE = 'niogen-mancha-nio-resgate'

# Coordenada aproximada pelo CEP (precisão "provável"): OpenStreetMap (Nominatim, busca por CEP); se não achar, BrasilAPI.
# Só o CEP sai do NIOGEN. Usado aqui (resgate) e no mari_viabilidade (nó "5d · Onde fica").
JS_GEO = r"""
const GEO_ERROS = [];   // amostra das falhas (fonte: mensagem), para o resumo
async function geoCep(helpers, cep) {
  cep = String(cep || '').replace(/\D/g, '');
  if (cep.length !== 8) return null;
  const ua = { 'User-Agent': 'niogen-mancha/1.0', 'Accept-Language': 'pt-BR' };
  // 1ª fonte: AwesomeAPI (CEP brasileiro, centro do logradouro) — achou 12 de 12 no resgate de 04/12; OSM e BrasilAPI, 2 de 12
  try {
    const w = await helpers.httpRequest({ method: 'GET', url: 'https://cep.awesomeapi.com.br/json/' + cep, timeout: 8000, json: true });
    if (w && w.lat && w.lng) return { lat: Number(w.lat), lon: Number(w.lng), origem: 'cep', fonte: 'awesomeapi' };
  } catch (e) { if (GEO_ERROS.length < 5) GEO_ERROS.push(String(e.message || e).slice(0, 120)); /* tenta a outra fonte */ }
  try {
    const r = await helpers.httpRequest({ method: 'GET', url: 'https://nominatim.openstreetmap.org/search', headers: ua, timeout: 8000, json: true,
      qs: { postalcode: cep.slice(0, 5) + '-' + cep.slice(5), country: 'Brazil', format: 'json', limit: 1 } });
    const a = Array.isArray(r) ? r[0] : null;
    if (a && a.lat && a.lon) return { lat: Number(a.lat), lon: Number(a.lon), origem: 'cep', fonte: 'osm' };
  } catch (e) { if (GEO_ERROS.length < 5) GEO_ERROS.push(String(e.message || e).slice(0, 120)); /* tenta a outra fonte */ }
  try {
    const b = await helpers.httpRequest({ method: 'GET', url: 'https://brasilapi.com.br/api/cep/v2/' + cep, timeout: 8000, json: true });
    const c = b && b.location && b.location.coordinates;
    if (c && c.latitude && c.longitude) return { lat: Number(c.latitude), lon: Number(c.longitude), origem: 'cep', fonte: 'brasilapi' };
  } catch (e) { /* sem coordenada: a mancha não decide */ }
  return null;
}
"""

JS_RESGATE = JS_GEO + r"""
// Resgate: cada candidato → coordenada pelo CEP (1 por segundo, regra do OpenStreetMap) → mancha_resgate_gravar
const lista = $('r2 · Candidatos').first().json.body || [];
const itens = [];
const cache = {};
for (const c of lista) {
  const cep = String(c.cep || '').replace(/\D/g, '');
  if (!(cep in cache)) { cache[cep] = await geoCep(this.helpers, cep); await new Promise(r => setTimeout(r, 1100)); }
  const g = cache[cep];
  itens.push({ conversa_id: c.conversa_id || null, venda_id: c.venda_id || null, saida_em: c.saida_em || null,
               lat: g ? g.lat : null, lon: g ? g.lon : null, origem: 'resgate' });
}
return [{ json: { p_itens: itens, candidatos: lista.length, ceps: Object.keys(cache).length,
                  sem_ponto: Object.values(cache).filter(v => !v).length, erros: GEO_ERROS } }];
"""


def build(ids):
    cred = ids.get('credenciais', {})
    sb_cred = {'supabaseApi': {'id': cred.get('supabase', ''), 'name': dm.CRED_SUPABASE}}
    te_cred = {'httpHeaderAuth': {'id': cred.get('teste', ''), 'name': dm.CRED_TESTE}}
    nodes = []

    def add(name, ntype, ver, params, x, y, **extra):
        n = {'parameters': params, 'name': name, 'type': ntype, 'typeVersion': ver, 'position': [x, y],
             'id': str(uuid.uuid5(uuid.NAMESPACE_URL, f'niogen/{WF_NOME}/{name}'))}
        n.update(extra)
        nodes.append(n)

    def rpc(name, fn, body, x, y, timeout=60000, **extra):
        add(name, 'n8n-nodes-base.httpRequest', 4.2, {
            'method': 'POST', 'url': f'{dm.SB}/rest/v1/rpc/{fn}', 'authentication': 'predefinedCredentialType',
            'nodeCredentialType': 'supabaseApi', 'sendBody': True, 'specifyBody': 'json', 'jsonBody': body,
            'options': {'timeout': timeout, 'response': {'response': {'fullResponse': True}}}}, x, y, credentials=sb_cred, **extra)

    def code(name, js, x, y, uma_vez=True):
        p = {'jsCode': js.strip()}
        if not uma_vez:
            p['mode'] = 'runOnceForEachItem'
        add(name, 'n8n-nodes-base.code', 2, p, x, y)

    def gancho(name, rota, x, y):
        add(name, 'n8n-nodes-base.webhook', 2,
            {'httpMethod': 'POST', 'path': rota, 'authentication': 'headerAuth', 'responseMode': 'lastNode', 'options': {}},
            x, y, credentials=te_cred, webhookId=str(uuid.uuid5(uuid.NAMESPACE_URL, f'niogen/{WF_NOME}/{rota}')))

    # resgate (uma vez) — a importação é do banco (0494)
    gancho('r1 · rota do resgate', ROTA_RESGATE, 0, 480)
    rpc('r2 · Candidatos', 'mancha_resgate_candidatos', '={{ JSON.stringify({ p_dias: Number(($json.body || {}).dias) || 60 }) }}',
        220, 480)
    code('r3 · Onde fica (CEP)', JS_RESGATE, 440, 480)
    rpc('r4 · Gravar o resgate', 'mancha_resgate_gravar', '={{ JSON.stringify({ p_itens: $json.p_itens }) }}', 660, 480,
        timeout=120000)

    ligacoes = [('r1 · rota do resgate', 'r2 · Candidatos'), ('r2 · Candidatos', 'r3 · Onde fica (CEP)'),
                ('r3 · Onde fica (CEP)', 'r4 · Gravar o resgate')]
    conns = {}
    for o, d in ligacoes:
        conns.setdefault(o, {'main': [[]]})['main'][0].append({'node': d, 'type': 'main', 'index': 0})
    settings = {'executionOrder': 'v1', 'saveDataErrorExecution': 'all', 'saveDataSuccessExecution': 'none',
                'saveManualExecutions': False, 'timezone': 'America/Sao_Paulo'}
    if ids.get('workflow_id'):
        settings['errorWorkflow'] = ids['workflow_id']
    return {'name': WF_NOME, 'nodes': nodes, 'connections': conns, 'settings': settings}


def salvar(wf):
    dm.checar_sem_segredo(wf)
    keep = {k: wf[k] for k in ('name', 'nodes', 'connections', 'settings') if k in wf}
    keep['active'] = wf.get('active', False)
    with open(EXPORT, 'w', encoding='utf-8') as f:
        json.dump(keep, f, ensure_ascii=False, indent=2)
        f.write('\n')
    print(f'export: {os.path.relpath(EXPORT, REPO)} ({len(keep["nodes"])} nós, active={keep["active"]})')


def cmd_criar():
    ids = dm.ler_ids()
    if ids.get(ID_KEY):
        raise SystemExit(f'já existe {ID_KEY} {ids[ID_KEY]} — nada foi criado.')
    if any(w.get('name') == WF_NOME for w in dm.api('GET', '/workflows?limit=250').get('data', [])):
        raise SystemExit(f'já existe um workflow chamado {WF_NOME} no n8n — nada foi criado.')
    wf = build(ids)
    dm.checar_sem_segredo(wf)
    r = dm.api('POST', '/workflows', wf)
    ids[ID_KEY] = r['id']
    dm.gravar_ids(ids)
    print(f'criado: {WF_NOME} ({r["id"]}), active={r.get("active")}')
    cmd_exportar()


def cmd_estrutura():
    ids = dm.ler_ids()
    atual = dm.api('GET', f'/workflows/{ids[ID_KEY]}')
    os.makedirs(os.path.join(AQUI, 'backups'), exist_ok=True)
    bk = os.path.join(AQUI, 'backups', f"{WF_NOME}_{datetime.datetime.now():%d%m%y_%H%M%S}.json")
    with open(bk, 'w', encoding='utf-8') as f:
        json.dump(atual, f, ensure_ascii=False, indent=2)
    print('backup:', os.path.relpath(bk, REPO))
    dm.put(ids[ID_KEY], build(ids))
    print('ok (active =', dm.api('GET', f'/workflows/{ids[ID_KEY]}').get('active'), ')')
    cmd_exportar()


def cmd_ativar(ligar=True):
    ids = dm.ler_ids()
    dm.api('POST', f'/workflows/{ids[ID_KEY]}/{"activate" if ligar else "deactivate"}')
    print('active:', dm.api('GET', f'/workflows/{ids[ID_KEY]}').get('active'))
    cmd_exportar()


def cmd_exportar():
    salvar(dm.api('GET', f'/workflows/{dm.ler_ids()[ID_KEY]}'))


def _post(rota, corpo, timeout):
    import urllib.request
    import urllib.error
    segredo = dm.env_usuario('MARI_TESTE_SECRET')
    req = urllib.request.Request(f'{dm.N8N}/webhook/{rota}', data=json.dumps(corpo).encode(), method='POST',
                                 headers={dm.HEADER_TESTE: segredo, 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            print(r.read().decode()[:3000])
    except urllib.error.HTTPError as e:
        raise SystemExit(f'HTTP {e.code}: {e.read().decode()[:800]}')


if __name__ == '__main__':
    acoes = {'build': lambda: salvar(build(dm.ler_ids())), 'criar': cmd_criar, 'estrutura': cmd_estrutura,
             'ativar': cmd_ativar, 'desativar': lambda: cmd_ativar(False), 'exportar': cmd_exportar,
             'resgate': lambda: _post(ROTA_RESGATE, {'dias': 60}, 900)}
    if len(sys.argv) < 2 or sys.argv[1] not in acoes:
        raise SystemExit('uso: ' + ' | '.join(acoes))
    acoes[sys.argv[1]]()
