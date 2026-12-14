-- NIOGEN | supabase/migrations/0536_agencia_conversas_leitura.sql | 14/12/2026 — Claude Code (Opus 5.5)
-- Pedido do Ricardo, 14/12: "Vou precisar liberar as conversas pra agência ter acesso as negociações… liberar a tela Conversas pra
-- eles, apenas com as conversas deles e sem opção de interagir. Apenas leitura. O número do telefone pode ficar oculto ou mascarado."
-- O que entra (só leitura, nenhuma política de RLS muda: a agência continua sem ler mari_turnos, mari_conversas nem o bucket):
--   1) mascarar_texto(t): tira do texto livre telefone, CPF/CNPJ, cartão, RG, data de nascimento, e-mail e o endereço dos links.
--      O CEP fica (a agência já o vê no Canais). Serve para o que o cliente digita e para a transcrição do áudio.
--   2) agencia_conversas_lista(agência): as conversas das campanhas da agência, com a última mensagem. Telefone: só DDD e 2 finais.
--   3) agencia_conversa(id, agência): as mensagens de UMA conversa, se ela for da agência; senão, nulo.
--      Nunca vão: nota privada, registro interno do sistema, nome de quem atendeu, arquivo de áudio/foto/documento do cliente.
-- Regra 20: só leitura, não toca estado; a fonte é a conversa do NIOGEN. Sem número gravado → sem item novo na conferência.
-- Cenário X257.

begin;
set local lock_timeout = '8s';

create or replace function public.mascarar_texto(t text) returns text
language plpgsql immutable set search_path = public as $$
declare s text := t;
begin
  if s is null or s = '' then return s; end if;
  s := regexp_replace(s, 'https?://([^/\s?#]+)[^\s]*', 'link (\1)', 'gi');
  s := regexp_replace(s, '[[:alnum:]._%+-]+\s?@\s?[[:alnum:]-]+(\.[[:alnum:]-]+)*', '[e-mail oculto]', 'g');
  -- o CEP com traço fica: troca o traço por um sinal que as regras de número não juntam, e devolve no fim
  s := regexp_replace(s, '(?<![\d.-])(\d{5})-(\d{3})(?![\d-])', '\1' || chr(1) || '\2', 'g');
  s := regexp_replace(s, '(?<!\d)\d{2}\.?\d{3}\.?\d{3}/\d{4}-?\d{2}(?!\d)', '[número oculto]', 'g');          -- CNPJ
  s := regexp_replace(s, '\+?\(?\d([ .()–-]{0,3}\d){8,}', '[número oculto]', 'g');                              -- 9+ dígitos: telefone, CPF, cartão
  s := regexp_replace(s, '(?<!\d)\d{4}[ -]\d{4}(?!\d)', '[número oculto]', 'g');                                -- telefone sem DDD
  s := regexp_replace(s, '(?<!\d)\d{1,2}\.\d{3}\.\d{3}(-[\dxX])?(?!\d)', '[número oculto]', 'g');               -- RG
  s := regexp_replace(s, '\m(rg\W{0,3}|mg-?)\d{6,9}\M', '[número oculto]', 'gi');
  s := regexp_replace(s, '(?<!\d)(0?[1-9]|[12]\d|3[01])\s?[/.-]\s?(0?[1-9]|1[0-2])\s?[/.-]\s?(19\d\d|200\d|201\d|[3-9]\d)(?!\d)', '[data oculta]', 'g');   -- nascimento
  s := regexp_replace(s, '(?<!\d)(0[1-9]|[12]\d|3[01])(0[1-9]|1[0-2])(19\d\d|200\d)(?!\d)', '[data oculta]', 'g');
  return replace(s, chr(1), '-');
end $$;

-- o texto que a pessoa lê: sem a marcação interna da Mari e sem dado pessoal
create or replace function public._agencia_fala(t text) returns text
language sql immutable set search_path = public as $$
  select nullif(btrim(public.mascarar_texto(
    regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(coalesce(t, ''),
      '\[HANDOFF\].*?(\[/HANDOFF\]|$)', '', 'gi'),
      '\[Mensagem do consultor da equipe[^\]]*\]', '', 'g'),
      '\[MIDIA:(audio|voice)\]', '🎤 áudio', 'gi'),
      '\[MIDIA:video\]', '🎬 vídeo', 'gi'),
      '\[MIDIA:[a-z]+\]', '📎 arquivo', 'gi'),
      '\[Imagem enviada pelo cliente\]', '📷 foto', 'g'),
      '\[Localização enviada pelo cliente[^\]]*\]', '📍 localização', 'g'),
      '\[[A-Z_]{3,}(:[^\]]*)?\]', '', 'g'))), '') $$;

