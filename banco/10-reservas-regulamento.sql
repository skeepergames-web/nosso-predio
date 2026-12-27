-- Reservas pelo regulamento de janeiro de 2025 (item 5) e pela tabela de valores do condomínio.
alter table condominios add column reserva_espacos jsonb not null default
  '[{"n":"Salão gourmet","valor":250,"max":40,"desc":0},{"n":"Churrasqueira","valor":150,"max":60,"desc":50}]'; -- desc: % a menos quando só moradores usam
alter table condominios add column reserva_extras jsonb not null default '[{"n":"Caixa de som","valor":20},{"n":"Pula-pula","valor":80}]';
alter table condominios add column reserva_min_dias int not null default 7;
alter table condominios alter column limite_dias set default 90;
alter table condominios alter column espacos set default array['Salão gourmet','Churrasqueira'];
update condominios set limite_dias = 90, espacos = array['Salão gourmet','Churrasqueira'];

alter table reservas
  add column espacos text[], add column so_moradores boolean not null default false,
  add column extras text[] not null default '{}', add column lona boolean not null default false,
  add column valor_espaco numeric(10,2) not null default 0, add column valor_total numeric(10,2) not null default 0,
  add column criada_em timestamptz not null default now(), add column respondida_em timestamptz, add column respondida_por uuid,
  add column convidados jsonb, add column convidados_n int, add column lista_fotos uuid[] not null default '{}';
update reservas set espaco = 'Salão gourmet' where espaco = 'Salão de festas';
update reservas set espacos = array[espaco];
alter table reservas alter column espacos set not null;

-- O que vai para a cota condominial: o uso do espaço ou a multa.
create table cobrancas (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  reserva_id bigint unique references reservas on delete cascade,
  motivo text not null check (motivo in ('Reserva','Multa')),
  descricao text not null, dia date not null, valor numeric(10,2) not null check (valor > 0),
  criada_em timestamptz not null default now(), cobrada_em timestamptz
);
create index on cobrancas (condominio_id) where cobrada_em is null;
create index on cobrancas (apartamento_id);
alter table cobrancas enable row level security;
revoke all on cobrancas from anon, authenticated;

create function interno.reais(v numeric) returns text language sql immutable as $$ select 'R$ ' || replace(to_char(v, 'FM9999990.00'), '.', ',') $$;
create function interno.do_espaco(e text[]) returns text language sql immutable as $$
  select string_agg(case x when 'Churrasqueira' then 'da churrasqueira' else 'do ' || lower(x) end, ' e ' order by o) from unnest(e) with ordinality t(x, o) $$;

-- Datas do item 5.3: não se reservam pelo app, vão para sorteio.
create function interno.data_especial(d date) returns boolean language plpgsql immutable as $$
declare y int := extract(year from d); a int := y % 19; b int := y / 100; c int := y % 100; h int; l int; m int; pascoa date; begin
  if to_char(d, 'MM-DD') in ('12-24','12-25','12-31','01-01') then return true; end if;
  h := (19*a + b - b/4 - (b - (b+8)/25 + 1)/3 + 15) % 30;
  l := (32 + 2*(b%4) + 2*(c/4) - h - c%4) % 7;
  m := (a + 11*h + 22*l) / 451;
  pascoa := make_date(y, (h + l - 7*m + 114) / 31, (h + l - 7*m + 114) % 31 + 1);
  return d between pascoa - 50 and pascoa - 47;
end $$;

drop function reservar(text[], date);
create function reservar(p_espacos text[], p_dia date, p_so_moradores boolean default false, p_extras text[] default '{}', p_lona boolean default false, p_total numeric default null)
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
  if exists (select 1 from reservas where apartamento_id = m.apartamento_id and espacos && es and dia >= interno.hoje() and situacao <> 'Recusada') then
    raise exception 'Seu apartamento já tem uma reserva desse espaço. Cancele a atual para fazer outra.'; end if;
  insert into reservas (condominio_id, apartamento_id, espaco, espacos, dia, so_moradores, extras, lona, valor_espaco, valor_total)
    values (c.id, m.apartamento_id, array_to_string(es, ' e '), es, p_dia, so, ex, coalesce(p_lona, false), ve, vt);
end $$;

