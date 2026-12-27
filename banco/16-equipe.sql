-- Equipe do prédio: guardião (piscina e sauna, só consulta) e porteiro (encomendas).
alter table membros drop constraint membros_papel_check;
alter table membros add constraint membros_papel_check check (papel in ('morador','adm','guardiao','porteiro'));
alter table membros drop constraint membros_check;
alter table membros add constraint membros_check check (papel <> 'morador' or apartamento_id is not null);
create index if not exists membros_condominio on membros (condominio_id, papel);

create function interno.quem_de(p_papeis text[]) returns public.membros language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then raise exception 'Sua conta ainda não está vinculada a um prédio.'; end if;
  if not m.papel = any(p_papeis) then raise exception 'Você não tem permissão para fazer isso.'; end if;
  return m;
end $$;

-- O porteiro também registra e entrega encomendas
create or replace function registrar_encomenda(p_apartamento bigint, p_descricao text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem_de(array['adm','porteiro']); begin
  if not exists (select 1 from apartamentos where id = p_apartamento and condominio_id = m.condominio_id) then raise exception 'Apartamento não encontrado.'; end if;
  perform interno.guarda_encomenda(m.condominio_id, p_apartamento, interno.texto(p_descricao,60,'Diga o que chegou.'));
end $$;
create or replace function receber_esperada(p_id bigint, p_morador_retirou boolean) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem_de(array['adm','porteiro']); e encomendas_esperadas; begin
  delete from encomendas_esperadas where id = p_id and condominio_id = m.condominio_id returning * into e;
  if e.id is null then raise exception 'Essa encomenda já foi recebida.'; end if;
  if p_morador_retirou then perform interno.avisa(e.condominio_id, e.apartamento_id, 'Encomenda retirada', 'Você retirou na portaria: ' || e.descricao || '.', 'portaria');
  else perform interno.guarda_encomenda(e.condominio_id, e.apartamento_id, e.descricao); end if;
end $$;
create or replace function entregar_encomenda(p_id bigint, p_codigo text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem_de(array['adm','porteiro']); e encomendas; begin
  update encomendas set entregue_em = now() where id = p_id and condominio_id = m.condominio_id and entregue_em is null and codigo = btrim(p_codigo) returning * into e;
  if e.id is null then raise exception 'Código não confere. Peça para o morador abrir o app.'; end if;
  perform interno.avisa(e.condominio_id, e.apartamento_id, 'Encomenda retirada', 'Sua encomenda foi entregue: ' || e.descricao || '.', 'portaria');
end $$;

create function vincular_equipe(p_email text, p_papel text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); u uuid; begin
  if p_papel is null or p_papel not in ('guardiao','porteiro') then raise exception 'Escolha a função.'; end if;
  select id into u from auth.users where lower(email) = lower(btrim(p_email)) and email_confirmed_at is not null;
  if u is null then raise exception 'Nenhuma conta com este e-mail. A pessoa precisa se cadastrar no app primeiro.'; end if;
  if exists (select 1 from membros where usuario_id = u) or exists (select 1 from donos where usuario_id = u) then raise exception 'Essa conta já está em uso em outro cadastro.'; end if;
  insert into membros (usuario_id, condominio_id, papel) values (u, m.condominio_id, p_papel);
end $$;
create function tirar_equipe(p_usuario uuid) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); begin
  delete from membros where usuario_id = p_usuario and condominio_id = m.condominio_id and papel in ('guardiao','porteiro');
  if not found then raise exception 'Pessoa não encontrada na equipe.'; end if;
end $$;

-- Cada um da equipe recebe só a sua parte
alter function public.estado() set schema interno;
revoke all on function interno.estado() from public, anon, authenticated;
create function public.estado() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare e jsonb := interno.estado()::jsonb; m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.papel = 'adm' then
    e := e || jsonb_build_object('equipe', (select coalesce(jsonb_agg(jsonb_build_object('id', b.usuario_id, 'n', f.nome, 'e', w.email, 'p', b.papel) order by b.papel, f.nome), '[]')
      from membros b join perfis f on f.id = b.usuario_id join auth.users w on w.id = b.usuario_id where b.condominio_id = m.condominio_id and b.papel in ('guardiao','porteiro')));
  elsif m.papel = 'porteiro' then
    e := e || jsonb_build_object('avisos', '[]'::jsonb, 'res', '[]'::jsonb,
      'apts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'u', a.nome, 'm', '[]'::jsonb)), '[]') from apartamentos a where a.condominio_id = m.condominio_id),
      'enc', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'u', a.nome, 'x', n.descricao, 'q', n.chegou_em) order by n.id desc), '[]') from encomendas n join apartamentos a on a.id = n.apartamento_id where n.condominio_id = m.condominio_id and n.entregue_em is null),
      'esp', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'u', a.nome, 'x', n.descricao, 'd', n.dia, 'cod', n.codigo_entrega, 'casa', n.em_casa) order by n.dia, n.id), '[]') from encomendas_esperadas n join apartamentos a on a.id = n.apartamento_id where n.condominio_id = m.condominio_id));
  elsif m.papel = 'guardiao' then
    e := e || jsonb_build_object('avisos', '[]'::jsonb, 'res', '[]'::jsonb,
      'pis', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'u', a.nome, 'x', k.nome, 'c', k.numero, 'd', k.vale_ate, 'pedido', t.situacao, 'dt', t.data_atestado, 'val', t.meses, 'f', t.foto_id) order by k.nome), '[]')
        from carteirinhas k join apartamentos a on a.id = k.apartamento_id left join atestados t on t.carteirinha_id = k.id where k.condominio_id = m.condominio_id));
  end if;
  return e::json;
