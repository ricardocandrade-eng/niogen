#!/usr/bin/env python3
# NIOGEN | portal/testar_sequencia.py | 17/12/2026 — Claude Code
# Testa a troca de CPF no mesmo pedido ("Consultar outro CPF/CNPJ", só dados fictícios) com navegador de verdade contra um
# portal SIMULADO neste PC. Nunca abre o portal da Nio. As telas imitam só os campos e botões que o robô usa.
# Uso: python portal/testar_sequencia.py   (Chrome ou Edge do sistema; NIO_TESTE_CANAL=msedge para o Edge)
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.stdout.reconfigure(encoding='utf-8')
os.environ.setdefault('NIO_PORTAL_SERVICO_SECRET', 'teste')
import credito as cr  # noqa: E402
import servico as sv  # noqa: E402

A, B, C = '52998224725', '11144477735', '39053344705'      # CPFs de exemplo, válidos só no dígito
HTML = r"""<!doctype html><meta charset=utf-8><style>button{width:260px;height:56px}</style><body><main id=m></main><script>
const N={'52998224725':'ANA TESTE','11144477735':'BRUNO TESTE','39053344705':'CARLA TESTE'};
const R={'52998224725':'Crédito aprovado Elegível para todas as formas de pagamento','11144477735':'Crédito negado',
 '39053344705':'Crédito aprovado Elegível apenas para a forma de pagamento: Cartão de Crédito'};
const m=document.getElementById('m'); window.cliques=[]; let doc='';
const Q=new URLSearchParams(location.search); const modo=window.name||'';
addEventListener('click',e=>{const b=e.target.closest('button'); if(b)fetch('/clique?'+encodeURIComponent(b.innerText))},true);
function pop(t,x,bs){const d=document.createElement('div');d.style='position:fixed;inset:0;z-index:999;background:#fff';
 d.innerHTML='<div><h2>'+t+'</h2><p>'+x+'</p></div>';bs.forEach(([n,f])=>{const b=document.createElement('button');b.innerText=n;b.onclick=()=>{d.remove();f()};d.firstChild.append(b)});document.body.append(d)}
function e0(){m.innerHTML='<button>Novo Pedido</button>';m.firstChild.onclick=e1}
function e1(){m.innerHTML='<input placeholder="Informe a UF" value=MG><input placeholder="Insira o código ou nome do seu PDV" value=1069521><input placeholder="Informe a matrícula do vendedor" value=TT1><button>Avançar</button>';m.querySelector('button').onclick=e2}
function e2(){m.innerHTML='<input name=cep><input name=numero><button>Buscar</button><input placeholder="Endereço de instalação" disabled><input name=referencia disabled><button>Avançar</button>';
 const b=m.querySelectorAll('button');b[0].onclick=()=>{m.querySelector('[placeholder^="Endereço de"]').value='Rua X, 1';m.querySelector('[name=referencia]').disabled=false};
 b[1].onclick=()=>pop('Viabilidade','Endereço disponível 1 Giga',[['Continuar',()=>e3('')]])}
function e3(velho){m.innerHTML='<input name=documento value="'+(velho?doc:'')+'"><input name=nome value="'+velho+'"><button>Buscar</button><button>Avançar</button>';
 const b=m.querySelectorAll('button');b[0].onclick=()=>{doc=m.querySelector('[name=documento]').value;setTimeout(()=>{m.querySelector('[name=nome]').value=N[doc]},2500)};
 b[1].onclick=()=>{e4()}}
function e4(){m.innerHTML='<input name=contato><input name=confirmacaoContato><input name=email><input name=confirma-email><input type=checkbox name=aceiteComunicacao><button>Avançar</button>';
 m.querySelector('button').onclick=()=>{fetch('/credito?'+doc);setTimeout(()=>pop('Resultado da análise de crédito',R[doc],[['Continuar',()=>{fetch('/BIOMETRIA')}],['Consultar outro CPF/CNPJ',()=>{
   fetch('/modo').then(r=>r.text()).then(x=>{ if(x==='quebrado'){m.innerHTML='outra tela'} else e3(N[doc]) })}],['Salvar interesse',()=>{}]]),600)}}
e0()</script>"""
VISTO, TUDO, MODO = [], [], ['normal']


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        VISTO.append(self.path)
        TUDO.append(self.path)
        corpo = (MODO[0] if self.path == '/modo' else HTML if self.path == '/administrativo' else '').encode()
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.end_headers()
        self.wfile.write(corpo)


