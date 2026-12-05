-- 0495 — Troca de parceiro na ficha (Ricardo, 04/12: "Põe a troca de parceiro na ficha")
-- Caso: L-1004 e L-1012 foram lançadas como "rua", mas são de um parceiro (Volta Redonda, ainda sem cadastro). Até aqui
-- origem e parceiro só nasciam na Nova venda: a trava da 0044 recusava qualquer mudança depois.
--
-- Decisões do Ricardo (04/12):
--   · trocas permitidas: rua (ou qualquer origem) → parceiro, e parceiro → outro parceiro. Parceiro → rua continua proibido
--     (é a trava da 0044: venda de parceiro não foge da conferência de qualidade virando "rua");
--   · venda que já passou de Qualificado entra com a conferência JÁ APROVADA (o time já fez essa parte; fica o autor e o motivo).
--     Em Qualificado (ou Saída), nasce pendente, como na Nova venda;
--   · quem troca: admin e backoffice.
--
-- Porta: public.venda_trocar_parceiro(venda, parceiro, motivo) — a única que muda origem/parceiro de venda que já existe.
-- O gatilho vendas_antes_conferencia só deixa passar a troca dentro dela (marca de sessão niogen.troca_parceiro = id da venda).
-- Guardas: parceiro ativo; motivo obrigatório; venda indevida não troca; entre parceiros, recusa se já há lançamento
-- (parceiro_pagamentos) do parceiro antigo — pagar o parceiro errado não se desfaz trocando o nome.
-- Instalada e confirmada pela Nio: gera os lançamentos do parceiro novo na hora (mesma função do gatilho vendas_lanca_parceiro).
--
-- Cinco regras (regra 20):
--   1. Etapa/status/destino/vez/prazo da venda não mudam; muda só de quem é a venda (origem/parceiro).
--   2. Nenhum estado novo parado: a conferência entra aprovada (vendida) ou pendente com o prazo de sempre (Qualificado).
--   3. Só pela função do banco, com motivo e autor (evento parceiro_trocado na ficha). A tela não grava a coluna.
--   4. Fonte: quem vendeu é fato do NIOGEN (o portal da Nio não sabe de parceiro).
--   5. Sem item novo na conferência: não cria estado nem número novo; os lançamentos seguem as conferências do programa.
-- Cenário: X217.

begin;

create or replace function public.vendas_antes_conferencia()
 returns trigger
 language plpgsql
 set search_path to 'public'
as $function$
declare
  par     public.parceiros%rowtype;
  v_horas int;
  vendida boolean := new.status in ('1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio', '5_comissao_firme');
  troca   boolean := tg_op = 'UPDATE' and coalesce(current_setting('niogen.troca_parceiro', true), '') = new.id::text;
begin
  -- 0495: a troca pela porta venda_trocar_parceiro (rua → parceiro ou parceiro → parceiro). Parceiro → rua nunca.
  if troca and new.origem = 'parceiro_pap'
     and (new.origem is distinct from old.origem or new.parceiro_id is distinct from old.parceiro_id) then
    select * into par from public.parceiros where id = new.parceiro_id;
    if not found or par.status <> 'ativo' then
      raise exception 'Parceiro sem aprovação ou fora do programa (suspenso/desligado): a venda não passa para ele.' using errcode = 'P0001';
    end if;
    if old.origem is distinct from 'parceiro_pap' then
      -- vendida: o time já fez a parte da conferência (Ricardo, 04/12); em Qualificado/Saída, nasce pendente como na Nova venda
      new.conferencia_status := case when vendida then 'aprovada' else 'pendente' end;
      new.conferencia_motivo := null;
      if vendida then
        new.conferencia_em  := now();
        new.conferencia_por := auth.uid();
      else
        select sla_conferencia_horas into v_horas from public.config_parceiros;
        new.conferencia_prazo_ate := public.parceiro_prazo_conferencia(now(), coalesce(v_horas, 2), new.cidade);
        new.conferencia_em  := null;
        new.conferencia_por := null;
      end if;
    end if;
    return new;
  end if;

  -- Revisão 06/11 (0044): venda de parceiro não sai do programa por edição (limpar parceiro_id/origem pularia a conferência).
  if tg_op = 'UPDATE' and old.origem = 'parceiro_pap'
     and (new.origem is distinct from old.origem or new.parceiro_id is distinct from old.parceiro_id) then
    raise exception 'Origem e parceiro de uma venda de parceiro não mudam.' using errcode = 'P0001';
  end if;

  if new.origem is distinct from 'parceiro_pap' then
    return new;       -- nenhuma outra origem muda
  end if;

  if tg_op = 'UPDATE' then
    if old.origem is distinct from 'parceiro_pap' or new.parceiro_id is distinct from old.parceiro_id then
      raise exception 'Origem e parceiro de uma venda não mudam (na ficha: "Trocar parceiro").' using errcode = 'P0001';
    end if;
  else
    select * into par from public.parceiros where id = new.parceiro_id;
    if not found or par.status <> 'ativo' then
      raise exception 'Parceiro sem aprovação ou fora do programa (suspenso/desligado): não pode enviar venda nova.' using errcode = 'P0001';
    end if;
    new.conferencia_status := 'pendente';   -- 0044: nasce sempre pendente; aprovar é UPDATE (deixa evento e carimbo)
  end if;

  -- Trava 0 → 1: conferência aprovada (vale também para voltar de Saída ou inserir já vendida).
  if vendida and (tg_op = 'INSERT' or old.status in ('0_qualificado', 'saida'))
     and new.conferencia_status is distinct from 'aprovada' then
    raise exception 'Venda de parceiro bloqueada: a conferência de qualidade precisa estar aprovada antes de passar de Qualificado.'
      using errcode = 'P0001';
  end if;

  -- Mudança de conferência: motivo obrigatório ao reprovar/devolver; carimbo de quem e quando; prazo ao (re)abrir.
  if tg_op = 'INSERT' or new.conferencia_status is distinct from old.conferencia_status then
    if new.conferencia_status in ('reprovada', 'devolvida') and new.conferencia_motivo is null then
      raise exception 'Reprovar ou devolver a conferência exige um motivo da lista.' using errcode = 'P0001';
    end if;
    if new.conferencia_status in ('pendente', 'aprovada') then
      new.conferencia_motivo := null;
    end if;
    if new.conferencia_status = 'pendente' then
      select sla_conferencia_horas into v_horas from public.config_parceiros;
      new.conferencia_prazo_ate := public.parceiro_prazo_conferencia(now(), coalesce(v_horas, 2), new.cidade);
      new.conferencia_em  := null;
      new.conferencia_por := null;
    else
      new.conferencia_em  := now();
      new.conferencia_por := coalesce(auth.uid(), new.conferencia_por);
    end if;
  end if;
  return new;
