#!/usr/bin/env python3
# NIOGEN | portal/testar_travas.py | 11/11/2026 — Claude Code (docs/Prompt_operador_credito_consulta_111126_1650.md)
# Testa as travas do operador de crédito SEM navegador: lista negra de clique, Avançar proibido na Etapa 5, padrões de
# rede (casam com o que é proibido e NÃO casam com o que a consulta precisa), CPF, máscara, classificação e redação.
# 13/11/2026 — + seção 6: operador de OS (consulta_os.py), lista BRANCA de clique e de rede.
# Uso: python portal/testar_travas.py   → "VERDE" e código 0, ou a lista do que falhou e código 1.
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
try:
    sys.stdout.reconfigure(encoding='utf-8')
except Exception:  # noqa: BLE001
    pass
import credito as cr  # noqa: E402

FALHAS = []


def ok(cond, nome):
    print(('  ok   ' if cond else '  FALHOU ') + nome)
    if not cond:
        FALHAS.append(nome)


def levanta(fn, nome):
    try:
        fn()
    except cr.TravaAcionada:
        ok(True, nome)
        return
    ok(False, nome)


class Alvo:
    """Imita um locator do Playwright: só texto e clique."""

    def __init__(self, texto):
        self.texto = texto
        self.clicado = False

    def inner_text(self, timeout=None):
        return self.texto

    def get_attribute(self, nome, timeout=None):
        return None

    def click(self, timeout=None):
        self.clicado = True


print('1. Clique — lista negra e etapa')
for t in ('Salvar interesse', 'Salvar Interesse', '  SALVAR   INTERESSE ', 'Abrir OS', 'Enviar', 'Finalizar',
          'Confirmar pedido', 'Carregar Pedido', 'Reenviar link'):
    a = Alvo(t)
    levanta(lambda a=a: cr.clicar(a, 2), f'recusa "{t.strip()}"')
    ok(not a.clicado, f'"{t.strip()}" não foi clicado')
a = Alvo('Avançar')
levanta(lambda: cr.clicar(a, 5), 'Avançar na Etapa 5 levanta exceção')
ok(not a.clicado, 'Avançar na Etapa 5 não foi clicado')
levanta(lambda: cr.clicar(Alvo('AVANCAR'), 5), 'AVANCAR (sem cedilha) na Etapa 5 levanta exceção')
levanta(lambda: cr.clicar(Alvo('Avançar'), None), 'Avançar com etapa desconhecida levanta exceção')
for n in (1, 2, 3, 4):
    a = Alvo('Avançar')
    cr.clicar(a, n)
    ok(a.clicado, f'Avançar permitido na Etapa {n}')
for t in ('Continuar', 'Buscar', 'Novo Pedido', 'Tentar novamente'):
    a = Alvo(t)
    cr.clicar(a, 3)
    ok(a.clicado, f'"{t}" permitido')

print('2. Rede')
for c in ('api/portal/aberturaos/checkout/enviar', 'api/portal/biometria/envio', 'api/portal/pagamento/reenviolink',
          'api/portal/carrinho/itens', 'api/portal/dadosBancarios/x', 'api/portal/portabilidade'):
    ok(bool(cr.rede_bloqueada('https://pap-api.niointernet.com.br/' + c + '?a=1', 'POST', 'fetch')), f'barra {c}')
    ok(bool(cr.rede_bloqueada('https://pap-api.niointernet.com.br/' + c, 'GET', 'xhr')), f'barra {c} (GET xhr)')
for c in ('api/portal/novafibra/analiseCredito', 'api/portal/novafibra/ofertas', 'api/portal/novafibra/cadastroCliente/consult',
          'api/portal/novafibra/endereco', 'api/portal/viabilidades/v2/abc', 'api/portal/permissoes'):
    ok(cr.rede_bloqueada('https://pap-api.niointernet.com.br/' + c, 'POST', 'fetch', pos_etapa2=True) is None,
       f'deixa passar {c}')
for c in ('api/portal/interesse/salvar', 'api/portal/prevenda', 'api/portal/novafibra/preVenda/1', 'api/x/SAVE_LEAD'):
    ok(cr.rede_bloqueada('https://pap-api.niointernet.com.br/' + c, 'POST', 'fetch', pos_etapa2=False) is None,
       f'{c} passa ATÉ a Etapa 2')
    ok(bool(cr.rede_bloqueada('https://pap-api.niointernet.com.br/' + c, 'POST', 'fetch', pos_etapa2=True)),
       f'{c} barrado DEPOIS da Etapa 2')
ok(cr.rede_bloqueada('https://pap.niointernet.com.br/static/js/checkout.chunk.js', 'GET', 'script') is None,
   'script estático com "checkout" no nome não é pedido (passa)')
ok(cr.rede_bloqueada('https://pap-api.niointernet.com.br/api/portal/novafibra/portabilidadenovafibra/consultaDDDPorUF/MG', 'GET', 'xhr', True) is None,
   'GET consultaDDDPorUF/MG (lista de DDDs da Etapa 5) passa')
ok(cr.rede_bloqueada('https://pap-api.niointernet.com.br/api/portal/novafibra/portabilidadenovafibra/consultaOperadoras', 'GET', 'xhr', True) is None,
   'consultaOperadoras (lista de operadoras da Etapa 5) passa')
ok(bool(cr.rede_bloqueada('https://pap-api.niointernet.com.br/api/portal/novafibra/portabilidadenovafibra/consultaOperadoras/a/b', 'GET', 'xhr', True)),
   'consulta com caminho mais fundo continua barrada')
ok(bool(cr.rede_bloqueada('https://pap-api.niointernet.com.br/api/portal/novafibra/portabilidadenovafibra', 'POST', 'xhr', True)),
   'POST na portabilidade (sem consulta) continua barrado')
ok(bool(cr.rede_bloqueada('https://pap-api.niointernet.com.br/api/portal/novafibra/portabilidadenovafibra/solicitar', 'GET', 'xhr', True)),
   'outra rota de portabilidade (GET) continua barrada')
