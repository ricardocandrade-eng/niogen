-- NIOGEN | supabase/migrations/0465_live2_form_url_montada.sql | 02/12/2026 — Claude Code
-- Ricardo, 02/12/2026: "O botão 'Ver resposta da Nio' já podia abrir com a url montada, por exemplo:
-- …/consultas/viabilidade/?fonte=nacional&cep=26015-270&numero_fachada=383 — CEP e número da fachada já montados".
-- _url_resposta_form(base, cep, numero): a base é config_links.nio_acompanhar_liberacao; com CEP de 8 dígitos ganha
-- ?fonte=nacional&cep=00000-000&numero_fachada=N (número só com letras e dígitos). Sem CEP, a base pura (como antes).
-- Na live2_fila (0464, ramo 9) o botão passa a levar o CEP e o número da conversa (mari_conversas.cep/numero) ou da venda
-- (vendas.cep/numero). O front monta igual (NG.urlRespostaNio) na ficha e na Cobertura.
-- Regra 20: nada muda de estado; só o endereço do link. Regra 19: uma função imutável por linha do ramo 9 (poucas linhas).
-- Subiu sem o portão dos fluxos, a pedido do Ricardo (mesma rodada da 0464).
begin;

create or replace function public._url_resposta_form(p_base text, p_cep text, p_numero text)
returns text
language sql
immutable
set search_path to 'public'
as $function$
  select case
           when coalesce(p_base, '') = '' then null
           when length(regexp_replace(coalesce(p_cep, ''), '\D', '', 'g')) <> 8 then p_base
           else p_base || case when position('?' in p_base) > 0 then '&' else '?' end
                || 'fonte=nacional&cep=' || substr(regexp_replace(p_cep, '\D', '', 'g'), 1, 5) || '-' || substr(regexp_replace(p_cep, '\D', '', 'g'), 6, 3)
                || coalesce('&numero_fachada=' || nullif(regexp_replace(coalesce(p_numero, ''), '[^0-9A-Za-z]', '', 'g'), ''), '')
         end
$function$;

do $mig$
declare
  d text := pg_get_functiondef('public.live2_fila()'::regprocedure);
  p text := E'jsonb_build_object\\(''url'', v_lk,';
begin
  if position('0465' in d) > 0 then
    raise notice '0465: live2_fila já monta a url do formulário';
    return;
  end if;
  if regexp_count(d, p) <> 2 then
    raise exception '0465: esperava 2 botões do formulário em live2_fila, achei %', regexp_count(d, p);
  end if;
  -- o 1º é o ramo da conversa, o 2º o da venda (0464)
  d := regexp_replace(d, p, 'jsonb_build_object(''url'', public._url_resposta_form(v_lk, c.cep, c.numero) /* 0465 */,');
  d := regexp_replace(d, p, 'jsonb_build_object(''url'', public._url_resposta_form(v_lk, vv0.cep, vv0.numero) /* 0465 */,');
  execute d;
end $mig$;

commit;
