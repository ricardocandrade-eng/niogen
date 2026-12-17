#!/usr/bin/env python3
# NIOGEN | portal/credito.py | 11/11/2026 — Claude Code (docs/Prompt_operador_credito_consulta_111126_1650.md)
# OPERADOR DE CRÉDITO — CONSULTA-SÓ. Dirige a tela do Novo Pedido do portal PAP (login BO TT837725) pelas Etapas 1–4 e
# LÊ a Etapa 5 (Pagamento/Ofertas) para saber se o CPF passa no crédito da Nio ou se já tem pedido em andamento.
# Autorização: Rogério (gerência SDE MG, 11/11) e Ricardo (11/11 16h15/16h41). Nunca Avança na Etapa 5, nunca clica
# "Salvar interesse", nunca chega ao Resumo, OS, biometria ou pagamento.
#
# Travas (testadas sem navegador em portal/testar_travas.py):
#   1. REDE   — page.route aborta qualquer pedido de API/documento cujo caminho case REDE_SEMPRE e, depois da Etapa 2,
#               REDE_POS_ETAPA2. Trava acionada → job "erro", página fechada.
#   2. CLIQUE — todo clique passa por clicar(): lista negra por texto + Avançar só nas etapas 1–4.
#   3. FREIO  — limites por hora/dia e cache de 24 h por CPF (hash com sal) ficam no servico.py, só em memória.
#   4. SEM CPF em log e resposta (cpf_mascara). Nada vai a disco além das amostras REDIGIDAS (7 dias).
#
# 11/11/2026 ~21h — MODO VIABILIDADE (docs/Prompt_consulta_unificada_111126_2045.md): params['modo'] = 'viabilidade' roda só as
# Etapas 0–2 SEM CPF e SEM contato, lê o modal de viabilidade e PARA (resultado 'viavel' ou 'sem_viabilidade'): nunca clica
# "Continuar" no modal, nunca chega à Etapa 3. Serve à tela Consulta de cobertura (Portal decide, DFV resgata).
#
# 12/11/2026 — MODO DUPLICIDADE (Ricardo, 12/11: a Mari pergunta ao cliente quando já há pedido Nio em aberto): params['modo'] =
# 'duplicidade' roda as Etapas 0–3 com o ENDEREÇO PADRÃO e o CPF, lê "Verificando duplicidade de pedido" e PARA: popup
# "Pedido encontrado" → 'pedido_em_andamento'; Etapa 4 aberta → 'sem_pedido_em_andamento'. Nunca digita contato, nunca
# chega à Etapa 4 nem à análise de crédito (sem Serasa). Travas: etapa4() recusa fora do modo crédito; rodar() para depois da 3.
#
# 16/11/2026 — CONSULTA DA FACHADA (Ricardo, 16/11; caso Rua Rafael Merula 67: o cliente disse "CS 1"/"Casa 1" e o portal só
# tem "Casa A"). A viabilidade é da fachada, não da unidade: quando a unidade do cliente não bate com a lista (ou não foi
# dita), o OPERADOR (que só consulta e larga o rascunho) segue com a 1ª unidade da lista SÓ para ler o resultado e marca
# out['unidade_a_confirmar'] (lista, unidade usada, a informada). Só vale 'viavel' (e o crédito): sem viabilidade com a
# unidade emprestada volta a ser complemento_fora_lista, como antes. A EXTENSÃO (que grava o pedido) nunca faz isso —
# lá a unidade é sempre a do cliente (extensao/travas.js). Travas: pode_fachada() + testar_travas.py, seção 7.
#
# Este módulo NÃO importa o Playwright no topo: o teste das travas roda sem navegador.

import datetime
import hashlib
import json
import os
import re
import time

PORTAL_HOST = 'https://pap.niointernet.com.br'

# ----------------------------------------------------------------------------------------------- travas de rede
REDE_SEMPRE = re.compile(r'aberturaos|checkout|carrinho|biometria|/pagamento/|reenviolink|dadosBancarios|portabilidade',
                         re.I)
REDE_POS_ETAPA2 = re.compile(r'interesse|prevenda|preVenda|SAVE_LEAD', re.I)
# Só pedidos que fazem algo: chamadas de API (xhr/fetch), documentos e qualquer método que não seja GET.
# Script/estilo/imagem estáticos não gravam nada no portal e não são barrados (um chunk "checkout.js" não é pedido).
TIPOS_VIGIADOS = ('xhr', 'fetch', 'document', 'eventsource', 'websocket', 'other')
# Consultas que a tela da Etapa 5 faz sozinha ao abrir (portabilidade do móvel: lista de DDDs da UF e de operadoras) e que
# casam "portabilidade" sem gravar nada. Barrar quebra a tela ("OPS, OCORREU UM ERRO!", visto em 11/11 17h40 e 18h16).
# Lista fechada: só rotas "consulta…" da portabilidade; qualquer outra rota de portabilidade segue barrada.
LIBERADOS = (
    re.compile(r'^api/portal/novafibra/portabilidadenovafibra/consulta[A-Za-z]+(/[A-Za-z0-9_-]{1,40})?$'),
)


def caminho_de(url):
    """Caminho sem query nem host (é o que vai para o log quando a trava dispara)."""
    u = str(url or '').split('?')[0].split('#')[0]
    if '://' in u:
        partes = u.split('/', 3)
        u = partes[3] if len(partes) > 3 else ''
    return u.lstrip('/')


def rede_bloqueada(url, metodo='GET', tipo='fetch', pos_etapa2=False):
    """Devolve o caminho barrado (str) ou None. Regra única usada pelo page.route e pelo teste das travas."""
    if tipo not in TIPOS_VIGIADOS and str(metodo).upper() == 'GET':
        return None
    c = '/' + caminho_de(url)
    if any(p.match(c.lstrip('/')) for p in LIBERADOS):
        return None
    if REDE_SEMPRE.search(c):
        return c.lstrip('/')
    if pos_etapa2 and REDE_POS_ETAPA2.search(c):
        return c.lstrip('/')
    return None


# ----------------------------------------------------------------------------------------------- travas de clique
LISTA_NEGRA = ('salvar interesse', 'abrir os', 'enviar', 'finalizar', 'confirmar pedido', 'carregar pedido', 'reenviar')
AVANCAR = re.compile(r'avan[cç]ar', re.I)
ETAPAS = {1: 'Identificação PDV', 2: 'Consulta de viabilidade', 3: 'Cadastro do cliente', 4: 'Contato',
          5: 'Pagamento/Ofertas'}


class TravaAcionada(Exception):
    pass


def _norm(t):
    return re.sub(r'\s+', ' ', str(t or '')).strip().lower()


def texto_proibido(texto):
    t = _norm(texto)
    return next((p for p in LISTA_NEGRA if p in t), None)


def conferir_clique(texto, etapa):
    """Levanta TravaAcionada se o clique é proibido. etapa = etapa em que a tela está (1–5)."""
    p = texto_proibido(texto)
    if p:
        raise TravaAcionada(f'clique recusado pela lista negra: "{p}"')
    if AVANCAR.search(str(texto or '')) and (etapa is None or int(etapa) >= 5):
        raise TravaAcionada(f'Avançar recusado na etapa {etapa} (só 1–4)')


def _texto_do(loc):
    t = ''
    try:
        t = loc.inner_text(timeout=3000) or ''
    except Exception:  # noqa: BLE001
        pass
    if not t.strip():
        for a in ('value', 'aria-label', 'title'):
            try:
                t = loc.get_attribute(a, timeout=1000) or ''
            except Exception:  # noqa: BLE001
                t = ''
            if t.strip():
                break
    return t


def clicar(loc, etapa):
    """ÚNICO caminho de clique do operador. Lê o texto do alvo, confere a lista negra e a etapa, e só então clica."""
    conferir_clique(_texto_do(loc), etapa)
    loc.click(timeout=15000)


# ----------------------------------------------------------------------------------------------- CPF
def so_digitos(s):
    return re.sub(r'\D', '', str(s or ''))


def cpf_valido(cpf):
    c = so_digitos(cpf)
    if len(c) != 11 or c == c[0] * 11:
        return False
    for n in (9, 10):
        soma = sum(int(c[i]) * (n + 1 - i) for i in range(n))
        dv = (soma * 10) % 11 % 10
        if dv != int(c[n]):
            return False
    return True


def cpf_mascara(cpf):
    c = so_digitos(cpf)
    return f'{c[:3]}.***.***-{c[-2:]}' if len(c) == 11 else '***'


def cpf_chave(cpf, sal):
    return hashlib.sha256((str(sal or '') + so_digitos(cpf)).encode()).hexdigest()


def sem_pii(msg):
    """Tira de mensagens de erro qualquer sequência longa de dígitos e e-mail (o Playwright às vezes ecoa valores)."""
    m = re.sub(r'[\w.+-]+@[\w-]+\.[\w.]+', '<email>', str(msg or ''))
    return re.sub(r'\d[\d.\-/ ]{5,}\d', '<num>', m)[:300]


# ----------------------------------------------------------------------------------------------- leitura do resultado
RESULTADOS = ('viavel', 'aprovado_todas', 'aprovado_cartao', 'aprovado_parcial', 'pendente', 'negado', 'negado_antifraude',
              'negado_debito', 'pedido_em_andamento', 'pedido_endereco',
              'sem_pedido_em_andamento',
              'sem_viabilidade', 'complemento_fora_lista', 'rua_divergente', 'erro_receita', 'contato_repetido', 'email_invalido',
              'nao_classificado', 'erro')
