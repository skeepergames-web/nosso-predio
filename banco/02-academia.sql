-- Academia: cada pessoa marca 1 hora por dia, com limite de vagas por hora.
alter table condominios
  add column academia_abre int not null default 6 check (academia_abre between 0 and 23),
  add column academia_fecha int not null default 22 check (academia_fecha between 1 and 24),
  add column academia_vagas int not null default 5 check (academia_vagas between 1 and 200),
  add column academia_dias int not null default 7 check (academia_dias between 1 and 60);
create table academia (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  usuario_id uuid not null references membros on delete cascade,
  dia date not null, hora int not null check (hora between 0 and 23),
  unique (usuario_id, dia)
);
create index on academia (condominio_id, dia, hora);
alter table academia enable row level security;
revoke all on academia from anon, authenticated;

-- O morador vê quantas vagas restam, mas não quem marcou. A ADM vê os nomes.
create function ver_academia() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; c condominios; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then return null; end if;
  select * into c from condominios where id = m.condominio_id;
  return json_build_object('abre', c.academia_abre, 'fecha', c.academia_fecha, 'vagas', c.academia_vagas, 'dias', c.academia_dias,
    'marcados', (select coalesce(json_agg(linha),'[]') from (select g.dia d, g.hora h, count(*)::int n, bool_or(g.usuario_id = m.usuario_id) meu,
      case when m.papel = 'adm' then json_agg(json_build_object('n', p.nome, 'u', a.nome) order by p.nome) end quem
      from academia g join perfis p on p.id = g.usuario_id join membros b on b.usuario_id = g.usuario_id left join apartamentos a on a.id = b.apartamento_id
      where g.condominio_id = c.id and g.dia >= interno.hoje() group by g.dia, g.hora order by g.dia, g.hora) linha));
end $$;

create function marcar_academia(p_dia date, p_hora int) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); c condominios; begin
  select * into c from condominios where id = m.condominio_id;
  if p_hora is null or p_hora < c.academia_abre or p_hora >= c.academia_fecha then raise exception 'A academia não abre nesse horário.'; end if;
  if p_dia is null or p_dia < interno.hoje() or p_dia >= interno.hoje() + c.academia_dias then raise exception 'Esse dia não está disponível.'; end if;
  if p_dia = interno.hoje() and p_hora < extract(hour from now() at time zone 'America/Sao_Paulo') then raise exception 'Esse horário já passou.'; end if;
  perform pg_advisory_xact_lock(hashtextextended('academia ' || c.id || ' ' || p_dia || ' ' || p_hora, 0));
  if (select count(*) from academia where condominio_id = c.id and dia = p_dia and hora = p_hora and usuario_id <> m.usuario_id) >= c.academia_vagas then
    raise exception 'Esse horário acabou de lotar. Escolha outro.'; end if;
  insert into academia (condominio_id, usuario_id, dia, hora) values (c.id, m.usuario_id, p_dia, p_hora)
    on conflict (usuario_id, dia) do update set hora = excluded.hora;
end $$;

create function desmarcar_academia(p_dia date) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  delete from academia where usuario_id = m.usuario_id and dia = p_dia;
end $$;

revoke all on function ver_academia(), marcar_academia(date, int), desmarcar_academia(date) from public, anon, authenticated;
grant execute on function ver_academia(), marcar_academia(date, int), desmarcar_academia(date) to authenticated;