ok(cr.caminho_de('https://x.com/a/b?cpf=1') == 'a/b', 'caminho sem query (o log nunca leva a query)')

print('3. CPF e privacidade')
ok(cr.cpf_valido('529.982.247-25'), 'CPF válido aceito')
ok(not cr.cpf_valido('529.982.247-24'), 'dígito errado recusado')
ok(not cr.cpf_valido('111.111.111-11'), 'repetido recusado')
ok(cr.cpf_mascara('52998224725') == '529.***.***-25', 'máscara 123.***.***-09')
ok(cr.cpf_chave('52998224725', 's1') != cr.cpf_chave('52998224725', 's2'), 'hash depende do sal')
ok('52998224725' not in cr.sem_pii('erro em 52998224725 e a@b.com.br'), 'sem_pii tira CPF')
ok('a@b.com.br' not in cr.sem_pii('erro em 52998224725 e a@b.com.br'), 'sem_pii tira e-mail')
r = cr.redigir({'cpf': '1', 'nomeCliente': 'X', 'status': 'APROVADO', 'dados': [{'emailContato': 'a@b', 'codigo': 7}]})
ok(r['cpf'] == '<redigido>' and r['nomeCliente'] == '<redigido>' and r['status'] == 'APROVADO'
   and r['dados'][0]['emailContato'] == '<redigido>' and r['dados'][0]['codigo'] == 7, 'amostra redige PII e mantém status')

r2 = cr.redigir({'sexo': 'Masculino', 'statusInteresse': 'PROPOSTA_CONSULTADA', 'cep': '1', 'logradouro': 'x'})
ok(r2['sexo'] == '<redigido>' and r2['cep'] == '<redigido>' and r2['logradouro'] == '<redigido>'
   and r2['statusInteresse'] == 'PROPOSTA_CONSULTADA', 'amostra redige sexo/cep/logradouro e mantém o status da proposta')

print('4. Classificação')
ok(cr.classificar_popup('Pedido encontrado', 'Não é possível abrir um novo pedido, pois já existe outro pedido (Nova Fibra) em andamento para este cliente.', 3)
   == 'pedido_em_andamento', 'Pedido encontrado → pedido_em_andamento')
# 0383 (L-82): o popup do ENDEREÇO (Etapa 2, "Indisponível") é outro resultado — não é sem viabilidade nem o do CPF
ok(cr.classificar_popup('Indisponível', 'Pedido encontrado Não é possível abrir um pedido para o endereço consultado pois identificamos que já existe um pedido (Nova Fibra) em andamento para o endereço informado.', 2)
   == 'pedido_endereco', 'Pedido no endereço → pedido_endereco')
ok(bool(cr.RE_PEDIDO_END.search('Indisponível Pedido encontrado Não é possível abrir um pedido para o endereço consultado pois identificamos que já existe um pedido (Nova Fibra) em andamento para o endereço informado.')),
   'Etapa 2: o modal "Indisponível" do pedido no endereço é reconhecido')
ok(not cr.RE_PEDIDO_END.search('Pedido encontrado Não é possível abrir um novo pedido, pois já existe outro pedido (Nova Fibra) em andamento para este cliente.'),
   'o popup do CPF não é lido como endereço')
ok(not cr.RE_PEDIDO_END.search('Indisponível Endereço sem viabilidade técnica no momento'), 'sem viabilidade de verdade continua sem viabilidade')
ok('pedido_endereco' in cr.RESULTADOS, 'pedido_endereco é resultado conhecido')
ok(cr.classificar_popup('OPS, OCORREU UM ERRO!', '', 3) == 'receita_retry', 'erro da Receita na Etapa 3 → nova tentativa')
# 11/12 (L-1320): na Etapa 2 o "não" é positivo — só o popup que DIZ sem viabilidade vira sem_viabilidade. Textos reais do banco.
P2 = lambda titulo, texto: cr.popup_etapa2({'titulo': titulo, 'texto': texto})   # noqa: E731
ok(P2('OPS, OCORREU UM ERRO!', 'OPS, OCORREU UM ERRO!\n\nTivemos um problema na sua solicitação, clique no botão abaixo para tentarmos novamente.\n\nTentar novamente')
   == 'erro_portal', 'Etapa 2: "OPS, ocorreu um erro" é erro do portal, não sem viabilidade (L-1320)')
ok(P2('Não Autorizado', 'Não Autorizado Sessão expirada. Por gentileza, logar novamente no Portal. OK') == 'sessao',
   'Etapa 2: "Sessão expirada" é sessão caída, não sem viabilidade')
ok(P2('Indisponível', 'Indisponível Sem viabilidade técnica O endereço consultado não tem viabilidade. Voltar Salvar interesse')
   == 'sem_viabilidade', 'Etapa 2: "Sem viabilidade técnica" continua sem viabilidade')
ok(P2('CEP/Endereço não localizado', 'CEP/Endereço não localizado O CEP/Endereço informado não foi localizado na base. Verifique se ele está correto')
   == 'sem_viabilidade', 'Etapa 2: "CEP/Endereço não localizado" continua como era')
ok(P2('Viabilidade parcial', 'Viabilidade parcial Endereço com tratamento especial Será necessário efetuar o cadastro do endereço. Continuar')
   == 'sem_viabilidade', 'Etapa 2: "Viabilidade parcial" continua sem_viabilidade (com cadastro_endereco)')
ok(P2('Indisponível', 'Pedido encontrado Não é possível abrir um pedido para o endereço consultado pois identificamos que já existe um pedido (Nova Fibra) em andamento para o endereço informado.')
   == 'pedido_endereco', 'Etapa 2: pedido no endereço continua pedido_endereco')
ok(P2('Atenção', 'Serviço indisponível no momento') == 'nao_classificado', 'Etapa 2: aviso desconhecido → nao_classificado (o time confere)')
ok(P2(None, None) == 'nao_classificado', 'Etapa 2: popup vazio → nao_classificado')