RE_ANDAMENTO = re.compile(r'já existe outro pedido|em andamento', re.I)
# 24/11 (L-82, Michele, prints do Ricardo): são DOIS popups "Pedido encontrado". No CPF (Etapa 3): "já existe outro pedido (Nova Fibra)
# em andamento para este cliente" → pedido_em_andamento (como antes). No ENDEREÇO (Etapa 2, título "Indisponível"): "Não é possível abrir
# um pedido para o endereço consultado pois identificamos que já existe um pedido (Nova Fibra) em andamento para o endereço informado"
# → pedido_endereco. Antes o do endereço caía em 'sem_viabilidade' e a Mari dizia que a rede não chega. Migration 0383.
RE_PEDIDO_END = re.compile(r'pedido[^.]{0,80}em andamento[^.]{0,40}endere[cç]o|endere[cç]o (consultado|informado)[^.]{0,120}pedido', re.I)
RE_NEGADO = re.compile(r'negad|não aprovad|nao aprovad|sem ofertas', re.I)
# 15/11 (Helton, print do Ricardo): popup "Resultado da análise de crédito · Crédito negado · Negado - Critérios Antifraude".
# É negado de outra natureza: a Nio vê Nio no endereço (ou outro sinal). NUNCA vira "tente outro CPF" — vai para o backoffice
# conferir com o cliente (dele → Já é cliente Nio; de outro morador → defesa na Nio). Migration 0212.
RE_ANTIFRAUDE = re.compile(r'anti\s*-?\s*fraude', re.I)
# 24/11 (L-70, print do Ricardo): popup "Crédito negado · CPF/CNPJ com débito na Nio." — o cliente já foi Nio e tem
# fatura em aberto. Quitando (a Nio dá desconto na negociação), o crédito volta. NÃO é "tente outro CPF": a Mari segue sem negar a
# venda e passa ao humano, que entra no mérito (Ricardo: "conduz ao humano, para que ele entre no mérito"). Migration 0380.
RE_DEBITO = re.compile(r'd[ée]bito\s+(na|com\s+a|junto\s+[àa])\s+nio|d[ée]bitos?\s+em\s+aberto', re.I)
# 20/11 (Cintia L-219, print do Ricardo): modal "Viabilidade parcial · Endereço com tratamento especial · Será necessário efetuar o
# cadastro do endereço" [Continuar] [Voltar]. NÃO é "sem cobertura": a fachada existe e a Nio precisa cadastrar o endereço (Forms
# "Tratamento nacional de endereço"). O resultado segue 'sem_viabilidade' (banco e Mari não mudam), com cadastro_endereco=True para
# a tela mandar ao formulário. O robô NUNCA clica Continuar neste modal (iniciaria o tratamento especial no portal).
RE_CADASTRO_END = re.compile(r'viabilidade\s+parcial|tratamento\s+especial|cadastro\s+do\s+endere', re.I)


def marca_cadastro(out, popup):
    if popup and RE_CADASTRO_END.search(f"{popup.get('titulo') or ''} {popup.get('texto') or ''}"):
        out['cadastro_endereco'] = True


# 11/12 (L-1320, Ricardo: "acusou esse resultado na viabilidade, mas o endereço tem viabilidade"): na Etapa 2, QUALQUER popup que
# não fosse o "disponível" virava 'sem_viabilidade' — inclusive o erro do próprio portal ("OPS, OCORREU UM ERRO! Tivemos um
# problema na sua solicitação", 10/12 22h22 e 12/11) e a sessão caída ("Não Autorizado · Sessão expirada", 27/11). Agora o "não"
# é POSITIVO: só é sem viabilidade o popup que DIZ isso (os três textos vistos em 307 consultas). Erro do portal → uma nova
# tentativa em página nova e, se repetir, 'erro' (o portal não decidiu; o DFV e a mancha indicam o caminho). Sessão → login de
# novo. Texto desconhecido → 'nao_classificado' (o time confere) — nunca "a rede não chega" por omissão.
RE_ERRO_PORTAL = re.compile(r'ops,?\s*ocorreu um erro|tivemos um problema na sua solicita', re.I)
RE_SESSAO_POPUP = re.compile(r'sess[aã]o expirada|n[aã]o autorizado|logar novamente', re.I)
RE_SEM_VIAB = re.compile(r'sem viabilidade|n[aã]o tem viabilidade|n[aã]o (foi )?localizado', re.I)


def popup_etapa2(pp):
    """O que o popup da Etapa 2 (endereço e viabilidade) quer dizer:
    'pedido_endereco' · 'sessao' · 'erro_portal' · 'sem_viabilidade' · 'nao_classificado'."""
    t = f"{(pp or {}).get('titulo') or ''} {(pp or {}).get('texto') or ''}"
    if RE_PEDIDO_END.search(t):       # 0383: pedido de lá no endereço não é falta de rede
        return 'pedido_endereco'
    if RE_SESSAO_POPUP.search(t):
        return 'sessao'
    if RE_ERRO_PORTAL.search(t):
        return 'erro_portal'
    if RE_SEM_VIAB.search(t) or RE_CADASTRO_END.search(t):
        return 'sem_viabilidade'
    return 'nao_classificado'


RE_PENDENTE = re.compile(r'pendente|24\s*h|aguard', re.I)
RE_RECEITA = re.compile(r'ops,?\s*ocorreu um erro', re.I)
# Etapa 4 (11/11 18h50): "Não é possível utilizar o telefone de contato informado pois excede a quantidade de repetições
# de mesmo número permitidas." — a Nio limita o mesmo celular em vários pedidos; a consulta precisa do celular do cliente.
RE_CONTATO = re.compile(r'repeti[cç][õo]es de mesmo n[úu]mero|telefone de contato informado', re.I)
# Etapa 4 (12/11 00h): "Atenção! E-mail inválido. Por favor preencha um e-mail válido para prosseguir." — a Nio recusa o
# e-mail (ex.: domínio incompleto, "@uol.com" no lugar de "@uol.com.br"); a consulta precisa de outro e-mail do cliente.
# Popup "Resultado da análise de crédito" (12/11 00h07): "Crédito aprovado · Elegível para todas as formas de pagamento ·
# Clique em Continuar para enviar ao cliente o link para Biometria…". O veredito vem no popup — NUNCA clicar em Continuar
# (dispara a biometria): só ler e parar.
RE_APROVADO = re.compile(r'cr[eé]dito aprovado', re.I)
RE_TODAS = re.compile(r'todas as formas', re.I)
# 19/11 (L-203): o portal também escreve "Elegível apenas para a forma de pagamento: Cartão de Crédito".
RE_SO_CARTAO = re.compile(r'eleg[ií]vel (somente |apenas |só |so )?(para|no|ao) (a )?(forma de pagamento:?\s*)?cart[aã]o|somente cart[aã]o|apenas cart[aã]o', re.I)
RE_EMAIL = re.compile(r'e-?mail inv[aá]lido|preencha um e-?mail v[aá]lido', re.I)


def classificar_popup(titulo, texto, etapa=None):
    """Classifica um popup visível. 'receita_retry' = erro da Receita na Etapa 3 (o fluxo tenta 1× de novo)."""
    t = f'{titulo or ""} {texto or ""}'
    if RE_CONTATO.search(t):
        return 'contato_repetido'
    if RE_EMAIL.search(t):
        return 'email_invalido'
    if RE_PEDIDO_END.search(t):
        return 'pedido_endereco'
    if RE_ANDAMENTO.search(t):
        return 'pedido_em_andamento'
    if RE_RECEITA.search(t) and etapa == 3:
        return 'receita_retry'
    if RE_ANTIFRAUDE.search(t):
        return 'negado_antifraude'
    if RE_DEBITO.search(t) and RE_NEGADO.search(t):
        return 'negado_debito'
    if RE_NEGADO.search(t):
        return 'negado'
    if RE_APROVADO.search(t):
        return 'aprovado_todas' if RE_TODAS.search(t) else 'aprovado_cartao' if RE_SO_CARTAO.search(t) else 'aprovado_parcial'
    if RE_PENDENTE.search(t):
        return 'pendente'
    return 'nao_classificado'


def tem_numero(opcao, numero):
    """A opção de endereço traz o número informado como número (não como parte de outro: 52 casa "Rua X, 52", não "520")."""
    return bool(re.search(r'(^|[\s,º°nN.-])' + re.escape(str(numero).strip()) + r'(?!\d)', str(opcao or '')))


def _sem_acento(t):
    import unicodedata
    return ''.join(c for c in unicodedata.normalize('NFD', str(t or '')) if unicodedata.category(c) != 'Mn')


# ---- 14/11/2026 (Helton, CEP 36087-460 com DUAS ruas): o portal resolveu "Rua Alvaro Coelho De Andrade Lemos, 99" e o cliente é da
# Rua Álvaro Cruz → "sem viabilidade" da rua errada. Antes de aceitar o endereço, o operador confere a RUA com a esperada (a que o
# cliente confirmou, ou a do CEP pelo ViaCEP). docs/Prompt_dfv_api_e_rua_do_portal_141126_1935.md, parte B.
# Tipo de via → forma única. Rua × Travessa do MESMO nome são ruas diferentes (visto em 14/11: "Travessa Grão Mogol" no lugar
# de "Rua Grão Mogol", JF): quando os DOIS lados dizem o tipo e ele difere, é outra rua. Sem tipo num dos lados, o tipo não decide.
RUA_TIPO = {'RUA': 'RUA', 'R': 'RUA', 'AV': 'AVENIDA', 'AVE': 'AVENIDA', 'AVENIDA': 'AVENIDA', 'TV': 'TRAVESSA', 'TRAV': 'TRAVESSA',
            'TRAVESSA': 'TRAVESSA', 'AL': 'ALAMEDA', 'ALAMEDA': 'ALAMEDA', 'PC': 'PRACA', 'PCA': 'PRACA', 'PRACA': 'PRACA',
            'EST': 'ESTRADA', 'ESTR': 'ESTRADA', 'ESTRADA': 'ESTRADA', 'ROD': 'RODOVIA', 'RODOVIA': 'RODOVIA', 'BC': 'BECO',
            'BECO': 'BECO', 'LGO': 'LARGO', 'LARGO': 'LARGO', 'LADEIRA': 'LADEIRA', 'LD': 'LADEIRA', 'VIELA': 'VIELA', 'VLA': 'VIELA',
            'PASSAGEM': 'PASSAGEM', 'PSG': 'PASSAGEM', 'SERVIDAO': 'SERVIDAO', 'VIA': 'VIA', 'ACESSO': 'ACESSO', 'RODOANEL': 'RODOANEL',
            'CAMINHO': 'CAMINHO', 'TRECHO': 'TRECHO', 'QUADRA': 'QUADRA', 'Q': 'QUADRA', 'BOULEVARD': 'BOULEVARD', 'BLV': 'BOULEVARD',
            'MARGINAL': 'MARGINAL'}
