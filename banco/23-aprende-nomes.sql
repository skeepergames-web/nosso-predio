-- O app aprende com o porteiro: guarda o nome que veio na etiqueta e o apartamento que ele escolheu.
-- Cada nome aponta para um apartamento só; se o porteiro corrigir, vale a última correção. Sem uso por 1 ano, deixa de valer.
create table nomes_etiqueta (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null,
  nome text not null check (length(nome) between 5 and 60),
  usado_em date not null default interno.hoje(),
  unique (condominio_id, nome),
  constraint nomes_etiqueta_mesmo_predio foreign key (apartamento_id, condominio_id) references apartamentos (id, condominio_id) on delete cascade
);
create index on nomes_etiqueta (apartamento_id);
alter table nomes_etiqueta enable row level security;
revoke all on nomes_etiqueta from public, anon, authenticated;

create function aprender_nome(p_apartamento bigint, p_nome text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem_de(array['porteiro']); n text := lower(btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g'))); begin
  if not exists (select 1 from apartamentos where id = p_apartamento and condominio_id = m.condominio_id) then raise exception 'Apartamento não encontrado.'; end if;
  if length(n) not between 5 and 60 or n !~ '^[^0-9<>]+ [^0-9<>]+$' then return; end if;
  -- morador cadastrado já é reconhecido pelo cadastro; não pode virar nome de outro apartamento
  if exists (select 1 from membros b join perfis f on f.id = b.usuario_id where b.condominio_id = m.condominio_id and lower(btrim(f.nome)) = n) then return; end if;
  insert into nomes_etiqueta (condominio_id, apartamento_id, nome) values (m.condominio_id, p_apartamento, n)
    on conflict (condominio_id, nome) do update set apartamento_id = excluded.apartamento_id, usado_em = excluded.usado_em;
  delete from nomes_etiqueta where id in (select id from nomes_etiqueta where apartamento_id = p_apartamento order by usado_em desc, id desc offset 20);
end $$;
revoke all on function aprender_nome(bigint, text) from public, anon, authenticated;
grant execute on function aprender_nome(bigint, text) to authenticated;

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
      'apts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'u', a.nome, 'm', (select coalesce(jsonb_agg(jsonb_build_object('n', f.nome) order by f.nome), '[]') from membros b join perfis f on f.id = b.usuario_id where b.apartamento_id = a.id and b.papel = 'morador'),
        'ap', (select coalesce(jsonb_agg(t.nome), '[]') from nomes_etiqueta t where t.apartamento_id = a.id and t.usado_em > interno.hoje() - 365))), '[]') from apartamentos a where a.condominio_id = m.condominio_id),
      'enc', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'u', a.nome, 'x', n.descricao, 'q', n.chegou_em) order by n.id desc), '[]') from encomendas n join apartamentos a on a.id = n.apartamento_id where n.condominio_id = m.condominio_id and n.entregue_em is null),
      'esp', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'u', a.nome, 'x', n.descricao, 'd', n.dia, 'cod', n.codigo_entrega, 'casa', n.em_casa) order by n.dia, n.id), '[]') from encomendas_esperadas n join apartamentos a on a.id = n.apartamento_id where n.condominio_id = m.condominio_id));
  elsif m.papel = 'guardiao' then
    e := e || jsonb_build_object('avisos', '[]'::jsonb, 'res', '[]'::jsonb,
      'pis', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'u', a.nome, 'x', k.nome, 'c', k.numero, 'd', k.vale_ate, 'pedido', t.situacao, 'dt', t.data_atestado, 'val', t.meses, 'f', t.foto_id) order by k.nome), '[]')
        from carteirinhas k join apartamentos a on a.id = k.apartamento_id left join atestados t on t.carteirinha_id = k.id where k.condominio_id = m.condominio_id));
  end if;
  return e::json;
end $$;
