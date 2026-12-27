-- Nosso Prédio: banco de dados. Rode uma vez no SQL Editor do Supabase.
-- As tabelas ficam fechadas: o app só lê e grava pelas funções lá embaixo,
-- que conferem quem é a pessoa e a qual condomínio ela pertence.

create table condominios (
  id bigint generated always as identity primary key,
  nome text not null,
  espacos text[] not null default array['Salão de festas','Churrasqueira'],
  horarios text[] not null default array['10h às 16h','18h às 23h'],
  limite_dias int not null default 60 check (limite_dias between 1 and 730)
);
create table perfis (
  id uuid primary key references auth.users on delete cascade,
  nome text not null,
  cpf_final text not null default ''      -- só os 2 últimos números
);
create table apartamentos (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  nome text not null,
  unique (condominio_id, nome)
);
create table membros (
  usuario_id uuid primary key references auth.users on delete cascade,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint references apartamentos on delete cascade,
  papel text not null check (papel in ('morador','adm')),
  avisos_vistos_em timestamptz not null default 'epoch',
  check (papel = 'adm' or apartamento_id is not null)
);
create table fotos (
  id uuid primary key default gen_random_uuid(),
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  imagem text not null check (imagem ~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$' and length(imagem) < 700000)
);
create table avisos (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  titulo text not null, texto text not null,
  criado_em timestamptz not null default now()
);
create table reservas (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  espaco text not null, dia date not null, horario text not null,
  situacao text not null default 'Aguardando' check (situacao in ('Aguardando','Aprovada','Recusada'))
);
-- O próprio banco impede duas reservas no mesmo espaço, dia e horário.
create unique index reserva_unica on reservas (condominio_id, espaco, dia, horario) where situacao <> 'Recusada';
create table encomendas (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  descricao text not null, codigo text not null,
  chegou_em timestamptz not null default now(), entregue_em timestamptz
);
create table encomendas_esperadas (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  descricao text not null, dia date not null,
  codigo_entrega text not null default '', em_casa boolean not null default true
);
create table visitas (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  nome text not null, tipo text not null, dia date not null,
  entrou_em timestamptz, saiu_em timestamptz
);
create table chamados (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  titulo text not null, lugar text not null, foto_id uuid references fotos on delete set null,
  situacao text not null default 'Aberto' check (situacao in ('Aberto','Em andamento','Resolvido'))
);
create table carteirinhas (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  nome text not null, numero text not null, vale_ate date,
  unique (condominio_id, numero)
);
create table atestados (                  -- só existe enquanto espera a ADM
  carteirinha_id bigint primary key references carteirinhas on delete cascade,
  data_atestado date not null, meses int not null check (meses in (0,1,3,6,12)),
  foto_id uuid references fotos on delete set null,
  situacao text not null default 'Em análise' check (situacao in ('Em análise','Recusado'))
);
create table notificacoes (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint not null references apartamentos on delete cascade,
  titulo text not null, texto text not null, aba text not null,
  criada_em timestamptz not null default now(), lida boolean not null default false
);
create index on notificacoes (apartamento_id, id desc);
create index on reservas (condominio_id, dia);
create index on visitas (condominio_id, dia);

do $$ declare t text; begin
  foreach t in array array['condominios','perfis','apartamentos','membros','fotos','avisos','reservas','encomendas','encomendas_esperadas','visitas','chamados','carteirinhas','atestados','notificacoes'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon, authenticated', t);
  end loop;
end $$;

-- Funções internas ---------------------------------------------------------
create schema if not exists interno;

create function interno.hoje() returns date language sql stable as
$$ select (now() at time zone 'America/Sao_Paulo')::date $$;

create function interno.dia_longo(d date) returns text language sql immutable as $$
  select (array['domingo','segunda-feira','terça-feira','quarta-feira','quinta-feira','sexta-feira','sábado'])[extract(dow from d)::int+1]
    || ', dia ' || extract(day from d)::int || ' de ' ||
    (array['janeiro','fevereiro','março','abril','maio','junho','julho','agosto','setembro','outubro','novembro','dezembro'])[extract(month from d)::int] $$;

create function interno.quem(p_papel text) returns public.membros language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then raise exception 'Sua conta ainda não está vinculada a um apartamento.'; end if;
  if m.papel <> p_papel then raise exception 'Você não tem permissão para fazer isso.'; end if;
  return m;
end $$;

create function interno.texto(t text, maximo int, falta text) returns text language plpgsql immutable as $$
begin
  t := btrim(coalesce(t,''));
  if t = '' then raise exception '%', falta; end if;
  if length(t) > maximo then raise exception 'Texto muito longo.'; end if;
  return t;
end $$;

create function interno.avisa(p_condo bigint, p_ap bigint, p_titulo text, p_texto text, p_aba text) returns void language sql security definer set search_path = public, pg_temp as
$$ insert into notificacoes (condominio_id, apartamento_id, titulo, texto, aba) values (p_condo, p_ap, p_titulo, p_texto, p_aba) $$;

create function interno.guarda_foto(m public.membros, p_foto text) returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare i uuid; begin
  if coalesce(p_foto,'') = '' then return null; end if;
  insert into fotos (condominio_id, apartamento_id, imagem) values (m.condominio_id, m.apartamento_id, p_foto) returning id into i;
  return i;
end $$;

create function interno.novo_perfil() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into perfis (id, nome, cpf_final) values (new.id,
    left(coalesce(nullif(btrim(new.raw_user_meta_data->>'nome'),''),'Sem nome'),60),
    coalesce(substring(new.raw_user_meta_data->>'cpf_final' from '^\d{2}$'),''));
  return new;
end $$;
create trigger ao_criar_conta after insert on auth.users for each row execute function interno.novo_perfil();

-- Criar o condomínio e a primeira ADM. Só roda aqui no SQL Editor.
create function interno.criar_condominio(p_nome text, p_email_adm text) returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare u uuid; c bigint; begin
  select id into u from auth.users where lower(email) = lower(btrim(p_email_adm));
  if u is null then raise exception 'Primeiro crie a conta da ADM no app com este e-mail: %', p_email_adm; end if;
  insert into condominios (nome) values (p_nome) returning id into c;
  insert into membros (usuario_id, condominio_id, papel) values (u, c, 'adm');
  return 'Pronto: ' || p_nome || ' criado.';
end $$;

-- O que cada pessoa pode ver -------------------------------------------------
create function estado() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; p perfis; e text; a boolean; c condominios; meu bigint; begin
  if auth.uid() is null then raise exception 'Entre na sua conta.'; end if;
  select * into p from perfis where id = auth.uid();
  select email into e from auth.users where id = auth.uid();
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then
    return json_build_object('papel','novo','me',json_build_object('n',p.nome,'e',e));
  end if;
  a := m.papel = 'adm'; meu := m.apartamento_id;
  select * into c from condominios where id = m.condominio_id;
  return json_build_object(
    'papel', m.papel, 'condominio', c.nome, 'espacos', c.espacos, 'horarios', c.horarios, 'limite', c.limite_dias,
    'me', json_build_object('n', p.nome, 'e', e, 'cpf', p.cpf_final, 'u', (select nome from apartamentos where id = meu)),
    'avisos', (select coalesce(json_agg(linha),'[]') from (select id, titulo t, texto x, (criado_em at time zone 'America/Sao_Paulo')::date d, criado_em > m.avisos_vistos_em novo
       from avisos where condominio_id = c.id order by id desc limit 50) linha),
    -- O morador vê que o horário está ocupado, mas não por quem.
    'res', (select coalesce(json_agg(linha),'[]') from (select case when a or r.apartamento_id = meu then r.id end id, case when a or r.apartamento_id = meu then ap.nome end u,
       r.espaco a, r.dia d, r.horario h, r.situacao s from reservas r join apartamentos ap on ap.id = r.apartamento_id
       where r.condominio_id = c.id and r.dia >= interno.hoje() and (a or r.apartamento_id = meu or r.situacao <> 'Recusada') order by r.dia, r.id) linha),
    'enc', (select coalesce(json_agg(linha),'[]') from (select n.id, ap.nome u, n.descricao x, case when n.apartamento_id = meu then n.codigo end c, n.chegou_em q
       from encomendas n join apartamentos ap on ap.id = n.apartamento_id where n.condominio_id = c.id and n.entregue_em is null and (a or n.apartamento_id = meu) order by n.id desc) linha),
    'esp', (select coalesce(json_agg(linha),'[]') from (select n.id, ap.nome u, n.descricao x, n.dia d, n.codigo_entrega cod, n.em_casa casa
       from encomendas_esperadas n join apartamentos ap on ap.id = n.apartamento_id where n.condominio_id = c.id and (a or n.apartamento_id = meu) order by n.dia, n.id) linha),
    'vis', (select coalesce(json_agg(linha),'[]') from (select v.id, ap.nome u, v.nome x, v.tipo t, v.dia d, v.entrou_em, v.saiu_em
       from visitas v join apartamentos ap on ap.id = v.apartamento_id where v.condominio_id = c.id and v.dia >= interno.hoje() and (a or v.apartamento_id = meu) order by v.dia, v.id) linha),
    'cha', (select coalesce(json_agg(linha),'[]') from (select h.id, ap.nome u, h.titulo t, h.lugar l, h.situacao s, h.foto_id f
       from chamados h join apartamentos ap on ap.id = h.apartamento_id where h.condominio_id = c.id and (a or h.apartamento_id = meu) order by h.situacao = 'Resolvido', h.id desc limit 100) linha),
    'pis', (select coalesce(json_agg(linha),'[]') from (select k.id, ap.nome u, k.nome x, k.numero c, k.vale_ate d, t.situacao pedido, t.data_atestado dt, t.meses val, case when a then t.foto_id end f
       from carteirinhas k join apartamentos ap on ap.id = k.apartamento_id left join atestados t on t.carteirinha_id = k.id
       where k.condominio_id = c.id and (a or k.apartamento_id = meu) order by k.nome) linha),
    'not', case when a then '[]'::json else (select coalesce(json_agg(linha),'[]') from (select id, titulo t, texto x, aba tab, criada_em q, lida l
       from notificacoes where apartamento_id = meu order by id desc limit 50) linha) end,
    'apts', case when a then (select coalesce(json_agg(linha),'[]') from (select ap.id, ap.nome u,
       (select coalesce(json_agg(json_build_object('id', b.usuario_id, 'n', f.nome, 'e', w.email)),'[]') from membros b join perfis f on f.id = b.usuario_id join auth.users w on w.id = b.usuario_id where b.apartamento_id = ap.id) m
       from apartamentos ap where ap.condominio_id = c.id) linha) else '[]'::json end);
end $$;

create function foto(p_id uuid) returns text language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  return (select imagem from fotos where id = p_id and condominio_id = m.condominio_id and (m.papel = 'adm' or apartamento_id = m.apartamento_id));
end $$;

-- Morador --------------------------------------------------------------------
create function reservar(p_espaco text, p_dia date, p_horario text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); c condominios; begin
  select * into c from condominios where id = m.condominio_id;
  if not (p_espaco = any(c.espacos) and p_horario = any(c.horarios)) then raise exception 'Espaço ou horário inválido.'; end if;
  if p_dia is null or p_dia <= interno.hoje() or p_dia > interno.hoje() + c.limite_dias then raise exception 'Esse dia não está disponível.'; end if;
  insert into reservas (condominio_id, apartamento_id, espaco, dia, horario) values (c.id, m.apartamento_id, p_espaco, p_dia, p_horario);
exception when unique_violation then raise exception 'Alguém acabou de reservar esse horário. Escolha outro.';
end $$;

create function cancelar_reserva(p_id bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  delete from reservas where id = p_id and apartamento_id = m.apartamento_id and dia >= interno.hoje();
  if not found then raise exception 'Reserva não encontrada.'; end if;
end $$;

create function liberar_visita(p_nome text, p_tipo text, p_dia date) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  if p_tipo not in ('Visita','Diarista','Prestador de serviço','Entrega') then raise exception 'Tipo inválido.'; end if;
  if p_dia is null or p_dia < interno.hoje() or p_dia > interno.hoje() + 60 then raise exception 'Escolha outro dia.'; end if;
  insert into visitas (condominio_id, apartamento_id, nome, tipo, dia) values (m.condominio_id, m.apartamento_id, interno.texto(p_nome,60,'Escreva o nome de quem vem.'), p_tipo, p_dia);
end $$;

create function abrir_chamado(p_titulo text, p_lugar text, p_foto text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  insert into chamados (condominio_id, apartamento_id, titulo, lugar, foto_id) values (m.condominio_id, m.apartamento_id,
    interno.texto(p_titulo,60,'Conte o que aconteceu.'), interno.texto(p_lugar,60,'Diga onde foi.'), interno.guarda_foto(m, p_foto));
end $$;

create function avisar_encomenda(p_descricao text, p_dia date, p_codigo text, p_em_casa boolean) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  if p_dia is null or p_dia < interno.hoje() or p_dia > interno.hoje() + 90 then raise exception 'Escolha outro dia.'; end if;
  insert into encomendas_esperadas (condominio_id, apartamento_id, descricao, dia, codigo_entrega, em_casa)
  values (m.condominio_id, m.apartamento_id, interno.texto(p_descricao,60,'Escreva o que vai chegar.'), p_dia, left(btrim(coalesce(p_codigo,'')),30), coalesce(p_em_casa,true));
end $$;

create function mudar_em_casa(p_id bigint, p_em_casa boolean) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  update encomendas_esperadas set em_casa = p_em_casa where id = p_id and apartamento_id = m.apartamento_id;
  if not found then raise exception 'Essa encomenda já foi recebida.'; end if;
end $$;

create function excluir_encomenda_esperada(p_id bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  delete from encomendas_esperadas where id = p_id and apartamento_id = m.apartamento_id;
end $$;

create function enviar_atestado(p_carteirinha bigint, p_nome text, p_data date, p_meses int, p_foto text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); k bigint; n text; velha uuid; begin
  if p_data is null or p_data > interno.hoje() then raise exception 'Confira a data do atestado.'; end if;
  if p_meses > 0 and p_data + make_interval(months => p_meses) < interno.hoje() then raise exception 'Esse atestado já venceu. Envie um mais novo.'; end if;
  if coalesce(p_foto,'') = '' then raise exception 'Envie a foto do atestado.'; end if;
  if p_carteirinha is null then
    loop n := (10000 + floor(random()*90000))::int::text; exit when not exists (select 1 from carteirinhas where condominio_id = m.condominio_id and numero = n); end loop;
    insert into carteirinhas (condominio_id, apartamento_id, nome, numero) values (m.condominio_id, m.apartamento_id, interno.texto(p_nome,60,'Escreva o nome da pessoa.'), n) returning id into k;
  else
    select id into k from carteirinhas where id = p_carteirinha and apartamento_id = m.apartamento_id;
    if k is null then raise exception 'Carteirinha não encontrada.'; end if;
  end if;
  select foto_id into velha from atestados where carteirinha_id = k;
  insert into atestados (carteirinha_id, data_atestado, meses, foto_id) values (k, p_data, p_meses, interno.guarda_foto(m, p_foto))
    on conflict (carteirinha_id) do update set data_atestado = excluded.data_atestado, meses = excluded.meses, foto_id = excluded.foto_id, situacao = 'Em análise';
  delete from fotos where id = velha;
end $$;

create function ler_notificacoes(p_id bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('morador'); begin
  update notificacoes set lida = true where apartamento_id = m.apartamento_id and not lida and (p_id is null or id = p_id);
  if p_id is null then update membros set avisos_vistos_em = now() where usuario_id = m.usuario_id; end if;
end $$;

-- Administração --------------------------------------------------------------
create function responder_reserva(p_id bigint, p_aprovar boolean) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); r reservas; begin
  update reservas set situacao = case when p_aprovar then 'Aprovada' else 'Recusada' end
    where id = p_id and condominio_id = m.condominio_id and situacao = 'Aguardando' returning * into r;
  if r.id is null then raise exception 'Essa reserva já foi respondida ou cancelada.'; end if;
  perform interno.avisa(r.condominio_id, r.apartamento_id, case when p_aprovar then 'Reserva aprovada' else 'Reserva não aprovada' end,
    'A administração do condomínio ' || case when p_aprovar then 'aprovou' else 'não aprovou' end || ' sua reserva ' ||
    case r.espaco when 'Salão de festas' then 'do salão de festas' when 'Churrasqueira' then 'da churrasqueira' else 'de ' || r.espaco end ||
    ' para ' || interno.dia_longo(r.dia) || ', das ' || r.horario || '.', 'reservas');
end $$;

create function avancar_chamado(p_id bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); h chamados; begin
  update chamados set situacao = case situacao when 'Aberto' then 'Em andamento' else 'Resolvido' end
    where id = p_id and condominio_id = m.condominio_id and situacao <> 'Resolvido' returning * into h;
  if h.id is null then raise exception 'Esse chamado já foi resolvido.'; end if;
  perform interno.avisa(h.condominio_id, h.apartamento_id, case h.situacao when 'Resolvido' then 'Chamado resolvido' else 'Chamado em andamento' end,
    'A administração do condomínio ' || case h.situacao when 'Resolvido' then 'resolveu' else 'começou a resolver' end || ' o seu chamado: ' || h.titulo || '.', 'chamados');
end $$;

create function publicar_aviso(p_titulo text, p_texto text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); begin
  insert into avisos (condominio_id, titulo, texto) values (m.condominio_id, interno.texto(p_titulo,60,'Escreva o título.'), interno.texto(p_texto,400,'Escreva a mensagem.'));
end $$;

create function interno.guarda_encomenda(p_condo bigint, p_ap bigint, p_desc text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into encomendas (condominio_id, apartamento_id, descricao, codigo) values (p_condo, p_ap, p_desc, (1000 + floor(random()*9000))::int::text);
  perform interno.avisa(p_condo, p_ap, 'Chegou uma encomenda', p_desc || ' na portaria. Abra o app para ver o código de retirada.', 'portaria');
end $$;

create function registrar_encomenda(p_apartamento bigint, p_descricao text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); begin
  if not exists (select 1 from apartamentos where id = p_apartamento and condominio_id = m.condominio_id) then raise exception 'Apartamento não encontrado.'; end if;
  perform interno.guarda_encomenda(m.condominio_id, p_apartamento, interno.texto(p_descricao,60,'Diga o que chegou.'));
end $$;

create function receber_esperada(p_id bigint, p_morador_retirou boolean) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); e encomendas_esperadas; begin
  delete from encomendas_esperadas where id = p_id and condominio_id = m.condominio_id returning * into e;
  if e.id is null then raise exception 'Essa encomenda já foi recebida.'; end if;
  if p_morador_retirou then perform interno.avisa(e.condominio_id, e.apartamento_id, 'Encomenda retirada', 'Você retirou na portaria: ' || e.descricao || '.', 'portaria');
  else perform interno.guarda_encomenda(e.condominio_id, e.apartamento_id, e.descricao); end if;
end $$;

create function entregar_encomenda(p_id bigint, p_codigo text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); e encomendas; begin
  update encomendas set entregue_em = now() where id = p_id and condominio_id = m.condominio_id and entregue_em is null and codigo = btrim(p_codigo) returning * into e;
  if e.id is null then raise exception 'Código não confere. Peça para o morador abrir o app.'; end if;
  perform interno.avisa(e.condominio_id, e.apartamento_id, 'Encomenda retirada', 'Sua encomenda foi entregue: ' || e.descricao || '.', 'portaria');
end $$;

create function mover_visita(p_id bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); x visitas; begin
  update visitas set saiu_em = case when entrou_em is not null then now() end, entrou_em = coalesce(entrou_em, now())
    where id = p_id and condominio_id = m.condominio_id and saiu_em is null returning * into x;
  if x.id is null then raise exception 'Essa visita já saiu.'; end if;
  perform interno.avisa(x.condominio_id, x.apartamento_id, case when x.saiu_em is null then 'Sua visita chegou' else 'Sua visita saiu' end,
    x.nome || case when x.saiu_em is null then ' entrou às ' else ' saiu às ' end || to_char(now() at time zone 'America/Sao_Paulo','HH24:MI') || '.', 'portaria');
end $$;

create function liberar_atestado(p_carteirinha bigint, p_meses int) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); k carteirinhas; t atestados; ate date; begin
  if p_meses not in (1,3,6,12) then raise exception 'Escolha a validade.'; end if;
  select * into k from carteirinhas where id = p_carteirinha and condominio_id = m.condominio_id;
  delete from atestados where carteirinha_id = k.id and situacao = 'Em análise' and data_atestado + make_interval(months => p_meses) >= interno.hoje() returning * into t;
  if t.carteirinha_id is null then raise exception 'Atestado vencido com esse prazo ou já respondido.'; end if;
  delete from fotos where id = t.foto_id;      -- a foto do atestado não fica guardada
  ate := greatest(k.vale_ate, (t.data_atestado + make_interval(months => p_meses))::date);
  update carteirinhas set vale_ate = ate where id = k.id;
  perform interno.avisa(k.condominio_id, k.apartamento_id, 'Piscina liberada', 'A administração do condomínio aprovou o atestado de ' || k.nome || '. A carteirinha vale até ' || to_char(ate,'DD/MM/YYYY') || '.', 'piscina');
end $$;

create function recusar_atestado(p_carteirinha bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); k carteirinhas; f uuid; begin
  select * into k from carteirinhas where id = p_carteirinha and condominio_id = m.condominio_id;
  select foto_id into f from atestados where carteirinha_id = k.id and situacao = 'Em análise';
  update atestados set situacao = 'Recusado', foto_id = null where carteirinha_id = k.id and situacao = 'Em análise';
  if not found then raise exception 'Esse atestado já foi respondido.'; end if;
  delete from fotos where id = f;
  perform interno.avisa(k.condominio_id, k.apartamento_id, 'Atestado não aceito', 'A administração do condomínio não aceitou o atestado de ' || k.nome || '. Envie outro pela aba Piscina.', 'piscina');
end $$;

create function buscar_morador(p_email text) returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); u auth.users; b membros; begin
  select * into u from auth.users where lower(email) = lower(btrim(p_email));
  if u.id is null then raise exception 'Nenhuma conta com esse e-mail. Confira ou peça para a pessoa criar a conta.'; end if;
  if u.email_confirmed_at is null then raise exception 'Essa pessoa ainda não confirmou o e-mail.'; end if;
  select * into b from membros where usuario_id = u.id;
  if b.usuario_id is not null then
    if b.condominio_id = m.condominio_id and b.apartamento_id is not null then raise exception 'Essa pessoa já está no apartamento %.', (select nome from apartamentos where id = b.apartamento_id); end if;
    raise exception 'Essa conta já está em uso em outro cadastro.';
  end if;
  return (select json_build_object('n', nome, 'e', u.email, 'cpf', cpf_final) from perfis where id = u.id);
end $$;

create function adicionar_apartamento(p_nome text) returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); i bigint; begin
  insert into apartamentos (condominio_id, nome) values (m.condominio_id, upper(interno.texto(p_nome,20,'Escreva o número do apartamento.'))) returning id into i;
  return i;
exception when unique_violation then raise exception 'Esse apartamento já existe.';
end $$;

create function vincular_morador(p_email text, p_apartamento bigint, p_novo text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); ap bigint; u uuid; begin
  perform buscar_morador(p_email);
  select id into u from auth.users where lower(email) = lower(btrim(p_email));
  if btrim(coalesce(p_novo,'')) <> '' then
    select id into ap from apartamentos where condominio_id = m.condominio_id and nome = upper(btrim(p_novo));
    if ap is null then ap := adicionar_apartamento(p_novo); end if;
  else select id into ap from apartamentos where id = p_apartamento and condominio_id = m.condominio_id; end if;
  if ap is null then raise exception 'Escolha ou crie um apartamento.'; end if;
  insert into membros (usuario_id, condominio_id, apartamento_id, papel) values (u, m.condominio_id, ap, 'morador');
end $$;

create function remover_morador(p_usuario uuid) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); begin
  delete from membros where usuario_id = p_usuario and condominio_id = m.condominio_id and papel = 'morador';
  if not found then raise exception 'Morador não encontrado.'; end if;
end $$;

-- Qualquer pessoa pode apagar a própria conta.
create function excluir_minha_conta() returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros; begin
  if auth.uid() is null then raise exception 'Entre na sua conta.'; end if;
  select * into m from membros where usuario_id = auth.uid();
  if m.papel = 'adm' and (select count(*) from membros where condominio_id = m.condominio_id and papel = 'adm') = 1 then
    raise exception 'Você é a única administração deste condomínio. Cadastre outra antes de excluir a conta.'; end if;
  delete from auth.users where id = auth.uid();
end $$;

-- Só quem entrou na conta pode chamar as funções do app; as internas, ninguém.
do $$ declare f record; begin
  for f in select p.oid::regprocedure s, n.nspname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'interno' or (n.nspname = 'public' and p.proname in ('estado','foto','reservar','cancelar_reserva','liberar_visita','abrir_chamado','avisar_encomenda','mudar_em_casa','excluir_encomenda_esperada','enviar_atestado','ler_notificacoes','responder_reserva','avancar_chamado','publicar_aviso','registrar_encomenda','receber_esperada','entregar_encomenda','mover_visita','liberar_atestado','recusar_atestado','buscar_morador','adicionar_apartamento','vincular_morador','remover_morador','excluir_minha_conta')) loop
    execute 'revoke all on function ' || f.s || ' from public, anon, authenticated';
    if f.nspname = 'public' then execute 'grant execute on function ' || f.s || ' to authenticated'; end if;
  end loop;
  revoke all on schema interno from public, anon, authenticated;
end $$;
