// NIOGEN | tests/colar/testar_colar.js | 09/12/2026 — Claude Code
// Teste do leitor do "Colar do WhatsApp" (docs/assets/colar.js) com os dois formatos que os vendedores PAP mandam.
// Dados INVENTADOS (o repositório é público): CPF/CNPJ de exemplo com dígito válido, nomes e telefones fictícios.
// Rodar: node tests/colar/testar_colar.js  (sai com erro se algum caso falhar)
'use strict';
const C = require('../../docs/assets/colar.js');

const TEXTO = `*Dados necessários para solicitação

vendedor (a): Fulano

Cliente: Maria Teste da Silva

CPF: 52998224725
Cnpj :11.222.333/0001-81

Data de nascimento: 1/2/1990
Nome da mãe,:
Joana Teste da Silva
*Telefone WhatsApp:32900000001
*Telefone Contato:*32900000002

*Endereço: Rua Inventada

*Número* : 610

*CEP*:36000000

*Ponto de Referência:*Perto da padaria

*Forma de Pagamento:*

(  X) Boleto   (  ) Débito Automático

*Dados Para Débito Automático:*

*Banco*
*Agência*
*Conta*

Plano :  1 gb  200

*E-mail*: maria.teste@exemplo.com

Preferência de data p/ Instalação :
Cidade :JF
Estado :MG

=====

NOME :  João Teste Souza
CPF : 111.444.777-35
CNPJ :
MÃE :
WHATSAPP : 3290000000z
CONTATO :
EMAIL : joao@exemplo.com
ENDEREÇO :  Rua Dois
NUMERO :  13
COMPLEMENTO :  casa
BAIRRO :  Centro
CEP : 36000-001
PLANO : 600 mega
VALOR : 110
FORMA DE PAGAMENTO :
DATA DE AGENDAMENTO: mais próxima
HORARIO INSTALAÇÃO ( ) 8 ao 12
(X) 13 as 18

===

NOME : SóNome
CPF : 12345678900
WHATSAPP : 32900000003
CEP : 3600
`;

let falhas = 0;
const confere = (nome, ok, extra) => { if (!ok) { falhas++; console.log(`FALHOU  ${nome}`, extra === undefined ? '' : JSON.stringify(extra)); } else console.log(`ok      ${nome}`); };

const f = C.ler(TEXTO);
confere('três fichas separadas por === / =====', f.length === 3, f.length);
const [a, b, c] = f;

confere('formato 1: vendedor, nome, CPF e CNPJ', a.vendedor === 'Fulano' && a.nome === 'Maria Teste da Silva' && a.cpf === '52998224725' && a.cnpj === '11222333000181', a);
confere('formato 1: com CNPJ o tipo fica para o backoffice', a.segmento === null);
confere('formato 1: mãe na linha de baixo, nascimento com dia e mês de 2 dígitos', a.mae === 'Joana Teste da Silva' && a.nascimento === '01/02/1990', a);
confere('formato 1: WhatsApp, contato e e-mail', a.whatsapp === '32900000001' && a.contato === '32900000002' && a.email === 'maria.teste@exemplo.com', a);
confere('formato 1: endereço, número, CEP e referência', a.logradouro === 'Rua Inventada' && a.numero === '610' && a.cep === '36000000' && a.referencia === 'Perto da padaria', a);
confere('formato 1: "( X) Boleto" = boleto; banco/agência/conta ignorados', a.forma === 'boleto' && !('banco' in a), a.forma);
confere('formato 1: "1 gb 200" = 1000 MB, R$ 200', a.plano_mb === 1000 && a.plano_preco === 200, a);
confere('formato 1: sem avisos', a.avisos.length === 0, a.avisos);

confere('formato 2: só CPF = Pessoa', b.segmento === 'PF' && b.cpf === '11144477735' && b.cnpj === null, b);
confere('formato 2: WhatsApp com letra vira aviso', b.avisos.some((x) => /letra/.test(x)), b.avisos);
confere('formato 2: sem forma de pagamento vira nota', b.forma === null && b.notas.some((x) => /Forma de pagamento/.test(x)), b.notas);
confere('formato 2: horário marcado (X) 13 as 18 = tarde', b.horario === 'tarde', b.horario);
confere('formato 2: "600 mega" + valor 110', b.plano_mb === 600 && b.plano_preco === 110, b);
confere('formato 2: CEP com traço e complemento', b.cep === '36000001' && b.complemento === 'casa' && b.bairro === 'Centro', b);

