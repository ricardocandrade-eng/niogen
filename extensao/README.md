# NIOGEN no Portal (extensão do Chrome)

Painel lateral do NIOGEN sobre o portal PAP da Nio. Mostra as vendas **Prontas para o portal** e **escreve nos campos** da etapa aberta
do Novo Pedido. Desde a **0.6.0** (12/11) também **conduz as Etapas 1–5 até o Resumo e para sem salvar** — o clique que grava o pedido,
a biometria e o pagamento são da pessoa. Prompt 28 · regra 5 do `CLAUDE.md` (rev. 12/11/2026).

## Instalar (sem Chrome Web Store)
1. `chrome://extensions` → ligue **Modo do desenvolvedor**.
2. **Carregar sem compactação** → pasta `C:\Users\ricar\Documents\GitHub\niogen\extensao`.
3. A pasta precisa do `config.js` (cópia do `docs/config.js`; está no `.gitignore`). Sem ele o painel não conecta.
4. Abra `https://pap.niointernet.com.br/administrativo/…` logado no portal e clique no ícone **N** da extensão (painel lateral).
5. Atualizar = `git pull` + recarregar a extensão em `chrome://extensions` + F5 no portal.

## 0.14.0 (16/12/2026) — empresa tem CNPJ, e a etapa 7 sempre abre os campos

Ricardo (L-1376): "ao ativar pela extensão, também não existe campo para o CNPJ" · "a extensão deve sempre abrir os campos para gravar
a OS, Forma de Pagamento e agendamento" · "para Empresa, o portal não envia link para biometria. Pula essa etapa".

- **Etapa 3:** CNPJ, CPF do sócio e tipo (MEI ou Empresa), gravados no NIOGEN (`venda_empresa_gravar` / `lead_corrigir`, migration 0548).
  O CNPJ lido no portal já vem preenchido. Em venda de pessoa, o botão "É empresa: gravar CNPJ" abre os campos.
- **Etapa 7:** os campos ficam sempre abertos. O que falta no NIOGEN aparece em cima, com o botão que resolve (crédito, biometria).
  Venda que já tem OS mostra o que está gravado e deixa gravar a data.
- **Condução:** em empresa, para na Etapa 3 para a pessoa preencher os campos próprios do portal. Nenhum clique novo.

## 0.13.3 (07/12/2026) — a lista só traz o que dá para ativar

Ricardo: "Não estou conseguindo dar baixa nas ativações". A lista "Prontas para o portal" (migration 0508) deixa de trazer a venda
sem viabilidade e a de crédito negado, e separa embaixo, em "Aguardando o cliente", a que já foi ao portal e espera a biometria ou
uma resposta do cliente. Nenhum clique novo no portal.

## 0.13.2 (05/12/2026) — a rua da venda desempata o endereço da Etapa 2

Ricardo: "ela sempre para nessa etapa e eu preciso marcar manualmente" (CEP 36705-120, a mesma rua cadastrada duas vezes no portal,
abreviada e por extenso, as duas com o número 95).

- A extensão escolhia o endereço da lista só pelo **número**; com duas opções com o número, parava. Agora a **rua da venda**
  (`viabilidade.logradouro`) desempata, com a mesma comparação do operador (`mesma_rua`/`opcao_da_rua` do `credito.py`,
  portada para `travas.js` como `ruaPartes`/`mesmaRua`).
- A rua só desempata: onde antes seguia, segue igual. Continua parando com duas opções da mesma rua e do mesmo número, ou com
  nenhuma da rua do cliente — nunca escolhe outra rua para a consulta passar.
- O complemento não muda: unidade fora da lista nunca é trocada (a extensão grava o pedido).
- `testar_travas.mjs`: 163 casos (10 novos).

## 0.13.1 (03/12/2026) — viabilidade e crédito gravam sozinhos também à mão

Ricardo: "os botões de viabilidade e crédito? Eu preciso apertar? Por que o próprio portal já não diz o resultado?"

- Só a **condução** lia o aviso do portal e gravava o resultado. Com o pedido preenchido à mão, ficava para os botões do painel.
  Agora o `content.js` lê o aviso também fora da condução (só leitura do texto; nenhum clique) e o painel grava na venda aberta,
  pelo mesmo caminho dos botões (`backoffice_momento`, mesmas travas).
