-- NIOGEN | supabase/migrations/0547_painel_dos_leads_backoffice.sql | 15/12/2026 — Claude Code (Opus 5.5)
-- Ricardo, 15/12 (depois de liberar o painel dos leads do Canais para as agências): abrir também para o backoffice → "Sim, abrir".
-- O que muda em regua_agencia(): o backoffice recebe o mesmo que o admin (todas as agências, independente de regua_agencia_liberada)
-- e a resposta traz `agencias` (id → nome) para admin e backoffice, porque a tabela agencias só o admin lê. A agência continua
-- recebendo só a dela, sem essa chave; o vendedor continua sem receber nada. Comentário: o backoffice segue só lendo (0541).
-- Regra 20: só leitura — sem estado, tabela, prazo ou número novo; sem item novo na conferência. Regra 19: +1 leitura de 2 linhas na
-- função e -1 chamada na tela do admin. Cenário X260 (o backoffice passa a ver; o vendedor não).
begin;

do $m$
declare
  d text; p record;
begin
  d := replace(pg_get_functiondef('public.regua_agencia(date, date, text)'::regprocedure), E'\r', '');
  if position('0547' in d) = 0 then
    for p in select * from (values
      ($a$if coalesce(public.meu_perfil(), '') = 'admin' then v_ag := false;$a$,
       $b$if coalesce(public.meu_perfil(), '') in ('admin', 'backoffice') then v_ag := false;   -- 0547$b$),
      ($a$-- backoffice, vendedor e a agência antes da liberação$a$, $b$-- vendedor e a agência antes da liberação$b$),
      ($a$  return r;
end $a$,
       $b$  if not v_ag then r := r || jsonb_build_object('agencias', (select coalesce(jsonb_object_agg(a.id, a.nome), '{}'::jsonb) from public.agencias a)); end if;
  return r;
end $b$)
    ) v(alvo, novo) loop
      if (length(d) - length(replace(d, p.alvo, ''))) / length(p.alvo) <> 1 then raise exception '0547: regua_agencia mudou: %', p.alvo; end if;
      d := replace(d, p.alvo, p.novo);
    end loop;
    execute d;
  end if;
end $m$;

commit;