def _fim_etapa2(titulo, texto):
    """Roda o fim da Etapa 2 com um popup, sem navegador: devolve (resultado ou exceção, out)."""
    c = cr.Consulta.__new__(cr.Consulta)
    c.out, c.etapa, c.page = {}, 2, None
    try:
        c.parar_popup_etapa2({'titulo': titulo, 'texto': texto, 'botoes': []}, 'na busca do endereço')
    except cr.Parar as p:
        return p.resultado, c.out, p.extra
    except cr.SessaoCaida:
        return 'SessaoCaida', c.out, {}
    return None, c.out, {}


r, o, x = _fim_etapa2('OPS, OCORREU UM ERRO!', 'Tivemos um problema na sua solicitação')
ok(r == 'erro' and o.get('erro_portal') is True and 'sem viabilidade' in (x.get('motivo') or ''),
   'Etapa 2: erro do portal sai como "erro", marcado para a nova tentativa')
r, o, x = _fim_etapa2('Não Autorizado', 'Sessão expirada. Por gentileza, logar novamente no Portal.')
ok(r == 'SessaoCaida', 'Etapa 2: sessão expirada levanta SessaoCaida (login e recomeço)')
r, o, x = _fim_etapa2('Indisponível', 'Sem viabilidade técnica O endereço consultado não tem viabilidade.')
ok(r == 'sem_viabilidade' and 'erro_portal' not in o and 'cadastro_endereco' not in o, 'Etapa 2: sem viabilidade de verdade segue igual')
r, o, x = _fim_etapa2('Viabilidade parcial', 'Endereço com tratamento especial Será necessário efetuar o cadastro do endereço.')
ok(r == 'sem_viabilidade' and o.get('cadastro_endereco') is True, 'Etapa 2: viabilidade parcial marca cadastro_endereco')
r, o, x = _fim_etapa2('Atenção', 'Algo que o portal nunca disse antes')
ok(r == 'nao_classificado' and 'não reconhecido' in (x.get('motivo') or ''), 'Etapa 2: aviso desconhecido sai como nao_classificado')
ok(cr.classificar_popup('Crédito', 'Cliente não aprovado na análise', 5) == 'negado', 'não aprovado → negado')
ok(cr.classificar_popup('Análise', 'Aguarde 24 h', 5) == 'pendente', 'aguarde 24 h → pendente')
ok(cr.classificar_popup('Atenção!', 'Não é possível utilizar o telefone de contato informado pois excede a quantidade de repetições de mesmo número permitidas. Informe outro número para prosseguir.', 4)
   == 'contato_repetido', 'celular repetido na Etapa 4 → contato_repetido')
ok(cr.classificar_popup('Atenção!', 'E-mail inválido. Por favor preencha um e-mail válido para prosseguir.', 4)
   == 'email_invalido', 'e-mail recusado na Etapa 4 → email_invalido')
ok(cr.classificar_popup('Resultado da análise de crédito', 'Resultado da análise de crédito Crédito aprovado Elegível para todas as formas de pagamento Clique em Continuar para enviar ao cliente o link para Biometria, ou em Consultar outro CPF/CNPJ. Continuar Consultar outro CPF/CNPJ', 4)
   == 'aprovado_todas', 'popup "Crédito aprovado · todas as formas" → aprovado_todas')
ok(cr.classificar_popup('Resultado da análise de crédito', 'Crédito aprovado Elegível somente para cartão de crédito', 4) == 'aprovado_cartao', 'aprovado só cartão → aprovado_cartao')
# 19/11 (L-203): texto novo do portal — "Elegível apenas para a forma de pagamento: Cartão de Crédito" caía em aprovado_parcial sem formas
ok(cr.classificar_popup('Resultado da análise de crédito', 'Resultado da análise de crédito\nCrédito aprovado\n\nElegível apenas para a forma de pagamento: Cartão de Crédito\nClique em Continuar para enviar ao cliente o link para Biometria, ou em Consultar outro CPF/CNPJ.\n\nContinuar\nConsultar outro CPF/CNPJ', 4) == 'aprovado_cartao', 'aprovado "apenas para a forma de pagamento: Cartão de Crédito" → aprovado_cartao')
ok(cr.classificar_popup('Resultado da análise de crédito', 'Crédito não aprovado', 4) == 'negado', '"Crédito não aprovado" continua negado')
ok(cr.classificar_popup('Resultado da análise de crédito', 'Crédito negado Negado - Critérios Antifraude Consultar outro CPF/CNPJ Salvar interesse', 4)
   == 'negado_antifraude', 'popup "Negado - Critérios Antifraude" → negado_antifraude (não é o negado comum)')
ok(cr.classificar_popup('Resultado da análise de crédito', 'Crédito negado Negado - Criterios Anti-fraude', 5) == 'negado_antifraude', 'antifraude sem acento/hífen → negado_antifraude')
ok('negado_antifraude' in cr.RESULTADOS, 'negado_antifraude é resultado conhecido')
# 24/11 (L-70, print do Ricardo): "Crédito negado · CPF/CNPJ com débito na Nio." → negado_debito (0380)
ok(cr.classificar_popup('Resultado da análise de crédito', 'Crédito negado\nCPF/CNPJ com débito na Nio.\nConsultar outro CPF/CNPJ\nSalvar interesse', 4)
   == 'negado_debito', 'popup "CPF/CNPJ com débito na Nio" → negado_debito (não é o negado comum)')