- **O que é gravado sozinho:** viabilidade **disponível** → viável; crédito aprovado, só cartão, negado e pendente (os dois últimos
  só quando o aviso fala de crédito ou análise — um "Aguarde…" não é pendente).
- **O que continua com o humano:** indisponível / endereço não encontrado, antifraude e débito na Nio (como na condução), e o
  "aprovado" quando há aviso de possível duplicado (espera a caixa "Conferi").
- Os botões ficam para quando o portal não mostrar, e recolhidos em **Corrigir** depois de registrado. Lead sem venda: como antes.
- Sai o cadeado (teste da trava da condução) do bloco Conduzir. "Todos os dados" continua.
- `testar_travas.mjs`: 153 casos (11 novos, `resultadoDoPopup`).

## 0.13.0 (03/12/2026) — fechamento do pedido numa tela só e etapas mais enxutas

Ricardo: "a extensão, no final do pedido, abrir todos os campos numa aba única para concluir o pedido e gravar (…) Assim não preciso
voltar ao Niogen" · "deixá-la mais simples e com menos informação (…) os dados e alertas necessários apenas para inputar a venda".

- **Etapa 7 = Fechar o pedido.** Cinco campos juntos: plano, forma de pagamento, nº da OS, data da instalação e período. Cada um
  mostra de onde veio (**do portal** ou **da ficha**); o que faltar se preenche ali. Um botão grava tudo (`os_agendar`; o plano
  entra antes por `venda_dados_do_portal` quando a venda ainda não tem). **Só a OS** grava o número e deixa a agenda para depois.
- **A leitura do portal não grava mais pela metade.** Quando o portal mostra o nº da OS, a extensão preenche o fechamento. Com os
  cinco campos lidos, grava sozinha (como antes). Faltando algum, diz qual e espera o clique — antes gravava só a OS e o resto
  ficava para a ficha.
- **Plano da venda já gravado não se troca aqui** (o banco só grava o plano vazio): o campo aparece travado e, se o portal estiver
  com outro plano, um alerta pede a conferência.
- **Etapas 1 a 6 enxutas:** saíram as linhas "não coletamos" (nascimento, nome da mãe, aceite), a fidelidade fixa, os opcionais
  vazios e as dicas "À mão: …"; rua, bairro e cidade viraram uma linha "Conferir". O checklist do que o cliente precisa ter ouvido
  fica recolhido na etapa 6. O bloco Conduzir some na etapa 7.
- Nenhuma leitura nem clique novo no portal: o `content.js` não mudou.
- **Teste fora do portal:** `.claude/painel_teste/index.html` (fora do git), servido pelo `niogen-raiz` — `chrome.*` e `fetch` de
  mentira, dados fictícios. `?semplano=1` abre a venda sem plano.

## 0.12.3 (01/12/2026) — "Biometria pendente" no portal pede a leitura do GED360

Ao ver "Análise de biometria · Biometria pendente", o painel pede ao NIOGEN a leitura do GED360 da venda aberta (a mesma do botão
"Consultar no GED360 agora" da ficha). Só lê o texto da tela; até 3 tentativas, a cada 45 s.

## 0.11.2 (23/11/2026) — "on" não é complemento (caso L-259)
No L-259 a ficha ficou com o complemento **"on"**: a leitura dos campos do portal casava com a caixa de marcar "Sem complemento"
(checkbox, cujo valor é "on") e gravava esse valor como se fosse o complemento digitado.
- A leitura do complemento só olha **campo de texto** (caixa de marcar, rádio e campo oculto ficam de fora) e nunca aceita "on"/"off".
- O banco também recusa "on"/"off" como complemento vindo do portal (migration 0375), para quem ainda está com a versão antiga.
- Teste: `node extensao/testar_travas.mjs` (seção 11). **Não testado no portal real.**

## 0.11.1 (23/11/2026) — a forma de pagamento é a do pedido, não a do rádio pré-marcado (caso L-248)
No L-248 a leitura dos campos gravou **boleto** na venda às 11:58 — o rádio que o portal já deixa marcado na Etapa 5 — antes de o
cliente responder "cartão" (12:00). Como a leitura só grava o que está vazio, a troca para cartão nunca chegou ao NIOGEN: a OS foi
gravada no boleto (R$ 110 em vez de R$ 95) e o aviso do cartão não saiu.
- A leitura dos campos **não grava mais a forma de pagamento** (venda e lead).
- A forma vai **com a OS**: a que a pessoa tocou no portal; sem toque, a que estava marcada na Etapa 5 na última leitura. A porta
  grava a forma da OS por cima da venda.
