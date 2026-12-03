-- NIOGEN | supabase/migrations/0476_link_expirado_some_com_bio_validada.sql | 03/12/2026 — Claude Code / Opus 5.5
-- Ricardo, 03/12 (caso L-82): "A ficha desse lead apresenta essa mensagem, mas não tem biometria pendente e não consigo remover
-- esse alerta" — card Agora: "Link da biometria expirou · pedir novo link à Nio e avisar o cliente" e "GED360: Link expirado".
-- Causa: a venda do L-82 teve a biometria DISPENSADA pela Nio em 27/11 ("sistema de biometria da Nio fora do ar") e ficou
-- validada. O único protocolo dela no GED360 (1572870, enviado em 15/11) nunca foi feito e passou a "LINK EXPIRADO"; o alerta do
-- GED360 (0105) olha só o protocolo, não a venda, e seguiu aberto — na ficha e na Live. O L-272 está igual (validada, link velho
-- expirado). O "Visto" só existe no detalhe do andamento, não no card Agora, por isso não havia como tirar.
-- O que muda: "LINK EXPIRADO" numa venda com a biometria já validada (ou dispensada) nasce visto pelo sistema — o link vencido não
-- pede mais nada. Vale nos dois sentidos: (1) gatilho em nio_biometria (antes de gravar), para a leitura que chega depois da
-- validação; (2) gatilho em vendas, quando a biometria vira validada com o alerta já aberto; (3) acerto dos que estão assim.
-- Só o "LINK EXPIRADO": risco e reprovada continuam pedindo uma pessoa, mesmo com a venda validada.
-- Regra 20: (1) não muda situação, vez nem prazo — a biometria já estava validada; (2) tira um pedido que não existe mais; o
-- link que expira com a biometria pendente continua alertando; (3) é o banco que fecha, por qualquer caminho (GED360, ficha,
-- extensão, dispensa); (4) fonte: a biometria da venda; (5) nada novo a conferir. Regra 15: vale para qualquer parceiro.
-- Desempenho: sem impacto em tela (gatilho de uma linha). Tela Live: nenhuma mudança na tela — só deixa de receber um alerta
-- vencido (como a 0359). Cenário X192. Guia do backoffice: sem impacto.
-- Medir em 7 dias: alertas "Link expirado" abertos em venda validada (hoje 5 linhas: L-82 e L-272) = 0.

begin;

-- (1) a leitura do GED360 que chega com a biometria já validada
create or replace function public._ged360_link_expirado_validada() returns trigger language plpgsql security definer set search_path = public as $function$
begin
  if new.resultado = 'LINK EXPIRADO' and new.alerta is not null and new.alerta_visto_em is null and new.venda_id is not null
     and exists (select 1 from public.vendas v where v.id = new.venda_id and v.biometria_status in ('validada', 'dispensada')) then
    new.alerta_visto_em := now();
  end if;
  return new;
end $function$;
drop trigger if exists nio_biometria_link_expirado_validada on public.nio_biometria;
create trigger nio_biometria_link_expirado_validada before insert or update on public.nio_biometria
  for each row execute function public._ged360_link_expirado_validada();

-- (2) a biometria vira validada (GED360, ficha, extensão ou "Nio dispensou") com o link expirado já aberto
create or replace function public._ged360_link_expirado_fecha_na_validacao() returns trigger language plpgsql security definer set search_path = public as $function$
begin
  if new.biometria_status in ('validada', 'dispensada') and old.biometria_status is distinct from new.biometria_status then
    update public.nio_biometria
       set alerta_visto_em = now()
     where venda_id = new.id and alerta_visto_em is null and alerta is not null and resultado = 'LINK EXPIRADO';
  end if;
  return new;
end $function$;
drop trigger if exists vendas_z_link_expirado_fecha_na_validacao on public.vendas;
create trigger vendas_z_link_expirado_fecha_na_validacao after update of biometria_status on public.vendas
  for each row execute function public._ged360_link_expirado_fecha_na_validacao();

-- (3) os que já estão assim (L-82, L-272)
update public.nio_biometria b
   set alerta_visto_em = now()
  from public.vendas v
 where v.id = b.venda_id and v.biometria_status in ('validada', 'dispensada')
   and b.alerta_visto_em is null and b.alerta is not null and b.resultado = 'LINK EXPIRADO';

commit;
