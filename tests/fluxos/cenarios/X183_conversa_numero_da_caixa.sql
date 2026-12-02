-- id: X183
-- titulo: Número da conversa (0467): o espelho do Chatwoot grava a caixa de cada conversa (153431 = 1265, 162399 = 0150); muda se a conversa mudar de caixa; sem caixa ou com caixa estranha não grava; o status da mensagem continua gravado; a tela só lê
-- tipo: atual
-- Ricardo, 02/12: "Eu consigo identificar com qual número o lead está falando, 1265 ou 0150?" → "Sim, coloca o número na conversa e nas listas".
select sim.como('servico');
select (public.mari_entrada('5532999830001', 'Ana X183', 'Oi', 'whatsapp', null, '980001', null) ->> 'silencio') as x183_a \gset
select (public.mari_entrada('5531999830002', 'Bia X183', 'Oi', 'whatsapp', null, '980002', null) ->> 'silencio') as x183_b \gset

-- mensagem criada na caixa do disparo (0150)
select public.mari_chatwoot_sync('980001', 'open', null, null, '{}'::text[],
  jsonb_build_object('id', 7700001, 'wamid', 'wamid.X183A', 'status', 'sent', 'dir', 'in', 'texto', 'Oi', 'caixa', '162399'));
select sim.confere('conversa da caixa 162399 fica com o número do disparo (0150)',
  (select inbox_id = '162399' from public.conversa_caixa where chatwoot_conversation_id = '980001'),
  (select coalesce(max(inbox_id), 'nada') from public.conversa_caixa where chatwoot_conversation_id = '980001'));
select sim.confere('o status da mensagem continua gravado (tiques)',
  exists (select 1 from public.mari_msg_cw where cw_msg_id = 7700001 and chatwoot_conversation_id = '980001'), 'sem mari_msg_cw');

-- mensagem criada na caixa da Mari (1265)
select public.mari_chatwoot_sync('980002', 'open', null, null, '{}'::text[],
  jsonb_build_object('id', 7700002, 'status', 'sent', 'dir', 'in', 'texto', 'Oi', 'caixa', '153431'));
select sim.confere('conversa da caixa 153431 fica com o número da Mari (1265)',
  (select inbox_id = '153431' from public.conversa_caixa where chatwoot_conversation_id = '980002'),
  (select coalesce(max(inbox_id), 'nada') from public.conversa_caixa where chatwoot_conversation_id = '980002'));

-- caixa estranha ou sem caixa (n8n antigo): não grava nem apaga
select public.mari_chatwoot_sync('980003', 'open', null, null, '{}'::text[], jsonb_build_object('id', 7700003, 'status', 'sent', 'caixa', '99999'));
select public.mari_chatwoot_sync('980002', 'open', null, null, '{}'::text[], jsonb_build_object('id', 7700004, 'status', 'delivered'));
select sim.confere('caixa de fora da conta não grava',
  not exists (select 1 from public.conversa_caixa where chatwoot_conversation_id = '980003'), 'gravou 99999');
select sim.confere('evento sem caixa não apaga a que já existe',
  (select inbox_id = '153431' from public.conversa_caixa where chatwoot_conversation_id = '980002'), 'perdeu a caixa');

-- se a conversa aparecer em outra caixa, vale a do último evento
select public.mari_chatwoot_sync('980002', 'open', null, null, '{}'::text[], jsonb_build_object('id', 7700005, 'status', 'sent', 'caixa', '162399'));
select sim.confere('a caixa acompanha o último evento',
  (select inbox_id = '162399' from public.conversa_caixa where chatwoot_conversation_id = '980002'), 'não trocou');

-- a tela só lê: quem entra no NIOGEN lê (com a regra de admin/backoffice), ninguém grava pela tela
select sim.confere('a tela lê o número e não grava',
  has_table_privilege('authenticated', 'public.conversa_caixa', 'SELECT')
  and not has_table_privilege('authenticated', 'public.conversa_caixa', 'INSERT')
  and not has_table_privilege('authenticated', 'public.conversa_caixa', 'UPDATE')
  and not has_table_privilege('anon', 'public.conversa_caixa', 'SELECT')
  and (select relrowsecurity from pg_class where oid = 'public.conversa_caixa'::regclass),
  'permissões erradas');