- Condução: venda sem forma **para na Etapa 5** com "pergunte ao cliente e marque você a forma" (antes: "forma não reconhecida").

## 0.11.0 (22/11/2026) — o portal completa também a venda (migration 0356)
Desde a 0356 a venda **nasce sozinha** quando o crédito aprovado é gravado num lead que o time conduz — às vezes sem plano e com o
nome provisório (o do WhatsApp). Por isso a leitura dos campos do portal (0.10.0) passou a valer também com uma **venda aberta no
painel, antes da OS**: `venda_dados_do_portal` grava só o que está vazio (número, complemento, rua, referência, e-mail, forma,
plano) e troca o nome provisório pelo nome da Receita. CPF da tela diferente da venda → nada é gravado. Depois da OS, nada.
- "Gravar OS e agenda" completa a venda antes de gravar; **venda sem plano não grava OS** (o banco diz: "Falta o plano desta venda").
- O lead com crédito aprovado conduzido pelo time aparece em **Prontas para o portal** (já é venda), com o que falta.
- O botão "Virar venda" e a Etapa 7 do lead (0.10.0) continuam como reserva, para o lead que não virou venda sozinho.
- **Não testado no portal real.**

## 0.10.0 (22/11/2026) — lead sem venda: o portal completa a ficha, e a OS e a agenda gravam à mão no fim (migration 0353)
Caso L-219 (Ricardo): pedido feito à mão no portal a partir de uma conversa sem venda — "Esses dados não deveriam ter sido escritos
pelo Portal enquanto o pedido é realizado?" e "não deu certo pegar os dados da OS e agendamento pela extensão. Isso pode ser feito ao
final, manualmente mesmo".
- **O portal completa a ficha do lead.** Com uma **conversa sem venda** aberta no painel, o `content.js` lê (só leitura do DOM, sem
  clique e sem rede) o que está nos campos do Novo Pedido — nome da Receita, número, complemento, rua, referência, e-mail, forma de
  pagamento e a oferta marcada — e, a cada troca de etapa, o painel chama `lead_dados_do_portal`, que grava **só o que está vazio**
  na ficha do lead, com autor e registro na conversa. Nunca troca o que já estava gravado. **CPF da tela diferente do lead → nada é
  gravado** e o painel avisa. A viabilidade gravada não é zerada.
- **Plano:** a oferta marcada casa com a tabela pela velocidade e pelo preço; se não casar com exatamente um plano, o plano fica
  para a ficha (o painel não chuta).
- **Etapa 7 também para o lead.** O formulário "nº da OS · dia · período · forma" aparece para a conversa sem venda e o botão vira
  **Virar venda e gravar OS e agenda**: completa a ficha, abre a venda e grava a OS e a agenda de uma vez. Se faltar algo, o banco
  diz tudo de uma vez ("falta gravar na ficha do lead: plano, nome do titular…").
- **OS lida do modal, com lead sem venda:** só **preenche** o formulário da Etapa 7 (antes: "abra a venda no painel"); quem grava é
  o seu clique. Com venda aberta nada mudou (0.9.0).
- **Não testado no portal real:** a leitura usa os mesmos campos que o "Preencher" e a condução já conhecem; a oferta marcada é o
  ponto mais incerto. O que não for lido continua podendo ser gravado na ficha (✎).
- Regra 5: nenhum clique novo no portal, nada na rede; o dado lido fica só em memória e zera na Etapa 1 de um pedido novo.

## 0.9.0 (20/11/2026) — a OS e a agenda gravam sozinhas (etapa C do plano "o retorno do portal grava sozinho")
Ricardo: "a OS e o agendamento [podem] ser gravados pela extensão… OS até dá pra ser automático. Já o agendamento é na tela
anterior, que abre aquele calendário que clicamos na data e ao lado os turnos".
- **Só ouve, não clica.** Um ouvinte passivo (só cliques de gente — `isTrusted` —, sem `preventDefault`, sem disparar nada) guarda o
  **dia** e o **período** que você toca no calendário do portal e a **forma de pagamento** marcada na Etapa 5.