RUA_TIPOS = set(RUA_TIPO)
RUA_ABREV = {'DR': 'DOUTOR', 'DRA': 'DOUTORA', 'PROF': 'PROFESSOR', 'PROFA': 'PROFESSORA', 'CEL': 'CORONEL', 'STA': 'SANTA',
             'STO': 'SANTO', 'S': 'SAO', 'PE': 'PADRE', 'PDE': 'PADRE', 'GAL': 'GENERAL', 'GEN': 'GENERAL', 'MAL': 'MARECHAL',
             'ENG': 'ENGENHEIRO', 'DEP': 'DEPUTADO', 'SEN': 'SENADOR', 'VER': 'VEREADOR', 'PRES': 'PRESIDENTE', 'CAP': 'CAPITAO',
             'TEN': 'TENENTE', 'SGT': 'SARGENTO', 'MONS': 'MONSENHOR', 'ALM': 'ALMIRANTE', 'BRIG': 'BRIGADEIRO', 'VISC': 'VISCONDE',
             'CONS': 'CONSELHEIRO', 'CDE': 'CONDE', 'JD': 'JARDIM', 'VL': 'VILA', 'NSA': 'NOSSA', 'NS': 'NOSSA', 'N': 'NOSSA',
             'SRA': 'SENHORA', 'GOV': 'GOVERNADOR', 'MIN': 'MINISTRO', 'DES': 'DESEMBARGADOR', 'IRM': 'IRMA', 'FR': 'FREI'}
RUA_ABREV['D'] = 'DOM'
RUA_LIGA = {'DE', 'DA', 'DO', 'DAS', 'DOS', 'E'}


def rua_partes(t):
    """'Rua Dr. João Pinheiro, 99 - Centro, Juiz de Fora - MG' → ('RUA', ['DOUTOR', 'JOAO', 'PINHEIRO']): tipo da via (ou None) e o
    nome sem de/da/do, abreviações por extenso. Só o que vem antes da 1ª vírgula ou do ' - ' (o resto é número, bairro e cidade)."""
    x = _sem_acento(str(t or '')).upper()
    x = re.split(r',|\s-\s', x, maxsplit=1)[0]
    x = re.sub(r'\(.*?\)', ' ', x)
    toks = [w for w in re.sub(r'[^A-Z0-9]+', ' ', x).split() if w]
    tipo = None
    while toks and toks[0] in RUA_TIPOS and len(toks) > 1:
        tipo = tipo or RUA_TIPO[toks[0]]
        toks = toks[1:]
    toks = [RUA_ABREV.get(w, w) for w in toks]
    return tipo, [w for w in toks if w not in RUA_LIGA]


def rua_tokens(t):
    return rua_partes(t)[1]


def mesma_rua(a, b):
    """True = mesma rua · False = outra rua · None = não dá para dizer (um dos dois vazio). Tipo diferente com os dois lados
    dizendo o tipo (Rua × Travessa) = outra rua. Nome: iguais, ou um é subsequência do outro com ≥ 2 nomes e o mesmo último
    nome ("Doutor João Pinheiro" × "João Pinheiro")."""
    (tpa, ta), (tpb, tb) = rua_partes(a), rua_partes(b)
    if not ta or not tb:
        return None
    # Rua × Avenida não decide: o ViaCEP e a base da Nio trocam um pelo outro (14/11: "Avenida Corcovado" no ViaCEP, "Rua Corcovado"
    # no portal e no DFV, Ribeirão das Neves). Travessa, Beco, Viela, Praça… × Rua continuam sendo outra rua (caso Matheus).
    if tpa and tpb and tpa != tpb and {tpa, tpb} != {'RUA', 'AVENIDA'}:
        return False
    if ta == tb:
        return True
    curto, longo = (ta, tb) if len(ta) <= len(tb) else (tb, ta)
    if len(curto) >= 2 and curto[-1] == longo[-1]:
        it = iter(longo)
        if all(w in it for w in curto):
            return True
    return False


def opcao_da_rua(opcoes, rua, numero):
    """Opção da lista do portal com a MESMA rua e o MESMO número (ou, sem número, a única da rua). Nunca devolve outra rua."""
    da_rua = [o for o in opcoes if mesma_rua(o, rua)]
    if numero:
        com_num = [o for o in da_rua if tem_numero(o, numero)]
        return com_num[0] if com_num else None
    return da_rua[0] if len(da_rua) == 1 else None


RE_BLOCO = re.compile(r'^\s*(?:bl(?:oco)?|torre|tr|ed(?:if[ií]cio)?)\.?\s*([a-z0-9]+)', re.I)
RE_SO_BLOCO = re.compile(r'^\s*(?:bl(?:oco)?|torre|tr|ed(?:if[ií]cio)?)\.?\s*[a-z0-9]+\s*$', re.I)


def bloco_de(t):
    """'Bloco 1 - Apartamento 205' → '1' · 'BL 3' → '3' · 'Apartamento 101' → None (11/11, prédio de vários blocos)."""
    m = RE_BLOCO.match(_sem_acento(t))
    return m.group(1).lower() if m else None


def opcoes_que_batem(opcoes, valor):
    """Todas as opções que podem ser a unidade digitada (para dizer 'escolha o bloco' em vez de 'fora da lista'):
    só bloco ('BL 1') → as unidades do bloco · bloco + número ('Bloco 2 apto 105') → essa · só número ('205') → todas com 205."""
    v = str(valor or '').strip()
    if not v:
        return []
    if RE_SO_BLOCO.match(_sem_acento(v)):
        b = bloco_de(v)
        return [o for o in opcoes if bloco_de(o) == b]
    b, nums = bloco_de(v), re.findall(r'\d+', v)
    if b and len(nums) >= 2:
        return [o for o in opcoes if bloco_de(o) == b and tem_numero(o, nums[-1])]
    if not b and len(nums) == 1:              # '205', 'Apto 205' → todas as unidades com 205 (uma por bloco)
        return [o for o in opcoes if tem_numero(o, nums[0])]
    n = lambda t: re.sub(r'\W+', '', _sem_acento(t).lower())   # noqa: E731
    return [o for o in opcoes if n(v) and n(v) in n(o)]


def escolher_opcao(opcoes, valor):
    """Opção da lista do portal que corresponde ao valor digitado: igual (sem caixa/acento/espaços) ou, se só uma, que contém."""
    n = lambda t: re.sub(r'\W+', '', _sem_acento(t).lower())   # noqa: E731
    v = n(valor)
    if not v:
        return None
    iguais = [o for o in opcoes if n(o) == v]
    if iguais:
        return iguais[0]
    if str(valor).strip().isdigit():          # "403" casa "Apartamento 403", nunca "Apartamento 1403" nem "03" → "103"
        num = [o for o in opcoes if tem_numero(o, str(valor).strip())]
        return num[0] if len(num) == 1 else None
    contem = [o for o in opcoes if v in n(o)]
    return contem[0] if len(contem) == 1 else None


MODOS_FACHADA = ('viabilidade', 'credito')   # operador da VPS: só consulta. Duplicidade usa o endereço padrão (não precisa).


def pode_fachada(modo, params):
    """16/11: o operador pode emprestar uma unidade da lista só para ler a viabilidade/crédito? Só nos modos de consulta,
    só com o endereço do cliente e só se quem chamou não desligou (params['fachada'] = False)."""
    p = params or {}
    return modo in MODOS_FACHADA and p.get('origem_endereco') == 'cliente' and p.get('fachada', True) is not False


def unidade_fachada(opcoes):
    """A unidade emprestada para a consulta da fachada: a 1ª opção não vazia da lista (None se não houver)."""
    return next((o for o in opcoes or [] if str(o or '').strip()), None)


def classificar_formas(formas):
    f = {str(x).upper() for x in formas or []}
    if not f:
        return None
    if f == {'BOLETO', 'CREDITO', 'DACC'}:
        return 'aprovado_todas'
    if f == {'CREDITO'}:
        return 'aprovado_cartao'
    return 'aprovado_parcial'


# ----------------------------------------------------------------------------------------------- amostras redigidas
RE_CHAVE_PII = re.compile(r'cpf|documento|nome|mae|nascimento|email|telefone|celular|endereco|sexo|genero|rg$|logradouro|cep|numero|whatsapp', re.I)
RE_URL_AMOSTRA = re.compile(r'analiseCredito|propostaCredito|elegibilidade|duplicidadepedido', re.I)


def redigir(obj):
    if isinstance(obj, dict):
        return {k: ('<redigido>' if RE_CHAVE_PII.search(str(k)) else redigir(v)) for k, v in obj.items()}
    if isinstance(obj, list):
        return [redigir(x) for x in obj]
    if isinstance(obj, str):
        return sem_pii(obj) if len(obj) < 400 else sem_pii(obj[:400]) + '…'
    return obj


def limpar_amostras(pasta, dias=7):
    if not pasta or not os.path.isdir(pasta):
        return 0
    limite = time.time() - dias * 86400
    n = 0
    prints = os.path.join(pasta, 'prints')
    if os.path.isdir(prints):
        for nome in os.listdir(prints):
            p = os.path.join(prints, nome)
            try:
                if nome.endswith('.jpg') and os.path.getmtime(p) < limite:
                    os.remove(p)
                    n += 1
            except OSError:
                pass
    for nome in os.listdir(pasta):
        if not nome.endswith('.json'):
            continue
        p = os.path.join(pasta, nome)
        try:
            if os.path.getmtime(p) < limite:
                os.remove(p)
                n += 1
        except OSError:
            pass
    return n


