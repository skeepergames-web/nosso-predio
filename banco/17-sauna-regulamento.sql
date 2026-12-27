-- Sauna pelo item 7 do regulamento: terça a domingo, 9h20 às 17h, 4 pessoas, pedida 1 hora antes, preparada pelo guardião.
-- Cada horário começa aos 20 minutos: a "hora 9" é das 9h20 às 10h20. A última, 16h20, termina às 17h.
alter table condominios
  add column sauna_abre int not null default 9, add column sauna_fecha int not null default 17, add column sauna_minuto int not null default 20,
  add column sauna_fechada int[] not null default '{1}',          -- dias da semana sem sauna: 0 domingo, 1 segunda...
  add column sauna_antes int not null default 60;                 -- minutos de antecedência
alter table condominios alter column sauna_vagas set default 4;
update condominios set sauna_vagas = 4;

create table sauna_preparo (
  condominio_id bigint not null references condominios on delete cascade,
  dia date not null, hora int not null,
  situacao text not null check (situacao in ('Preparando','Pronta')),
  por uuid, em timestamptz not null default now(),
  primary key (condominio_id, dia, hora)
);
alter table sauna_preparo enable row level security;
revoke all on sauna_preparo from anon, authenticated;

create function interno.agora() returns timestamp language sql stable as $$ select now() at time zone 'America/Sao_Paulo' $$;
create function interno.faixa_sauna(c public.condominios, h int) returns text language sql immutable as $$
  select h || 'h' || lpad(c.sauna_minuto::text, 2, '0') || ' às ' || case when h + 1 >= c.sauna_fecha then c.sauna_fecha || 'h' else (h + 1) || 'h' || lpad(c.sauna_minuto::text, 2, '0') end $$;

create or replace function marcar_academia(p_dia date, p_hora int, p_aparelho text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); c condominios; tem int; l text := case when p_aparelho = 'Sauna' then 'Sauna' else 'Academia' end; begin
  select * into c from condominios where id = m.condominio_id for share;
  if p_dia is null or p_dia < interno.hoje() or p_dia >= interno.hoje() + c.academia_dias then raise exception 'Esse dia não está disponível.'; end if;
  if l = 'Sauna' then
    if extract(dow from p_dia)::int = any(c.sauna_fechada) then raise exception 'A sauna não abre nesse dia.'; end if;
    if p_hora is null or p_hora < c.sauna_abre or p_hora >= c.sauna_fecha then raise exception 'A sauna não abre nesse horário.'; end if;
    if p_dia + make_interval(hours => p_hora, mins => c.sauna_minuto) < interno.agora() + make_interval(mins => c.sauna_antes) then
      raise exception 'Marque com pelo menos 1 hora de antecedência, para o guardião preparar a sauna.'; end if;
    -- 9h20 às 10h20 pega um pedaço das 9h e um das 10h
    if exists (select 1 from academia where usuario_id = m.usuario_id and dia = p_dia and lugar = 'Academia' and (hora = p_hora or (hora = p_hora + 1 and p_hora + 1 < c.sauna_fecha))) then
      raise exception 'Você já marcou a academia nesse horário. Escolha outro.'; end if;
  else
    if p_hora is null or p_hora < c.academia_abre or p_hora >= c.academia_fecha then raise exception 'Não abre nesse horário.'; end if;
    if p_dia = interno.hoje() and p_hora < extract(hour from interno.agora()) then raise exception 'Esse horário já passou.'; end if;
    select (x->>'q')::int into tem from jsonb_array_elements(c.academia_aparelhos) x where x->>'n' = p_aparelho;
    if tem is null then raise exception 'Escolha um aparelho.'; end if;
    if tem = 0 then raise exception 'Esse aparelho está fora de uso. Escolha outro.'; end if;
    if exists (select 1 from academia where usuario_id = m.usuario_id and dia = p_dia and lugar = 'Sauna' and (hora = p_hora or (hora = p_hora - 1 and p_hora < c.sauna_fecha))) then
      raise exception 'Você já marcou a sauna nesse horário. Escolha outro.'; end if;
  end if;
  perform pg_advisory_xact_lock(hashtextextended(l || ' ' || c.id || ' ' || p_dia || ' ' || p_hora, 0));
  if (select count(*) from academia where condominio_id = c.id and lugar = l and dia = p_dia and hora = p_hora and usuario_id <> m.usuario_id) >= (case l when 'Sauna' then c.sauna_vagas else c.academia_vagas end) then
    raise exception 'Esse horário acabou de lotar. Escolha outro.'; end if;
  if l = 'Academia' and (select count(*) from academia where condominio_id = c.id and lugar = l and dia = p_dia and hora = p_hora and usuario_id <> m.usuario_id and aparelho = p_aparelho) >= tem then
    raise exception 'Alguém acabou de escolher esse aparelho. Escolha outro.'; end if;
  insert into academia (condominio_id, usuario_id, dia, hora, aparelho, lugar) values (c.id, m.usuario_id, p_dia, p_hora, p_aparelho, l)
    on conflict (usuario_id, dia, lugar) do update set hora = excluded.hora, aparelho = excluded.aparelho, condominio_id = excluded.condominio_id;