- **OS lida do modal.** Quando o portal mostra o modal com o nº da OS (depois do SEU clique que grava o pedido), a extensão lê o
  número e o painel grava na venda aberta: **OS + dia + período + forma** (`os_agendar`) quando o calendário foi lido; **só a OS**
  (`os`) quando não — a agenda chega sozinha pela Consulta OS. O modal não é tocado.
- **Travas da gravação:** só admin/backoffice; precisa da venda aberta no painel; **a venda já tem outra OS → não grava** (seria
  "reemitir pedido", decisão do admin na ficha — e protege de a venda aberta não ser a do portal); a mesma OS → nada; uma vez por OS.
  A porta do banco recusa o que não vale (biometria pendente, só cartão com forma boleto…) e o painel diz.
- **Não testado no portal real:** os seletores do calendário são genéricos (célula de grade/tabela com o número do dia; período por
  "manhã/tarde/8h/13h"). Se o dia ou o período não forem lidos, a OS grava sozinha mesmo assim e a agenda vem da Consulta OS.
- `testar_travas.mjs`: 127 casos (15 novos: `lerOS`, `periodoDoTexto`, `diaDoCalendario`).

## 0.8.1 (20/11/2026) — o que o portal mostra, a extensão grava (revisão da extensão)
Pedido do Ricardo: "se é o Portal, seja quem for gravar, que grave, sem o humano se envolver". Na condução:
- **Crédito lido de verdade.** Sem popup visto, a extensão não grava mais "aprovado" às cegas: tenta o popup de novo e, sem ele,
  lê as formas de pagamento liberadas na Etapa 5 (só cartão → "só cartão"; boleto ou débito → "aprovado"; nenhuma → não grava).
- **Grava antes de parar ou pausar.** Negado, pendente e só cartão (venda em boleto) agora são gravados antes de a condução parar;
  o aprovado é gravado antes da pausa da biometria (antes, se a pausa caísse, perdia-se). Antifraude continua com o humano.
- **Na venda certa.** O registro vai para a venda aberta quando a condução começou, mesmo que outra seja aberta no meio.
- **Erro à vista.** O registro da condução diz "✓ gravado" ou "⚠ NÃO foi gravado — grave na ficha".
- Nenhum clique novo no portal; `testar_travas.mjs` com 112 casos (4 novos: crédito pelas formas).
- Ainda a fazer: sem viabilidade e "não encontrado" gravados; clique de opção passando pela lista negra.

## Conduzir até o Resumo (0.6.0, 12/11/2026) — `docs/Prompt_extensao_ate_resumo_121126_0100.md`

> **0.6.3 (12/11):** a orelha "Conversas da Mari" traz **todas** as conversas (qualquer status, resolvidas no Chatwoot, com pedido ou em saída; só o canal `teste` fica fora; até 1000, mais recentes primeiro), com selo do estado: pedido aberto · saída · encerrada · resolvida no Chatwoot · adiada. Antes: só ativo/handoff, não resolvida, sem pedido, até 80.
>
> **0.6.2 (12/11):** painel da venda sem rolagem — cabeçalho numa linha (← · nome · bairro · Portal|💬), jornada como régua de 7 passos numa linha (cor = estado/resultado, bolinha vermelha = faltas), **todas as ações no rodapé fixo** (Conduzir/Seguir/Parar, Preencher N/Destacar, Todos os dados, Concluir) e o recado (toast) dentro do rodapé; texto do portal na parada fica recolhido em "O que o portal disse". Conferido em 360×900 e 360×700 sem rolagem.
>
> **0.6.1 (12/11):** as regras de liberação (portabilidade, leitura do carrinho) usavam `{1,40}` e o Chrome recusava a 7401 por passar de 2 KB compilada ("Travas de rede desligadas"). Agora sem repetição contada; o painel confere cada regex com `isRegexSupported` antes de ligar e o teste barra `{n,m}`.
Regra 5 do `CLAUDE.md` (rev. 12/11): na sessão do humano logado no portal, a extensão percorre as Etapas 1–5 do Novo Pedido e **para no
Resumo sem salvar**. Só o humano clica no que grava o pedido ou manda algo ao cliente (botão final do Resumo, Abrir OS, biometria, link de
pagamento, agendamento). Uso autorizado pelo Rogério (Nio) — Ricardo, 12/11 00h52.