ok(cr.classificar_popup('Resultado da análise de crédito', 'Credito negado CPF com debito na Nio', 5) == 'negado_debito', 'débito sem acento → negado_debito')
ok(cr.classificar_popup('Resultado da análise de crédito', 'Crédito negado Negado - Critérios Antifraude', 4) == 'negado_antifraude', 'antifraude continua antifraude')
ok('negado_debito' in cr.RESULTADOS, 'negado_debito é resultado conhecido')
ok(cr.classificar_popup('Aviso', 'Algo novo', 5) == 'nao_classificado', 'outro → nao_classificado')
ok(cr.tem_numero('Rua Elder Gonçalves De Souza, 52 - Conjunto', '52'), 'endereço: escolhe a opção com o número 52')
ok(not cr.tem_numero('Rua Elder Gonçalves De Souza, 520 - Conjunto', '52'), 'endereço: não confunde 520 com 52')
ok(not cr.tem_numero('Rua 52, 10 - Centro', '5'), 'endereço: não pega dígito de outro número')
ok(cr.escolher_opcao(['CASA A', 'CASA B', 'APTO 101'], 'casa b') == 'CASA B', 'complemento: "casa b" escolhe CASA B')
ok(cr.escolher_opcao(['CASA A', 'CASA B'], 'Casa  A') == 'CASA A', 'complemento: ignora caixa e espaços')
ok(cr.escolher_opcao(['APTO 101 BL 1', 'APTO 102 BL 1'], '101') == 'APTO 101 BL 1', 'complemento: "101" escolhe a única que contém')
ok(cr.escolher_opcao(['CASA A', 'CASA B'], 'CASA') is None, 'complemento: ambíguo não escolhe')
ok(cr.escolher_opcao(['CASA A'], 'FUNDOS') is None, 'complemento: fora da lista não escolhe')
APTOS = ['Apartamento 101', 'Apartamento 102', 'Apartamento 103', 'Apartamento 301', 'Apartamento 302', 'Apartamento 1403']
ok(cr.escolher_opcao(APTOS, '403') is None, 'complemento: 403 fora da lista não vira 1403 (unidade nunca é trocada)')
ok(cr.escolher_opcao(APTOS, '03') is None, 'complemento: "03" não vira 103')
ok(cr.escolher_opcao(APTOS, '302') == 'Apartamento 302', 'complemento: "302" escolhe Apartamento 302')
ok(cr.escolher_opcao(APTOS, 'apto 302') is None, 'complemento: "apto 302" (escrita diferente) não escolhe sozinho → botões')
ok(cr.classificar_formas(['BOLETO', 'CREDITO', 'DACC']) == 'aprovado_todas', '3 formas → aprovado_todas')
ok(cr.classificar_formas(['CREDITO']) == 'aprovado_cartao', 'só cartão → aprovado_cartao')
ok(cr.classificar_formas(['BOLETO', 'CREDITO']) == 'aprovado_parcial', 'subconjunto → aprovado_parcial')
o = cr.ler_oferta('Nio Essencial\n800 Mega\nR$ 140,00/mês\nCom fidelidade')
ok(o == {'nome': 'Nio Essencial', 'velocidade': '800 Mega', 'preco': 'R$ 140,00', 'fidelidade': True}, 'lê cartão de oferta')

print('4b. Modo duplicidade (12/11, Mari): para na Etapa 3, nunca chega ao contato nem ao crédito')
for modo in ('duplicidade', 'viabilidade'):
    c = cr.Consulta(None, {'modo': modo, 'origem_endereco': 'padrao', 'cpf': None}, {})
    try:
        c.etapa4()
        ok(False, f'modo {modo}: etapa4() recusa')
    except cr.Parar as p:
        ok(p.resultado == 'erro' and 'bloqueado' in str(p.extra.get('motivo', '')), f'modo {modo}: etapa4() recusa (Parar erro)')
    except Exception as e:  # noqa: BLE001
        ok(False, f'modo {modo}: etapa4() recusa — levantou {type(e).__name__}')
ok('sem_pedido_em_andamento' in cr.RESULTADOS, 'sem_pedido_em_andamento é resultado conhecido')
ok(cr.Consulta(None, {'origem_endereco': 'padrao', 'cpf': None}, {}).modo == 'credito', 'sem modo = crédito (consulta da tela)')

print('5. JS injetado na página (sintaxe, se houver node)')
import shutil, subprocess, tempfile
if shutil.which('node'):
    for nome in ('POPUP_JS', 'RADIOS_JS', 'OFERTAS_JS', 'ENDERECO_JS', 'NOME_JS', 'ETAPA_JS', 'ENDERECO_OPCOES_JS'):
        with tempfile.NamedTemporaryFile('w', suffix='.js', delete=False, encoding='utf-8') as f:
            f.write('const f = ' + getattr(cr, nome) + ';')
        r = subprocess.run(['node', '--check', f.name], capture_output=True)
        os.unlink(f.name)
        ok(r.returncode == 0, f'{nome} compila')
else:
    print('  (sem node: pulado)')

print('6. Operador de OS — Consulta OS (13/11): lista BRANCA de clique e de rede, e nenhum dado pessoal na leitura')
import consulta_os as co  # noqa: E402
for t_ in ('Filtros', 'Filtrar', '  FILTRAR ', 'filtros'):
    a = Alvo(t_)
    co.clicar(a)
    ok(a.clicado, f'"{t_.strip()}" permitido')
for t_ in ('Detalhar', 'Atualizar o status da OS', 'Enviar link de pagamento', 'Reenviar link de pagamento', 'Agendar instalação',
           'Reagendar', 'Cancelar OS', 'Salvar', 'Atualizar Pedido', 'Carregar pedido', 'Novo Pedido', 'Sair', 'Filtrar e salvar', ''):
    a = Alvo(t_)
    levanta(lambda a=a: co.clicar(a), f'recusa "{t_}"')
    ok(not a.clicado, f'"{t_}" não foi clicado')
