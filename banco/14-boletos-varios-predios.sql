-- Uma caixa de e-mail pode servir vários prédios. O nome do prédio no e-mail decide para qual administração o boleto vai.
alter table condominios add column boleto_nomes text[] not null default '{}';   -- como o prédio aparece escrito nos e-mails
update condominios set boleto_nomes = array['Now Smart','Condomínio Now'] where nome = 'Now Smart';

create table caixa_predios (
  condominio_id bigint primary key references condominios on delete cascade,
  caixa_id bigint not null references caixas on delete cascade
);
create index on caixa_predios (caixa_id);
insert into caixa_predios select condominio_id, id from caixas where condominio_id is not null;
alter table caixas drop column condominio_id;

-- Com mais de um prédio na caixa, o que não diz de qual é fica guardado aqui. Nenhuma administração vê.
create table boletos_sem_predio (
  id bigint generated always as identity primary key,
  caixa_id bigint not null references caixas on delete cascade,
  mensagem text not null, anexo int not null, remetente text not null, assunto text not null, recebido_em timestamptz not null, arquivo text,
  unique (caixa_id, mensagem, anexo)
);
alter table caixa_predios enable row level security; alter table boletos_sem_predio enable row level security;
revoke all on caixa_predios, boletos_sem_predio from anon, authenticated;