-- Sem custo até 7 dias antes. Depois, 50% do aluguel do espaço. O app mostra a multa e manda o valor de volta para confirmar.
drop function cancelar_reserva(bigint);
create function cancelar_reserva(p_id bigint, p_multa numeric default null) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); r reservas; multa numeric := 0; minimo int; begin
  select * into r from reservas where id = p_id and apartamento_id = m.apartamento_id and dia >= interno.hoje() and situacao <> 'Recusada' for update;
  if r.id is null then raise exception 'Reserva não encontrada.'; end if;
  select reserva_min_dias into minimo from condominios where id = m.condominio_id;
  if r.situacao = 'Aprovada' and r.dia < interno.hoje() + minimo then multa := round(r.valor_espaco * 0.5, 2); end if;
  if multa > 0 and p_multa is distinct from multa then
    raise exception 'Cancelar agora tem multa de %. Feche e abra de novo para confirmar.', interno.reais(multa); end if;
  delete from fotos where id = any(r.lista_fotos);
  delete from reservas where id = r.id;
  if multa > 0 then
    insert into cobrancas (condominio_id, apartamento_id, motivo, descricao, dia, valor) values (r.condominio_id, r.apartamento_id, 'Multa', 'Cancelamento ' || interno.do_espaco(r.espacos), r.dia, multa);
    perform interno.avisa(r.condominio_id, r.apartamento_id, 'Reserva cancelada com multa', 'A multa de ' || interno.reais(multa) || ' pelo cancelamento ' || interno.do_espaco(r.espacos) || ' vai na cota do condomínio.', 'reservas');
  end if;
end $$;

-- A aprovação da administração vale no lugar do termo assinado. Fica gravado quem aprovou e quando.
create or replace function responder_reserva(p_id bigint, p_aprovar boolean) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); r reservas; begin
  update reservas set situacao = case when p_aprovar then 'Aprovada' else 'Recusada' end, respondida_em = now(), respondida_por = auth.uid()
    where id = p_id and condominio_id = m.condominio_id and situacao = 'Aguardando' returning * into r;
  if r.id is null then raise exception 'Essa reserva já foi respondida ou cancelada.'; end if;
  if p_aprovar and r.valor_total > 0 then
    insert into cobrancas (condominio_id, apartamento_id, reserva_id, motivo, descricao, dia, valor) values (r.condominio_id, r.apartamento_id, r.id, 'Reserva',
      'Uso ' || interno.do_espaco(r.espacos) || case when r.so_moradores then ', só moradores' else '' end || case when cardinality(r.extras) > 0 then ', com ' || lower(array_to_string(r.extras, ' e ')) else '' end, r.dia, r.valor_total);
  end if;
  if not p_aprovar then
    delete from fotos where id = any(r.lista_fotos);
    update reservas set convidados = null, convidados_n = null, lista_fotos = '{}' where id = r.id;
  end if;
  perform interno.avisa(r.condominio_id, r.apartamento_id, case when p_aprovar then 'Reserva aprovada' else 'Reserva não aprovada' end,
    'A administração do condomínio ' || case when p_aprovar then 'aprovou' else 'não aprovou' end || ' sua reserva ' || interno.do_espaco(r.espacos) || ' para ' || interno.dia_longo(r.dia) || '.' ||
    case when p_aprovar and r.valor_total > 0 then ' O valor de ' || interno.reais(r.valor_total) || ' vai na cota do condomínio.' else '' end ||
    case when p_aprovar and not r.so_moradores and r.convidados_n is null and r.dia - 2 >= interno.hoje() then ' Envie a lista de convidados até ' || to_char(r.dia - 2, 'DD/MM') || '.' else '' end, 'reservas');
end $$;

-- Lista de convidados: nomes escritos no app, foto ou páginas do PDF. p_fotos nulo mantém os arquivos que já estavam.
create function enviar_lista(p_id bigint, p_convidados jsonb, p_quantidade int, p_fotos text[]) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); r reservas; q jsonb; n int; total int; maximo int; novas uuid[]; f text; begin
  select * into r from reservas where id = p_id and apartamento_id = m.apartamento_id and situacao <> 'Recusada' for update;
  if r.id is null then raise exception 'Reserva não encontrada.'; end if;
  if r.so_moradores then raise exception 'Essa reserva é só para moradores. Não precisa de lista.'; end if;
  if r.dia - 2 < interno.hoje() then raise exception 'O prazo da lista já passou. Fale com a administração.'; end if;
  if jsonb_typeof(coalesce(p_convidados, '[]')) <> 'array' or jsonb_array_length(coalesce(p_convidados, '[]')) > 300 then raise exception 'Confira a lista de convidados.'; end if;
  select jsonb_agg(jsonb_build_object('n', interno.texto(x->>'n', 60, 'Há um convidado sem nome.'), 'c', coalesce((x->>'c')::boolean, false), 'ok', false) order by o),
    count(*) filter (where not coalesce((x->>'c')::boolean, false)), count(*) into q, n, total from jsonb_array_elements(coalesce(p_convidados, '[]')) with ordinality t(x, o);
  novas := r.lista_fotos;
  if p_fotos is not null then
    if cardinality(p_fotos) > 5 then raise exception 'Envie até 5 páginas.'; end if;
    delete from fotos where id = any(r.lista_fotos);
    novas := '{}';
    foreach f in array p_fotos loop novas := array_append(novas, interno.guarda_foto(m, f)); end loop;
    novas := array_remove(novas, null);
  end if;
  if total = 0 then
    if cardinality(novas) = 0 then raise exception 'Escreva os nomes ou envie o arquivo da lista.'; end if;
    if p_quantidade is null or p_quantidade < 0 then raise exception 'Diga quantos convidados estão na lista.'; end if;
    n := p_quantidade;
  end if;
  select sum((x->>'max')::int) into maximo from condominios c, jsonb_array_elements(c.reserva_espacos) x where c.id = r.condominio_id and x->>'n' = any(r.espacos);
  if n > maximo then raise exception 'O limite é de % convidados, sem contar crianças até 10 anos.', maximo; end if;
  update reservas set convidados = q, convidados_n = n, lista_fotos = novas where id = r.id;
