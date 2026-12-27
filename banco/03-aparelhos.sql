-- Academia: 3 vagas por hora, e cada pessoa escolhe o aparelho que vai usar.
-- "q" é quantos aparelhos iguais existem.
alter table condominios alter column academia_vagas set default 3;
update condominios set academia_vagas = 3;
alter table condominios add column academia_aparelhos jsonb not null
  default '[{"n":"Esteira","q":1},{"n":"Bicicleta","q":1},{"n":"Halteres","q":1},{"n":"Estação de musculação","q":1},{"n":"Bola de pilates","q":1}]';
delete from academia;
alter table academia add column aparelho text not null;

create or replace function ver_academia() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; c condominios; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then return null; end if;
  select * into c from condominios where id = m.condominio_id;
  return json_build_object('abre', c.academia_abre, 'fecha', c.academia_fecha, 'vagas', c.academia_vagas, 'dias', c.academia_dias, 'aparelhos', c.academia_aparelhos,
    'marcados', (select coalesce(json_agg(linha),'[]') from (select g.dia d, g.hora h, count(*)::int n, bool_or(g.usuario_id = m.usuario_id) meu,
      max(g.aparelho) filter (where g.usuario_id = m.usuario_id) ma, json_agg(g.aparelho order by g.aparelho) ap,
      case when m.papel = 'adm' then json_agg(json_build_object('n', p.nome, 'u', a.nome, 'a', g.aparelho) order by p.nome) end quem
      from academia g join perfis p on p.id = g.usuario_id join membros b on b.usuario_id = g.usuario_id left join apartamentos a on a.id = b.apartamento_id
      where g.condominio_id = c.id and g.dia >= interno.hoje() group by g.dia, g.hora order by g.dia, g.hora) linha));
end $$;

drop function marcar_academia(date, int);
create function marcar_academia(p_dia date, p_hora int, p_aparelho text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); c condominios; tem int; begin
  select * into c from condominios where id = m.condominio_id;
  if p_hora is null or p_hora < c.academia_abre or p_hora >= c.academia_fecha then raise exception 'A academia não abre nesse horário.'; end if;
  if p_dia is null or p_dia < interno.hoje() or p_dia >= interno.hoje() + c.academia_dias then raise exception 'Esse dia não está disponível.'; end if;
  if p_dia = interno.hoje() and p_hora < extract(hour from now() at time zone 'America/Sao_Paulo') then raise exception 'Esse horário já passou.'; end if;
  select (x->>'q')::int into tem from jsonb_array_elements(c.academia_aparelhos) x where x->>'n' = p_aparelho;
  if tem is null then raise exception 'Escolha um aparelho.'; end if;
  perform pg_advisory_xact_lock(hashtextextended('academia ' || c.id || ' ' || p_dia || ' ' || p_hora, 0));
  if (select count(*) from academia where condominio_id = c.id and dia = p_dia and hora = p_hora and usuario_id <> m.usuario_id) >= c.academia_vagas then
    raise exception 'Esse horário acabou de lotar. Escolha outro.'; end if;
  if (select count(*) from academia where condominio_id = c.id and dia = p_dia and hora = p_hora and usuario_id <> m.usuario_id and aparelho = p_aparelho) >= tem then
    raise exception 'Alguém acabou de escolher esse aparelho. Escolha outro.'; end if;
  insert into academia (condominio_id, usuario_id, dia, hora, aparelho) values (c.id, m.usuario_id, p_dia, p_hora, p_aparelho)
    on conflict (usuario_id, dia) do update set hora = excluded.hora, aparelho = excluded.aparelho;
end $$;
revoke all on function marcar_academia(date, int, text) from public, anon, authenticated;
grant execute on function marcar_academia(date, int, text) to authenticated;
