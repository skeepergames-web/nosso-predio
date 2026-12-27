-- Dono do app: cria os prédios, escolhe a administração de cada um e troca de perfil quando quiser.
-- Cada conta continua ligada a um prédio só. A do dono muda de lugar quando ele troca.
create table donos (usuario_id uuid primary key references auth.users on delete cascade);
alter table donos enable row level security;
revoke all on donos from anon, authenticated;
alter table boletos_sem_predio add column resolvido boolean not null default false;

create function interno.dono() returns uuid language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not exists (select 1 from donos where usuario_id = auth.uid()) then raise exception 'Você não tem permissão para fazer isso.'; end if;
  return auth.uid();
end $$;
create function interno.predio(p_id bigint) returns public.condominios language plpgsql stable security definer set search_path = public, pg_temp as $$
declare c condominios; begin
  select * into c from condominios where id = p_id;
  if c.id is null then raise exception 'Prédio não encontrado.'; end if;
  return c;
end $$;

create function ver_predios() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not exists (select 1 from donos where usuario_id = auth.uid()) then return null; end if;
  return json_build_object(
    'atual', (select json_build_object('id', m.condominio_id, 'p', m.papel, 'ap', m.apartamento_id) from membros m where m.usuario_id = auth.uid()),
    'lista', (select coalesce(json_agg(linha), '[]') from (select c.id, c.nome n, c.boleto_nomes nomes, exists (select 1 from caixa_predios x where x.condominio_id = c.id) caixa,
        (select count(*) from membros m where m.condominio_id = c.id and m.papel = 'morador' and m.usuario_id <> auth.uid()) mor,
        (select coalesce(json_agg(json_build_object('id', a.id, 'u', a.nome)), '[]') from apartamentos a where a.condominio_id = c.id) apts,
        (select coalesce(json_agg(json_build_object('id', m.usuario_id, 'n', f.nome, 'e', w.email) order by f.nome), '[]') from membros m join perfis f on f.id = m.usuario_id join auth.users w on w.id = m.usuario_id
          where m.condominio_id = c.id and m.papel = 'adm' and m.usuario_id <> auth.uid()) adms
      from condominios c order by c.id) linha),
    'sem', (select coalesce(json_agg(linha), '[]') from (select id, assunto t, remetente de, recebido_em q, arquivo is not null pdf from boletos_sem_predio where not resolvido order by id limit 200) linha));
end $$;

create function interno.nome_livre(p_nome text, p_id bigint) returns text language plpgsql stable security definer set search_path = public, pg_temp as $$
declare n text := regexp_replace(interno.texto(p_nome, 60, 'Escreva o nome do prédio.'), '\s+', ' ', 'g'); begin
  if exists (select 1 from condominios where interno.simples(nome) = interno.simples(n) and id is distinct from p_id) then raise exception 'Já existe um prédio com esse nome.'; end if;
  return n;
end $$;
create function criar_predio(p_nome text) returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare d uuid := interno.dono(); i bigint; begin
  insert into condominios (nome) values (interno.nome_livre(p_nome, null)) returning id into i;
  return i;
