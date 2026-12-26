# NIOGEN | meta/pracas_dez26.py | 26/12/2026 — Claude Code — anúncios por praça na campanha NIO_PRACAS_dez26 (BH, Curitiba, Montes Claros)
"""Sobe as artes por praça, cria os criativos (1x1 + 9x16, recursos automáticos desligados) e os anúncios, SEMPRE pausados,
e ajusta verba, mira e posicionamentos dos três conjuntos. Idempotente: procura pelo nome antes de criar. Não liga nada.
Uso: python -X utf8 meta/pracas_dez26.py --artes <pasta> [--criar | --ajustar | --conferir]   (sem opção = simulação)
Token: META_ACCESS_TOKEN_NIO (leitura do campanha1_jf.py; nunca impresso)."""
import argparse, json, os, sys, uuid
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import campanha1_jf as c

CAMPANHA, VERBA = '120258270267790211', 10000
MODELO = '2620830565087912'   # criativo do HA (C3): de onde vêm as artes do BH_03 e a lista de recursos desligados
# A Meta soma o piso dos conjuntos PAUSADOS da campanha (1885648): piso baixo aqui; quem divide a verba são os tetos (52+32+23 = 107 para 100).
CJ = {'BH': ('120258270267850211', 3000, 5200), 'CWB': ('120258270284740211', 1500, 3200), 'MOC': ('120258270284930211', 1000, 2300)}
POS = {'publisher_platforms': ['facebook', 'instagram'], 'facebook_positions': ['feed'],
       'instagram_positions': ['stream', 'story', 'reels'], 'device_platforms': ['mobile', 'desktop']}
REG = 'R$ 95/mês no cartão (R$ 110 no boleto)'
BTU = 'R$ 55/mês, no cartão, boleto ou débito'
cidade = lambda n, p: f'Mora em {n} e ainda não é cliente Nio? 600 Mega de fibra por {p}, com preço do plano fixo até janeiro de 2030. Mande seu CEP no WhatsApp e veja se chega na sua rua 👇'
tecnico = lambda n, p: f'{n}, a Nio Fibra já passa na sua rua? Mande seu CEP no WhatsApp que a gente confere. 600 Mega por {p}, preço do plano fixo até janeiro de 2030. Para quem ainda não é cliente Nio.'
RUA = 'A Nio Fibra passa na sua rua?'
ADS = [
    ('BH', 'AD_BH_01_cidade', 'NIO_bh_cidade', 'BH: 600 Mega por R$ 95 no cartão', cidade('BH', REG)),
    ('BH', 'AD_BH_02_tecnico', 'NIO_bh_tecnico', RUA, tecnico('Belo Horizonte', REG)),
    ('BH', 'AD_BH_03_aindaNaoTem', None, 'Ainda não tem Nio? 600 Mega R$ 95',
     f'Ainda não tem Nio em casa, BH? 🏠 Fibra óptica 600 Mega por {REG}, preço fixo até janeiro de 2030. Manda seu CEP no WhatsApp e veja se chega na sua rua 👇'),
    ('CWB', 'AD_CWB_01_cidade', 'NIO_curitiba_cidade', 'Curitiba: 600 Mega por R$ 95 no cartão', cidade('Curitiba', REG)),
    ('CWB', 'AD_CWB_02_tecnico', 'NIO_curitiba_tecnico', RUA, tecnico('Curitiba', REG)),
    ('MOC', 'AD_MOC_01_cidade', 'NIO_montes_claros_cidade', 'Montes Claros: 600 Mega por R$ 55', cidade('Montes Claros', BTU)),
    ('MOC', 'AD_MOC_02_tecnico', 'NIO_montes_claros_tecnico', RUA, tecnico('Montes Claros', BTU)),
]


def enviar(arq):
    b, nome = uuid.uuid4().hex, os.path.basename(arq)
    corpo = (f'--{b}\r\nContent-Disposition: form-data; name="filename"; filename="{nome}"\r\nContent-Type: image/jpeg\r\n\r\n').encode() \
        + open(arq, 'rb').read() + f'\r\n--{b}--\r\n'.encode()
    r = c.api('POST', f'{c.CONTA}/adimages', corpo=corpo, tipo=f'multipart/form-data; boundary={b}')
    return list(r['images'].values())[0]['hash']


