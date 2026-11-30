-- NIOGEN | supabase/migrations/0448_credito_cartao_sem_outro_titular.sql | 30/11/2026 — Claude Code / Fable 5.2
-- Ricardo, 30/11, sobre o aviso do crédito "só no cartão": "Essa parte do texto pode manter: 'A análise de crédito da Nio saiu:
-- o seu pedido foi aprovado para pagamento no cartão de crédito 💳'. Mas em seguida não fale sobre outro cartão até o cliente se
-- manifestar. Isso o backoffice sinaliza depois."
--  1) bo_credito_cartao fica só com a primeira frase (sai o "se não usa cartão, outra pessoa da casa pode ser a titular");
--  2) a nota "📣 O NIOGEN já avisou o cliente do crédito" deixa de dizer que o outro titular foi oferecido (função
--     _credito_avisar, remendada no texto da nota — nada mais muda nela).
-- A Mari continua sabendo responder se o cliente disser que não usa cartão (prompt: "se o cliente não tem cartão, diga que outra
-- pessoa da casa pode ser a titular") — isso já é o cliente se manifestando.
-- Regra 20: nenhuma situação, estado ou evento novo — muda só o texto de um aviso que já existe. Cenário X54 (B) ajustado.
-- Desempenho: sem impacto em tela. Medir em 7 dias: respostas dos clientes ao aviso do cartão (5 envios nos últimos 30 dias).

begin;

update public.config_mari_textos
   set texto = $t$A análise de crédito da Nio saiu: o seu pedido foi aprovado para pagamento no cartão de crédito 💳$t$
 where chave = 'bo_credito_cartao';

do $$
declare v_def text; v_novo text;
begin
  select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = '_credito_avisar';
  if v_def is null then raise exception '0448: função _credito_avisar não encontrada'; end if;
  v_novo := replace(v_def, 'só no cartão — ofereceu cartão ou outra pessoa da casa como titular',
                           'só no cartão — o aviso não fala de outro titular; se o cliente disser que não usa cartão, quem oferece é você');
  if v_novo = v_def then raise exception '0448: o trecho da nota do cartão não foi encontrado em _credito_avisar'; end if;
  execute v_novo;
end $$;

commit;