API = 'https://pap-api.niointernet.com.br/'
ok(co.rede_bloqueada(API + 'api/portal/novafibra/consultastatusos?startDate=1&cpf=2&orderId=3', 'GET', 'xhr') is None, 'GET consultastatusos passa')
ok(bool(co.rede_bloqueada(API + 'api/portal/novafibra/consultastatusos', 'POST', 'xhr')), 'POST consultastatusos é barrado')
ok(bool(co.rede_bloqueada(API + 'api/portal/novafibra/consultastatusos/atualizar', 'GET', 'xhr')), 'rota mais funda de consultastatusos é barrada')
for c in ('manutencao?x=1', 'auth/user/info', 'api/portal/permissoes', 'api/portal/permissoes/skills'):
    ok(co.rede_bloqueada(API + c, 'GET', 'xhr') is None, f'sessão: GET {c.split("?")[0]} passa')
ok(co.rede_bloqueada(API + 'api/portal/loginbo', 'POST', 'xhr') is None, 'sessão: loginbo passa (a página confere o login ao abrir)')
for c in ('api/portal/pagamento/reenviolink', 'api/portal/novafibra/reenviolinkpagamento', 'api/portal/novafibra/agendamento',
          'api/portal/novafibra/reagendamento', 'api/portal/novafibra/cancelamentoos', 'api/portal/novafibra/atualizastatusos',
          'api/portal/aberturaos/checkout/enviar', 'api/portal/historico', 'api/portal/novafibra/analiseCredito',
          'api/portal/gestao/usuario', 'api/portal/powerbi/embed-info'):
    ok(bool(co.rede_bloqueada(API + c, 'GET', 'xhr')), f'barra GET {c}')
    ok(bool(co.rede_bloqueada(API + c, 'POST', 'fetch')), f'barra POST {c}')
ok(bool(co.rede_bloqueada(API + 'api/portal/permissoes', 'POST', 'xhr')), 'POST em rota de sessão é barrado')
ok(bool(co.rede_bloqueada(API + 'auth/logout', 'POST', 'xhr')), 'logout disparado pela página continua BARRADO (o robô não desloga ninguém)')
ok(co.e_saida_de_sessao(co.rede_bloqueada(API + 'auth/logout', 'POST', 'xhr')), 'logout barrado é lido como sessão caída (entra de novo), não como trava')
ok(not co.e_saida_de_sessao(co.rede_bloqueada(API + 'api/portal/pagamento/reenviolink', 'POST', 'xhr')), 'qualquer outra chamada barrada continua sendo trava')
ok(not co.e_saida_de_sessao(co.rede_bloqueada(API + 'auth/logout/tudo', 'POST', 'xhr')), 'rota parecida com logout não é confundida')
ok(co.rede_bloqueada('https://pap.niointernet.com.br/administrativo/consulta-os', 'GET', 'document') is None, 'abrir a tela (GET no front) passa')
ok(co.rede_bloqueada('https://pap.niointernet.com.br/static/js/bundle.js', 'GET', 'script') is None, 'script do front passa')
ok(bool(co.rede_bloqueada('https://pap.niointernet.com.br/qualquer', 'POST', 'fetch')), 'POST no front é barrado')
ok(co.rede_bloqueada('https://browser-intake-datadoghq.com/api/v2/rum?x=1', 'POST', 'fetch') is None, 'telemetria de outro host não é pedido ao portal (passa)')
ok(bool(co.rede_bloqueada('https://outro.exemplo.com/api/pagamento/reenviolink', 'POST', 'fetch')), 'pagamento em qualquer host é barrado')
RESP = {'codigo': 2000, 'mensagem': 'Sucesso', 'data': [{
    'idVenda': 'abc', 'addressId': '1', 'statusOS': 'Em Aprovisionamento', 'numeroOS': '90000001', 'plano': 'Nio Fibra',
    'statusAgendamento': 'Concluído com sucesso', 'agendamento': '13/11/2026 - 08:00 às 12:00', 'pendencia': '', 'caseNumber': '',
    'motivoCancelamento': '-', 'subMotivoCancelamento': '-', 'numeroBA': 'SA-1', 'idSalesforce': 'x',
    'clientEmail': 'pessoa@exemplo.com.br', 'clientPhoneWhatsapp': '32999990000', 'attendancePdv': 'PDV X',
    'reenvioLinkPagamentoHabilitado': False}]}
r = co.ler_resposta(RESP, '90000001')
ok(r['resultado'] == 'lida' and r['leitura'] == {'status_ordem': 'Em Aprovisionamento', 'status_agendamento': 'Concluído com sucesso',
   'agendamento': '13/11/2026 - 08:00 às 12:00', 'numero_ba': 'SA-1'}, 'lê status, agendamento e BA; vazio e "-" não entram')
ok('exemplo.com' not in str(r) and '32999990000' not in str(r) and 'PDV X' not in str(r) and 'abc' not in str(r),
   'e-mail, telefone, PDV e ids internos do cliente não saem da leitura')
RESP['data'][0].update(statusOS='Cancelado', motivoCancelamento='Inviabilidade Total', subMotivoCancelamento='Sem rede', pendencia='LOCAL FECHADO')
r = co.ler_resposta(RESP, '90000001')
ok(r['leitura']['motivo_cancelamento'] == 'Inviabilidade Total · Sem rede' and r['leitura']['pendencia'] == 'LOCAL FECHADO', 'lê motivo de cancelamento e pendência')
ok(co.ler_resposta(RESP, '90000002')['resultado'] == 'nao_encontrada', 'OS que não veio na resposta → nao_encontrada (não lê a OS de outro)')
ok(co.ler_resposta({'codigo': 2000, 'data': []}, '90000001')['resultado'] == 'nao_encontrada', 'lista vazia → nao_encontrada')
ok(co.ler_resposta({'erro': 'x'}, '90000001')['resultado'] == 'erro', 'resposta fora do formato → erro')
ok(co.ler_resposta({'data': [{'numeroOS': '90000001', 'statusOS': '-'}]}, '90000001')['resultado'] == 'erro', 'sem status → erro (não grava leitura vazia)')