end $$;

create function marcar_convidado(p_id bigint, p_posicao int, p_chegou boolean) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); begin
  update reservas set convidados = jsonb_set(convidados, array[p_posicao::text, 'ok'], to_jsonb(coalesce(p_chegou, false)))
    where id = p_id and condominio_id = m.condominio_id and p_posicao >= 0 and p_posicao < jsonb_array_length(convidados);
  if not found then raise exception 'A lista mudou. Abra de novo.'; end if;
end $$;

create function mudar_valor(p_nome text, p_valor numeric) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); begin
  if p_valor is null or p_valor < 0 or p_valor > 10000 then raise exception 'Confira o valor.'; end if;
  update condominios c set
    reserva_espacos = (select jsonb_agg(case when x->>'n' = p_nome then x || jsonb_build_object('valor', round(p_valor, 2)) else x end order by o) from jsonb_array_elements(c.reserva_espacos) with ordinality t(x, o)),
    reserva_extras = (select jsonb_agg(case when x->>'n' = p_nome then x || jsonb_build_object('valor', round(p_valor, 2)) else x end order by o) from jsonb_array_elements(c.reserva_extras) with ordinality t(x, o))
    where id = m.condominio_id;
end $$;

create function marcar_cobrada(p_id bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); begin
  update cobrancas set cobrada_em = now() where id = p_id and condominio_id = m.condominio_id and cobrada_em is null;
  if not found then raise exception 'Essa cobrança já foi marcada.'; end if;
end $$;

-- O morador vê que o dia está ocupado, mas não por quem.
create function ver_reservas() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; c condominios; a boolean; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then return null; end if;
  a := m.papel = 'adm';
  select * into c from condominios where id = m.condominio_id;
  return json_build_object('espacos', c.reserva_espacos, 'extras', c.reserva_extras, 'min', c.reserva_min_dias, 'max', c.limite_dias,
    'res', (select coalesce(json_agg(case when a or r.apartamento_id = m.apartamento_id then
        json_build_object('id', r.id, 'u', p.nome, 'e', r.espacos, 'd', r.dia, 's', r.situacao, 'so', r.so_moradores, 'x', r.extras, 'lona', r.lona, 've', r.valor_espaco, 'vt', r.valor_total, 'q', r.convidados, 'qn', r.convidados_n, 'f', r.lista_fotos)
        else json_build_object('e', r.espacos, 'd', r.dia, 's', r.situacao) end order by r.dia, r.id), '[]')
      from reservas r join apartamentos p on p.id = r.apartamento_id
      where r.condominio_id = c.id and r.dia >= interno.hoje() and (a or r.apartamento_id = m.apartamento_id or r.situacao <> 'Recusada')),
    'cob', (select coalesce(json_agg(linha), '[]') from (select k.id, p.nome u, k.motivo t, k.descricao x, k.dia d, k.valor v from cobrancas k join apartamentos p on p.id = k.apartamento_id
      where k.condominio_id = c.id and k.cobrada_em is null and (a or k.apartamento_id = m.apartamento_id) and (k.motivo = 'Multa' or k.dia <= interno.hoje()) order by k.dia, k.id) linha));
end $$;

do $$ declare f text; begin
  foreach f in array array['reservar(text[],date,boolean,text[],boolean,numeric)','cancelar_reserva(bigint,numeric)','enviar_lista(bigint,jsonb,int,text[])','marcar_convidado(bigint,int,boolean)','mudar_valor(text,numeric)','marcar_cobrada(bigint)','ver_reservas()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
revoke all on function interno.reais(numeric), interno.do_espaco(text[]), interno.data_especial(date) from public;
