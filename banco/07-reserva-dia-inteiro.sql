-- Reserva sem horário: vale o dia inteiro. Quem reserva um espaço pode pegar o outro no mesmo dia,
-- mas os outros apartamentos não reservam nenhum espaço nesse dia.
drop function public.estado();
alter function interno.estado() set schema public;
revoke all on function public.estado() from public, anon, authenticated;
grant execute on function public.estado() to authenticated;
alter table condominios drop column reserva_dia_inteiro;
alter table reservas alter column horario set default 'Dia inteiro';

drop function reservar(text, date, text);
create function reservar(p_espacos text[], p_dia date) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); c condominios; e text; begin
  select * into c from condominios where id = m.condominio_id;
  if coalesce(cardinality(p_espacos), 0) = 0 or not coalesce(p_espacos <@ c.espacos, false) then raise exception 'Escolha o espaço.'; end if;
  if p_dia is null or p_dia <= interno.hoje() or p_dia > interno.hoje() + c.limite_dias then raise exception 'Esse dia não está disponível.'; end if;
  perform pg_advisory_xact_lock(hashtextextended('reserva ' || c.id, 0));
  if exists (select 1 from reservas where condominio_id = c.id and dia = p_dia and apartamento_id <> m.apartamento_id and situacao <> 'Recusada') then
    raise exception 'Alguém acabou de reservar esse dia. Escolha outro.'; end if;
  foreach e in array p_espacos loop
    if exists (select 1 from reservas where apartamento_id = m.apartamento_id and espaco = e and dia >= interno.hoje() and situacao <> 'Recusada') then
      raise exception 'Seu apartamento já tem uma reserva desse espaço. Cancele a atual para fazer outra.'; end if;
    insert into reservas (condominio_id, apartamento_id, espaco, dia) values (c.id, m.apartamento_id, e, p_dia);
  end loop;
end $$;
revoke all on function reservar(text[], date) from public, anon, authenticated;
grant execute on function reservar(text[], date) to authenticated;

create or replace function responder_reserva(p_id bigint, p_aprovar boolean) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); r reservas; begin
  update reservas set situacao = case when p_aprovar then 'Aprovada' else 'Recusada' end
    where id = p_id and condominio_id = m.condominio_id and situacao = 'Aguardando' returning * into r;
  if r.id is null then raise exception 'Essa reserva já foi respondida ou cancelada.'; end if;
  perform interno.avisa(r.condominio_id, r.apartamento_id, case when p_aprovar then 'Reserva aprovada' else 'Reserva não aprovada' end,
    'A administração do condomínio ' || case when p_aprovar then 'aprovou' else 'não aprovou' end || ' sua reserva ' ||
    case r.espaco when 'Salão de festas' then 'do salão de festas' when 'Churrasqueira' then 'da churrasqueira' else 'de ' || r.espaco end ||
    ' para ' || interno.dia_longo(r.dia) || '.', 'reservas');
end $$;
