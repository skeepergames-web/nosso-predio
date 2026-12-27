-- Avisos no celular com o app fechado: o banco põe na fila, a função "avisar" (Edge Function) entrega pelo Firebase.
create table aparelhos (
  token text primary key check (length(token) between 20 and 500),
  usuario_id uuid not null references auth.users on delete cascade,
  visto_em timestamptz not null default now()
);
create index on aparelhos (usuario_id);
create table push_fila (
  id bigint generated always as identity primary key,
  usuario_id uuid not null references auth.users on delete cascade,
  titulo text not null, texto text not null, aba text not null, grupo text not null default '',
  criada_em timestamptz not null default now()
);
alter table aparelhos enable row level security; alter table push_fila enable row level security;
revoke all on aparelhos, push_fila from anon, authenticated;

-- O celular é de quem entrou por último nele.
create function registrar_aparelho(p_token text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Entre na sua conta.'; end if;
  insert into aparelhos (token, usuario_id) values (p_token, auth.uid()) on conflict (token) do update set usuario_id = excluded.usuario_id, visto_em = now();
  delete from aparelhos where token in (select token from aparelhos where usuario_id = auth.uid() order by visto_em desc offset 10);
end $$;
create function esquecer_aparelho(p_token text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin delete from aparelhos where token = p_token and usuario_id = auth.uid(); end $$;

-- Só a Edge Function usa estas duas.
create function push_pegar() returns json language plpgsql security definer set search_path = public, pg_temp as $$
declare r json; begin
  with f as (delete from push_fila where id in (select id from push_fila order by id limit 200 for update skip locked) returning *)
  select coalesce(json_agg(json_build_object('token', a.token, 'titulo', f.titulo, 'texto', f.texto, 'aba', f.aba, 'grupo', f.grupo) order by f.id), '[]') into r
    from f join aparelhos a on a.usuario_id = f.usuario_id where f.criada_em > now() - interval '6 hours';
  return r;
end $$;
create function push_sumiu(p_tokens text[]) returns void language sql security definer set search_path = public, pg_temp as $$ delete from aparelhos where token = any(p_tokens) $$;

create function interno.fila(p_usuario uuid, p_titulo text, p_texto text, p_aba text, p_grupo text) returns void language sql security definer set search_path = public, pg_temp as $$
  insert into push_fila (usuario_id, titulo, texto, aba, grupo) select p_usuario, p_titulo, p_texto, p_aba, p_grupo where exists (select 1 from aparelhos where usuario_id = p_usuario)
    and (p_grupo = '' or not exists (select 1 from push_fila where usuario_id = p_usuario and grupo = p_grupo)) $$; -- 50 boletos juntos viram um aviso só
create function interno.fila_papel(p_condo bigint, p_papel text, p_titulo text, p_texto text, p_aba text, p_grupo text) returns void language sql security definer set search_path = public, pg_temp as $$
  select interno.fila(usuario_id, p_titulo, p_texto, p_aba, p_grupo) from membros where condominio_id = p_condo and papel = p_papel $$;

-- Quem recebe o quê. Um erro no aviso nunca pode desfazer a reserva, o chamado ou a encomenda.
create function interno.ao_avisar() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare c condominios; q text; a text; begin
  if tg_table_name = 'notificacoes' then
    perform interno.fila(usuario_id, new.titulo, new.texto, new.aba, '') from membros where apartamento_id = new.apartamento_id and papel = 'morador';
  elsif tg_table_name = 'avisos' then
    perform interno.fila_papel(new.condominio_id, 'morador', 'Aviso do prédio', new.titulo, 'avisos', '');
  elsif tg_table_name = 'academia' then
    if new.lugar = 'Sauna' then
      select * into c from condominios where id = new.condominio_id;
      select f.nome, p.nome into q, a from membros m join perfis f on f.id = m.usuario_id join apartamentos p on p.id = m.apartamento_id where m.usuario_id = new.usuario_id;
      perform interno.fila_papel(new.condominio_id, 'guardiao', 'Sauna marcada', q || ', apto ' || a || ', das ' || interno.faixa_sauna(c, new.hora) || '. Prepare a sauna.', 'sauna', '');
    end if;
  else
    if tg_table_name = 'atestados' then
      if new.situacao <> 'Em análise' then return null; end if;
      select k.condominio_id, p.nome into c.id, a from carteirinhas k join apartamentos p on p.id = k.apartamento_id where k.id = new.carteirinha_id;
      perform interno.fila_papel(c.id, 'adm', 'Atestado para conferir', 'Apto ' || a || ' enviou um atestado da piscina.', 'piscina', '');
    elsif tg_table_name = 'boletos' then
      if new.situacao = 'Novo' then perform interno.fila_papel(new.condominio_id, 'adm', 'Boletos para validar', 'Chegaram boletos novos por e-mail.', 'boletos', 'boletos'); end if;
    else
      select nome into a from apartamentos where id = new.apartamento_id;
      if tg_table_name = 'reservas' then
        perform interno.fila_papel(new.condominio_id, 'adm', 'Reserva para aprovar', 'Apto ' || a || ' pediu ' || lower(new.espaco) || ' para ' || to_char(new.dia, 'DD/MM') || '.', 'reservas', '');
      elsif tg_table_name = 'chamados' then
        perform interno.fila_papel(new.condominio_id, 'adm', 'Novo chamado', 'Apto ' || a || ': ' || new.titulo, 'chamados', '');
      end if;
    end if;
  end if;
  return null;
exception when others then raise warning 'aviso no celular: %', sqlerrm; return null;
end $$;
create trigger push after insert on notificacoes for each row execute function interno.ao_avisar();
create trigger push after insert on avisos for each row execute function interno.ao_avisar();
create trigger push after insert on reservas for each row execute function interno.ao_avisar();
create trigger push after insert on chamados for each row execute function interno.ao_avisar();
create trigger push after insert on boletos for each row execute function interno.ao_avisar();
create trigger push after insert or update of situacao, foto_id on atestados for each row execute function interno.ao_avisar();
create trigger push after insert on academia for each row execute function interno.ao_avisar();
create trigger push_troca after update of hora on academia for each row when (old.hora is distinct from new.hora) execute function interno.ao_avisar();

-- Acorda a Edge Function quando algo entra na fila. O pedido só sai depois que a gravação termina.
create function interno.acorda_push() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from novas) and to_regnamespace('net') is not null then
    execute $q$select net.http_post(url := 'https://gphacgdxhopckbevjykc.supabase.co/functions/v1/avisar', body := '{}'::jsonb, headers := '{"content-type":"application/json"}'::jsonb)$q$;
  end if;
  return null;
exception when others then raise warning 'aviso no celular: %', sqlerrm; return null;
end $$;
create trigger acorda after insert on push_fila referencing new table as novas for each statement execute function interno.acorda_push();
do $$ begin create extension if not exists pg_net; exception when others then raise notice 'sem pg_net (teste)'; end $$;

revoke all on function registrar_aparelho(text), esquecer_aparelho(text), push_pegar(), push_sumiu(text[]) from public, anon, authenticated;
grant execute on function registrar_aparelho(text), esquecer_aparelho(text) to authenticated;
grant execute on function push_pegar(), push_sumiu(text[]) to service_role;
revoke all on function interno.fila(uuid, text, text, text, text), interno.fila_papel(bigint, text, text, text, text, text), interno.ao_avisar(), interno.acorda_push() from public;