create or replace function public.agencia_conversas_lista(p_agencia_id text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_lim int := 1000;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') and not public.sou_agencia() then return null; end if;
  with c as materialized (
    select c.id, c.lead_numero, c.created_at, c.telefone, c.nome_contato, c.dados, c.venda_id, c.cidade, a.ad_nome, a.campanha_nome
      from public.v_mari_conversa_anuncio a join public.mari_conversas c on c.id = a.conversa_id
     where a.campanha_id in (select public.agencia_campanhas(p_agencia_id))
       and c.origem = 'meta_ads' and c.canal = 'whatsapp' and coalesce(c.telefone, '') not like '5500000000%'
     order by c.created_at desc limit v_lim
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', c.id, 'lead', coalesce('L-' || c.lead_numero::text, 'C-' || left(c.id::text, 6)), 'chegou_em', c.created_at,
      'nome', public.mascarar_texto(coalesce(nullif(btrim(v.cliente_nome), ''), nullif(btrim(c.dados ->> 'nome'), ''),
                case when length(regexp_replace(c.nome_contato, '\D', '', 'g')) < 8 then nullif(btrim(c.nome_contato), '') end)),
      'telefone', case when regexp_replace(c.telefone, '\D', '', 'g') ~ '^55\d{10,11}$'
                       then '(' || substr(regexp_replace(c.telefone, '\D', '', 'g'), 3, 2) || ') •••••-••' || right(regexp_replace(c.telefone, '\D', '', 'g'), 2) else 'oculto' end,
      'cidade', coalesce(nullif(btrim(v.cidade), ''), nullif(btrim(c.cidade), '')),
      'ad_nome', c.ad_nome, 'campanha_nome', c.campanha_nome, 'situacao_nome', s.nome,
      'ultima_em', coalesce(u.created_at, c.created_at), 'ultima_quem', case u.papel when 'lead' then 'cliente' when 'mari' then 'mari' when 'humano' then 'time' end,
      'ultima_txt', left(coalesce(case when u.papel = 'humano' then regexp_replace(public._agencia_fala(left(u.texto, 600)), '(Aqui é|\m[Ss]ou) (o |a )?[A-ZÀ-Ú][a-zà-ú]+( [A-ZÀ-Ú][a-zà-ú]+)?', '\1 [atendente]', 'g') else public._agencia_fala(left(u.texto, 600)) end, case when u.tem_midia then '📎 mídia' end), 140)
    ) order by coalesce(u.created_at, c.created_at) desc), '[]'::jsonb) into r
  from c
  left join public.vendas v on v.id = c.venda_id
  left join lateral (select t.papel, t.texto, t.created_at, t.midia is not null as tem_midia from public.mari_turnos t
                      where t.conversa_id = c.id and t.papel in ('lead', 'mari', 'humano') order by t.created_at desc, t.id desc limit 1) u on true
  left join lateral (select le.situacao from public.lead_estado le where le.conversa_id = c.id order by le.em desc nulls last limit 1) e on true
  left join public.config_situacao s on s.codigo = e.situacao;
  return r;
end $$;

create or replace function public.agencia_conversa(p_conversa uuid, p_agencia_id text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_lim int := 600;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') and not public.sou_agencia() then return null; end if;
  -- a porta: a conversa precisa ser de uma campanha da agência, pela mesma regra da lista
  if not exists (select 1 from public.v_mari_conversa_anuncio a join public.mari_conversas c on c.id = a.conversa_id
                  where a.conversa_id = p_conversa and a.campanha_id in (select public.agencia_campanhas(p_agencia_id))
                    and c.origem = 'meta_ads' and c.canal = 'whatsapp' and coalesce(c.telefone, '') not like '5500000000%') then
    return null;
  end if;
  with m as (
    select t.created_at as em, t.id as ord, case t.papel when 'lead' then 'cliente' when 'mari' then 'mari' else 'time' end as quem,
           -- quem atendeu se apresenta pelo nome: para a agência, "[atendente]" (o nome do dono da conta não aparece no NIOGEN)
           case when t.papel = 'humano' then regexp_replace(public._agencia_fala(t.texto), '(Aqui é|\m[Ss]ou) (o |a )?[A-ZÀ-Ú][a-zà-ú]+( [A-ZÀ-Ú][a-zà-ú]+)?', '\1 [atendente]', 'g') else public._agencia_fala(t.texto) end as txt,
           (select jsonb_agg(distinct x ->> 'tipo') from jsonb_array_elements(case when jsonb_typeof(t.midia) = 'array' then t.midia else '[]'::jsonb end) x where x ->> 'tipo' is not null) as midia,
           null::text as imagem
      from public.mari_turnos t
     where t.conversa_id = p_conversa and t.papel in ('lead', 'mari', 'humano')
       -- lembrete que saiu como áudio ou imagem também fica gravado como texto: vale só a mídia (mesma regra da tela do time)
       and not (t.papel = 'mari' and t.tags ? 'cadencia' and exists (
             select 1 from public.mari_midia_envios e where e.conversa_id = p_conversa and e.ok and e.origem = 'cadencia'
                and e.passo = t.tags ->> 'cadencia' and abs(extract(epoch from e.created_at - t.created_at)) < 120))
    union all
    select e.created_at, e.id, 'mari', public._agencia_fala(e.texto), jsonb_build_array(case e.tipo when 'voz' then 'audio' else 'imagem' end), e.imagem_url
      from public.mari_midia_envios e where e.conversa_id = p_conversa and e.ok
  ), u as (select * from m where txt is not null or midia is not null order by em desc, ord desc limit v_lim)
  select jsonb_build_object('mensagens', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'em', em, 'quem', quem, 'txt', txt, 'midia', midia, 'imagem', imagem)) order by em, ord), '[]'::jsonb),
         'truncado', count(*) >= v_lim) into r from u;
  return r;
end $$;

revoke all on function public.mascarar_texto(text) from public, anon;
revoke all on function public._agencia_fala(text) from public, anon, authenticated;
revoke all on function public.agencia_conversas_lista(text) from public, anon;
revoke all on function public.agencia_conversa(uuid, text) from public, anon;
grant execute on function public.agencia_conversas_lista(text) to authenticated;
grant execute on function public.agencia_conversa(uuid, text) to authenticated;

notify pgrst, 'reload schema';

commit;
