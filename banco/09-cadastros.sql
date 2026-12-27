-- Cadastros: pets e carros de cada apartamento.
create table pets (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  nome text not null, raca text not null,
  porte text not null check (porte in ('Pequeno','Médio','Grande'))
);
create table carros (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  modelo text not null, ano int not null,
  placa text not null check (placa ~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$'),
  unique (condominio_id, placa)
);
create index on pets (apartamento_id);
create index on carros (apartamento_id);
alter table pets enable row level security;
alter table carros enable row level security;
revoke all on pets, carros from anon, authenticated;

-- O morador vê só os do próprio apartamento. A ADM vê todos.
create function ver_cadastros() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then return null; end if;
  return json_build_object(
    'pets', (select coalesce(json_agg(linha),'[]') from (select p.id, a.nome u, p.nome n, p.raca r, p.porte p from pets p join apartamentos a on a.id = p.apartamento_id
      where p.condominio_id = m.condominio_id and (m.papel = 'adm' or p.apartamento_id = m.apartamento_id) order by a.nome, p.nome) linha),
    'carros', (select coalesce(json_agg(linha),'[]') from (select c.id, a.nome u, c.modelo m, c.ano a, c.placa pl from carros c join apartamentos a on a.id = c.apartamento_id
      where c.condominio_id = m.condominio_id and (m.papel = 'adm' or c.apartamento_id = m.apartamento_id) order by a.nome, c.modelo) linha));
end $$;

create function salvar_pet(p_id bigint, p_nome text, p_raca text, p_porte text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); n text := interno.texto(p_nome, 40, 'Escreva o nome do pet.'); r text := interno.texto(p_raca, 40, 'Escreva a raça.'); begin
  if p_porte is null or p_porte not in ('Pequeno','Médio','Grande') then raise exception 'Escolha o porte.'; end if;
  if p_id is null then
    if (select count(*) from pets where apartamento_id = m.apartamento_id) >= 10 then raise exception 'Cada apartamento pode cadastrar até 10 pets.'; end if;
    insert into pets (condominio_id, apartamento_id, nome, raca, porte) values (m.condominio_id, m.apartamento_id, n, r, p_porte);
  else
    update pets set nome = n, raca = r, porte = p_porte where id = p_id and apartamento_id = m.apartamento_id;
    if not found then raise exception 'Pet não encontrado.'; end if;
  end if;
end $$;

create function salvar_carro(p_id bigint, p_modelo text, p_ano int, p_placa text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); d text := interno.texto(p_modelo, 40, 'Escreva o modelo do carro.'); l text := upper(regexp_replace(coalesce(p_placa,''), '[^A-Za-z0-9]', '', 'g')); begin
  if p_ano is null or p_ano < 1900 or p_ano > extract(year from interno.hoje()) + 1 then raise exception 'Confira o ano do carro.'; end if;
  if l !~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$' then raise exception 'Confira a placa. Exemplos: ABC1D23 ou ABC1234.'; end if;
  if p_id is null then
    if (select count(*) from carros where apartamento_id = m.apartamento_id) >= 10 then raise exception 'Cada apartamento pode cadastrar até 10 carros.'; end if;
    insert into carros (condominio_id, apartamento_id, modelo, ano, placa) values (m.condominio_id, m.apartamento_id, d, p_ano, l);
  else
    update carros set modelo = d, ano = p_ano, placa = l where id = p_id and apartamento_id = m.apartamento_id;
    if not found then raise exception 'Carro não encontrado.'; end if;
  end if;
exception when unique_violation then raise exception 'Essa placa já está cadastrada no condomínio. Fale com a administração.';
end $$;

create function excluir_cadastro(p_tipo text, p_id bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  if p_tipo = 'pet' then delete from pets where id = p_id and apartamento_id = m.apartamento_id;
  elsif p_tipo = 'carro' then delete from carros where id = p_id and apartamento_id = m.apartamento_id;
  else raise exception 'Tipo inválido.'; end if;
end $$;

revoke all on function ver_cadastros(), salvar_pet(bigint, text, text, text), salvar_carro(bigint, text, int, text), excluir_cadastro(text, bigint) from public, anon, authenticated;
grant execute on function ver_cadastros(), salvar_pet(bigint, text, text, text), salvar_carro(bigint, text, int, text), excluir_cadastro(text, bigint) to authenticated;
