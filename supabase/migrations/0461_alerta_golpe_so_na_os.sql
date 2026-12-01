-- NIOGEN | supabase/migrations/0461_alerta_golpe_so_na_os.sql | 01/12/2026 — Claude Code / Fable 5.2
-- Ricardo, 01/12 (L-677, L-641): "Eu estou com receio da mensagem de alerta de golpe estar esfriando nossos leads (...) o texto
-- iniciando com '🚨 Atenção, golpe!...' no momento que ele está fechando a compra pode estar inibindo eles a continuarem" →
-- proposta (alerta só depois da OS gravada, texto calmo) → "Sim, depois da OS e com esse texto. Consegue fazer isso
-- imediatamente, sem provar o portão?".
-- Medido na produção em 01/12: 10 alertas enviados desde 28/11, 8 deles no handoff (0447), antes de existir pedido — e o texto
-- dizia "Seu pedido segue normal". 4 clientes não responderam depois (L-637 teve o crédito negado 9 min depois; L-644, L-655 e
-- L-677 receberam o alerta colado no pedido do link da biometria). Amostra pequena: não prova que o alerta esfria, mas o momento
-- e o tom estavam errados.
--  1) o gatilho do handoff (0447) sai: o alerta volta a nascer quando a OS é gravada (0446), com a confirmação da instalação
--     (0366) como segunda chance — nunca repete. A função _golpe_avisar_handoff fica, sem uso (volta: recriar o gatilho da 0447).
--  2) texto novo, sem sirene e sem a palavra "golpe" na abertura; a resposta rápida do time acompanha, se ninguém a editou.
-- Regra 20: (1) nenhuma situação nova · (2) nenhum estado muda — só um aviso, mais tarde · (3) consequência segue sendo linha em
-- chatwoot_acoes · (4) fonte: a OS gravada na venda · (5) cenários X169 (reescrito), X168, X92, H5 e X176 passam a reconhecer o
-- alerta por "DDD 62". Desempenho: sem impacto em tela. Aplicada sem portão por decisão do Ricardo (pendência: rodar o portão
-- no fim do dia). Medir em 7 dias: vendas com OS × alertas enviados; respostas do cliente depois do alerta.

begin;

drop trigger if exists mari_conversas_golpe_handoff on public.mari_conversas;

update public.config_mari_textos
   set texto = $t$Um cuidado 💚 Sobre o seu pedido, quem fala com você somos nós, por este número. Se outro número (geralmente DDD 62) disser que o pedido não deu certo, que vai demorar ou oferecer outra operadora, não é a Nio: não responda e me avise aqui. Seu pedido está confirmado ✅$t$
 where chave = 'bo_alerta_golpe';

update public.config_respostas_rapidas
   set texto = $t$Um cuidado 💚 Sobre o seu pedido, quem fala com você somos nós, por este número. Se outro número (geralmente DDD 62) disser que o pedido não deu certo, que vai demorar ou oferecer outra operadora, não é a Nio: não responda e me avise aqui. Seu pedido está confirmado ✅$t$
 where rotulo ilike 'Alerta de golpe%' and texto like '🚨 *Atenção, golpe!* Mensagem de *outro número* (geralmente DDD 62)%';

commit;