print('\n7. Rua conferida antes de aceitar o endereço (14/11, Helton — CEP 36087-460 com duas ruas)')
HELTON_PORTAL = 'Rua Alvaro Coelho De Andrade Lemos, 99 - Santa Cruz, Juiz De Fora - MG'
ok(cr.mesma_rua(HELTON_PORTAL, 'Rua Álvaro Cruz') is False, 'Helton: "Alvaro Coelho De Andrade Lemos" × "Álvaro Cruz" → outra rua')
ok(cr.mesma_rua('Rua Alvaro Cruz, 99 - Santa Cruz, Juiz De Fora - MG', 'Rua Álvaro Cruz') is True, 'Helton: "Alvaro Cruz, 99 - …" × "Rua Álvaro Cruz" → mesma rua')
ok(cr.mesma_rua('R. Dr. João Pinheiro', 'Rua Doutor Joao Pinheiro') is True, 'R. Dr. João Pinheiro × Rua Doutor Joao Pinheiro → mesma')
ok(cr.mesma_rua('Travessa Grão Mogol, 49 - Nossa Senhora Das Graças, Juiz De Fora - MG', 'Rua Grão Mogol') is False,
   'Matheus (14/11): Travessa Grão Mogol × Rua Grão Mogol → outra rua (os dois dizem o tipo)')
ok(cr.mesma_rua('Beco Santo Antonio, 1009 - Vera Cruz, Belo Horizonte - MG', 'Rua Desembargador Bráulio') is False,
   'Sérggio (12/11): Beco Santo Antonio × Rua Desembargador Bráulio → outra rua')
ok(cr.mesma_rua('Av. Rio Branco', 'Avenida Rio Branco') is True, 'Av. × Avenida → mesmo tipo, mesma rua')
ok(cr.mesma_rua('Rua Corcovado, 192 - Botafogo (Justinópolis), Ribeirão Das Neves - MG', 'Avenida Corcovado') is True,
   'José Lúcio (14/11): Rua × Avenida Corcovado → mesma (ViaCEP e Nio trocam Rua/Avenida)')
ok(cr.mesma_rua('Viela Corcovado', 'Rua Corcovado') is False, 'Viela × Rua do mesmo nome → outra rua')
ok(cr.mesma_rua('Rio Branco', 'Rua Rio Branco') is True, 'sem tipo num dos lados → o tipo não decide')
ok(cr.mesma_rua('R. Quinze, 23 - Vista Do Sol', 'Rua Quinze') is True, 'Christian (12/11): R. Quinze × Rua Quinze → mesma')
ok(cr.mesma_rua('Rua São Mateus', 'Rua Santos Dumont') is False, 'São Mateus × Santos Dumont → outra')
ok(cr.mesma_rua('Rua Doutor João Pinheiro', 'Rua João Pinheiro') is True, 'título a mais (Doutor) com o mesmo nome → mesma')
ok(cr.mesma_rua('Rua Sta. Rita', 'Rua Santa Rita de Cássia') is False, 'Santa Rita × Santa Rita de Cássia → outra (último nome diferente)')
ok(cr.mesma_rua('Rua Halfeld', 'Rua Halfeld, 100 - Centro') is True, 'nome de uma palavra, igual → mesma')
ok(cr.mesma_rua('Rua Halfeld', 'Rua Marechal Deodoro') is False, 'uma palavra × outra → outra')
ok(cr.mesma_rua('', 'Rua Álvaro Cruz') is None and cr.mesma_rua(None, None) is None, 'vazio → não dá para dizer (None)')
OPS = [HELTON_PORTAL, 'Rua Alvaro Cruz, 99 - Santa Cruz, Juiz De Fora - MG', 'Rua Alvaro Cruz, 98 - Santa Cruz, Juiz De Fora - MG']
ok(cr.opcao_da_rua(OPS, 'Rua Álvaro Cruz', '99') == OPS[1], 'lista: escolhe a da MESMA rua e mesmo número (não a 1ª com o 99)')
ok(cr.opcao_da_rua(OPS[:1], 'Rua Álvaro Cruz', '99') is None, 'lista só com a outra rua → nenhuma (vira rua_divergente)')
ok(cr.opcao_da_rua(OPS, 'Rua Álvaro Cruz', '7') is None, 'rua certa sem o número → nenhuma (não chuta outro número)')
ok('rua_divergente' in cr.RESULTADOS, 'rua_divergente é resultado conhecido')

# 7. 16/11 — consulta da FACHADA (unidade fora da lista): só o operador, só consulta, só com o endereço do cliente
ok(cr.pode_fachada('viabilidade', {'origem_endereco': 'cliente'}), 'fachada: viabilidade com o endereço do cliente → pode')
ok(cr.pode_fachada('credito', {'origem_endereco': 'cliente'}), 'fachada: crédito com o endereço do cliente → pode (consulta, larga o rascunho)')
ok(not cr.pode_fachada('credito', {'origem_endereco': 'padrao'}), 'fachada: endereço padrão → não')
ok(not cr.pode_fachada('duplicidade', {'origem_endereco': 'cliente'}), 'fachada: duplicidade → não')
ok(not cr.pode_fachada('os', {'origem_endereco': 'cliente'}), 'fachada: operador de OS → não')
ok(not cr.pode_fachada('viabilidade', {'origem_endereco': 'cliente', 'fachada': False}), 'fachada: desligada por quem chamou → não')
ok(cr.unidade_fachada(['', 'Casa A', 'Casa B']) == 'Casa A', 'fachada: empresta a 1ª unidade não vazia')
ok(cr.unidade_fachada([]) is None, 'fachada: lista vazia → nenhuma (segue parando)')
ok(cr.escolher_opcao(['Casa A'], 'Casa 1') is None, 'caso 16/11: "Casa 1" nunca vira "Casa A" sozinho (só a fachada empresta)')

