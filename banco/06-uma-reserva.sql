-- Reservas: uma de cada espaço por apartamento, e o dia fica fechado para os outros.
alter table condominios add column reserva_dia_inteiro boolean not null default true;

create or replace function reservar(p_espaco text, p_dia date, p_horario text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); c condominios; begin
  select * into c from condominios where id = m.condominio_id;
  if not coalesce(p_espaco = any(c.espacos) and p_horario = any(c.horarios), false) then raise exception 'Espaço ou horário inválido.'; end if;
  if p_dia is null or p_dia <= interno.hoje() or p_dia > interno.hoje() + c.limite_dias then raise exception 'Esse dia não está disponível.'; end if;
  perform pg_advisory_xact_lock(hashtextextended('reserva ' || c.id || ' ' || p_espaco, 0));
  if exists (select 1 from reservas where apartamento_id = m.apartamento_id and espaco = p_espaco and dia >= interno.hoje() and situacao <> 'Recusada') then
    raise exception 'Seu apartamento já tem uma reserva desse espaço. Cancele a atual para fazer outra.'; end if;
  if c.reserva_dia_inteiro and exists (select 1 from reservas where condominio_id = c.id and espaco = p_espaco and dia = p_dia and situacao <> 'Recusada') then
    raise exception 'Alguém acabou de reservar esse dia. Escolha outro.'; end if;
  insert into reservas (condominio_id, apartamento_id, espaco, dia, horario) values (c.id, m.apartamento_id, p_espaco, p_dia, p_horario);
exception when unique_violation then raise exception 'Alguém acabou de reservar esse horário. Escolha outro.';
end $$;

alter function estado() set schema interno;
revoke all on function interno.estado() from public, anon, authenticated;
create function public.estado() returns json language sql stable security definer set search_path = public, pg_temp as $$
  select (interno.estado()::jsonb || jsonb_build_object('dia_inteiro',
    (select c.reserva_dia_inteiro from membros m join condominios c on c.id = m.condominio_id where m.usuario_id = auth.uid())))::json $$;
revoke all on function public.estado() from public, anon, authenticated;
grant execute on function public.estado() to authenticated;
