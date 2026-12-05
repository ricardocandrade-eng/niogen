-- NIOGEN | supabase/migrations/0502_template_retomar_atendimento.sql | 05/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 05/12: "Eu preciso criar um template genérico para cutucar o cliente que está com a janela da Meta fechada. Algo que sirva
-- para ele responder, independente do assunto, principalmente para quem já é cliente ou estava com negociação avançada" → texto com o
-- número de apoio ("pode incluir o número 32 92003-5815 como nosso contato … para ele saber que é da Mari tbem") → botões "Pode falar"
-- e "Me chama depois" → "Coloque os templates na lista do Niogen de respostas rápidas". E: "Esse nio_oportunidade_retomada não está
-- no niogen. Confere".
-- Conferido: o nio_oportunidade_retomada está APPROVED no banco desde 10/11, mas o menu da conversa (conversa.js) esconde template
-- com mais de uma variável e o backoffice_responder__nucleo recusa ("precisa de mais dados") — ele só preenchia o {{1}} (nome do
-- cliente). Os dois templates "Aqui é {{2}}" usam o {{2}} para o nome de quem envia, como já fazem a 0110 (oportunidade_enviar) e a
-- 0324 (venda_janela).
-- O que muda:
--  (1) config_templates_waba.var2_atendente: o {{2}} do template é o nome de quem envia. Marcado no nio_oportunidade_retomada e no novo.
--  (2) nio_retomar_atendimento (UTILITY, PENDING até a Meta aprovar): reabrir a janela de 24 h em qualquer assunto, com o WhatsApp de
--      apoio (mesmo número da 0317 e da 0426) e os botões "Pode falar" · "Me chama depois". Submissão: n8n/waba_template_retomar.py.
--  (3) backoffice_responder__nucleo: template com var2_atendente aceita 2 variáveis e manda {{2}} = 1º nome de quem envia; os demais
--      seguem iguais (só {{1}}; com 2+ variáveis, a mesma recusa). Remendo por texto a partir da versão no ar.
--  A tela (docs/assets/conversa.js) passa a listar em "Templates aprovados" também os de 2 variáveis com var2_atendente.
-- Regra 20 / regras de ouro: não cria situação, evento nem estado (1, 7); o envio continua pela mesma porta (backoffice_responder →
-- __nucleo, com a casca intacta) e pela fila do Chatwoot (2, 4); o template é texto que a PESSOA escolhe e envia, nenhuma mensagem
-- automática nasce aqui (6). Fonte única: o texto do template mora em config_templates_waba (4). Conferência (5): não ganha item —
-- é configuração, sem estado nem prazo. Cenário X223. Desempenho: a tela lê uma coluna a mais na mesma consulta; nenhuma chamada nova.
begin;

-- (1) a marcação
alter table public.config_templates_waba add column if not exists var2_atendente boolean not null default false;
comment on column public.config_templates_waba.var2_atendente is
  '0502: o {{2}} do template é o nome de quem envia (1º nome do usuário). Com ela, o menu da conversa lista e o backoffice_responder envia o template de 2 variáveis.';
update public.config_templates_waba set var2_atendente = true where nome = 'nio_oportunidade_retomada';

-- (2) o template novo
insert into public.config_templates_waba (nome, categoria, idioma, corpo, botoes, rodape, meta_id, status, uso, var2_atendente) values
  ('nio_retomar_atendimento', 'UTILITY', 'pt_BR',
   E'Oi, {{1}}! Aqui é {{2}}, da equipe da Mari, que cuida do seu atendimento Nio 😊\n\nPreciso falar com você sobre o seu atendimento. Como a nossa conversa ficou parada, o WhatsApp só me deixa continuar depois que você responder. É só tocar no botão abaixo 👇\n\nSe a gente te chamar pelo (32) 92003-5815, pode responder: também somos nós.',
   '["Pode falar", "Me chama depois"]'::jsonb, null, null, 'PENDING',
   'conversa — reabrir a janela de 24 h em qualquer assunto (0502)', true)
on conflict (nome) do nothing;

-- (3) o núcleo do envio: {{2}} = quem envia, só nos templates marcados
do $$
declare d text := pg_get_functiondef('public.backoffice_responder__nucleo'::regproc);
begin
  if position('var2_atendente' in d) > 0 then return; end if;
  if regexp_count(d, '''g''\)\) > 1 then') <> 1
     or regexp_count(d, 'jsonb_build_array\(v_nome\)\), ''content_type''') <> 1
     or regexp_count(d, '''processed_params'', jsonb_build_object\(''body'', jsonb_build_object\(''1'', v_nome\)\)\)\);') <> 1 then
    raise exception '0502: backoffice_responder__nucleo mudou — refazer o remendo a partir da versão no ar';
  end if;
  d := regexp_replace(d, '''g''\)\) > 1 then',
                      '''g'')) > 1 + v_tpl.var2_atendente::int then   -- 0502: com var2_atendente, aceita o {{2}}');
  d := regexp_replace(d, 'jsonb_build_array\(v_nome\)\), ''content_type''',
                      'case when v_tpl.var2_atendente then jsonb_build_array(v_nome, split_part(btrim(quem), '' '', 1)) else jsonb_build_array(v_nome) end), ''content_type''');
  d := regexp_replace(d, '''processed_params'', jsonb_build_object\(''body'', jsonb_build_object\(''1'', v_nome\)\)\)\);',
                      '''processed_params'', jsonb_build_object(''body'', case when v_tpl.var2_atendente   -- 0502
          then jsonb_build_object(''1'', v_nome, ''2'', split_part(btrim(quem), '' '', 1)) else jsonb_build_object(''1'', v_nome) end)));');
  execute d;
end $$;

commit;