-- Só letras e números, sem acento, com um espaço entre as palavras
create function interno.simples(t text) returns text language sql immutable as $$
  select ' ' || btrim(regexp_replace(translate(lower(coalesce(t, '')), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'), '[^a-z0-9]+', ' ', 'g')) || ' ' $$;
create function interno.fala_do_predio(p_condo bigint, p_texto text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from condominios c, unnest(c.boleto_nomes || c.nome) n where c.id = p_condo and length(btrim(interno.simples(n))) > 2 and position(interno.simples(n) in interno.simples(p_texto)) > 0) $$;
-- Primeiro o assunto; se ele não disser, o texto do e-mail. Se falar de dois prédios, não escolhe nenhum.
create function interno.acha_predio(p_caixa bigint, p_remetente text, p_assunto text, p_corpo text) returns bigint language plpgsql stable security definer set search_path = public, pg_temp as $$
declare t text; a bigint[]; begin
  foreach t in array array[coalesce(p_assunto, ''), coalesce(p_corpo, '')] loop
    select array_agg(x.condominio_id) into a from caixa_predios x where x.caixa_id = p_caixa and interno.fala_do_predio(x.condominio_id, t);
    if cardinality(a) = 1 then return (select condominio_id from boleto_remetentes where condominio_id = a[1] and email = p_remetente); end if;
    if cardinality(a) > 1 then return null; end if;
  end loop;
  return null;
end $$;

create or replace function interno.caixa(p_chave text) returns public.caixas language plpgsql security definer set search_path = public, pg_temp as $$
declare k caixas; begin
  update caixas set vista_em = now() where chave_hash = encode(sha256(convert_to(coalesce(p_chave, ''), 'UTF8')), 'hex') and ligada_em is not null returning * into k;
  if k.id is null then raise exception 'Caixa não ligada.'; end if;
  return k;
end $$;
create or replace function caixa_pedir(p_codigo text, p_chave_hash text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if p_codigo !~ '^[A-Z2-9]{8}$' or p_chave_hash !~ '^[0-9a-f]{64}$' then raise exception 'Pedido inválido.'; end if;
  delete from caixas where ligada_em is null and criada_em < now() - interval '1 hour';
  if (select count(*) from caixas where ligada_em is null) >= 50 then raise exception 'Muitos pedidos. Tente mais tarde.'; end if;
  insert into caixas (codigo, chave_hash) values (p_codigo, p_chave_hash);
end $$;
create or replace function caixa_consultar(p_chave text, p_mensagens text[]) returns json language plpgsql security definer set search_path = public, pg_temp as $$
declare k caixas := interno.caixa(p_chave); begin
  return json_build_object('remetentes', (select coalesce(json_agg(distinct r.email), '[]') from boleto_remetentes r join caixa_predios x using (condominio_id) where x.caixa_id = k.id),
    'faltam', (select coalesce(json_agg(m), '[]') from unnest(p_mensagens) m
      where not exists (select 1 from boletos b join caixa_predios x using (condominio_id) where x.caixa_id = k.id and b.mensagem = m and b.anexo = 0)
        and not exists (select 1 from boletos_sem_predio s where s.caixa_id = k.id and s.mensagem = m and s.anexo = 0)));
end $$;

drop function caixa_entregar(text, text, int, text, text, timestamptz, boolean, text);
create function caixa_entregar(p_chave text, p_mensagem text, p_anexo int, p_remetente text, p_assunto text, p_recebido timestamptz, p_confirmado boolean, p_arquivo text, p_corpo text default null) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare k caixas := interno.caixa(p_chave); de text := lower(p_remetente); predios bigint[]; c bigint; ap bigint; pr text := ''; h text; arq text := p_arquivo; ass text := left(coalesce(nullif(btrim(p_assunto), ''), 'Sem assunto'), 200); begin
  select array_agg(x.condominio_id) into predios from caixa_predios x where x.caixa_id = k.id;
  if not exists (select 1 from boleto_remetentes where condominio_id = any(predios) and email = de) then raise exception 'Remetente não autorizado.'; end if;
  if length(p_mensagem) > 100 or length(arq) > 6000000 or length(p_corpo) > 20000 then raise exception 'Mensagem grande demais.'; end if;
  c := interno.acha_predio(k.id, de, p_assunto, p_corpo);
  if c is null and cardinality(predios) = 1 then c := predios[1]; pr := 'O e-mail não diz que é deste prédio. Confira antes de liberar.'; end if;
  if c is null then
    insert into boletos_sem_predio (caixa_id, mensagem, anexo, remetente, assunto, recebido_em, arquivo)
      values (k.id, p_mensagem, p_anexo, de, ass, p_recebido, case when p_confirmado and arq ~ '^JVBERi0[A-Za-z0-9+/]*=*$' then arq end) on conflict do nothing;
    return;
  end if;
  ap := interno.acha_apartamento(c, p_assunto);
  if p_confirmado is not true then pr := 'O e-mail diz ser desse remetente, mas o Gmail não confirmou. Pode ser golpe.'; arq := null;
  elsif arq is null then pr := 'O e-mail veio sem PDF que dê para abrir.';
  elsif arq !~ '^JVBERi0[A-Za-z0-9+/]*=*$' then pr := 'O anexo não é um PDF.'; arq := null;
  else
    h := md5(arq);
    if exists (select 1 from boletos where condominio_id = c and resumo = h and situacao in ('Novo','Liberado')) then pr := 'Esse mesmo PDF já chegou antes.';
    elsif pr = '' and ap is null then pr := 'Não achei o apartamento no assunto.'; end if;
  end if;
  insert into boletos (condominio_id, apartamento_id, mensagem, anexo, remetente, assunto, recebido_em, arquivo, resumo, problema)
    values (c, ap, p_mensagem, p_anexo, de, ass, p_recebido, arq, h, pr) on conflict do nothing;
end $$;
revoke all on function caixa_entregar(text, text, int, text, text, timestamptz, boolean, text, text) from public, anon, authenticated;
grant execute on function caixa_entregar(text, text, int, text, text, timestamptz, boolean, text, text) to anon;

create or replace function desligar_caixa() returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); i bigint; begin
  delete from caixa_predios where condominio_id = m.condominio_id returning caixa_id into i;
  delete from caixas where id = i and not exists (select 1 from caixa_predios where caixa_id = i);
end $$;
create or replace function ligar_caixa(p_codigo text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); i bigint; begin
  select id into i from caixas where codigo = upper(regexp_replace(coalesce(p_codigo, ''), '[^A-Za-z0-9]', '', 'g')) and ligada_em is null and criada_em > now() - interval '1 hour';
  if i is null then raise exception 'Código não encontrado ou vencido. Gere outro.'; end if;
  perform desligar_caixa();
  update caixas set ligada_em = now() where id = i;
  insert into caixa_predios values (m.condominio_id, i);
end $$;
-- Colocar mais um prédio em uma caixa que já funciona. Só roda no SQL Editor.
create function interno.juntar_predio(p_novo text, p_igual_a text, p_nomes text[]) returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare n bigint; k bigint; begin
  select id into strict n from condominios where nome = p_novo;
  select x.caixa_id into strict k from caixa_predios x join condominios c on c.id = x.condominio_id where c.nome = p_igual_a;
  update condominios set boleto_nomes = p_nomes where id = n;
  insert into caixa_predios values (n, k) on conflict (condominio_id) do update set caixa_id = excluded.caixa_id;
  return 'Pronto: os boletos de ' || p_novo || ' vão para a administração dele.';
end $$;
create or replace function ver_boletos() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; a boolean; begin
  select * into m from membros where usuario_id = auth.uid();
  if m.usuario_id is null then return null; end if;
  a := m.papel = 'adm';
  return json_build_object(
    'lista', (select coalesce(json_agg(linha), '[]') from (select b.id, p.nome u, b.apartamento_id ap, b.situacao s, b.linha l, b.valor v, b.vencimento d, b.recebido_em q, b.arquivo is not null pdf,
        case when a then b.remetente end de, case when a then b.assunto end t, case when a then b.problema end pr
      from boletos b left join apartamentos p on p.id = b.apartamento_id
      where b.condominio_id = m.condominio_id and ((a and b.situacao in ('Novo','Liberado')) or (b.situacao = 'Liberado' and b.apartamento_id = m.apartamento_id))
      order by coalesce(b.vencimento, b.recebido_em::date) desc, b.id desc limit 500) linha),
    'remetentes', case when a then (select coalesce(json_agg(email order by email), '[]') from boleto_remetentes where condominio_id = m.condominio_id) else '[]' end,
    'ligada', a and exists (select 1 from caixa_predios where condominio_id = m.condominio_id),
    'vista', case when a then (select date_trunc('minute', vista_em) from caixas where id = (select caixa_id from caixa_predios where condominio_id = m.condominio_id)) end,
    'nomes', (select to_json(boleto_nomes || nome) from condominios where id = m.condominio_id));
end $$;
revoke all on function interno.simples(text), interno.fala_do_predio(bigint, text), interno.acha_predio(bigint, text, text, text), interno.juntar_predio(text, text, text[]) from public;