end;
$function$;

create or replace function public.venda_trocar_parceiro(p_venda uuid, p_parceiro uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare
  v      public.vendas%rowtype;
  par    public.parceiros%rowtype;
  antigo text;
  lanc   jsonb;
  vendida boolean;
begin
  if coalesce(public.meu_perfil(), '') not in ('admin', 'backoffice') then
    raise exception 'Só admin ou backoffice troca o parceiro da venda.' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_motivo, '')), '') is null then
    raise exception 'Diga o motivo da troca de parceiro.' using errcode = 'P0001';
  end if;
  select * into v from public.vendas where id = p_venda for update;
  if not found then raise exception 'Venda não encontrada.' using errcode = 'P0002'; end if;
  if p_parceiro is null then
    raise exception 'Venda de parceiro não volta a ser "rua" (a conferência de qualidade não se pula).' using errcode = 'P0001';
  end if;
  select * into par from public.parceiros where id = p_parceiro;
  if not found or par.status <> 'ativo' then
    raise exception 'Parceiro sem aprovação ou fora do programa: aprove o cadastro em Parceiros PAP antes.' using errcode = 'P0001';
  end if;
  if v.origem = 'parceiro_pap' and v.parceiro_id = p_parceiro then
    raise exception 'A venda já é deste parceiro.' using errcode = 'P0001';
  end if;
  if coalesce(v.parceiro_indevida, false) then
    raise exception 'Venda marcada como indevida: desmarque antes de trocar o parceiro.' using errcode = 'P0001';
  end if;
  if v.origem = 'parceiro_pap' and exists (select 1 from public.parceiro_pagamentos where venda_id = v.id) then
    raise exception 'Esta venda já tem lançamento para o parceiro atual: a troca não desfaz pagamento. Fale com o Ricardo.' using errcode = 'P0001';
  end if;

  select nome into antigo from public.parceiros where id = v.parceiro_id;
  vendida := v.status in ('1_vendido', '2_aguardando_instalacao', '3_instalado', '4_ativo_provisorio', '5_comissao_firme');

  perform set_config('niogen.troca_parceiro', v.id::text, true);
  update public.vendas set origem = 'parceiro_pap', parceiro_id = p_parceiro where id = v.id;
  perform set_config('niogen.troca_parceiro', '', true);

  insert into public.eventos_venda (venda_id, tipo, detalhe, criado_por)
  values (v.id, 'parceiro_trocado', jsonb_build_object(
    'de_origem', v.origem, 'de_parceiro', v.parceiro_id, 'de_parceiro_nome', antigo,
    'para_parceiro', p_parceiro, 'para_parceiro_nome', par.nome, 'motivo', btrim(p_motivo),
    'conferencia', case when v.origem = 'parceiro_pap' then 'mantida' when vendida then 'aprovada' else 'pendente' end), auth.uid());

  -- instalada e confirmada pela Nio: os lançamentos do parceiro novo saem agora (o gatilho só roda quando o status muda)
  lanc := public.parceiro_lancar_instalacao(v.id);

  return jsonb_build_object('ok', true, 'lancamentos', lanc,
    'resumo', '✓ venda passou para o parceiro ' || par.nome
      || case when v.origem = 'parceiro_pap' then ' (antes: ' || coalesce(antigo, '?') || ')'
              when vendida then ' · conferência de qualidade aprovada'
              else ' · conferência de qualidade pendente' end
      || case when coalesce((lanc ->> 'lancado')::boolean, false) then ' · lançamentos gerados' else '' end);
end $f$;
comment on function public.venda_trocar_parceiro(uuid, uuid, text) is
  '0495: troca de parceiro na ficha (rua→parceiro ou parceiro→parceiro; nunca parceiro→rua). Admin/backoffice, com motivo; evento parceiro_trocado.';
revoke all on function public.venda_trocar_parceiro(uuid, uuid, text) from public, anon;
grant execute on function public.venda_trocar_parceiro(uuid, uuid, text) to authenticated, service_role;

notify pgrst, 'reload schema';

commit;
