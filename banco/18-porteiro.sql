-- Porteiro também cuida das visitas (com foto) e consulta os carros por apartamento.
alter table visitas add column foto_id uuid references fotos on delete set null;
alter table carros add column usuario_id uuid references auth.users on delete set null; -- quem cadastrou

drop function liberar_visita(text, text, date);
create function liberar_visita(p_nome text, p_tipo text, p_dia date, p_foto text default null) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  if p_tipo is null or p_tipo not in ('Visita','Diarista','Prestador de serviço','Entrega') then raise exception 'Tipo inválido.'; end if;
  if p_dia is null or p_dia < interno.hoje() or p_dia > interno.hoje() + 60 then raise exception 'Escolha outro dia.'; end if;
  -- foto de visita é dado pessoal de outra pessoa: some 30 dias depois
  delete from fotos where id in (select foto_id from visitas where condominio_id = m.condominio_id and foto_id is not null and dia < interno.hoje() - 30);
  insert into visitas (condominio_id, apartamento_id, nome, tipo, dia, foto_id) values (m.condominio_id, m.apartamento_id, interno.texto(p_nome,60,'Escreva o nome de quem vem.'), p_tipo, p_dia, interno.guarda_foto(m, p_foto));
end $$;
revoke all on function liberar_visita(text, text, date, text) from public, anon, authenticated;
grant execute on function liberar_visita(text, text, date, text) to authenticated;

create or replace function mover_visita(p_id bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem_de(array['adm','porteiro']); x visitas; begin
  update visitas set saiu_em = case when entrou_em is not null then now() end, entrou_em = coalesce(entrou_em, now())
    where id = p_id and condominio_id = m.condominio_id and saiu_em is null returning * into x;
  if x.id is null then raise exception 'Essa visita já saiu.'; end if;
  perform interno.avisa(x.condominio_id, x.apartamento_id, case when x.saiu_em is null then 'Sua visita chegou' else 'Sua visita saiu' end,
    x.nome || case when x.saiu_em is null then ' entrou às ' else ' saiu às ' end || to_char(now() at time zone 'America/Sao_Paulo','HH24:MI') || '.', 'portaria');
end $$;

create or replace function public.estado() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare e jsonb := interno.estado()::jsonb; m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.papel in ('adm','porteiro','morador') then -- visitas, com a foto que o morador mandou
    e := e || jsonb_build_object('vis', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'u', a.nome, 'x', v.nome, 't', v.tipo, 'd', v.dia, 'entrou_em', v.entrou_em, 'saiu_em', v.saiu_em, 'f', v.foto_id) order by v.dia, v.id), '[]')
      from visitas v join apartamentos a on a.id = v.apartamento_id where v.condominio_id = m.condominio_id and v.dia >= interno.hoje() and (m.papel <> 'morador' or v.apartamento_id = m.apartamento_id)));
  end if;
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

create or replace function foto(p_id uuid) returns text language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  return (select imagem from fotos where id = p_id and condominio_id = m.condominio_id and (m.papel = 'adm' or apartamento_id = m.apartamento_id
    or (m.papel = 'guardiao' and exists (select 1 from atestados t where t.foto_id = p_id))
    or (m.papel = 'porteiro' and exists (select 1 from visitas v where v.foto_id = p_id and v.dia >= interno.hoje()))));
end $$;

create or replace function salvar_carro(p_id bigint, p_modelo text, p_ano int, p_placa text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); d text := interno.texto(p_modelo, 40, 'Escreva o modelo do carro.'); l text := upper(regexp_replace(coalesce(p_placa,''), '[^A-Za-z0-9]', '', 'g')); begin
  if p_ano is null or p_ano < 1900 or p_ano > extract(year from interno.hoje()) + 1 then raise exception 'Confira o ano do carro.'; end if;
  if l !~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$' then raise exception 'Confira a placa. Exemplos: ABC1D23 ou ABC1234.'; end if;
  if p_id is null then
    if (select count(*) from carros where apartamento_id = m.apartamento_id) >= 10 then raise exception 'Cada apartamento pode cadastrar até 10 carros.'; end if;
    insert into carros (condominio_id, apartamento_id, modelo, ano, placa, usuario_id) values (m.condominio_id, m.apartamento_id, d, p_ano, l, m.usuario_id);
  else
    update carros set modelo = d, ano = p_ano, placa = l where id = p_id and apartamento_id = m.apartamento_id;
    if not found then raise exception 'Carro não encontrado.'; end if;
  end if;
exception when unique_violation then raise exception 'Essa placa já está cadastrada no condomínio. Fale com a administração.';
end $$;

create or replace function ver_cadastros() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then return null; end if;
  return json_build_object(
    'pets', (select coalesce(json_agg(linha),'[]') from (select p.id, a.nome u, p.nome n, p.raca r, p.porte p from pets p join apartamentos a on a.id = p.apartamento_id
      where p.condominio_id = m.condominio_id and (m.papel = 'adm' or p.apartamento_id = m.apartamento_id) order by a.nome, p.nome) linha),
    'carros', (select coalesce(json_agg(linha),'[]') from (select c.id, a.nome u, c.modelo m, c.ano a, c.placa pl,
      -- quem cadastrou; nos antigos, os moradores do apartamento
      coalesce((select f.nome from perfis f where f.id = c.usuario_id), (select string_agg(f.nome, ', ' order by f.nome) from membros b join perfis f on f.id = b.usuario_id where b.apartamento_id = c.apartamento_id), 'Sem morador ligado') q,
      case when m.papel in ('adm','porteiro') then (select string_agg(f.nome, ', ' order by f.nome) from membros b join perfis f on f.id = b.usuario_id where b.apartamento_id = c.apartamento_id) end mo from carros c join apartamentos a on a.id = c.apartamento_id
      where c.condominio_id = m.condominio_id and (m.papel in ('adm','porteiro') or c.apartamento_id = m.apartamento_id) order by a.nome, c.modelo) linha));
end $$;