confere('ficha ruim: nome sem sobrenome, CPF inválido, CEP curto', c.avisos.some((x) => /sobrenome/.test(x)) && c.avisos.some((x) => /não confere/.test(x)) && c.avisos.some((x) => /CEP com 4/.test(x)), c.avisos);

const PLANOS = [
  { id: 6, nome: 'Fibra 600 MB', preco: 110 }, { id: 8, nome: 'Super 1 GB', preco: 170 },
  { id: 9, nome: 'Ultra 1 GB + Mesh', preco: 200 }, { id: 21, nome: 'Empresas Ultra 1 GB', preco: 180 },
];
const ac = { nome: (p) => p.nome, preco: (p) => p.preco };
confere('plano: 1 GB a R$ 200 = Ultra', (C.planoPorTexto(PLANOS, a, ac) || {}).id === 9);
confere('plano: 600 MB a R$ 110 = Fibra 600', (C.planoPorTexto(PLANOS, b, ac) || {}).id === 6);
confere('plano de empresa: 1 GB sem preço igual na lista fica com o único 1 GB', (C.planoPorTexto([PLANOS[3]], a, ac) || {}).id === 21);
confere('plano: dois candidatos e nenhum preço igual = não escolhe', C.planoPorTexto([PLANOS[1], PLANOS[3]], a, ac) === null);

const ex = C.extras(a, 'NMEI');
confere('extras de empresa levam o CPF do responsável, vendedor, mãe e nascimento', /CPF do responsável: 52998224725/.test(ex) && /Vendedor: Fulano/.test(ex) && /Mãe:/.test(ex) && /Nascimento:/.test(ex), ex);
confere('extras de Pessoa levam o CNPJ informado', /CNPJ informado: 11222333000181/.test(C.extras(a, 'PF')));

// 11/12: máscara de empresa — "CNPJ" sem dois pontos, WHATSAPP em branco e o telefone em "CONTATO" (antes "CONTATO" caía no
// "conta" do débito e sumia). WhatsApp em branco usa o contato.
const EMPRESA = `NOME : Pedro Teste Inventado
CPF :111.444.777-35
CNPJ 11.222.333/0001-81
MÃE : Ana Teste Inventada
WHATSAPP :
CONTATO : 32900000004
EMAIL : pedro@exemplo.com
ENDEREÇO :  Rua Tres
NUMERO : 195
COMPLEMENTO : casa
BAIRRO : Centro
CEP : 36000002
PLANO :  1gb
VALOR :  170
FORMA DE PAGAMENTO : pix
DATA DE AGENDAMENTO : 08/09`;
const [d] = C.ler(EMPRESA);
confere('empresa: CPF do sócio e CNPJ (sem dois pontos)', d.cpf === '11144477735' && d.cnpj === '11222333000181' && d.segmento === null, d);
confere('empresa: "CONTATO" é telefone, não conta do débito', d.contato === '32900000004', d.contato);
confere('empresa: WhatsApp em branco usa o contato, sem aviso', d.whatsapp === '32900000004' && !d.avisos.length && d.notas.some((x) => /em branco/.test(x)), d);
confere('empresa: extras não repetem o telefone', !/Outro telefone/.test(C.extras(d, 'NMEI')) && /CPF do responsável: 11144477735/.test(C.extras(d, 'NMEI')));
confere('WhatsApp com letra não é trocado pelo contato', C.ler('NOME : A Bc\nCPF : 11144477735\nWHATSAPP : 3290000000z\nCONTATO : 32900000004')[0].avisos.some((x) => /letra/.test(x)));
confere('rótulo "Conta" sozinho continua ignorado', !C.ler('NOME : A Bc\nCPF : 11144477735\nConta: 12345-6')[0].contato);