end $$;
create function mudar_nome_predio(p_id bigint, p_nome text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare d uuid := interno.dono(); c condominios := interno.predio(p_id); begin update condominios set nome = interno.nome_livre(p_nome, c.id) where id = c.id; end $$;

create function vincular_adm(p_predio bigint, p_email text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare d uuid := interno.dono(); c condominios := interno.predio(p_predio); u uuid; b membros; begin
  select id into u from auth.users where lower(email) = lower(btrim(p_email)) and email_confirmed_at is not null;
  if u is null then raise exception 'Nenhuma conta com este e-mail. A pessoa precisa se cadastrar no app primeiro.'; end if;
  if exists (select 1 from donos where usuario_id = u) then raise exception 'Essa é uma conta de dono. Ela já entra em todos os prédios.'; end if;
  select * into b from membros where usuario_id = u;
  if b.usuario_id is not null then raise exception 'Essa pessoa já é % do prédio %. Tire de lá antes.', case b.papel when 'adm' then 'administração' else 'moradora' end, (select nome from condominios where id = b.condominio_id); end if;
  insert into membros (usuario_id, condominio_id, papel) values (u, c.id, 'adm');
end $$;
create function tirar_adm(p_usuario uuid) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare d uuid := interno.dono(); begin
  delete from membros where usuario_id = p_usuario and papel = 'adm' and usuario_id <> d;
  if not found then raise exception 'Administração não encontrada.'; end if;
end $$;

-- Sem apartamento escolhido, usa um de teste, que não é de ninguém.
create function trocar_perfil(p_predio bigint, p_papel text, p_apartamento bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare d uuid := interno.dono(); c condominios := interno.predio(p_predio); ap bigint; begin
  if p_papel is null or p_papel not in ('adm','morador') then raise exception 'Escolha o perfil.'; end if;
  if p_papel = 'morador' then
    if p_apartamento is null then
      insert into apartamentos (condominio_id, nome) values (c.id, 'MEU TESTE') on conflict (condominio_id, nome) do update set nome = excluded.nome returning id into ap;
    else select id into ap from apartamentos where id = p_apartamento and condominio_id = c.id; end if;
    if ap is null then raise exception 'Escolha o apartamento.'; end if;
  end if;
  insert into membros (usuario_id, condominio_id, apartamento_id, papel) values (d, c.id, ap, p_papel)
    on conflict (usuario_id) do update set condominio_id = excluded.condominio_id, apartamento_id = excluded.apartamento_id, papel = excluded.papel;
end $$;

-- Boletos: põe o prédio na mesma caixa de e-mail dos outros, com os mesmos remetentes.
create function boletos_do_predio(p_predio bigint, p_ligar boolean, p_nomes text[]) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare d uuid := interno.dono(); c condominios := interno.predio(p_predio); k bigint; ns text[]; begin
  if p_ligar is not true then delete from caixa_predios where condominio_id = c.id; return; end if;
  select coalesce(array_agg(btrim(x)), '{}') into ns from unnest(coalesce(p_nomes, '{}')) x where btrim(x) <> '';
  if cardinality(ns) > 10 or exists (select 1 from unnest(ns) x where length(x) > 60) then raise exception 'São até 10 nomes curtos.'; end if;
  if exists (select 1 from unnest(ns) x where length(btrim(interno.simples(x))) < 4) then raise exception 'Use nomes com pelo menos 4 letras, para não confundir os prédios.'; end if;
  if exists (select 1 from condominios o, unnest(o.boleto_nomes || o.nome) a, unnest(ns || c.nome) b where o.id <> c.id and interno.simples(a) = interno.simples(b)) then raise exception 'Outro prédio já usa um desses nomes.'; end if;
  if not exists (select 1 from caixa_predios where condominio_id = c.id) then
    select x.caixa_id into k from caixa_predios x join caixas q on q.id = x.caixa_id order by q.vista_em desc nulls last limit 1;
    if k is null then raise exception 'Nenhuma caixa de e-mail está ligada ainda.'; end if;
    insert into boleto_remetentes select c.id, r.email from boleto_remetentes r join caixa_predios x using (condominio_id) where x.caixa_id = k group by r.email on conflict do nothing;
    insert into caixa_predios values (c.id, k);
  end if;
  update condominios set boleto_nomes = ns where id = c.id;
end $$;
create function pdf_sem_predio(p_id bigint) returns text language plpgsql stable security definer set search_path = public, pg_temp as $$
declare d uuid := interno.dono(); begin return (select arquivo from boletos_sem_predio where id = p_id and not resolvido); end $$;
create function dar_predio(p_id bigint, p_predio bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare d uuid := interno.dono(); s boletos_sem_predio; c condominios; ap bigint; begin
  select * into s from boletos_sem_predio where id = p_id and not resolvido for update;
  if s.id is null then raise exception 'Esse boleto já foi resolvido.'; end if;
  if p_predio is not null then
    c := interno.predio(p_predio); ap := interno.acha_apartamento(c.id, s.assunto);
    insert into boletos (condominio_id, apartamento_id, mensagem, anexo, remetente, assunto, recebido_em, arquivo, resumo, problema)
      values (c.id, ap, s.mensagem, s.anexo, s.remetente, s.assunto, s.recebido_em, s.arquivo, md5(s.arquivo),
        case when s.arquivo is null then 'O e-mail veio sem PDF confiável.' when exists (select 1 from boletos where condominio_id = c.id and resumo = md5(s.arquivo) and situacao in ('Novo','Liberado')) then 'Esse mesmo PDF já chegou antes.'
          when ap is null then 'Não achei o apartamento no assunto.' else 'O prédio foi escolhido à mão. Confira antes de liberar.' end) on conflict do nothing;
  end if;
  update boletos_sem_predio set resolvido = true, arquivo = null where id = s.id; -- fica a marca, para o mesmo e-mail não voltar
end $$;

do $$ declare f text; begin
  foreach f in array array['ver_predios()','criar_predio(text)','mudar_nome_predio(bigint,text)','vincular_adm(bigint,text)','tirar_adm(uuid)','trocar_perfil(bigint,text,bigint)','boletos_do_predio(bigint,boolean,text[])','pdf_sem_predio(bigint)','dar_predio(bigint,bigint)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
revoke all on function interno.dono(), interno.predio(bigint), interno.nome_livre(text, bigint) from public;

create or replace function excluir_minha_conta() returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros; begin
  if auth.uid() is null then raise exception 'Entre na sua conta.'; end if;
  if exists (select 1 from donos where usuario_id = auth.uid()) then raise exception 'Essa é a conta do dono dos prédios. Fale com o suporte para excluir.'; end if;
  select * into m from membros where usuario_id = auth.uid();
  if m.papel = 'adm' and (select count(*) from membros where condominio_id = m.condominio_id and papel = 'adm') = 1 then
    raise exception 'Você é a única administração deste condomínio. Cadastre outra antes de excluir a conta.'; end if;
  delete from auth.users where id = auth.uid();
end $$;

-- Primeira conta de dono
insert into donos select id from auth.users where email = 'meupredioofc@gmail.com' on conflict do nothing;
