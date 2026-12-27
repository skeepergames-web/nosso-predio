-- O apartamento pode ter várias reservas do mesmo espaço, em dias diferentes.
create or replace function reservar(p_espacos text[], p_dia date, p_so_moradores boolean default false, p_extras text[] default '{}', p_lona boolean default false, p_total numeric default null)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); c condominios; es text[]; ex text[]; ve numeric; vt numeric; so boolean := coalesce(p_so_moradores, false); begin
  if p_total is null then raise exception 'Atualize o app para reservar.'; end if;
  select * into c from condominios where id = m.condominio_id for share;
  select array_agg(x->>'n' order by o), sum(round((x->>'valor')::numeric * (case when so then 100 - (x->>'desc')::int else 100 end) / 100, 2)) into es, ve
    from jsonb_array_elements(c.reserva_espacos) with ordinality t(x, o) where x->>'n' = any(p_espacos);
  if es is null or not p_espacos <@ es then raise exception 'Escolha o espaço.'; end if;
  if so and not 'Churrasqueira' = any(es) then raise exception 'O desconto para moradores vale só na churrasqueira.'; end if;
  select coalesce(array_agg(x->>'n' order by o), '{}'), ve + coalesce(sum((x->>'valor')::numeric), 0) into ex, vt
    from jsonb_array_elements(c.reserva_extras) with ordinality t(x, o) where x->>'n' = any(coalesce(p_extras, '{}'));
  if not coalesce(p_extras, '{}') <@ ex then raise exception 'Acessório inválido.'; end if;
  if p_dia is null or p_dia < interno.hoje() + c.reserva_min_dias or p_dia > interno.hoje() + c.limite_dias then
    raise exception 'A reserva é feita de % a % dias antes.', c.reserva_min_dias, c.limite_dias; end if;
  if interno.data_especial(p_dia) then raise exception 'Essa data vai para sorteio. Fale com a administração.'; end if;
  if coalesce(p_lona, false) and not 'Churrasqueira' = any(es) then raise exception 'A lona é só para a churrasqueira.'; end if;
  if coalesce(p_lona, false) and p_dia < interno.hoje() + 10 then raise exception 'Lona ou tenda precisa ser avisada 10 dias antes.'; end if;
  if vt <> p_total then raise exception 'O valor mudou para %. Feche e abra a reserva de novo.', interno.reais(vt); end if;
  perform pg_advisory_xact_lock(hashtextextended('reserva ' || c.id, 0));
  if exists (select 1 from reservas where condominio_id = c.id and dia = p_dia and apartamento_id <> m.apartamento_id and situacao <> 'Recusada') then
    raise exception 'Alguém acabou de reservar esse dia. Escolha outro.'; end if;
  if exists (select 1 from reservas where apartamento_id = m.apartamento_id and espacos && es and dia = p_dia and situacao <> 'Recusada') then
    raise exception 'Seu apartamento já reservou esse espaço nesse dia.'; end if;
  insert into reservas (condominio_id, apartamento_id, espaco, espacos, dia, so_moradores, extras, lona, valor_espaco, valor_total)
    values (c.id, m.apartamento_id, array_to_string(es, ' e '), es, p_dia, so, ex, coalesce(p_lona, false), ve, vt);
end $$;