# 8. 20/11 (Cintia L-219) — "Viabilidade parcial · tratamento especial · cadastro do endereço": marca, nunca é "viável"
PARCIAL = {'titulo': 'Viabilidade parcial', 'texto': 'Endereço com tratamento especial. Será necessário efetuar o cadastro do endereço.', 'botoes': ['Continuar', 'Voltar']}
o = {}; cr.marca_cadastro(o, PARCIAL)
ok(o.get('cadastro_endereco') is True, 'viabilidade parcial → cadastro_endereco (vai ao formulário da Nio)')
o = {}; cr.marca_cadastro(o, {'titulo': 'Viabilidade', 'texto': 'Endereço sem viabilidade técnica', 'botoes': ['Voltar']})
ok('cadastro_endereco' not in o, 'sem viabilidade comum → não marca cadastro')
ok(bool(cr.RE_CADASTRO_END.search('Viabilidade parcial Endereço disponível com tratamento especial')), 'modal parcial com "disponível" no texto → o Continuar segue proibido')

# 9. 25/11 — operador do Dashboard (dashboard.py): lista branca de clique e de rede, leitura do xlsx do Power BI e dos cartões
import io as _io, zipfile as _zf  # noqa: E402
import dashboard as dsh  # noqa: E402
CFG = [{'aba': 'Dinâmica - OSAB', 'modo': 'importar', 'visual': 'Exportação - OSAB', 'filtros': {'tp_venda_irregular': 'todos', 'ANOMES': 'meses'}},
       {'aba': 'Geral', 'modo': 'listar'}]
for r_ in ('Dinâmica - OSAB', 'Geral', 'tp_venda_irregular', 'ANOMES', 'Selecionar tudo', '202611', 'Mais opções', 'Exportar dados', 'Exportar', 'Cancelar'):
    ok(dsh.clique_permitido(r_, CFG), f'dashboard: clique "{r_}" permitido')
for r_ in ('Cadastro Usuários', 'Pedidos', 'Gestão de Fila', 'Histórico de Atuação', 'Eficácia', 'FAIXA', 'Salvar', 'Excluir', ''):
    ok(not dsh.clique_permitido(r_, CFG), f'dashboard: clique "{r_}" recusado')
A_ = 'https://pap-api.niointernet.com.br/'
ok(dsh.rede_bloqueada(A_ + 'api/portal/powerbi/embed-info', 'GET') is None, 'dashboard: GET embed-info passa')
ok(dsh.rede_bloqueada(A_ + 'api/portal/permissoes', 'GET') is None, 'dashboard: GET permissoes passa')
ok(dsh.rede_bloqueada(A_ + 'api/app/novafibra/supervisor/permissao/matricula/XX000000', 'GET') is None, 'dashboard: GET permissão do supervisor passa (a página lê ao abrir)')
ok(bool(dsh.rede_bloqueada(A_ + 'api/app/novafibra/supervisor/permissao/matricula/XX000000', 'POST')), 'dashboard: POST na permissão do supervisor barrado')
ok(dsh.rede_bloqueada(A_ + 'auth/saml/login', 'GET') is None and dsh.rede_bloqueada(A_ + 'auth/saml/callback', 'POST') is None, 'dashboard: SSO (renovar o token) passa')
ok(bool(dsh.rede_bloqueada(A_ + 'api/app/novafibra/pedido', 'POST')), 'dashboard: outra rota do app barrada')
for c_ in ('api/portal/gestao/usuario', 'api/portal/novafibra/analiseCredito', 'api/portal/aberturaos/checkout/enviar',
           'api/portal/pagamento/reenviolink', 'api/portal/cadastro/usuario'):
    ok(bool(dsh.rede_bloqueada(A_ + c_, 'GET')), f'dashboard: barra GET {c_}')
    ok(bool(dsh.rede_bloqueada(A_ + c_, 'POST')), f'dashboard: barra POST {c_}')
ok(bool(dsh.rede_bloqueada(A_ + 'auth/logout', 'POST')), 'dashboard: logout barrado')
ok(bool(dsh.rede_bloqueada('https://pap.niointernet.com.br/x', 'POST')), 'dashboard: POST no front barrado')
ok(dsh.rede_bloqueada('https://wabi-brazil-south-b-primary-api.analysis.windows.net/public/reports/querydata', 'POST') is None,
   'dashboard: consulta do Power BI passa')


def _xlsx(linhas):
    def cel(v, ref):
        if isinstance(v, (int, float)):
            return f'<x:c r="{ref}"><x:v>{v}</x:v></x:c>'
        return f'<x:c r="{ref}" t="inlineStr"><x:is><x:t>{v}</x:t></x:is></x:c>'
    rows = ''.join('<x:row>' + ''.join(cel(v, chr(65 + i) + str(n + 1)) for i, v in enumerate(r) if v is not None) + '</x:row>'
                   for n, r in enumerate(linhas))
    b = _io.BytesIO()
    with _zf.ZipFile(b, 'w') as z:
        z.writestr('xl/worksheets/sheet1.xml', '<?xml version="1.0"?><x:worksheet xmlns:x="http://schemas.openxmlformats.org/'
                   'spreadsheetml/2006/main"><x:sheetData>' + rows + '</x:sheetData></x:worksheet>')
    return b.getvalue()


CAB = ['REDE', 'DATA HORA - Atualização', 'DATA VENDA', 'NR ORDEM', 'STATUS', 'DATA ATIVACAO', 'FIM EXECUÇÃO REAL']
X_ = _xlsx([CAB, ['DHARMA', 46351.600844907, 46348, 12261610, 'Concluído', 46349.788576389, None],
            ['DHARMA', 46351.600844907, 46348, 12261611, 'Em Aprovisionamento', None, None], [], ['Filtros aplicados:\ncheck é ok']])
o_ = dsh.osab_painel(dsh.ler_xlsx(X_))
ok(len(o_['linhas']) == 2 and o_['filtros'].startswith('Filtros aplicados'), 'dashboard: OSAB lê 2 linhas e o rodapé não vira linha')
l_ = {x['pedido']: x for x in o_['linhas']}
ok(l_['12261610']['situacao'] == 'Concluído' and l_['12261610']['data_fechamento'] == '2026-11-23T18:55:33-03:00',
   'dashboard: OSAB — pedido sem ".0", data real da instalação em hora de Brasília (igual ao osab.js)')