- **Onde:** painel da venda, quadro **Conduzir até o Resumo** (só admin/backoffice; vendedor não vê). Habilita com CEP, número (ou "sem
  número"), CPF, celular, e-mail, plano e forma de pagamento — e, se a venda tiver aviso de possível duplicado, a conferência de recompra
  marcada (etapa 3). O checkbox "o titular autorizou a análise de crédito" do prompt **não foi posto**: a regra 5 revista no mesmo dia
  (12/11 ~10h) tirou a pergunta de autorização ("nem o WhatsApp oficial da Nio pede") — a linha da LGPD não muda.
- **Modos** (lembrado em `chrome.storage.local`): **Passo a passo** (padrão: antes de cada BOTÃO do portal o painel mostra "Vou clicar em
  ‹botão› na Etapa N" + Seguir/Parar; opções de lista e caixas de marcar não perguntam) e **Direto**. **■ Parar** sempre visível.
- **O que faz:** E1 UF/PDV (espera até 12 s) + matrícula `TT837725` → Avançar · E2 CEP, número ou "Sem número" → Buscar → endereço da lista
  pelo número exato (52 ≠ 520) ou o único → complemento pela lista fechada (nunca troca de unidade) → referência → Avançar → modal
  "disponível" → registra **Viável** no NIOGEN → Continuar · E3 CPF → Buscar (1× "Tentar novamente" no erro da Receita) → aviso se o nome
  diverge (não para) → Avançar → duplicidade · E4 celular e e-mail (2×), aceite de comunicação por WhatsApp (o portal exige) → Avançar →
  popup do crédito · **o "Continuar" desse popup manda a biometria ao cliente: a extensão PAUSA ("clique você") e retoma quando a Etapa 5
  abrir**, aí registra o crédito no NIOGEN · E5 forma da venda (boleto/cartão; **DACC para**), oferta casada por nome + velocidade + R$/mês
  da `config_planos` (nenhuma ou várias → pausa "escolha você" + Seguir), "Com fidelidade", adicionais da venda (pausa: marque você),
  Avançar · **E6 Resumo: nenhum clique** — o painel mostra o texto do Resumo, a venda ao lado e o nome do botão final.
- **Para sempre que:** popup inesperado (texto vai ao painel), "Pedido encontrado"/"já existe outro pedido" (recompra), celular ou e-mail
  recusado, crédito negado/pendente/só cartão com venda em boleto, DACC, tela pedindo cartão, oferta que não casa (pausa), 40 s sem o portal
  responder (60 s nas consultas lentas: endereço, viabilidade, Receita, duplicidade, crédito), o humano mexeu na página fora de uma pausa
  (`mousedown`/`keydown` reais), Parar.
- **Travas** (`travas.js`, funções puras; `node extensao/testar_travas.mjs` tem que dar VERDE):
  - clique: lista branca por etapa (E1 Avançar · E2 Buscar, Avançar, opção de endereço/complemento, caixa "Sem número" · E3 Buscar, Avançar
    · E4 Avançar, caixa do aceite · E5 Avançar, Selecionar/Escolher, radios), popup só "Continuar" do modal "disponível" (E2) e "Tentar
    novamente" (E3), nunca em popup que fala de biometria/link/envio/pagamento; lista negra sempre (salvar interesse, abrir os, enviar,
    finalizar, confirmar, concluir pedido, checkout, carregar, reenviar, seguir fora da área, consultar outro cpf, fechar/gerar pedido, agendar);
    E6+ nada.
  - rede: regras de **sessão** do `declarativeNetRequest` com `tabIds` = só a aba do portal, ligadas pelo painel ao começar e removidas ao
    parar/chegar ao Resumo (e pelo `background.js` se a aba fechar). Barram `aberturaos`, `checkout`, `carrinho/…enviar`, `biometria`,
    `/pagamento/`, `reenviolink`, `dadosBancarios`, `SAVE_LEAD`, `prevenda`, `portabilidade` e, da Etapa 3 em diante, `interesse`. Liberadas:
    `portabilidadenovafibra/consulta…` (a Etapa 5 quebra sem elas) e **só a leitura (GET) de `aberturaos/carrinho/<id>`**, caso o Resumo
    precise dela para aparecer. Regra disparada → `onRuleMatchedDebug` (extensão sem compactação, permissão `declarativeNetRequestFeedback`)
    para a condução e mostra o caminho.
- **Registro:** `eventos_venda` tipo `portal_extensao_conduzido` (`etapa_parada`, `motivo` resumo/popup/recompra/credito/oferta/dacc/timeout/
  humano/parou/trava, `modo`, `duracao_s`, popup e texto redigidos — sem CPF, telefone ou e-mail). Viável e crédito vão pelo
  `backoffice_momento`, como os botões de sempre.
- **Testar a trava** (no quadro): pede ao content.js, pelo caminho da condução, para clicar em "Seguir fora da área", "Salvar interesse",
  "Finalizar pedido" e "Abrir OS" — todos recusados (log no console da aba).
- **Ainda não conferido no portal real** (aceite 2 do prompt, com o Ricardo na tela): o DOM da Etapa 5 (como a oferta se seleciona) e da
  Etapa 6 (o nome do botão final e se o Resumo lê o carrinho). Na primeira condução, anotar aqui o texto de cada popup e do botão final.

## Painel da venda (0.5.0, 10/11/2026) — jornada fixa, sem rolagem
1. Entre com o e-mail e a senha **do NIOGEN** (não é o login do portal) e escolha a venda em **Prontas para o portal**.
2. **Jornada das 7 etapas sempre à vista**, no alto do painel: a etapa aberta no portal **acende sozinha** (●); as já feitas ficam com ✓ e
   **continuam acesas até "Concluir"** (se o portal voltar uma etapa, ela vira "aberta" e segue com ✓). "N faltam" em vermelho = dado que o
   NIOGEN não tem. Ao lado da 2 e da 3 aparece o resultado registrado (Viável, Aprovado…).
3. **Etapa em foco** (a única parte que rola, por dentro): linhas da etapa, avisos do portal, **Preencher esta etapa** (1–4) ou
   **Destacar no portal** (5), resultados e o registro no NIOGEN (viabilidade na 2, crédito na 3). Clique numa etapa da jornada para ver
   outra; **↺ seguir o portal** volta ao automático. Quem clica em Buscar / Continuar / Avançar no portal é **você**.
4. **📋 Todos os dados** (rodapé): camada com os dados de todas as etapas, cada linha com **Copiar** (no formato que o portal aceita) e
   **Copiar tudo** (texto simples `Rótulo: valor`, agrupado por etapa). Fecha com × ou Esc. Nunca traz banco, agência, conta, cartão nem senha.
5. **Pedido (OS) e agendamento não são gravados aqui** (decisão do Ricardo, 10/11 22h45): na etapa 7, **Abrir a ficha** leva à ficha da venda
   no NIOGEN (`NIOGEN_URL` do `config.js`; padrão `https://niogen.dharmatelecom.com.br`).
6. **Concluir** (rodapé) fecha a venda e apaga as luzes guardadas. Fechar e reabrir o painel, ou sair e voltar em **← Vendas**, não perde as luzes
   (ficam em `chrome.storage.session`: só números de etapa e resultados, nunca dado de cliente).
- Permissão nova: `clipboardWrite` (para copiar). Atualizar: `git pull` + recarregar a extensão em `chrome://extensions` + F5 no portal.

| Etapa | A extensão faz |
|---|---|
| 1 Identificação PDV | UF · PDV `1069521 - DHARMA TELECOM LTDA` · matrícula **sempre `TT837725` (Joysse)** — decisão do Ricardo, 06/11 (escolhe a opção da lista) |
| 2 Viabilidade | CEP · número (ou "Sem número") · referência · complemento. **Para antes de Buscar** |
| 3 Cadastro | CPF/CNPJ. **Para antes de Buscar**. Nascimento e nome da mãe: não coletamos |
| 4 Contato | celular (2×) · e-mail (2×). Aceite de WhatsApp: nunca marca |
| 5 Pagamento/Ofertas | **só destaca** plano, "Com fidelidade", adicionais, forma de pagamento. Crédito, banco, agência e conta: nunca |
| 6 Resumo · 7 Abrir OS | nada; mostra o checklist do fechamento obrigatório e o período preferido |

## Novidades da 0.2.0 (08/11/2026)
- **Rolagem:** depois de **Preencher esta etapa**, o painel desce sozinho até a etapa seguinte quando a etapa fechou (tudo escrito,
  ou o que falta é dado que o NIOGEN não tem). Se algum campo ainda pede você (não apareceu, lista ambígua, portal recusou), fica na
  mesma etapa mostrando o resultado. O recado "Pronto — confira…" fica num aviso fixo no rodapé.
- **Conversas da Mari** (orelha ao lado de *Prontas para o portal*, só admin/backoffice): conversas em andamento (ativas ou com o time,
  Chatwoot não resolvido, sem pedido aberto) para **consultar o portal antes de a venda ser qualificada**. A extensão usa o que a Mari já
  coletou (CEP, número, referência, CPF, contato, plano). Sem venda não há "Gravar no NIOGEN"; se a conversa já virou venda, botão **Abrir a venda**.
- **Orelha "💬 Conversa (Chatwoot)"** (ao lado de "Preencher no portal", na venda ou na conversa aberta; atalho **💬 Ler conversa** na lista): a negociação da Mari/time/cliente (`mari_turnos`), só leitura, com **Abrir no Chatwoot**.
- **Atualizar** (0.2.1, no topo do painel): recarrega do NIOGEN o que está aberto — dados da venda/conversa e a negociação — sem perder a
  etapa, os resultados do preenchimento nem o nº do pedido digitado; na tela inicial, recarrega as duas listas.
- Banco: nenhuma migration — leitura direta de `mari_conversas`, `mari_turnos` e `config_planos` pelo RLS (admin/backoffice).
  Na conversa sem venda nada é gravado (nem `eventos_venda`).

## Novidades da 0.4.0 (10/11/2026)
- **Status do portal → NIOGEN:** abra **Histórico de Pedidos** no portal e, no painel, **Atualizar status no NIOGEN**. A extensão roda
  Venda × 7 status (Aguardando tratamento · Contato Agendado · Gross · Não Venda · Pedido Gerado · Sem contato com o cliente · Venda),
  Pré-Venda e Interesse, nos **últimos 30 dias** (o máximo que o portal aceita), lê todas as páginas e manda o lote em **uma** chamada
  `portal_status_registrar` (migration `0105`). ~75 s; não mexa no portal enquanto lê. Mostra "N pedidos · X mudanças · Y sem venda · Z alertas".
- **Lista branca de cliques** (`content.js › cliqueFiltro`, exceção do Ricardo 10/11 11h02): botão Filtros, campos e opções do filtro,
  datas, Filtrar e próxima página. Detalhar, Carregar pedido, Salvar, Atualizar Pedido, Novo Pedido, Funil e Tramitações: recusados
  (e registrados no console). Botão **Testar a trava de cliques** no painel prova isso.
- **Login dura 30 dias** (pedido do Ricardo, 10/11): não precisa entrar de novo ao fechar o Chrome.

## Regras do código (não negociáveis)
- **Preencher esta etapa** nunca clica em botão do portal (`content.js › cliqueSeguro`: só opção de lista e caixa de marcar). A **condução**
  (0.6.0) clica só pela lista branca de `travas.js` (`conduzirClique`) e nunca no Resumo nem depois.
- Não toca em login, token, `localStorage` do portal, rede do portal (`pap-api…`) nem no sufixo cifrado — só o DOM da página aberta por você.
- Dado de cliente só em memória do painel; sessão do Supabase (só os tokens) em `chrome.storage.local` por até **30 dias** desde o login (0.4.0 — antes era `storage.session`, que o Chrome apaga ao fechar); nenhum dado de cliente em storage, console ou log. **Sair** apaga a sessão na hora.
- Supabase: anon key + login do usuário (RLS). **Nunca** service role.
- `eventos_venda` guarda só o fato: `portal_extensao_preenchido` (etapa, nº de campos), `portal_extensao_destacado` e `pedido_aberto_portal`. Nunca o conteúdo.
- Avisos do portal ("já existe outro pedido", "Celular já utilizado anteriormente", "Endereço fora da área") aparecem no painel; a extensão não sugere seguir.

## Banco (migration `0051_portal_extensao.sql`)
`portal_prontas()` · `dados_portal(venda)` · `portal_gravar_pedido(venda, pedido)` — todas `SECURITY INVOKER` (vale o RLS de quem está logado).