# ----------------------------------------------------------------------------------------------- JS de leitura da tela
POPUP_JS = r"""
() => {
  // Os modais do portal (11/11) são uma camada position:fixed, z-index alto, do tamanho da tela, sem role nem classe
  // semântica (styled-components), com um cartão e os botões dentro. Carregando ("Consultando…") = mesma camada SEM botão.
  const vis = (el) => { const r = el.getBoundingClientRect(); const s = getComputedStyle(el);
    return r.width > 60 && r.height > 40 && s.visibility !== 'hidden' && s.display !== 'none' && +s.opacity > 0.05; };
  const temBotao = (el) => [...el.querySelectorAll('button,[role=button]')].some((b) => vis(b) && (b.innerText || '').trim());
  const sel = '[role=dialog],[role=alertdialog],[aria-modal=true],.modal-content,.MuiDialog-paper,.swal2-popup,.ReactModal__Content';
  let cands = [...document.querySelectorAll(sel)].filter((el) => vis(el) && temBotao(el));
  if (!cands.length) {
    cands = [...document.querySelectorAll('body *')].filter((el) => {
      const s = getComputedStyle(el);
      if (s.position !== 'fixed' || !(+s.zIndex >= 100)) return false;
      const r = el.getBoundingClientRect();
      return r.width >= innerWidth * 0.5 && r.height >= innerHeight * 0.5 && vis(el) && temBotao(el);
    });
  }
  if (!cands.length) return null;
  const el = cands.find((c) => !cands.some((o) => o !== c && c.contains(o))) || cands[0];
  const h = el.querySelector('h1,h2,h3,h4,h5,h6,[class*=title i],[class*=Title]');
  const texto = (el.innerText || '').trim();
  const botoes = [...el.querySelectorAll('button,[role=button]')].filter(vis).map((b) => (b.innerText || '').trim()).filter(Boolean);
  return { titulo: h ? (h.innerText || '').trim() : (texto.split(/\r?\n/)[0] || ''), texto: texto.slice(0, 1200), botoes };
}
"""

RADIOS_JS = r"""
() => [...document.querySelectorAll('input[name="radio-group"]')].map((e) => ({
  v: String(e.value || '').toUpperCase(),
  d: !!(e.disabled || e.getAttribute('aria-disabled') === 'true' || e.closest('[aria-disabled=true],.Mui-disabled,.disabled,[disabled]')),
}))
"""

OFERTAS_JS = r"""
() => {
  const vis = (el) => { const r = el.getBoundingClientRect(); return r.width > 40 && r.height > 20; };
  const preco = /R\$\s*\d/;
  const folhas = [...document.querySelectorAll('div,li,label,article,section')].filter((el) => {
    const t = (el.innerText || '').trim();
    if (!vis(el) || !preco.test(t) || t.length > 400 || /resumo da oferta/i.test(t)) return false;
    return ![...el.children].some((c) => preco.test(c.innerText || '') && (c.innerText || '').trim().length > 20);
  });
  const vistos = new Set();
  return folhas.map((el) => (el.innerText || '').trim()).filter((t) => !vistos.has(t) && vistos.add(t)).slice(0, 12);
}
"""

ENDERECO_JS = r"""
() => {
  for (const i of document.querySelectorAll('input[placeholder="Endereço de instalação"]')) {
    if ((i.value || '').trim()) return i.value.trim();
  }
  for (const s of document.querySelectorAll('select')) {
    const t = [...s.selectedOptions].map((o) => o.textContent.trim()).join(' ');
    if (t && !/selecione/i.test(t)) return t;
  }
  return null;
}
"""

NOME_JS = r"""
() => {
  const vis = (e) => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
  for (const e of document.querySelectorAll('input')) {
    const k = `${e.name || ''} ${e.placeholder || ''} ${e.id || ''}`;
    if (vis(e) && /nome/i.test(k) && !/m[aã]e|social/i.test(k) && (e.value || '').trim()) return e.value.trim();
  }
  return null;
}
"""

ETAPA_JS = r"""
() => {
  // Retrato da área do pedido (sem o menu lateral): campos, opções abertas, avisos e botões. Sem valores digitados.
  const vis = (e) => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
  const raiz = document.querySelector('main') || document.body;
  const campos = [...raiz.querySelectorAll('input,select,textarea')].filter(vis).map((e) =>
    `${e.name || e.placeholder || e.type}${e.disabled ? ' (bloqueado)' : ''}${(e.value || '').trim() ? ' [preenchido]' : ' [vazio]'}`);
  const opcoes = [...raiz.querySelectorAll('li,[role=option]')].filter(vis).map((e) => (e.innerText || '').trim())
    .filter((t) => t && t.length < 160 && !/^etapa|^(identifica|consulta|cadastro|contato|pagamento)/i.test(t)).slice(0, 15);
  const avisos = [...raiz.querySelectorAll('[class*=error i],[class*=erro i],[class*=invalid i],[class*=feedback i],small,span')]
    .filter(vis).map((e) => (e.innerText || '').trim())
    .filter((t) => t && t.length < 200 && /n[aã]o|inv[aá]lid|obrigat|encontrad|informe|erro/i.test(t)).slice(0, 8);
  const botoes = [...raiz.querySelectorAll('button')].filter(vis).map((b) => `${(b.innerText || '').trim()}${b.disabled ? ' (bloqueado)' : ''}`).filter(Boolean);
  return { campos, opcoes, avisos: [...new Set(avisos)], botoes };
}
"""

ENDERECO_OPCOES_JS = r"""
() => {
  // Lista aberta sob o campo "Endereço de instalação" (o CEP trouxe mais de um endereço).
  const vis = (e) => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
  const inp = document.querySelector('input[placeholder="Endereço de instalação"]');
  if (!inp) return null;
  const caixa = inp.parentElement;
  const lis = [...(caixa ? caixa.querySelectorAll('li') : [])].filter(vis)
    .filter((l) => !l.hasAttribute('disabled') && !/nenhum resultado/i.test(l.innerText || ''));
  return { aberto: lis.length > 0, opcoes: lis.map((l) => (l.innerText || '').trim()).slice(0, 30),
           vazio: !(inp.value || '').trim(), bloqueado: inp.disabled };
}
"""

RE_PEDIDO = re.compile(r'Novo pedido\s*[-–]\s*(\d{10,})', re.I)


def ler_oferta(texto):
    linhas = [x.strip() for x in str(texto or '').splitlines() if x.strip()]
    vel = re.search(r'\d+\s*(?:Mega|MB|Giga|GB)\b', texto or '', re.I)
    preco = re.search(r'R\$\s*[\d.]+,\d{2}', texto or '')
    fid = None
    if re.search(r'sem fidelidade', texto or '', re.I):
        fid = False
    elif re.search(r'com fidelidade', texto or '', re.I):
        fid = True
    return {'nome': linhas[0] if linhas else '', 'velocidade': vel.group(0) if vel else None,
            'preco': preco.group(0) if preco else None, 'fidelidade': fid}


RE_VELOCIDADE = re.compile(r'\b\d{2,4}\s*(?:mega|mbps|mb\b)|\b\d(?:[.,]\d)?\s*(?:giga|gbps|gb\b)', re.I)


def velocidade_de(popup):
    """Velocidade máxima que o modal de viabilidade cita (ex.: "1 Giga", "700 Mega"), se citar."""
    if not popup:
        return None
    m = RE_VELOCIDADE.findall(f'{popup.get("titulo") or ""} {popup.get("texto") or ""}')
    return m[-1].strip() if m else None


def resumo_viabilidade(popup):
    if not popup:
        return None
    botoes = {_norm(b) for b in popup.get('botoes') or []}
    linhas = [x.strip() for x in (popup.get('texto') or '').splitlines()
              if x.strip() and _norm(x) not in botoes and len(x.strip()) < 80]
    return ' · '.join(linhas[:3]) or None


# ----------------------------------------------------------------------------------------------- o fluxo
class SessaoCaida(Exception):
    pass


class SequenciaPerdida(Exception):
    """17/12: a troca de CPF no mesmo pedido não saiu como esperado ANTES de o CPF novo ir ao portal → caminho completo."""


# 17/12/2026 (Ricardo: "fazer essas consultas trocando apenas o CPF/CNPJ"): o popup do crédito traz "Consultar outro CPF/CNPJ".
# Só na consulta com dados fictícios (params['sequencia']): o pedido de rascunho fica aberto e o CPF seguinte entra nele.
RE_TROCAR = re.compile(r'^\s*consultar outro cpf(\s*/\s*cnpj)?\s*$', re.I)
SEQ_RESULTADOS = ('aprovado_todas', 'aprovado_cartao', 'aprovado_parcial', 'negado', 'negado_antifraude', 'negado_debito')


def pode_seguir(params, resultado, popup):
    """O pedido pode ficar aberto para o próximo CPF? Só dados fictícios, só com veredito e só com o botão no popup."""
    p = params or {}
    return bool(p.get('sequencia') is True and (p.get('modo') or 'credito') == 'credito' and p.get('origem_endereco') == 'padrao'
                and resultado in SEQ_RESULTADOS and any(RE_TROCAR.match(str(b)) for b in (popup or {}).get('botoes') or []))


class Parar(Exception):
    """Fim antecipado com resultado (popup, sem viabilidade…)."""

    def __init__(self, resultado, **extra):
        super().__init__(resultado)
        self.resultado = resultado
        self.extra = extra