ok(l_['12261610']['dt_ref'] == '2026-11-25' and l_['12261610']['fonte'] == 'painel', 'dashboard: OSAB — dt_ref e fonte painel')
F_ = _xlsx([['REDE', 'NR ORDEM', 'DT VENCIMENTO', 'STATUS PGTO', 'DIAS EM ATRASO', 'INDICADOR', 'NR FATURA', 'DIAS ATÉ BLOQUEIO'],
            ['DHARMA', 12261610, 46336, 'Em aberto', 12, 'FPD', 'F1', 3]])
f_ = dsh.faturas_painel(dsh.ler_xlsx(F_))['linhas']
ok(len(f_) == 1 and f_[0]['nr_ordem'] == '12261610' and f_[0]['dias_atraso'] == 12 and f_[0]['dt_vencimento'] == '2026-11-10'
   and f_[0]['dias_ate_bloqueio'] == 3, 'dashboard: faturas — OS, atraso, vencimento e dias até o bloqueio')
ok(dsh.faturas_painel(dsh.ler_xlsx(_xlsx([['REDE', 'NR ORDEM', 'DT VENCIMENTO', 'STATUS PGTO']])))['linhas'] == [], 'dashboard: faturas vazia = lista vazia')
ok(dsh.ler_cartao('FPD (Data Vencimento)\n1\nSTATUS\nQTD.\n% QTD.\nPagas\n1\n100,0%\nA vencer\n0\n0,0%\nVencidas\n0\n0,0%\n0 a 15 Dias')
   == {'pagas': 1, 'a_vencer': 0, 'vencidas': 0}, 'dashboard: cartão FPD lido (pagas 1, a vencer 0, vencidas 0)')
ok(dsh.ler_cartao('SPD (Data Vencimento)\nSTATUS\nQTD.\nPagas\nA vencer\nVencidas') == {'pagas': 0, 'a_vencer': 0, 'vencidas': 0},
   'dashboard: cartão vazio = zeros')
# 26/11 — Radar Nio: 'Dados resumidos' entra na lista branca; 'Dados subjacentes' e o título de um gráfico não
ok(dsh.clique_permitido('Dados resumidos', CFG), 'radar: clique "Dados resumidos" permitido')
for r_ in ('Dados subjacentes', 'Dados com layout atual', 'FPD VENCIMENTO', 'Mostrar como tabela'):
    ok(not dsh.clique_permitido(r_, CFG), f'radar: clique "{r_}" recusado')
R_ = dsh.resumo_tabela(dsh.ler_xlsx(_xlsx([[], ['ANOMES', '% FPD'], ['202611', 0.0], ['202612', 0.125], [], ['Filtros aplicados:\nx']])))
ok(R_ == {'colunas': ['ANOMES', '% FPD'], 'linhas': [['202611', 0.0], ['202612', 0.125]]}, 'radar: resumo do gráfico — cabeçalho, 2 meses, sem rodapé')
ok(dsh.resumo_tabela(dsh.ler_xlsx(_xlsx([[], ['ANOMES', '% SPD']]))) == {'colunas': ['ANOMES', '% SPD'], 'linhas': []}, 'radar: gráfico vazio = só cabeçalho')
ok(bool(dsh.RADAR_PULAR.match('Segmentação de Dados')) and not dsh.RADAR_PULAR.match('Gráfico de colunas empilhadas'), 'radar: pula filtro, lê gráfico')

# 26/11 — "dados fictícios" da tela Consulta (regra 5, autorizado pelo Rogério via Ricardo): rodízio de endereço, celular e e-mail
os.environ.setdefault('NIO_PORTAL_SERVICO_SECRET', 'teste')
import servico as sv  # noqa: E402
os.environ.update(CREDITO_FIC_ENDERECOS='36013-260,420,Centro; 30130-000,10,,Loja 1 ;lixo', CREDITO_FIC_CELULARES='(32) 99999-0001;32999990002;12',
                  CREDITO_FIC_EMAILS='a@x.com;b@x.com;sem-arroba;c@x.com')
cf_ = sv.cfg_credito()
ok([e['cep'] for e in cf_['fic_enderecos']] == ['36013260', '30130000'] and cf_['fic_enderecos'][1]['referencia'] == 'Centro'
   and cf_['fic_enderecos'][1]['complemento'] == 'Loja 1' and cf_['fic_enderecos'][0]['complemento'] == '',
   'fictícios: endereços lidos do .env (CEP inválido fora, referência padrão)')
ok(cf_['fic_celulares'] == ['32999990001', '32999990002'] and cf_['fic_emails'] == ['a@x.com', 'b@x.com', 'c@x.com'],
   'fictícios: celular e e-mail inválidos ficam fora da lista')
sv.FIC_N[0] = 0
t_ = [sv.proximo_ficticio(cf_) for _ in range(12)]
ok(len({(e['cep'], c['celular'], c['email']) for e, c in t_}) == 12, 'fictícios: 12 consultas seguidas, 12 trios diferentes (2×2×3)')
ok(t_[0][0]['cep'] != t_[1][0]['cep'], 'fictícios: o endereço alterna a cada consulta')
for k_ in ('CREDITO_FIC_ENDERECOS', 'CREDITO_FIC_CELULARES', 'CREDITO_FIC_EMAILS'):
    os.environ.pop(k_)
try:
    sv.novo_job_credito({'cpf': '529.982.247-25', 'ficticio': True})
    ok(False, 'fictícios: sem lista no .env → 503')
except sv.pl.Falha as f_:
    ok('CREDITO_FIC' in str(f_), 'fictícios: sem lista no .env → recusa (não cai no contato de ninguém)')

print()
if FALHAS:
    print(f'VERMELHO — {len(FALHAS)} falha(s)')
    sys.exit(1)
print('VERDE — todas as travas conferidas')
