-- Leitura da etiqueta pela câmera: o código de rastreio evita registrar o mesmo pacote duas vezes.
alter table encomendas add column rastreio text;
create index on encomendas (condominio_id, rastreio) where rastreio is not null and entregue_em is null;

drop function interno.guarda_encomenda(bigint, bigint, text);
create function interno.guarda_encomenda(p_condo bigint, p_ap bigint, p_desc text, p_rastreio text default null) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare r text := nullif(left(upper(regexp_replace(coalesce(p_rastreio, ''), '[^A-Za-z0-9]', '', 'g')), 60), ''); u text; begin
  if r is not null then
    perform pg_advisory_xact_lock(hashtextextended('rastreio ' || p_condo || ' ' || r, 0));
    select a.nome into u from encomendas e join apartamentos a on a.id = e.apartamento_id where e.condominio_id = p_condo and e.rastreio = r and e.entregue_em is null limit 1;
    if u is not null then raise exception 'Esse pacote já foi registrado para o apto %.', u; end if;
  end if;
  insert into encomendas (condominio_id, apartamento_id, descricao, codigo, rastreio) values (p_condo, p_ap, p_desc, (1000 + floor(random()*9000))::int::text, r);
  perform interno.avisa(p_condo, p_ap, 'Chegou uma encomenda', p_desc || ' na portaria. Abra o app para ver o código de retirada.', 'portaria');
end $$;
revoke all on function interno.guarda_encomenda(bigint, bigint, text, text) from public;

drop function registrar_encomenda(bigint, text);
create function registrar_encomenda(p_apartamento bigint, p_descricao text, p_rastreio text default null) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem_de(array['adm','porteiro']); begin
  if not exists (select 1 from apartamentos where id = p_apartamento and condominio_id = m.condominio_id) then raise exception 'Apartamento não encontrado.'; end if;
  perform interno.guarda_encomenda(m.condominio_id, p_apartamento, interno.texto(p_descricao,60,'Diga o que chegou.'), p_rastreio);
end $$;
drop function receber_esperada(bigint, boolean);
create function receber_esperada(p_id bigint, p_morador_retirou boolean, p_rastreio text default null) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem_de(array['adm','porteiro']); e encomendas_esperadas; begin
  delete from encomendas_esperadas where id = p_id and condominio_id = m.condominio_id returning * into e;
  if e.id is null then raise exception 'Essa encomenda já foi recebida.'; end if;
  if p_morador_retirou then perform interno.avisa(e.condominio_id, e.apartamento_id, 'Encomenda retirada', 'Você retirou na portaria: ' || e.descricao || '.', 'portaria');
  else perform interno.guarda_encomenda(e.condominio_id, e.apartamento_id, e.descricao, p_rastreio); end if;
end $$;
revoke all on function registrar_encomenda(bigint, text, text), receber_esperada(bigint, boolean, text) from public, anon, authenticated;
grant execute on function registrar_encomenda(bigint, text, text), receber_esperada(bigint, boolean, text) to authenticated;

-- O porteiro passa a receber o nome dos moradores de cada apartamento, para o app achar o dono da etiqueta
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
      'apts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'u', a.nome, 'm', (select coalesce(jsonb_agg(jsonb_build_object('n', f.nome) order by f.nome), '[]') from membros b join perfis f on f.id = b.usuario_id where b.apartamento_id = a.id and b.papel = 'morador'))), '[]') from apartamentos a where a.condominio_id = m.condominio_id),
      'enc', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'u', a.nome, 'x', n.descricao, 'q', n.chegou_em) order by n.id desc), '[]') from encomendas n join apartamentos a on a.id = n.apartamento_id where n.condominio_id = m.condominio_id and n.entregue_em is null),
      'esp', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'u', a.nome, 'x', n.descricao, 'd', n.dia, 'cod', n.codigo_entrega, 'casa', n.em_casa) order by n.dia, n.id), '[]') from encomendas_esperadas n join apartamentos a on a.id = n.apartamento_id where n.condominio_id = m.condominio_id));
  elsif m.papel = 'guardiao' then
    e := e || jsonb_build_object('avisos', '[]'::jsonb, 'res', '[]'::jsonb,
      'pis', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'u', a.nome, 'x', k.nome, 'c', k.numero, 'd', k.vale_ate, 'pedido', t.situacao, 'dt', t.data_atestado, 'val', t.meses, 'f', t.foto_id) order by k.nome), '[]')
        from carteirinhas k join apartamentos a on a.id = k.apartamento_id left join atestados t on t.carteirinha_id = k.id where k.condominio_id = m.condominio_id));
  end if;
  return e::json;
end $$;
