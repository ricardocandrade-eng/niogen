# NIOGEN | scripts/inicio_sessao.py | 02/12/2026 — Claude Code
# Protocolo de início de sessão do Code numa chamada só (CLAUDE.md, passos 2, 4b, 4c e 4d), com saída curta.
# Só lê: git log, conferência do guia publicado, último backup, vigia da governança e o tamanho da fila.
# Não publica guia, não roda backup e não corrige nada — diz o que fazer.
#
#   python scripts/inicio_sessao.py
import datetime as dt
import os
import re
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PASTA = r'C:\Users\ricar\Meu Drive\Projetos Claude\dharmapro-nio'
DIARIO = os.path.join(PASTA, 'ESTADO ATUAL — Diário de Bordo.md')
PENDENCIAS = os.path.join(PASTA, 'PENDENCIAS.md')
BACKUP = r'C:\Users\ricar\backups\niogen\ULTIMO_BACKUP.txt'


def rodar(cmd):
    env = dict(os.environ, PYTHONIOENCODING='utf-8')
    r = subprocess.run(cmd, cwd=REPO, capture_output=True, text=True, encoding='utf-8', errors='replace', env=env)
    return r.returncode, (r.stdout + r.stderr).strip()


def ler(p):
    with open(p, encoding='utf-8') as f:
        return f.read()


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    hoje = dt.datetime.now()
    print('INÍCIO DE SESSÃO — %s' % hoje.strftime('%d/%m/%Y %Hh%M'))

    # 1. Diário: última atualização
    desde = None
    try:
        m = re.search(r'Última atualização:\s*\**(\d{2})/(\d{2})/(\d{4})\s*(\d{2})h(\d{2})', ler(DIARIO))
        if m:
            d, mo, a, h, mi = map(int, m.groups())
            desde = dt.datetime(a, mo, d, h, mi)
            print('Diário: última atualização %s' % desde.strftime('%d/%m %Hh%M'))
        else:
            print('!! Diário: linha "Última atualização" não encontrada')
    except OSError as e:
        print('!! Diário não lido: %s' % e)

    # 2. git: commits depois do Diário e sem push
    rodar(['git', 'fetch', '-q', 'origin'])
    if desde:
        _, log = rodar(['git', 'log', '--since', desde.strftime('%Y-%m-%d %H:%M'), '--format=%h %ad %s', '--date=format:%d/%m %Hh%M'])
        linhas = [l for l in log.splitlines() if l.strip()]
        print('git: %d commit(s) depois do Diário%s' % (len(linhas), ' — conferir se estão no registro:' if linhas else ''))
        for l in linhas[:10]:
            print('   ' + l[:110])
    _, sem_push = rodar(['git', 'log', '@{u}..HEAD', '--format=%h %s'])
    _, atras = rodar(['git', 'log', 'HEAD..@{u}', '--format=%h'])
    _, sujos = rodar(['git', 'status', '--porcelain', '--untracked-files=no'])
    print('git: %d sem push · %d atrás do GitHub · %d arquivo(s) rastreado(s) mudado(s)' % (
        len(sem_push.splitlines()), len(atras.splitlines()), len(sujos.splitlines())))

    # 3. guia do backoffice publicado
    cod, out = rodar([sys.executable, 'scripts/publicar_guia.py', '--conferir'])
    ult = out.splitlines()[-1] if out else ''
    if cod == 0 and ult.startswith('OK'):
        print('Guia: publicado igual ao arquivo')
    else:
        print('!! Guia: %s → rodar python scripts/publicar_guia.py e registrar' % ult[:160])

    # 4. backup do banco
    try:
        b = ler(BACKUP)
        quando = re.search(r'Quando:\s*(\d{2})/(\d{2})/(\d{4})\s*(\d{2}):(\d{2})', b)
        idade = None
        if quando:
            d, mo, a, h, mi = map(int, quando.groups())
            idade = (hoje - dt.datetime(a, mo, d, h, mi)).total_seconds() / 86400
        if 'FALHOU' in b or idade is None or idade > 2:
            print('!! Backup: %s → AVISAR O RICARDO e rodar scripts/backup_banco.sh' % b.splitlines()[0][:80])
        else:
            print('Backup: OK, de %.1f dia(s)' % idade)
    except OSError:
        print('!! Backup: ULTIMO_BACKUP.txt não lido → avisar o Ricardo')

    # 5. vigia da governança (só os avisos)
    _, out = rodar([sys.executable, 'scripts/vigiar_governanca.py'])
    avisos = [l.strip() for l in out.splitlines() if l.strip().startswith('!!')]
    print('Governança: %s' % ('no formato' if not avisos else '%d aviso(s):' % len(avisos)))
    for a in avisos[:6]:
        print('   ' + a[:150])

    # 6. tamanho da fila (o PENDENCIAS.md é lido inteiro depois, pelo passo 5 do protocolo)
    try:
        blocos = []
        for l in ler(PENDENCIAS).splitlines():
            if l.startswith('## '):
                blocos.append([re.sub(r'\s+—\s+\d+\s*$', '', l[3:]).strip(), 0])
            elif l.startswith('- [ ]') and blocos:
                blocos[-1][1] += 1
        print('Fila: ' + ' · '.join('%s %d' % (n, c) for n, c in blocos if c))
    except OSError:
        print('!! PENDENCIAS.md não lido')
    return 0


if __name__ == '__main__':
    sys.exit(main())
