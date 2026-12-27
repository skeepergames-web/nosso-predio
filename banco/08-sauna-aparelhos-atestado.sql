-- 1) Atestado: sempre 12 meses, ninguém muda.
update atestados set meses = 12;
create or replace function enviar_atestado(p_carteirinha bigint, p_nome text, p_data date, p_meses int, p_foto text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); k bigint; n text; velha uuid; begin
  if p_data is null or p_data > interno.hoje() then raise exception 'Confira a data do atestado.'; end if;
  if p_data + interval '12 months' < interno.hoje() then raise exception 'Esse atestado já venceu. Envie um mais novo.'; end if;
  if coalesce(p_foto,'') = '' then raise exception 'Envie a foto do atestado.'; end if;
  if p_carteirinha is null then
    loop n := (10000 + floor(random()*90000))::int::text; exit when not exists (select 1 from carteirinhas where condominio_id = m.condominio_id and numero = n); end loop;
    insert into carteirinhas (condominio_id, apartamento_id, nome, numero) values (m.condominio_id, m.apartamento_id, interno.texto(p_nome,60,'Escreva o nome da pessoa.'), n) returning id into k;
  else
    select id into k from carteirinhas where id = p_carteirinha and apartamento_id = m.apartamento_id;
    if k is null then raise exception 'Carteirinha não encontrada.'; end if;
  end if;
  select foto_id into velha from atestados where carteirinha_id = k;
  insert into atestados (carteirinha_id, data_atestado, meses, foto_id) values (k, p_data, 12, interno.guarda_foto(m, p_foto))
    on conflict (carteirinha_id) do update set data_atestado = excluded.data_atestado, meses = 12, foto_id = excluded.foto_id, situacao = 'Em análise';
  delete from fotos where id = velha;
end $$;

create or replace function liberar_atestado(p_carteirinha bigint, p_meses int) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); k carteirinhas; t atestados; ate date; begin
  select * into k from carteirinhas where id = p_carteirinha and condominio_id = m.condominio_id;
  delete from atestados where carteirinha_id = k.id and situacao = 'Em análise' and data_atestado + interval '12 months' >= interno.hoje() returning * into t;
  if t.carteirinha_id is null then raise exception 'Atestado vencido ou já respondido.'; end if;
  delete from fotos where id = t.foto_id;
  ate := greatest(k.vale_ate, (t.data_atestado + interval '12 months')::date);
  update carteirinhas set vale_ate = ate where id = k.id;
  perform interno.avisa(k.condominio_id, k.apartamento_id, 'Piscina liberada', 'A administração do condomínio aprovou o atestado de ' || k.nome || '. A carteirinha vale até ' || to_char(ate,'DD/MM/YYYY') || '.', 'piscina');
end $$;

-- 2) Sauna: marcação separada da academia, com as próprias vagas.
alter table condominios add column sauna_vagas int not null default 3 check (sauna_vagas between 0 and 200);
alter table academia add column lugar text not null default 'Academia' check (lugar in ('Academia','Sauna'));
alter table academia drop constraint academia_usuario_id_dia_key;
alter table academia add constraint academia_uma_por_dia unique (usuario_id, dia, lugar);

-- 3) Duas esteiras, e a ADM muda a quantidade de cada aparelho.
alter table condominios alter column academia_aparelhos set default
  '[{"n":"Esteira","q":2},{"n":"Bicicleta","q":1},{"n":"Halteres","q":1},{"n":"Estação de musculação","q":1}]';
update condominios set academia_aparelhos = default;

create function interno.marcados(m public.membros, p_lugar text) returns json language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(json_agg(linha),'[]') from (select g.dia d, g.hora h, count(*)::int n, bool_or(g.usuario_id = m.usuario_id) meu,
    max(g.aparelho) filter (where g.usuario_id = m.usuario_id) ma, json_agg(g.aparelho order by g.aparelho) ap,
    case when m.papel = 'adm' then json_agg(json_build_object('n', p.nome, 'u', a.nome, 'a', g.aparelho) order by p.nome) end quem
    from academia g join perfis p on p.id = g.usuario_id join membros b on b.usuario_id = g.usuario_id left join apartamentos a on a.id = b.apartamento_id
    where g.condominio_id = m.condominio_id and g.lugar = p_lugar and g.dia >= interno.hoje() group by g.dia, g.hora order by g.dia, g.hora) linha $$;

create or replace function ver_academia() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; c condominios; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then return null; end if;
  select * into c from condominios where id = m.condominio_id;
  return json_build_object('abre', c.academia_abre, 'fecha', c.academia_fecha, 'vagas', c.academia_vagas, 'dias', c.academia_dias, 'aparelhos', c.academia_aparelhos,
    'marcados', interno.marcados(m, 'Academia'), 'sauna', json_build_object('vagas', c.sauna_vagas, 'marcados', interno.marcados(m, 'Sauna')));