FALHAS = []


def ok(c, nome):
    print(('  ok   ' if c else '  FALHOU ') + nome)
    if not c:
        FALHAS.append(nome)


def main():
    srv = HTTPServer(('127.0.0.1', 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    cr.PORTAL_HOST = f'http://127.0.0.1:{srv.server_port}'
    op = sv.Operador()
    op.nav = op.pw.chromium.launch(headless=True, channel=os.environ.get('NIO_TESTE_CANAL', 'chrome'))
    op.ctx = op.nav.new_context()
    op.estado['logado'] = True
    cfg = {'matricula': 'TT1'}

    def consulta(cpf, seq=True):
        VISTO.clear()
        t = time.time()
        out, _, _ = op.consultar_credito({'cpf': cpf, 'endereco': {'cep': '36013260', 'numero': '1', 'referencia': 'x'},
                                          'contato': {'celular': '32999990001', 'email': 'a@x.com'}, 'origem_endereco': 'padrao',
                                          'sequencia': seq}, cfg, lambda **k: None)
        print(f'  -- {out["resultado"]} · {time.time() - t:.1f} s · abas {len(op.ctx.pages)} {out.get("motivo") or ""}')
        return out, '/administrativo' in VISTO

    o, inicio = consulta(A)
    ok(o['resultado'] == 'aprovado_todas' and o['nome_receita'] == 'ANA TESTE' and inicio and op.seq, '1º CPF: caminho completo e pedido fica aberto')
    o, inicio = consulta(B)
    ok(o['resultado'] == 'negado' and o['nome_receita'] == 'BRUNO TESTE' and not inicio, '2º CPF: só troca, com nome e crédito DELE (nunca os do anterior)')
    ok(f'/credito?{B}' in VISTO and f'/credito?{A}' not in VISTO, '2º CPF: a análise foi do 2º CPF, uma vez')
    o, inicio = consulta(C)
    ok(o['resultado'] == 'aprovado_cartao' and o['nome_receita'] == 'CARLA TESTE' and not inicio, '3º CPF depois de um negado: segue no mesmo pedido')
    o, inicio = consulta(C)
    ok(o['resultado'] == 'aprovado_cartao' and inicio, 'mesmo CPF de novo: caminho completo')
    MODO[0] = 'quebrado'
    o, inicio = consulta(A)
    ok(o['resultado'] == 'aprovado_todas' and o['nome_receita'] == 'ANA TESTE' and inicio and VISTO.count(f'/credito?{A}') == 1,
       'a Etapa 3 não reabriu: volta ao caminho completo, com uma análise só')
    MODO[0] = 'normal'
    o, inicio = consulta(B, seq=False)
    ok(inicio and op.seq is None and len(op.ctx.pages) == 0, 'consulta comum (Mari, cliente): fecha o pedido em espera e não deixa nada aberto')
    consulta(A)
    op.seq = (op.seq[0], time.time() - sv.SEQ_TTL - 1)
    op.largar_seq(so_vencida=True)
    ok(op.seq is None and len(op.ctx.pages) == 0, 'ninguém pediu o próximo em 8 min: fecha sozinho')
    ok(TUDO.count('/clique?Continuar') == TUDO.count('/administrativo') and not any('BIOMETRIA' in v or 'Salvar' in v for v in TUDO),
       'Continuar só no popup da viabilidade (1 por caminho completo); nunca no do crédito, nunca Salvar interesse')
    pp = {'botoes': ['Continuar', 'Consultar outro CPF/CNPJ']}
    base = {'sequencia': True, 'origem_endereco': 'padrao'}
    ok(cr.pode_seguir(base, 'negado', pp) and not cr.pode_seguir({**base, 'sequencia': False}, 'negado', pp)
       and not cr.pode_seguir({**base, 'origem_endereco': 'cliente'}, 'negado', pp) and not cr.pode_seguir(base, 'email_invalido', pp)
       and not cr.pode_seguir(base, 'negado', {'botoes': ['Continuar']}), 'só segue com dados fictícios, veredito e o botão na tela')
    op.nav.close()
    print('\nVERMELHO' if FALHAS else '\nVERDE — troca de CPF conferida')
    sys.stdout.flush()
    os._exit(1 if FALHAS else 0)


if __name__ == '__main__':
    main()
