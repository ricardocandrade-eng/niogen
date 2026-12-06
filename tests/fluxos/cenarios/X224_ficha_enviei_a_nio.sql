-- id: X224
-- titulo: Ficha › "Enviei à Nio" (05/12): o formulário enviado à Nio (cadastro da unidade, liberação 200 m…) fica registrado na conversa (espera) e na venda (pendência)
-- tipo: atual
select sim.lead_pronto('Ana X224') as c \gset
select sim.lead_pronto('Bia X224') as c2 \gset
select sim.lead_com_venda('Caio X224') as c3 \gset
select sim._servico();
select public.mari_viab_gravar(:'c', '{"resultado":"sem_viabilidade"}'::jsonb, '{"match":"nao_encontrado","total_fachadas_no_cep":3}'::jsonb, null)::text as r \gset
select public.mari_viab_gravar(:'c2', '{"resultado":"complemento_fora_lista"}'::jsonb, '{"match":"nao_encontrado","total_fachadas_no_cep":3}'::jsonb, null)::text as r2 \gset
select sim.como('backoffice');
select ((now() at time zone 'America/Sao_Paulo')::date + 2)::text as ate \gset
-- conversa sem viabilidade (elegível pelos 200 m): liberação da fachada
select coalesce(sim.recusa(format('select public.backoffice_conversa_espera(%L, %L::date, %L)', :'c', :'ate', 'Aguardando retorno do form (liberação da fachada (200 m))')), 'aceitou') as e1 \gset
select sim.confere('conversa sem viabilidade: o envio da liberação fica registrado', :'e1' = 'aceitou', :'e1');
-- conversa com a unidade fora da lista do portal: cadastro da unidade (antes a Ficha não tinha onde registrar)
select coalesce(sim.recusa(format('select public.backoffice_conversa_espera(%L, %L::date, %L)', :'c2', :'ate', 'Aguardando retorno do form (cadastro da unidade)')), 'aceitou') as e2 \gset
select sim.confere('unidade fora da lista: o envio do cadastro da unidade fica registrado', :'e2' = 'aceitou', :'e2');
-- venda: pendência "viabilidade_confirmar" com o tipo na descrição
select sim.venda(:'c3')::text as v3 \gset
select coalesce(sim.recusa(format('select public.pendencia_abrir(%L, %L, %L, %L::date)', :'v3', 'viabilidade_confirmar', 'Formulário enviado à Nio: Cadastro da unidade', :'ate')), 'aceitou') as e3 \gset
select sim.confere('venda: o envio vira pendência com o tipo', :'e3' = 'aceitou', :'e3');
select sim._servico();