end $$;

create or replace function marcar_academia(p_dia date, p_hora int, p_aparelho text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); c condominios; tem int; l text := case when p_aparelho = 'Sauna' then 'Sauna' else 'Academia' end; begin
  select * into c from condominios where id = m.condominio_id for share;
  if p_hora is null or p_hora < c.academia_abre or p_hora >= c.academia_fecha then raise exception 'Não abre nesse horário.'; end if;
  if p_dia is null or p_dia < interno.hoje() or p_dia >= interno.hoje() + c.academia_dias then raise exception 'Esse dia não está disponível.'; end if;
  if p_dia = interno.hoje() and p_hora < extract(hour from now() at time zone 'America/Sao_Paulo') then raise exception 'Esse horário já passou.'; end if;
  if l = 'Academia' then
    select (x->>'q')::int into tem from jsonb_array_elements(c.academia_aparelhos) x where x->>'n' = p_aparelho;
    if tem is null then raise exception 'Escolha um aparelho.'; end if;
    if tem = 0 then raise exception 'Esse aparelho está fora de uso. Escolha outro.'; end if;
  end if;
  if exists (select 1 from academia where usuario_id = m.usuario_id and dia = p_dia and hora = p_hora and lugar <> l) then
    raise exception 'Você já marcou % nessa hora. Escolha outro horário.', case l when 'Sauna' then 'a academia' else 'a sauna' end; end if;
  perform pg_advisory_xact_lock(hashtextextended(l || ' ' || c.id || ' ' || p_dia || ' ' || p_hora, 0));
  if (select count(*) from academia where condominio_id = c.id and lugar = l and dia = p_dia and hora = p_hora and usuario_id <> m.usuario_id) >= (case l when 'Sauna' then c.sauna_vagas else c.academia_vagas end) then
    raise exception 'Esse horário acabou de lotar. Escolha outro.'; end if;
  if l = 'Academia' and (select count(*) from academia where condominio_id = c.id and lugar = l and dia = p_dia and hora = p_hora and usuario_id <> m.usuario_id and aparelho = p_aparelho) >= tem then
    raise exception 'Alguém acabou de escolher esse aparelho. Escolha outro.'; end if;
  insert into academia (condominio_id, usuario_id, dia, hora, aparelho, lugar) values (c.id, m.usuario_id, p_dia, p_hora, p_aparelho, l)
    on conflict (usuario_id, dia, lugar) do update set hora = excluded.hora, aparelho = excluded.aparelho;
end $$;

create or replace function desmarcar_academia(p_dia date) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  delete from academia where usuario_id = m.usuario_id and dia = p_dia and lugar = 'Academia';
end $$;
create function desmarcar_sauna(p_dia date) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  delete from academia where usuario_id = m.usuario_id and dia = p_dia and lugar = 'Sauna';
end $$;

-- Quem marcou por último e ficar sem aparelho perde o horário e é avisado.
create function mudar_aparelho(p_nome text, p_quantidade int) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); x record; begin
  if p_quantidade is null or p_quantidade not between 0 and 20 then raise exception 'Quantidade inválida.'; end if;
  perform 1 from condominios where id = m.condominio_id for update;
  update condominios set academia_aparelhos = (select jsonb_agg(case when a->>'n' = p_nome then jsonb_set(a, '{q}', to_jsonb(p_quantidade)) else a end order by i)
    from jsonb_array_elements(academia_aparelhos) with ordinality t(a, i))
    where id = m.condominio_id and academia_aparelhos @> jsonb_build_array(jsonb_build_object('n', p_nome));
  if not found then raise exception 'Aparelho não encontrado.'; end if;
  for x in delete from academia g using (select id, row_number() over (partition by dia, hora order by id) pos from academia
      where condominio_id = m.condominio_id and aparelho = p_nome and (dia > interno.hoje() or dia = interno.hoje() and hora >= extract(hour from now() at time zone 'America/Sao_Paulo'))) s,
      membros b where g.id = s.id and s.pos > p_quantidade and b.usuario_id = g.usuario_id returning b.apartamento_id ap, g.hora h, g.usuario_id u loop
    perform interno.avisa(m.condominio_id, x.ap, 'Horário da academia cancelado', p_nome || ' está fora de uso. ' ||
      (select nome from perfis where id = x.u) || ' perdeu o horário das ' || x.h || 'h às ' || x.h + 1 || 'h. Marque com outro aparelho.', 'academia');
  end loop;
end $$;

revoke all on function interno.marcados(public.membros, text), desmarcar_sauna(date), mudar_aparelho(text, int) from public, anon, authenticated;
grant execute on function desmarcar_sauna(date), mudar_aparelho(text, int) to authenticated;