def criar(pasta, simular):
    mod = c.api('GET', MODELO, {'fields': 'asset_feed_spec,degrees_of_freedom_spec'})
    desligar = sorted(mod['degrees_of_freedom_spec']['creative_features_spec'])
    ja = {i['name']: i['hash'] for i in c.listar(f'{c.CONTA}/adimages', 'hash,name', limite=3000)}
    crs = c.listar(f'{c.CONTA}/adcreatives', 'id,name,status', limite=3000)
    exist = {k: c.listar(f'{v[0]}/ads', 'id,name,status,effective_status') for k, v in CJ.items()}
    for pr, nome, arte, titulo, texto in ADS:
        if any(p in (titulo + texto).lower() for p in c.PROIBIDO):
            raise SystemExit(f'{nome}: texto proibido')
        dims = {}
        if arte:
            hs = {}
            for f in ('1x1', '9x16'):
                arq = os.path.join(pasta, f'{arte}_{f}_261226.jpg')
                h = ja.get(os.path.basename(arq)) or (f'SIMULADO_{f}' if simular else enviar(arq))
                hs[f], dims[h] = h, Image.open(arq).size
        else:
            ims = {i['hash'] for i in mod['asset_feed_spec']['images']}
            hs = {'1x1': 'c7dce25bef31fa561e54303d03148f2d', '9x16': '5a1f5d9cd6c80debe85a103531c55188'}
            assert set(hs.values()) <= ims
            for i in c.api('GET', f'{c.CONTA}/adimages', {'hashes': list(hs.values()), 'fields': 'hash,original_width,original_height'})['data']:
                dims[i['hash']] = (i['original_width'], i['original_height'])
        afs = {'images': [{'hash': hs[f], 'adlabels': [{'name': f'img_{f}'}]} for f in ('1x1', '9x16')],
               'bodies': [{'text': texto}], 'titles': [{'text': titulo}], 'descriptions': [{'text': ' '}],
               'link_urls': [{'website_url': 'https://api.whatsapp.com/send'}], 'call_to_action_types': ['WHATSAPP_MESSAGE'],
               'ad_formats': ['SINGLE_IMAGE'], 'optimization_type': 'PLACEMENT', 'asset_customization_rules': c.regras_posicionamento()}
        spec = lambda ks: {'name': f'CR_{nome}', 'asset_feed_spec': afs,
                           'object_story_spec': {'page_id': '1421228191072269', 'instagram_user_id': c.INSTAGRAM_ID},
                           'degrees_of_freedom_spec': {'creative_features_spec': {k: {'enroll_status': 'OPT_OUT'} for k in ks}}}
        c.validar_criativo(spec(desligar), dims)
        if simular:
            print(f'  {nome}: ok · {titulo} · {dims}'); continue
        cr = c.por_nome(crs, f'CR_{nome}')
        if not cr:
            cr, d = c.tentar([(f'{len(ks)} recursos desligados', lambda ks=ks: c.criar_criativo(c.CONTA, spec(ks), dims))
                              for ks in (desligar, c.OPT_OUT + c.OPT_OUT_CORTE)], nome, [])
            print(f'  CR_{nome}: {cr["id"]} ({d})')
        ad = c.por_nome(exist[pr], nome) or c.api('POST', f'{c.CONTA}/ads', {'name': nome, 'adset_id': CJ[pr][0], 'status': 'PAUSED',
                                                                         'creative': {'creative_id': cr['id']}})
        print(f'  {nome}: {ad["id"]}')


def ajustar():
    for pr, (i, piso, teto) in CJ.items():
        t = c.api('GET', i, {'fields': 'targeting'})['targeting']
        t = {**t, **POS, 'geo_locations': {**t['geo_locations'], 'location_types': ['home']}}
        c.api('POST', i, {'targeting': t, 'daily_min_spend_target': piso, 'daily_spend_cap': teto})
        print(f'  {pr}: ajustado')
    c.api('POST', CAMPANHA, {'daily_budget': VERBA}); print('  verba ajustada')


def conferir():
    print(c.api('GET', CAMPANHA, {'fields': 'name,status,effective_status,daily_budget'}))
    ligados = 0
    for s in c.listar(f'{CAMPANHA}/adsets', 'id,name,status,daily_min_spend_target,daily_spend_cap,targeting'):
        t = s['targeting']; ligados += s['status'] != 'PAUSED'
        print(s['name'], s['status'], s.get('daily_min_spend_target'), s.get('daily_spend_cap'), t['geo_locations'].get('location_types'),
              t.get('facebook_positions'), t.get('instagram_positions'), t['age_min'], t['age_max'], t.get('targeting_automation'))
    for a in c.listar(f'{CAMPANHA}/ads', 'id,name,status,effective_status,issues_info,ad_review_feedback,creative{id,degrees_of_freedom_spec}'):
        ligados += a['status'] != 'PAUSED'
        if a['name'] in {x[1] for x in ADS}:
            f = a['creative'].get('degrees_of_freedom_spec', {}).get('creative_features_spec', {})
            print(' ', a['name'], a['id'], a['effective_status'], 'criativo', a['creative']['id'], '· ligados:',
                  [k for k, v in f.items() if v.get('enroll_status') != 'OPT_OUT'], 'de', len(f), a.get('issues_info') or '', a.get('ad_review_feedback') or '')
    print('fora de PAUSED:', ligados)


if __name__ == '__main__':
    p = argparse.ArgumentParser(); p.add_argument('--artes')
    for o in ('criar', 'ajustar', 'conferir'): p.add_argument(f'--{o}', action='store_true')
    a = p.parse_args()
    c.TOKEN = c.ler_token() or sys.exit('META_ACCESS_TOKEN_NIO ausente.')
    c.escolher_versao()
    if a.ajustar: ajustar()
    elif a.conferir: conferir()
    else: criar(a.artes, not a.criar)