end $$;

-- O guardião (ou a ADM) avisa que está preparando e, depois, que ficou pronta. Cada apartamento marcado recebe um aviso.
create function preparar_sauna(p_hora int, p_situacao text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem_de(array['guardiao','adm']); c condominios; atual text; x record; begin
  if p_situacao is null or p_situacao not in ('Preparando','Pronta') then raise exception 'Situação inválida.'; end if;
  select * into c from condominios where id = m.condominio_id;
  perform pg_advisory_xact_lock(hashtextextended('preparo ' || c.id, 0));
  if not exists (select 1 from academia where condominio_id = c.id and lugar = 'Sauna' and dia = interno.hoje() and hora = p_hora) then raise exception 'Ninguém está marcado nesse horário.'; end if;
  select situacao into atual from sauna_preparo where condominio_id = c.id and dia = interno.hoje() and hora = p_hora;
  if atual = p_situacao or atual = 'Pronta' then raise exception 'Os moradores já foram avisados.'; end if;
  insert into sauna_preparo (condominio_id, dia, hora, situacao, por) values (c.id, interno.hoje(), p_hora, p_situacao, auth.uid())
    on conflict (condominio_id, dia, hora) do update set situacao = excluded.situacao, por = excluded.por, em = now();
  for x in select distinct b.apartamento_id ap from academia g join membros b on b.usuario_id = g.usuario_id
      where g.condominio_id = c.id and b.condominio_id = c.id and g.lugar = 'Sauna' and g.dia = interno.hoje() and g.hora = p_hora and b.apartamento_id is not null loop
    perform interno.avisa(c.id, x.ap, case p_situacao when 'Pronta' then 'Sua sauna está pronta' else 'Sua sauna está sendo preparada' end,
      case p_situacao when 'Pronta' then 'O guardião já preparou a sauna para o horário das ' else 'O guardião está preparando a sauna para o horário das ' end || interno.faixa_sauna(c, p_hora) || '.', 'sauna');
  end loop;
end $$;

create or replace function ver_academia() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; c condominios; g boolean; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then return null; end if;
  select * into c from condominios where id = m.condominio_id;
  g := m.papel = 'guardiao';
  if g then m.papel := 'adm'; end if; -- o guardião vê quem marcou a sauna; a academia vai vazia
  return json_build_object('abre', c.academia_abre, 'fecha', c.academia_fecha, 'vagas', c.academia_vagas, 'dias', c.academia_dias,
    'aparelhos', case when g then '[]' else c.academia_aparelhos end, 'marcados', case when g then '[]'::json else interno.marcados(m, 'Academia') end,
    'sauna', json_build_object('vagas', c.sauna_vagas, 'abre', c.sauna_abre, 'fecha', c.sauna_fecha, 'min', c.sauna_minuto, 'fechada', c.sauna_fechada, 'antes', c.sauna_antes, 'marcados', interno.marcados(m, 'Sauna'),
      'prep', (select coalesce(json_agg(json_build_object('h', hora, 's', situacao)), '[]') from sauna_preparo where condominio_id = c.id and dia = interno.hoje())));
end $$;

revoke all on function preparar_sauna(int, text) from public, anon, authenticated;
grant execute on function preparar_sauna(int, text) to authenticated;
revoke all on function interno.agora(), interno.faixa_sauna(public.condominios, int) from public;