end $$;
revoke all on function public.estado() from public, anon, authenticated;
grant execute on function public.estado() to authenticated;

create or replace function foto(p_id uuid) returns text language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  return (select imagem from fotos where id = p_id and condominio_id = m.condominio_id and (m.papel = 'adm' or apartamento_id = m.apartamento_id
    or (m.papel = 'guardiao' and exists (select 1 from atestados t where t.foto_id = p_id))));
end $$;

create or replace function ver_academia() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; c condominios; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then return null; end if;
  select * into c from condominios where id = m.condominio_id;
  if m.papel = 'guardiao' then m.papel := 'adm'; -- vê quem marcou a sauna; a academia vai vazia
    return json_build_object('abre', c.academia_abre, 'fecha', c.academia_fecha, 'vagas', c.academia_vagas, 'dias', c.academia_dias, 'aparelhos', '[]'::json, 'marcados', '[]'::json,
      'sauna', json_build_object('vagas', c.sauna_vagas, 'marcados', interno.marcados(m, 'Sauna'))); end if;
  return json_build_object('abre', c.academia_abre, 'fecha', c.academia_fecha, 'vagas', c.academia_vagas, 'dias', c.academia_dias, 'aparelhos', c.academia_aparelhos,
    'marcados', interno.marcados(m, 'Academia'), 'sauna', json_build_object('vagas', c.sauna_vagas, 'marcados', interno.marcados(m, 'Sauna')));
end $$;

-- O dono entra em qualquer um dos quatro perfis
create or replace function trocar_perfil(p_predio bigint, p_papel text, p_apartamento bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare d uuid := interno.dono(); c condominios := interno.predio(p_predio); ap bigint; begin
  if p_papel is null or p_papel not in ('adm','morador','guardiao','porteiro') then raise exception 'Escolha o perfil.'; end if;
  if p_papel = 'morador' then
    if p_apartamento is null then
      insert into apartamentos (condominio_id, nome) values (c.id, 'MEU TESTE') on conflict (condominio_id, nome) do update set nome = excluded.nome returning id into ap;
    else select id into ap from apartamentos where id = p_apartamento and condominio_id = c.id; end if;
    if ap is null then raise exception 'Escolha o apartamento.'; end if;
  end if;
  insert into membros (usuario_id, condominio_id, apartamento_id, papel) values (d, c.id, ap, p_papel)
    on conflict (usuario_id) do update set condominio_id = excluded.condominio_id, apartamento_id = excluded.apartamento_id, papel = excluded.papel;
end $$;
revoke all on function vincular_equipe(text, text), tirar_equipe(uuid) from public, anon, authenticated;
grant execute on function vincular_equipe(text, text), tirar_equipe(uuid) to authenticated;
revoke all on function interno.quem_de(text[]) from public;
