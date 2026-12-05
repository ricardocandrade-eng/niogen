-- id: X219
-- titulo: Link fixo do parceiro no Pocket (0497): admin gera (uma vez só) e troca com motivo; backoffice não vê a chave; a chave entra só com parceiro ativo e link não revogado, e conta o uso; desligar revoga sozinho
-- tipo: atual
-- Ricardo, 05/12: "Sim, link fixo" — o link de uso único e 1 h travava os parceiros; agora um link por parceiro, guardado e revogável.

select sim.como('servico');
select id as par from public.parceiros where status = 'ativo' order by id limit 1 \gset
select sim.confere('montagem: um parceiro ativo, sem link ainda', :'par' is not null
  and not exists (select 1 from public.parceiro_links where parceiro_id = :'par' and revogado_em is null), '');

select sim.como('backoffice');
select sim.confere('backoffice não vê nem gera o link',
  sim.recusa(format('select public.parceiro_link_ver(%L)', :'par')) is not null
  and sim.recusa(format('select public.parceiro_link_garantir(%L)', :'par')) is not null, '');
select sim.confere('ninguém de fora do serviço confere a chave',
  sim.recusa(format('select public.parceiro_link_usar(%L)', repeat('a', 64))) is not null, '');

select sim.como('admin');
select sim.confere('sem link, ver devolve vazio', public.parceiro_link_ver(:'par') is null, '');
select public.parceiro_link_garantir(:'par') ->> 'chave' as k1 \gset
select sim.confere('garantir cria a chave (64 hexadecimais) com autor',
  :'k1' ~ '^[0-9a-f]{64}$'
  and exists (select 1 from public.parceiro_links where chave = :'k1' and criado_por is not null and revogado_em is null), :'k1');
select sim.confere('garantir de novo devolve o MESMO link (fixo), e ver também',
  public.parceiro_link_garantir(:'par') ->> 'chave' = :'k1' and public.parceiro_link_ver(:'par') ->> 'chave' = :'k1'
  and (select count(*) = 1 from public.parceiro_links where parceiro_id = :'par'), '');

select sim.como('servico');
select public.parceiro_link_usar(:'k1') as uso1 \gset
select sim.confere('a chave entra: devolve o parceiro e conta o uso',
  :'uso1' = :'par'
  and (select usos = 1 and ultimo_uso_em is not null from public.parceiro_links where chave = :'k1'), :'uso1');
select sim.confere('chave inventada ou fora do formato não entra',
  public.parceiro_link_usar(repeat('0', 64)) is null and public.parceiro_link_usar('x'' or 1=1') is null, '');

select sim.como('admin');
select sim.confere('trocar sem motivo é recusado',
  sim.recusa(format('select public.parceiro_link_trocar(%L, %L)', :'par', '  ')) is not null, '');
select public.parceiro_link_trocar(:'par', 'perdeu o celular') ->> 'chave' as k2 \gset
select sim.confere('trocar: link novo, o antigo fica revogado com motivo e autor',
  :'k2' <> :'k1'
  and exists (select 1 from public.parceiro_links where chave = :'k1' and revogado_em is not null and revogado_motivo = 'perdeu o celular' and revogado_por is not null)
  and public.parceiro_link_ver(:'par') ->> 'chave' = :'k2', '');

select sim.como('servico');
select sim.confere('o link antigo não entra mais; o novo entra',
  public.parceiro_link_usar(:'k1') is null and public.parceiro_link_usar(:'k2') = :'par'::uuid, '');

-- suspenso: a chave fica, mas não entra; reativado volta a entrar
update public.parceiros set status = 'suspenso', status_motivo = 'teste X219' where id = :'par';
select sim.confere('suspenso não entra, e o link não é revogado',
  public.parceiro_link_usar(:'k2') is null
  and exists (select 1 from public.parceiro_links where chave = :'k2' and revogado_em is null), '');
update public.parceiros set status = 'ativo' where id = :'par';
select sim.confere('reativado entra de novo com o mesmo link', public.parceiro_link_usar(:'k2') = :'par'::uuid, '');

-- desligado: o gatilho revoga sozinho
update public.parceiros set status = 'desligado', status_motivo = 'saiu do programa' where id = :'par';
select sim.confere('desligar revoga o link na hora, com o motivo',
  exists (select 1 from public.parceiro_links where chave = :'k2' and revogado_em is not null and revogado_motivo = 'parceiro desligado: saiu do programa')
  and public.parceiro_link_usar(:'k2') is null, '');
select sim.como('admin');
select sim.confere('desligado não recebe link novo',
  sim.recusa(format('select public.parceiro_link_garantir(%L)', :'par')) is not null, '');
