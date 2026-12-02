#!/usr/bin/env python3
# NIOGEN | scripts/waba_copiar_templates_disparo.py | 02/12/2026 — Claude Code (Fase 2 do desenho "conversa no número do disparo", 01/12)
# A Mari passa a atender também na caixa 162399 do Chatwoot (número do disparo +55 32 2888-0150, WABA 2949716945407409).
# Cadência, avisos da venda e indicação saem pela conversa do Chatwoot, ou seja, pela WABA da caixa: o template precisa
# existir, com o MESMO nome, nas duas WABAs. Este script copia da WABA Nio (1419511943295487) para a do disparo os
# templates que a Mari e o backoffice mandam a cliente (lista em config_templates_waba, menos os internos e os desligados).
#
# Token: variável de usuário do Windows WABA_NIO_TOKEN (system user Nio_API). Nunca em arquivo.
#
# Uso:  python scripts/waba_copiar_templates_disparo.py            # dry-run: lista o que copiaria
#       python scripts/waba_copiar_templates_disparo.py --enviar   # submete os que faltam na WABA do disparo
#       python scripts/waba_copiar_templates_disparo.py --status   # compara o status nas duas WABAs
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fila_vero_templates as fv   # noqa: E402  (graph() com o token WABA_NIO_TOKEN)

WABA_NIO = '1419511943295487'
WABA_DISPARO = fv.WABA_FILA
# internos (só vão ao Ricardo, pelo número da Mari), desligado na Meta, ou do caminho antigo da Fila Vero (link para o número da Mari)
FORA = {'alerta_fila_vero', 'alerta_mari_silencio', 'resumo_diario_interno', 'nio_lembrete_biometria', 'nio_fv_clique'}
CAMPOS = 'name,status,category,language,components,parameter_format'


def todos(waba):
    out, url = {}, f'/{waba}/message_templates?fields={CAMPOS}&limit=100'
    while url:
        r = fv.graph('GET', url)
        if 'erro' in r:
            raise SystemExit(f'erro lendo templates da WABA {waba}: {r}')
        for m in r.get('data', []):
            out.setdefault(m['name'], m)   # se houver mais de um idioma, fica o 1º (todos os nossos são pt_BR)
        nxt = (r.get('paging') or {}).get('next')
        url = nxt.split('/v21.0', 1)[1] if nxt else None
    return out


def lista_banco():
    # nomes em config_templates_waba (fonte da cadência e do backoffice); lidos pela CLI só-leitura
    import subprocess
    q = os.path.join(os.environ.get('TEMP', '.'), 'niogen_tpl_nomes.sql')
    with open(q, 'w', encoding='utf-8') as f:
        f.write('select nome from public.config_templates_waba order by nome;\n')
    p = subprocess.run([fv.NPX, 'supabase', 'db', 'query', '--remote', '--read-only', '-o', 'json', '-f', q],
                       cwd=fv.REPO, capture_output=True, text=True, encoding='utf-8')
    if p.returncode != 0:
        raise SystemExit('não consegui ler config_templates_waba: ' + p.stderr[-400:])
    return [r['nome'] for r in json.loads(p.stdout)['rows']]


def payload(m):
    comps = []
    for c in m.get('components', []):
        c = dict(c)
        if c.get('type') == 'HEADER' and c.get('format') in ('IMAGE', 'VIDEO', 'DOCUMENT'):
            raise ValueError(f"cabeçalho {c['format']} precisa de upload novo — copiar à mão")
        comps.append(c)
    body = {'name': m['name'], 'language': m.get('language', 'pt_BR'), 'category': m['category'], 'components': comps}
    if m.get('parameter_format'):
        body['parameter_format'] = m['parameter_format']
    return body


def main():
    nomes = [n for n in lista_banco() if n not in FORA]
    nio, disp = todos(WABA_NIO), todos(WABA_DISPARO)
    if '--status' in sys.argv:
        for n in nomes:
            a, b = nio.get(n), disp.get(n)
            print(f"{n:34} Nio: {a['status'] if a else '—':10} disparo: {b['status'] if b else 'não existe'}")
        return
    for n in nomes:
        if n in disp:
            print(f'{n}: já existe na WABA do disparo ({disp[n]["status"]}) — pulei'); continue
        if n not in nio:
            print(f'{n}: não existe na WABA Nio — pulei'); continue
        if nio[n]['status'] != 'APPROVED':
            print(f'{n}: {nio[n]["status"]} na WABA Nio — pulei'); continue
        try:
            body = payload(nio[n])
        except ValueError as e:
            print(f'{n}: {e}'); continue
        if '--enviar' not in sys.argv:
            print(f'[dry-run] {n} ({body["category"]}, {len(body["components"])} componentes)'); continue
        print(f'{n}: {fv.graph("POST", f"/{WABA_DISPARO}/message_templates", body)}')


if __name__ == '__main__':
    main()