// 28/12: ficha sem rótulo — nome na 1ª linha, endereço numa frase só e CEP sozinho (antes: "Falta o nome · Falta o CEP · Falta o número")
const [e] = C.ler('PADARIA INVENTADA LTDA\nCnpj 11.222.333/0001-81 \nCpf 11144477735\nEmail padaria.@exemplo.com\nTel: 51900000001\nPlano 1giga\nEndereco:\nRua Inventada Martins num 1088 no bairro Centro, em Canoas - RS\n90000190');
confere('sem rótulo: nome, CEP e número', e.nome === 'PADARIA INVENTADA LTDA' && e.cep === '90000190' && e.numero === '1088', e);
confere('sem rótulo: endereço separado', e.logradouro === 'Rua Inventada Martins' && e.bairro === 'Centro' && e.cidade === 'Canoas' && e.uf === 'RS', e);
confere('sem rótulo: só o e-mail com ponto antes do @ é aviso; o deduzido vira nota', e.avisos.length === 1 && /ponto fora/.test(e.avisos[0]) && e.notas.some((x) => /CEP, nome, número/.test(x)), [e.avisos, e.notas]);

const [g] = C.ler('Bom dia\nSegue venda nova\nMaria Teste da Silva\n111.444.777-35\n(32) 90000-0001\nmaria@exemplo.com\nAv. Brasil, 250, apto 302, São Mateus, Juiz de Fora - MG, CEP 36000-001\n600 mega\nBoleto');
confere('nada com rótulo: pessoa inteira', g.nome === 'Maria Teste da Silva' && g.cpf === '11144477735' && g.whatsapp === '32900000001' && g.email === 'maria@exemplo.com' && g.forma === 'boleto' && g.plano_mb === 600 && !g.avisos.length, g);
confere('nada com rótulo: endereço inteiro', g.logradouro === 'Av. Brasil' && g.numero === '250' && g.complemento === 'apto 302' && g.bairro === 'São Mateus' && g.cidade === 'Juiz de Fora' && g.uf === 'MG' && g.cep === '36000001', g);

const end = (t) => { const x = C.ler('NOME: A Bc\nCPF: 11144477735\nEndereço: ' + t)[0]; return [x.logradouro, x.numero, x.complemento, x.bairro, x.cidade, x.uf].map((v) => v || '').join('|'); };
for (const [t, q] of [
  ['Rua 25 de Março, 100', 'Rua 25 de Março|100||||'],
  ['Rua 25 de Março 100 Centro', 'Rua 25 de Março|100||Centro||'],
  ['Rua 13', 'Rua 13|||||'],
  ['Rua 13, 45', 'Rua 13|45||||'],
  ['Rua das Flores nº 12A casa 2', 'Rua das Flores|12A|casa 2|||'],
  ['Rua das Flores n° 12 - Centro - Canoas/RS', 'Rua das Flores|12||Centro|Canoas|RS'],
  ['Rua das Flores, 12 - Canoas - RS', 'Rua das Flores|12|||Canoas|RS'],
  ['Rua das Flores, s/n, bairro Boa Vista', 'Rua das Flores|S/N||Boa Vista||'],
  ['Rua das Flores quadra 5 lote 10', 'Rua das Flores quadra 5 lote 10|||||'],
  ['Rodovia BR 101', 'Rodovia BR 101|||||'],
  ['Rua Nova', 'Rua Nova|||||'],
]) confere('endereço: ' + t, end(t) === q, end(t));

confere('rótulo vence a linha solta', C.ler('Loja do Fulano Teste\nNOME : Ana Bc\nCPF : 11144477735')[0].nome === 'Ana Bc');
confere('depois do endereço, linha solta não vira nome', C.ler('CPF: 11144477735\nRua Nova 10\nBoa Vista')[0].nome === null);
confere('forma ou saudação não vira nome', C.ler('Boa tarde pessoal\nCPF: 11144477735\nCartão de crédito')[0].nome === null);
confere('data de nascimento só com números não vira CEP', C.ler('NOME: A Bc\nCPF: 11144477735\n01021990')[0].cep === null);
confere('número da casa na linha de baixo do endereço', C.ler('NOME: A Bc\nCPF: 11144477735\nRua Nova\n77')[0].numero === '77');

console.log(falhas ? `\n${falhas} FALHA(S)` : '\ntudo certo');
process.exit(falhas ? 1 : 0);