class Consulta:
    """Uma consulta = uma página nova no contexto logado. Use rodar(); a página é sempre fechada no fim."""

    def __init__(self, ctx, params, cfg, progresso=None, log=print):
        self.ctx = ctx
        self.p = params          # {cpf, endereco?, contato?, modo?}
        self.modo = params.get('modo') or 'credito'   # 'viabilidade' = só Etapas 0–2, sem CPF
        self.cfg = cfg           # CREDITO_* do .env
        self.progresso = progresso or (lambda **k: None)
        self.log = log
        self.page = None
        self.etapa = 0
        self.pos_etapa2 = False
        self.trava = None
        self.print_viab = None   # 25/11: print da viabilidade tirado no meio da consulta de crédito (Etapa 2)
        self.respostas = []
        self.aberta = False      # 17/12: o pedido ficou aberto, à espera do próximo CPF
        self.nome_anterior = None
        self.out = self._out_vazio()

    @staticmethod
    def _out_vazio():
        return {'pedido_portal': None, 'nome_receita': None, 'endereco': None, 'popup': None,
                'formas_liberadas': [], 'ofertas': [], 'etapa_parada': None}

    # ---------------------------------------------------------------- utilidades de página
    def _rota(self, route, request):
        try:
            barrado = rede_bloqueada(request.url, request.method, request.resource_type, self.pos_etapa2)
        except Exception:  # noqa: BLE001
            barrado = None
        if barrado:
            if not self.trava:
                self.trava = f'{request.method} {barrado}'
            return route.abort()
        return route.continue_()

    def _resposta(self, r):
        if RE_URL_AMOSTRA.search(r.url):
            self.respostas.append(r)

    def _checar_trava(self):
        if self.trava:
            raise TravaAcionada(f'trava acionada: {self.trava}')

    def _ir_etapa(self, n):
        self.etapa = n
        self.progresso(etapa_atual=n, etapa_nome=ETAPAS.get(n))

    def esperar(self, cond, segundos, passo=0.5):
        fim = time.time() + segundos
        while time.time() < fim:
            self._checar_trava()
            v = cond()
            if v:
                return v
            self.page.wait_for_timeout(int(passo * 1000))
        self._checar_trava()
        return None

    def visivel(self, loc):
        try:
            return loc.count() > 0 and loc.first.is_visible()
        except Exception:  # noqa: BLE001
            return False

    def campo(self, *nomes, exato=False):
        """Primeiro input visível por placeholder, depois por label/name."""
        for n in nomes:
            for loc in (self.page.locator(f'input[name="{n}"]'), self.page.get_by_placeholder(n, exact=exato),
                        self.page.get_by_label(n, exact=exato)):
                try:
                    for i in range(min(loc.count(), 4)):
                        if loc.nth(i).is_visible():
                            return loc.nth(i)
                except Exception:  # noqa: BLE001
                    pass
        return None

    def preencher(self, loc, valor, devagar=True):
        loc.click(timeout=10000)
        loc.fill('')
        if devagar:
            loc.press_sequentially(str(valor), delay=35)
        else:
            loc.fill(str(valor))

    def botao(self, padrao):
        loc = self.page.get_by_role('button', name=re.compile(padrao, re.I))
        for i in range(min(loc.count(), 6)):
            b = loc.nth(i)
            try:
                if b.is_visible() and b.is_enabled():
                    return b
            except Exception:  # noqa: BLE001
                pass
        return None

    def etapa_na_tela(self):
        """Etapa pelos campos que só existem nela (o stepper mostra os 5 títulos o tempo todo)."""
        pg = self.page
        try:
            if pg.locator('input[name="radio-group"]').count() > 0:
                return 5
            if self.visivel(pg.locator('input[name="contato"]')):
                return 4
            if self.campo('documento', 'CPF/CNPJ'):
                return 3
            if self.campo('cep', 'Endereço ou CEP'):
                return 2
            if self.campo('Informe a matrícula do vendedor'):
                return 1
        except Exception:  # noqa: BLE001
            pass
        return None

    def clicar(self, loc):
        # a etapa considerada é a MAIOR entre a máquina de estados e a tela: Avançar nunca sai na 5
        na_tela = self.etapa_na_tela() or 0
        clicar(loc, max(self.etapa or 0, na_tela))

    def avancar(self):
        b = self.esperar(lambda: self.botao(r'^\s*avan[cç]ar'), 20)
        if not b:
            motivo = f'Avançar não habilitou na etapa {self.etapa}'
            if self.etapa == 2 and getattr(self, 'comp_sem_lista', False):
                motivo = ('o portal pede o complemento, mas a lista de unidades não abriu — confira no portal'
                          + (f' ({self.comp_erro})' if getattr(self, 'comp_erro', '') else ''))[:900]
            raise Parar('nao_classificado', texto_tela=self.texto_tela(), motivo=motivo)
        self.clicar(b)

    def popup(self):
        try:
            return self.page.evaluate(POPUP_JS)
        except Exception:  # noqa: BLE001
            return None

    def texto_tela(self):
        """Retrato da área do pedido (campos, opções, avisos, botões) — não o menu lateral do portal."""
        try:
            r = self.page.evaluate(ETAPA_JS) or {}
            partes = [f'Etapa {self.etapa} · {ETAPAS.get(self.etapa, "")}']
            for chave, rot in (('avisos', 'Avisos'), ('opcoes', 'Opções na tela'), ('campos', 'Campos'), ('botoes', 'Botões')):
                if r.get(chave):
                    partes.append(f'{rot}: ' + ' · '.join(r[chave]))
            return sem_pii(chr(10).join(partes))[:900]
        except Exception:  # noqa: BLE001
            try:
                return sem_pii((self.page.inner_text('main') or '')[:800])
            except Exception:  # noqa: BLE001
                return ''

    def ler_pedido(self):
        try:
            m = RE_PEDIDO.search(self.page.inner_text('body') or '')
            if m:
                self.out['pedido_portal'] = m.group(1)
        except Exception:  # noqa: BLE001
            pass

    def parar_por_popup(self, pp):
        cls = classificar_popup(pp.get('titulo'), pp.get('texto'), self.etapa)
        self.out['popup'] = pp
        if cls == 'aprovado_todas' and not self.out.get('formas_liberadas'):
            self.out['formas_liberadas'] = ['BOLETO', 'CREDITO', 'DACC']
        elif cls == 'aprovado_cartao' and not self.out.get('formas_liberadas'):
            self.out['formas_liberadas'] = ['CREDITO']
        raise Parar(cls)

    def opcao(self, texto):
        """Escolhe a opção de uma lista suspensa (autocomplete) que contém o texto."""
        def achar():
            for loc in (self.page.get_by_role('option', name=re.compile(re.escape(texto), re.I)),
                        self.page.locator('li, [class*=option i]', has_text=texto)):
                try:
                    for i in range(min(loc.count(), 5)):
                        if loc.nth(i).is_visible():
                            return loc.nth(i)
                except Exception:  # noqa: BLE001
                    pass
            return None
        o = self.esperar(achar, 15)
        if not o:
            raise Parar('erro', motivo=f'opção "{texto}" não apareceu na etapa {self.etapa}')
        self.clicar(o)

    # ---------------------------------------------------------------- etapas
    def etapa0(self):
        pg = self.page
        pg.goto(PORTAL_HOST + '/administrativo', wait_until='domcontentloaded', timeout=45000)
        if 'login.microsoftonline.com' in pg.url or '/login' in pg.url.split('?')[0].lower():
            raise SessaoCaida('portal pediu login')
        menu = self.esperar(lambda: next((l for l in (pg.get_by_role('link', name=re.compile(r'^\s*novo pedido\s*$', re.I)),
                                                      pg.get_by_role('button', name=re.compile(r'^\s*novo pedido\s*$', re.I)),
                                                      pg.get_by_text(re.compile(r'^\s*novo pedido\s*$', re.I)))
                                          if self.visivel(l)), None), 30)
        if not menu:
            if 'login' in pg.url.lower():
                raise SessaoCaida('portal pediu login')
            raise Parar('erro', motivo='menu "Novo Pedido" não apareceu')
        self.clicar(menu.first)

    def etapa1(self):
        self._ir_etapa(1)
        mat = self.esperar(lambda: self.campo('Informe a matrícula do vendedor'), 30)
        if not mat:
            raise Parar('erro', motivo='Etapa 1 não abriu (página em branco?)')
        # UF (MG) e PDV (1069521) chegam preenchidos alguns segundos DEPOIS do campo aparecer (visto em 11/11):
        # espera até 12 s antes de decidir que estão vazios.
        def _cheio(*nomes):
            loc = self.campo(*nomes)
            return loc is not None and (loc.input_value() or '').strip()
        self.esperar(lambda: _cheio('Informe a UF') and _cheio('Insira o código ou nome do seu PDV'), 12)
        uf = self.campo('Informe a UF')
        if uf is not None and not (uf.input_value() or '').strip():   # reescolher a UF limpa o PDV: só se vazia
            self.preencher(uf, 'MG')
            self.opcao('MG')
        pdv = self.campo('Insira o código ou nome do seu PDV')
        if pdv is not None and not (pdv.input_value() or '').strip():
            self.preencher(pdv, '1069521')
            self.opcao('1069521')
        matricula = self.cfg['matricula']
        if matricula.lower() not in (mat.input_value() or '').lower():
            self.preencher(mat, matricula)
            self.opcao(matricula)
        self.avancar()

    def etapa2(self):
        e = self.p['endereco']
        cep = self.esperar(lambda: self.campo('cep', 'Endereço ou CEP'), 30)   # input name="cep" (visto em 11/11)
        self._ir_etapa(2)
        if not cep:
            raise Parar('erro', motivo='Etapa 2 não abriu')
        self.ler_pedido()
        self.preencher(cep, so_digitos(e['cep']))
        num = self.campo('numero', 'Número')
        if e.get('numero'):
            if num is not None:
                self.preencher(num, e['numero'], devagar=False)
        else:
            sn = self.page.locator('input[name="semNumero"]')
            if self.visivel(sn) and not sn.first.is_checked():
                sn.first.check(force=True)
        b = self.botao(r'^\s*buscar\s*$')
        if b:
            self.clicar(b)
        ref = self.resolver_endereco(e)
        pp = self.popup()
        if pp and not ref:
            self.parar_popup_etapa2(pp, 'na busca do endereço')
        if not ref:
            raise Parar('nao_classificado', texto_tela=self.texto_tela(), motivo='endereço não resolveu na Etapa 2')
        ref = self.conferir_rua(e, ref)
        self.complemento(str(e.get('complemento') or '').strip())
        self.preencher(ref, e.get('referencia') or 'Sem referência', devagar=False)
        try:
            resolvido = self.page.evaluate(ENDERECO_JS)
        except Exception:  # noqa: BLE001
            resolvido = None
        self.out['endereco'] = {'origem': self.p['origem_endereco'], 'resolvido': resolvido, 'viabilidade': None}
        self.avancar()
        pp = self.esperar(self.popup, 45, passo=1)          # "Consultando viabilidade" 8–20 s
        if not pp:
            raise Parar('nao_classificado', texto_tela=self.texto_tela(), motivo='sem modal de viabilidade em 45 s')
        txt = f'{pp.get("titulo")} {pp.get("texto")}'
        continuar = next((x for x in pp.get('botoes') or [] if re.match(r'^\s*continuar\s*$', x, re.I)), None)
        if self.modo == 'credito' and self.p['origem_endereco'] == 'cliente':
            # 25/11 (Ricardo: "o operador da VPS sempre levar o print da consulta"): na consulta de crédito, o print da
            # viabilidade sai aqui, com o modal na tela — Etapas 0–2, antes de digitar o CPF. Endereço padrão: sem print.
            self.print_viab = self._foto()
        if continuar and re.search(r'dispon', txt, re.I) and not re.search(r'indispon', txt, re.I) and not RE_CADASTRO_END.search(txt):
            self.out['endereco']['viabilidade'] = resumo_viabilidade(pp)
            self.out['velocidade'] = velocidade_de(pp)   # 25/11: também no crédito (a Cobertura mostra a viabilidade dele)
            if self.modo == 'viabilidade':     # só viabilidade: lê e PARA — nunca clica Continuar, nunca vai à Etapa 3
                raise Parar('viavel')
            b = self.botao(r'^\s*continuar\s*$')
            if not b:
                raise Parar('erro', motivo='botão Continuar sumiu do modal de viabilidade')
            self.clicar(b)               # NUNCA "Salvar interesse" (lista negra)
            return
        self.out['endereco']['viabilidade'] = resumo_viabilidade(pp)
        self.parar_popup_etapa2(pp, 'na consulta de viabilidade')

    def parar_popup_etapa2(self, pp, onde):
        """Fim da Etapa 2 por um popup que não é o "disponível". Só o popup que DIZ sem viabilidade vira 'sem_viabilidade'
        (11/12, L-1320): erro do portal, sessão caída e texto desconhecido nunca viram "a rede não chega"."""
        self.out['popup'] = pp
        cls = popup_etapa2(pp)
        if cls == 'sessao':
            raise SessaoCaida(f'portal disse sessão expirada {onde}')
        if cls == 'erro_portal':
            self.out['erro_portal'] = True       # o serviço tenta UMA vez de novo, em página nova (nunca um botão do popup)
            raise Parar('erro', motivo=f'o portal respondeu "ocorreu um erro" {onde} — não é sem viabilidade; consulte de novo')
        if cls == 'nao_classificado':
            raise Parar('nao_classificado', texto_tela=self.texto_tela(),
                        motivo=f'aviso do portal não reconhecido {onde}: {sem_pii(pp.get("titulo") or "")[:80]}')
        if cls == 'sem_viabilidade':
            marca_cadastro(self.out, pp)
        raise Parar(cls)

    def conferir_rua(self, e, ref):
        """14/11 (Helton): depois do Buscar o portal pode preencher SOZINHO outra rua do mesmo CEP. Antes de Avançar, compara a rua
        resolvida com a esperada. Diferente → abre a lista de "Endereço de instalação" e escolhe a da rua certa (mesma rua e
        mesmo número); sem ela, PARA com rua_divergente — o modal de viabilidade de uma rua errada nunca vira "sem viabilidade".
        Opção tocada na tela (e['opcao']) é escolha do humano: não confere. Sem rua esperada: como antes."""
        rua = str(e.get('logradouro_esperado') or '').strip()
        if not rua or str(e.get('opcao') or '').strip():
            return ref
        try:
            resolvido = self.page.evaluate(ENDERECO_JS)
        except Exception:  # noqa: BLE001
            resolvido = None
        if mesma_rua(resolvido, rua) is not False:
            return ref
        num = str(e.get('numero') or '').strip()
        ops = []
        try:
            self.clicar(self.page.locator('input[placeholder="Endereço de instalação"]').first)
            fim = time.time() + 6
            while time.time() < fim:
                info = self.page.evaluate(ENDERECO_OPCOES_JS)
                if info and info.get('aberto'):
                    ops = info['opcoes']
                    break
                self.page.wait_for_timeout(500)
        except TravaAcionada:
            raise
        except Exception:  # noqa: BLE001
            ops = []
        alvo = opcao_da_rua(ops, rua, num) if ops else None
        if alvo:
            self.clicar(self.page.locator('input[placeholder="Endereço de instalação"] ~ ul li', has_text=alvo).first)
            self.page.wait_for_timeout(1500)
            novo = self.resolver_endereco(e)
            try:
                resolvido2 = self.page.evaluate(ENDERECO_JS)
            except Exception:  # noqa: BLE001
                resolvido2 = None
            if novo is not None and mesma_rua(resolvido2, rua) is not False:
                self.out['rua_corrigida'] = {'de': sem_pii(resolvido), 'para': sem_pii(resolvido2)}
                return novo
        try:
            self.page.keyboard.press('Escape')
        except Exception:  # noqa: BLE001
            pass
        self.out['endereco'] = {'origem': self.p['origem_endereco'], 'resolvido': resolvido, 'esperado': rua, 'viabilidade': None}
        raise Parar('rua_divergente', motivo=f'o portal resolveu "{str(resolvido or "?").split(",")[0].strip()}" e o cliente é '
                                             f'da "{rua}" — escolha o endereço certo',
                    opcoes={'tipo': 'endereco', 'lista': ops[:30]} if ops else None)

    def resolver_endereco(self, e):
        """Depois do Buscar: espera a Referência habilitar. Se o CEP trouxe mais de um endereço, o portal abre uma lista
        em "Endereço de instalação" e espera a escolha (visto em 11/11 com um CEP de várias ruas/complementos): escolhe a
        opção com o número informado, ou a única opção; com várias e nenhuma clara, para e devolve a lista."""
        def ref_ok():
            r = self.campo('referencia', 'Referência (Obrigatório)')
            return r if r is not None and r.is_enabled() else None
        fim = time.time() + 35
        abriu = False
        while time.time() < fim:
            self._checar_trava()
            r = ref_ok()
            if r is not None:
                return r
            if self.popup():
                return None
            info = None
            try:
                info = self.page.evaluate(ENDERECO_OPCOES_JS)
            except Exception:  # noqa: BLE001
                pass
            if info and info.get('aberto'):
                ops = info['opcoes']
                num = str(e.get('numero') or '').strip()
                alvo = None
                escolhida = str(e.get('opcao') or '').strip()     # opção tocada na tela do NIOGEN (texto exato)
                rua = str(e.get('logradouro_esperado') or '').strip()
                if escolhida:
                    alvo = next((o for o in ops if o.strip() == escolhida), None) or escolher_opcao(ops, escolhida)
                elif rua:
                    # 14/11 (Helton): com a rua esperada, só a opção da MESMA rua e do mesmo número — nunca a 1ª com o número.
                    alvo = opcao_da_rua(ops, rua, num)
                    if alvo is None and not any(mesma_rua(o, rua) for o in ops):
                        self.out['endereco'] = {'origem': self.p['origem_endereco'], 'resolvido': None, 'esperado': rua, 'viabilidade': None}
                        raise Parar('rua_divergente', motivo=f'o portal não tem "{rua}" na lista deste CEP — escolha o endereço certo',
                                    opcoes={'tipo': 'endereco', 'lista': ops[:30]})
                if alvo is None and num and not rua:
                    alvo = next((o for o in ops if tem_numero(o, num)), None)
                if alvo is None and len(ops) == 1 and not (rua and mesma_rua(ops[0], rua) is False):
                    alvo = ops[0]
                if alvo is None:
                    raise Parar('nao_classificado', texto_tela=sem_pii('CEP com mais de um endereço; nenhum com o número '
                                                                          f'informado. Opções: ' + ' · '.join(ops[:15])),
                                motivo='CEP com vários endereços — escolha o endereço certo',
                                opcoes={'tipo': 'endereco', 'lista': ops[:30]})
                li = self.page.locator('input[placeholder="Endereço de instalação"] ~ ul li', has_text=alvo).first
                self.clicar(li)
                self.page.wait_for_timeout(1500)
                continue
            if info and info.get('vazio') and not info.get('bloqueado') and not abriu and time.time() > fim - 27:
                abriu = True            # campo liberado e vazio: abre a lista para ver as opções
                try:
                    self.clicar(self.page.locator('input[placeholder="Endereço de instalação"]').first)
                except TravaAcionada:
                    raise
                except Exception:  # noqa: BLE001
                    pass
            self.page.wait_for_timeout(700)
        return ref_ok()

    def lista_complementos(self, comp, digitar=''):
        """Abre a lista do campo Complemento (só aparece com o clique — visto em 11/11) e devolve os textos das opções.
        Espera até 6 s a lista carregar (11/11 ~23h: Rua Almirante Barroso 170 voltou vazia em 1,5 s). Com `digitar`,
        escreve o complemento no campo (filtro da lista) antes de ler. self.comp_vazio = o portal disse "nenhum resultado"."""
        self.comp_vazio = False
        # 11/11 ~22h40 (36016-130/170): o clique no campo esgotava o tempo — campo no pé da tela, depois da lista de
        # endereços do CEP. Rola até ele e tenta 3 jeitos de abrir; guarda o erro para o motivo.
        try:
            comp.scroll_into_view_if_needed(timeout=3000)
        except Exception:  # noqa: BLE001
            pass
        aberto = False
        erros = []
        for jeito in ('clique', 'forcado', 'teclado'):
            try:
                if jeito == 'clique':
                    comp.click(timeout=4000)
                elif jeito == 'forcado':
                    comp.click(timeout=3000, force=True)
                else:
                    comp.focus(timeout=3000)
                    self.page.keyboard.press('ArrowDown')
                aberto = True
                break
            except Exception as e:  # noqa: BLE001
                erros.append(f'{jeito}: {type(e).__name__}')
                linhas = [x.strip() for x in str(e).splitlines() if x.strip()]
                self.log(f'complemento {jeito}: ' + sem_pii(' | '.join(linhas[:2] + linhas[-4:]))[:300])
        if not aberto:
            sonda = self.sonda_complemento()
            self.log('complemento sonda: ' + sem_pii(sonda[:290]))
            self.log('complemento sonda+: ' + sem_pii(sonda[290:580]))
            self.comp_erro = ' · '.join(erros)
            return []
        try:
            if digitar:
                comp.fill('', force=True)
                comp.type(digitar, delay=60)
        except Exception as e:  # noqa: BLE001
            self.comp_erro = f'digitar: {type(e).__name__}'[:160]
        fim = time.time() + 6
        brutos = []
        while time.time() < fim:
            self.page.wait_for_timeout(500)
            try:
                brutos = [t.strip() for t in comp.locator('xpath=following-sibling::ul//li').all_inner_texts() if t.strip()]
            except Exception:  # noqa: BLE001
                brutos = []
            ops = [t for t in brutos if not re.search(r'nenhum resultado', t, re.I)]
            if ops:
                return ops[:400]
            if brutos:                       # só "Nenhum resultado": a lista carregou e está vazia
                self.comp_vazio = True
                return []
        return []

    def sonda_complemento(self):
        """Diagnóstico sem dado de cliente: quantos campos 'Complemento' há, se aparecem, onde, e o que está por cima."""
        try:
            return self.page.evaluate(r"""() => {
              const els = [...document.querySelectorAll('input')].filter(i => /omplement/i.test((i.placeholder||'') + ' ' + (i.name||'') + ' ' + (i.id||'') + ' ' + (i.getAttribute('aria-label')||'')));
              const lab = [...document.querySelectorAll('label,span,div,p')].filter(e => e.children.length === 0 && /^\s*complemento\s*$/i.test(e.textContent||''));
              const d = (el) => { const r = el.getBoundingClientRect(); const cx = r.x + r.width / 2, cy = r.y + r.height / 2;
                const top = document.elementFromPoint(Math.max(0, cx), Math.max(0, Math.min(cy, innerHeight - 1)));
                return `${el.tagName.toLowerCase()}[ph=${el.placeholder||''} name=${el.name||''} type=${el.type||''} ro=${el.readOnly} dis=${el.disabled}] box=${Math.round(r.x)},${Math.round(r.y)},${Math.round(r.width)}x${Math.round(r.height)} vis=${getComputedStyle(el).visibility}/${getComputedStyle(el).display}/op${getComputedStyle(el).opacity} topo=${top ? top.tagName.toLowerCase() + '.' + String(top.className||'').slice(0,40) : '-'}`; };
              return `inputs=${els.length} [${els.slice(0,3).map(d).join(' | ')}] rotulos=${lab.length} [${lab.slice(0,2).map(d).join(' | ')}] vp=${innerWidth}x${innerHeight} scroll=${Math.round(scrollY)}/${document.documentElement.scrollHeight}`;
            }""")[:700]
        except Exception as e:  # noqa: BLE001
            return f'sonda falhou: {type(e).__name__}'

    def alvo_complemento(self, ops, valor):
        """A opção da lista que É a unidade digitada — ou para, dizendo por quê (11/11, prédio de vários blocos):
        'escolher' (nada digitado) · 'ambiguo' (bate com várias, ex. 205 em 3 blocos, ou só 'BL 1') · 'nao_encontrado'."""
        alvo = escolher_opcao(ops, valor) if valor else None
        n = lambda t: re.sub(r'\W+', '', _sem_acento(t).lower())   # noqa: E731
        if alvo and n(alvo) != n(valor) and not bloco_de(valor) and any(bloco_de(o) for o in ops):
            alvo = None                     # prédio com blocos e o bloco não foi dito: não adivinha
        batem = opcoes_que_batem(ops, valor) if valor and alvo is None else []
        # só aceita a única que bate se o bloco foi dito (ou o prédio não tem blocos): '205' com só 'Bloco 1 - 205' na
        # lista pode ser o 205 de um bloco não cadastrado — aí pergunta, nunca escolhe outra unidade
        com_bloco = bool(bloco_de(valor)) or not any(bloco_de(o) for o in ops)
        if alvo is None and len(batem) == 1 and com_bloco and not RE_SO_BLOCO.match(_sem_acento(valor)):
            alvo = batem[0]                 # 'Bloco 2 apto 105' → 'Bloco 2 - Apartamento 105' (a mesma unidade, escrita diferente)
        if alvo is not None:
            return alvo
        situacao = 'escolher' if not valor else 'ambiguo' if batem else 'nao_encontrado'
        motivo = {'escolher': 'o endereço tem unidades e o portal pede o complemento',
                  'ambiguo': f'"{valor}" bate com {len(batem)} unidades da lista — escolha a do cliente',
                  'nao_encontrado': f'complemento "{valor}" não está na lista do portal'}[situacao]
        raise Parar('complemento_fora_lista', motivo=motivo,
                    opcoes={'tipo': 'complemento', 'lista': ops[:400], 'situacao': situacao, 'batem': batem[:100]})

    def alvo_ou_fachada(self, ops, valor):
        """alvo_complemento(); se ele parar e o modo permitir (pode_fachada), devolve a unidade emprestada e marca
        out['unidade_a_confirmar'] — o resultado depois diz 'viável no endereço, unidade a confirmar'."""
        try:
            return self.alvo_complemento(ops, valor)
        except Parar as p:
            usada = unidade_fachada(ops)
            if not usada or not pode_fachada(self.modo, self.p):
                raise
            self.out['unidade_a_confirmar'] = {'informada': valor or None, 'usada': usada, 'motivo': p.extra.get('motivo'),
                                               'opcoes': p.extra.get('opcoes')}
            self.log(f'complemento: unidade a confirmar ({(p.extra.get("opcoes") or {}).get("situacao")}) — consulta da fachada')
            return usada

    def complemento(self, valor):
        """Complemento do portal = lista FECHADA das unidades cadastradas no endereço ("Apartamento 101", "CASA A"…), que só
        abre com o clique; texto solto não vale e o Avançar não habilita (11/11). Escolhe a opção que bate com o informado
        ("403" → "Apartamento 403"). Unidade fora da lista NUNCA é trocada por outra: para com complemento_fora_lista
        (pode já ter Nio na unidade ou ela não estar cadastrada) e devolve as opções."""
        pg = self.page
        sel = pg.locator('select[name*="omplement" i]')
        if self.visivel(sel):
            ops = [o.strip() for o in sel.first.locator('option').all_inner_texts() if o.strip()]
            alvo = self.alvo_ou_fachada(ops, valor)
            sel.first.select_option(label=alvo)
            return
        # 11/11 ~23h (36016-130/170): o portal recria o campo — um input com name="complemento" aparece e some, e o que
        # fica tem name="" e placeholder "Complemento". Um seletor ÚNICO, só com o que está visível, resolvido a cada ação.
        comp = pg.locator('input[placeholder="Complemento"]:visible, input[placeholder*="omplement" i]:visible, '
                          'input[name*="omplement" i]:visible').first
        if not self.visivel(comp) or not comp.is_enabled():
            return                          # endereço sem campo de complemento (casa): segue
        ops = self.lista_complementos(comp)
        if not ops and valor and not self.comp_vazio:      # lista não abriu no clique: tenta pelo filtro (digitando)
            ops = self.lista_complementos(comp, digitar=valor)
        if not ops:
            if self.comp_vazio and valor:   # o portal pede a unidade e não tem NENHUMA cadastrada neste endereço
                pg.keyboard.press('Escape')
                raise Parar('complemento_fora_lista', opcoes={'tipo': 'complemento', 'lista': [], 'situacao': 'nenhuma'},
                            motivo=f'o portal não tem nenhuma unidade cadastrada neste endereço (complemento "{valor}")')
            self.comp_sem_lista = True      # campo sem lista: segue (se o portal exigir, o Avançar dirá)
            return
        try:
            alvo = self.alvo_ou_fachada(ops, valor)
        except Parar:
            pg.keyboard.press('Escape')
            raise
        li = comp.locator('xpath=following-sibling::ul//li', has_text=alvo).first
        self.clicar(li)
        pg.wait_for_timeout(800)

    def etapa3(self):
        cpf = self.esperar(lambda: self.campo('documento', 'CPF/CNPJ'), 30)   # input name="documento" (11/11)
        if not cpf:
            raise Parar('nao_classificado', texto_tela=self.texto_tela(), motivo='Etapa 3 não abriu')
        self._ir_etapa(3)
        self.pos_etapa2 = True           # a partir daqui, interesse/pré-venda na rede = trava
        self.ler_pedido()
        self.preencher(cpf, so_digitos(self.p['cpf']))
        if so_digitos(cpf.input_value()) != so_digitos(self.p['cpf']):
            raise Parar('erro', motivo='o campo do CPF não ficou com o CPF pedido')   # nunca ler o crédito de outro CPF
        tentativas = 0
        while True:
            b = self.botao(r'^\s*buscar\s*$')
            if b:
                self.clicar(b)

            def pronto():
                pp = self.popup()
                if pp:
                    return ('popup', pp)
                nome = self.page.evaluate(NOME_JS)
                if nome and nome != self.nome_anterior:     # o nome do CPF anterior ainda na tela não vale
                    return ('nome', nome)
                return None
            r = self.esperar(pronto, 45, passo=1)    # Receita 5–20 s
            if not r:
                raise Parar('nao_classificado', texto_tela=self.texto_tela(), motivo='Receita sem resposta em 45 s')
            if r[0] == 'nome':
                self.out['nome_receita'] = r[1]
                break
            pp = r[1]
            cls = classificar_popup(pp.get('titulo'), pp.get('texto'), 3)
            if cls == 'receita_retry':
                if tentativas >= 1:
                    self.out['popup'] = pp
                    raise Parar('erro_receita')
                tentativas += 1
                fechar = self.botao(r'tentar novamente')    # só fecha o modal; depois Buscar de novo
                if fechar:
                    self.clicar(fechar)
                self.page.wait_for_timeout(1500)
                continue
            self.parar_por_popup(pp)
        self.ler_pedido()
        self.avancar()
        # "Verificando duplicidade de pedido" 25–30 s → popup "Pedido encontrado" ou Etapa 4

        def depois():
            pp = self.popup()
            if pp:
                return ('popup', pp)
            if self.visivel(self.page.locator('input[name="contato"]')):
                return ('etapa4', None)
            return None
        r = self.esperar(depois, 60, passo=1)
        if not r:
            raise Parar('nao_classificado', texto_tela=self.texto_tela(), motivo='sem Etapa 4 em 60 s')
        if r[0] == 'popup':
            self.parar_por_popup(r[1])
        if self.modo == 'duplicidade':      # passou da duplicidade sem popup: não há pedido em aberto. PARA aqui.
            raise Parar('sem_pedido_em_andamento')

    def etapa4(self):
        if self.modo != 'credito':          # trava: contato e crédito só no modo crédito
            raise Parar('erro', motivo=f'modo {self.modo} tentou a Etapa 4 (bloqueado)')
        self._ir_etapa(4)
        c = self.p['contato']
        cel = so_digitos(c['celular'])
        for nome, valor in (('contato', cel), ('confirmacaoContato', cel), ('email', c['email']),
                            ('confirma-email', c['email'])):
            loc = self.page.locator(f'input[name="{nome}"]')
            if self.visivel(loc):
                self.preencher(loc.first, valor, devagar=nome in ('contato', 'confirmacaoContato'))
        aceite = self.page.locator('input[name="aceiteComunicacao"]')
        if aceite.count():                  # obrigatório (Ricardo, 11/11 16h15): sem ele o Avançar não habilita
            try:
                if not aceite.first.is_checked():
                    aceite.first.check(force=True)
            except Exception:  # noqa: BLE001
                pass
        self.page.wait_for_timeout(500)    # a página rola sozinha depois de preencher: clique por seletor
        self.avancar()

        def depois():
            pp = self.popup()
            if pp:
                return ('popup', pp)
            if self.page.locator('input[name="radio-group"]').count() > 0:
                return ('etapa5', None)
            return None
        r = self.esperar(depois, 60, passo=1)
        if not r:
            raise Parar('nao_classificado', texto_tela=self.texto_tela(), motivo='sem Etapa 5 em 60 s')
        if r[0] == 'popup':
            self.parar_por_popup(r[1])

    def etapa5(self):
        self._ir_etapa(5)                   # a partir daqui, NENHUM Avançar (clicar() recusa)
        self.page.wait_for_timeout(3000)   # popup atrasado (negado aparece em popup)
        self._checar_trava()
        pp = self.popup()
        if pp:
            self.parar_por_popup(pp)
        radios = self.esperar(lambda: [x for x in (self.page.evaluate(RADIOS_JS) or [])] or None, 40)
        formas = sorted({x['v'] for x in radios or [] if not x['d'] and x['v']})
        self.out['formas_liberadas'] = formas
        try:
            if self.p['origem_endereco'] == 'cliente':
                vistas, ofertas = set(), []
                for t in self.page.evaluate(OFERTAS_JS) or []:
                    o = ler_oferta(t)
                    chave = (o['nome'], o['velocidade'], o['preco'])
                    # cartão de plano = nome + velocidade + preço; fora: só preço, resumo repetido, aviso de taxa
                    if not o['velocidade'] or not o['preco'] or o['nome'].startswith('R$') or chave in vistas:
                        continue
                    vistas.add(chave)
                    ofertas.append(o)
                self.out['ofertas'] = ofertas
        except Exception:  # noqa: BLE001
            pass
        cls = classificar_formas(formas)
        if not cls:
            pp = self.popup()
            if pp:
                self.parar_por_popup(pp)
            raise Parar('nao_classificado', texto_tela=self.texto_tela(), motivo='Etapa 5 sem formas habilitadas')
        raise Parar(cls)

    # ---------------------------------------------------------------- troca de CPF no mesmo pedido (17/12)
    def fechar(self):
        self.aberta = False
        try:
            self.page.close()
        except Exception:  # noqa: BLE001
            pass

    def trocar_cpf(self):
        """Clica "Consultar outro CPF/CNPJ" e espera a Etapa 3 vazia do CPF anterior. Qualquer surpresa → SequenciaPerdida
        (nada do CPF novo foi ao portal ainda)."""
        try:
            pp = self.popup()
            b = self.botao(r'^\s*consultar outro cpf')     # sem a barra de "CPF/CNPJ": ela quebra o seletor do Playwright
            if not pp or not b:
                raise SequenciaPerdida('o popup do crédito não está mais na tela')
            self.clicar(b)
            if not self.esperar(lambda: not self.popup() and self.campo('documento', 'CPF/CNPJ'), 20):
                raise SequenciaPerdida('a Etapa 3 não reabriu')
        except SequenciaPerdida:
            raise
        except Exception as e:  # noqa: BLE001   (inclui trava de rede e de clique)
            raise SequenciaPerdida(f'{type(e).__name__}: {sem_pii(e)}') from None

    def rodar_seguinte(self, params, progresso=None):
        """O próximo CPF no pedido que ficou aberto: mesmo endereço e contato, Etapas 3–5 de novo."""
        self.aberta = False
        self.nome_anterior = self.out.get('nome_receita')
        endereco = self.out.get('endereco')
        self.p = dict(params, endereco=self.p['endereco'], contato=self.p['contato'], origem_endereco=self.p['origem_endereco'])
        self.progresso = progresso or (lambda **k: None)
        self.trava, self.respostas, self.print_viab = None, [], None
        self.out = dict(self._out_vazio(), endereco=endereco, seguida=True)
        self._ir_etapa(3)
        t0 = time.time()
        self.trocar_cpf()
        return self._executar(t0, seguinte=True)

    # ---------------------------------------------------------------- execução
    def rodar(self):
        t0 = time.time()
        self.page = self.ctx.new_page()
        self.page.route('**/*', self._rota)
        self.page.on('response', self._resposta)
        return self._executar(t0)

    def _executar(self, t0, seguinte=False):
        resultado, extra = 'erro', {}
        try:
            if not seguinte:
                self.etapa0()
                self.etapa1()
                self.etapa2()
            if self.modo == 'viabilidade':     # etapa2 sempre para no modo viabilidade; isto é cinto de segurança
                raise Parar('erro', motivo='modo viabilidade passou da Etapa 2 (bloqueado)')
            self.etapa3()
            if self.modo == 'duplicidade':     # cinto de segurança: a etapa3 já para no modo duplicidade
                raise Parar('erro', motivo='modo duplicidade passou da Etapa 3 (bloqueado)')
            self.etapa4()
            self.etapa5()
        except Parar as p:
            resultado, extra = p.resultado, p.extra
        except TravaAcionada as t:
            resultado, extra = 'erro', {'motivo': str(t), 'trava': True}
        except SessaoCaida:
            raise
        except Exception as e:  # noqa: BLE001
            resultado, extra = 'erro', {'motivo': f'{type(e).__name__}: {sem_pii(e)}'}
        finally:
            uac = self.out.get('unidade_a_confirmar')
            if uac and self.modo == 'viabilidade' and resultado == 'sem_viabilidade':
                # 16/11: com a unidade emprestada só o "viável" vale; o "não" volta a ser a unidade fora da lista, como antes
                resultado, extra = 'complemento_fora_lista', {'motivo': uac.get('motivo'), 'opcoes': uac.get('opcoes')}
                self.out.pop('unidade_a_confirmar', None)
                # 05/12 (Ricardo: "No retorno do portal dentro do Niogen deveria ter acusado sem viabilidade, não?" — caso
                # 26385-360/60 "Fundos"): o "não" da fachada não se perde mais. O resultado segue complemento_fora_lista (a Mari e o
                # banco não mudam), mas leva a unidade com que a fachada foi lida: a regra única (NG.regraCobertura) trata como
                # sem viabilidade — cadastrar a unidade não resolve; o caminho é a regra dos 200 m / mancha.
                self.out['fachada_sem_viab'] = uac.get('usada')
            if self.trava and resultado != 'erro':
                resultado, extra = 'erro', {'motivo': f'trava acionada: {self.trava}', 'trava': True}
            self.ler_pedido_seguro()
            self.amostras_corpos = self._ler_amostras()
            self.print_jpeg = self.print_seguro(resultado)
            self.aberta = not self.trava and pode_seguir(self.p, resultado, self.out.get('popup'))
            if not self.aberta:
                self.fechar()            # para sair de qualquer popup: fechar a página, nunca um botão dele
        out = dict(self.out)
        out.update(resultado=resultado, etapa_parada=self.etapa or None, ms=int((time.time() - t0) * 1000))
        if extra.get('motivo'):
            out['motivo'] = sem_pii(extra['motivo'])
        if extra.get('texto_tela'):
            out['texto_tela'] = extra['texto_tela']
        if not extra.get('opcoes') and (out.get('unidade_a_confirmar') or {}).get('opcoes'):
            extra['opcoes'] = out['unidade_a_confirmar']['opcoes']   # 16/11: a tela mostra a lista para escolher a unidade
        if extra.get('opcoes'):
            out['opcoes'] = extra['opcoes']       # a tela mostra como botões; tocar refaz a consulta com a escolhida
        if extra.get('trava'):
            out['trava'] = True
        if self.p['origem_endereco'] != 'cliente':
            out['ofertas'] = []
        return out

    def print_seguro(self, resultado):
        """Print da tela do portal no fim da consulta. 11/11: só viabilidade que não saiu. 25/11 (Ricardo: "veja uma forma do
        operador da VPS sempre levar o print da consulta (resultado da viabilidade e do crédito)" — e "Aprovo" ao aviso de que o
        print do crédito mostra CPF e nome): SEMPRE na viabilidade e no crédito. Duplicidade (Mari) segue sem print.
        Só a tela visível, em JPEG; fica na VPS 7 dias (chmod 700) e só admin/backoffice abrem (edge credito-consulta)."""
        if self.modo not in ('viabilidade', 'credito'):
            return None
        return self._foto()

    def _foto(self):
        try:
            if self.page and not self.page.is_closed():
                return self.page.screenshot(type='jpeg', quality=60, full_page=False, timeout=5000)
        except Exception:  # noqa: BLE001
            return None
        return None

    def ler_pedido_seguro(self):
        try:
            if self.page and not self.page.is_closed():
                self.ler_pedido()
        except Exception:  # noqa: BLE001
            pass

    def _ler_amostras(self):
        corpos = []
        for r in self.respostas[:20]:
            item = {'caminho': caminho_de(r.url), 'metodo': r.request.method, 'status': r.status}
            try:
                item['corpo'] = redigir(r.json())
            except Exception:  # noqa: BLE001
                item['corpo'] = None
            corpos.append(item)
        return corpos


def gravar_amostra(pasta, job_id, out, corpos):
    """Um JSON por consulta, só com valores redigidos (estrutura e campos de status). Fora do repo, 7 dias."""
    if not pasta:
        return None
    try:
        os.makedirs(pasta, exist_ok=True)
        try:
            os.chmod(pasta, 0o700)
        except OSError:
            pass
        pp = out.get('popup') or None
        amostra = {
            'job': job_id[:8], 'quando': datetime.datetime.now().isoformat(timespec='seconds'),
            'resultado': out.get('resultado'), 'etapa_parada': out.get('etapa_parada'),
            'formas_liberadas': out.get('formas_liberadas'),
            'popup': {'titulo': sem_pii(pp.get('titulo')), 'texto': sem_pii(pp.get('texto')),
                      'botoes': pp.get('botoes')} if pp else None,
            'respostas': corpos,
        }
        nome = os.path.join(pasta, f'{datetime.datetime.now().strftime("%d%m%y_%H%M%S")}_{job_id[:8]}.json')
        with open(nome, 'w', encoding='utf-8') as f:
            json.dump(amostra, f, ensure_ascii=False, indent=1)
        return nome
    except Exception:  # noqa: BLE001
        return None
