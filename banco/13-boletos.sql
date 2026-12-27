-- Boletos que chegam por e-mail. Nada aparece para o morador antes de a administração liberar.
create table caixas (                       -- o programa que lê o e-mail; a chave dele fica só como resumo (sha256)
  id bigint generated always as identity primary key,
  condominio_id bigint unique references condominios on delete cascade,
  codigo text not null, chave_hash text not null unique,
  criada_em timestamptz not null default now(), ligada_em timestamptz, vista_em timestamptz
);
create table boleto_remetentes (
  condominio_id bigint not null references condominios on delete cascade,
  email text not null check (email = lower(email)), primary key (condominio_id, email)
);
create table boletos (
  id bigint generated always as identity primary key,
  condominio_id bigint not null references condominios on delete cascade,
  apartamento_id bigint references apartamentos on delete cascade,
  mensagem text not null, anexo int not null, remetente text not null, assunto text not null, recebido_em timestamptz not null,
  arquivo text, resumo text, problema text not null default '',
  situacao text not null default 'Novo' check (situacao in ('Novo','Liberado','Recusado','Retirado')),
  linha text, valor numeric(12,2), vencimento date,
  respondido_por uuid, respondido_em timestamptz,
  unique (condominio_id, mensagem, anexo),
  check (situacao <> 'Liberado' or (apartamento_id is not null and arquivo is not null))
);
create index on boletos (apartamento_id);
create index on boletos (condominio_id, resumo);
alter table caixas enable row level security; alter table boleto_remetentes enable row level security; alter table boletos enable row level security;
revoke all on caixas, boleto_remetentes, boletos from anon, authenticated;

-- Acha o apartamento no assunto. Na dúvida (nenhum ou mais de um), devolve nulo e a administração escolhe.
create function interno.acha_apartamento(p_condo bigint, p_assunto text) returns bigint language plpgsql stable security definer set search_path = public, pg_temp as $$
declare s text := upper(p_assunto); a record; p text[]; n int := 0; r bigint; ok boolean; begin
  for a in select id, upper(nome) nome from apartamentos where condominio_id = p_condo loop
    p := regexp_match(a.nome, '^\s*(\d+)[\s/-]*([A-Z]*)\s*$');
    if p is null then ok := position(a.nome in s) > 0;
    elsif p[2] = '' then ok := s ~ ('(^|[^0-9])' || p[1] || '([^0-9]|$)');
    else ok := s ~ ('(^|[^0-9])' || p[1] || '[\s/,.-]*((BLOCO|BL|TORRE)[\s.:]*)?' || p[2] || '([^A-Z]|$)')
      or s ~ ('(BLOCO|BL|TORRE)[\s.:]*' || p[2] || '[^A-Z0-9]+[^0-9]*' || p[1] || '([^0-9]|$)'); end if;
    if ok then n := n + 1; r := a.id; end if;
  end loop;
  return case when n = 1 then r end;
end $$;

-- Confere os dígitos da linha digitável (47 números) e tira dela o valor e o vencimento.
create function interno.le_linha(p text, out linha text, out valor numeric, out vencimento date) language plpgsql immutable as $$
declare d text := regexp_replace(coalesce(p, ''), '\D', '', 'g'); f text; t int; x int; i int; b text; begin
  if length(d) <> 47 then return; end if;
  foreach f in array array[substr(d,1,10), substr(d,11,11), substr(d,22,11)] loop
    t := 0;
    for i in 1..length(f)-1 loop
      x := substr(f, length(f)-i, 1)::int * case when i % 2 = 1 then 2 else 1 end; t := t + x/10 + x%10;
    end loop;
    if (10 - t % 10) % 10 <> right(f, 1)::int then return; end if;
  end loop;
  b := substr(d,1,4) || substr(d,34,14) || substr(d,5,5) || substr(d,11,10) || substr(d,22,10);
  t := 0;
  for i in 1..43 loop t := t + substr(b, 44-i, 1)::int * (2 + (i-1) % 8); end loop;
  x := 11 - t % 11; if x > 9 then x := 1; end if;
  if x <> substr(d,33,1)::int then return; end if;
  linha := d; valor := nullif(substr(d,38,10)::numeric / 100, 0);
  if substr(d,34,4)::int >= 1000 then vencimento := date '2022-05-29' + substr(d,34,4)::int; end if;
end $$;

create function interno.caixa(p_chave text) returns public.caixas language plpgsql security definer set search_path = public, pg_temp as $$
declare k caixas; begin
  update caixas set vista_em = now() where chave_hash = encode(sha256(convert_to(coalesce(p_chave, ''), 'UTF8')), 'hex') and condominio_id is not null returning * into k;
  if k.id is null then raise exception 'Caixa não ligada.'; end if;
  return k;
end $$;

-- Usadas pelo programa do e-mail, que não tem conta no app: a chave dele é conferida em cada chamada.
create function caixa_pedir(p_codigo text, p_chave_hash text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if p_codigo !~ '^[A-Z2-9]{8}$' or p_chave_hash !~ '^[0-9a-f]{64}$' then raise exception 'Pedido inválido.'; end if;
  delete from caixas where condominio_id is null and criada_em < now() - interval '1 hour';
  if (select count(*) from caixas where condominio_id is null) >= 50 then raise exception 'Muitos pedidos. Tente mais tarde.'; end if;
  insert into caixas (codigo, chave_hash) values (p_codigo, p_chave_hash);
end $$;
create function caixa_consultar(p_chave text, p_mensagens text[]) returns json language plpgsql security definer set search_path = public, pg_temp as $$
declare k caixas := interno.caixa(p_chave); begin
  return json_build_object('remetentes', (select coalesce(json_agg(email), '[]') from boleto_remetentes where condominio_id = k.condominio_id),
    'faltam', (select coalesce(json_agg(m), '[]') from unnest(p_mensagens) m where not exists (select 1 from boletos where condominio_id = k.condominio_id and mensagem = m and anexo = 0)));
end $$;
create function caixa_entregar(p_chave text, p_mensagem text, p_anexo int, p_remetente text, p_assunto text, p_recebido timestamptz, p_confirmado boolean, p_arquivo text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare k caixas := interno.caixa(p_chave); ap bigint; pr text := ''; h text; arq text := p_arquivo; begin
  if not exists (select 1 from boleto_remetentes where condominio_id = k.condominio_id and email = lower(p_remetente)) then raise exception 'Remetente não autorizado.'; end if;
  if length(p_mensagem) > 100 or length(arq) > 6000000 then raise exception 'Mensagem grande demais.'; end if;
  ap := interno.acha_apartamento(k.condominio_id, p_assunto);
  if p_confirmado is not true then pr := 'O e-mail diz ser desse remetente, mas o Gmail não confirmou. Pode ser golpe.'; arq := null;
  elsif arq is null then pr := 'O e-mail veio sem PDF que dê para abrir.';
  elsif arq !~ '^JVBERi0[A-Za-z0-9+/]*=*$' then pr := 'O anexo não é um PDF.'; arq := null;
  else
    h := md5(arq);
    if exists (select 1 from boletos where condominio_id = k.condominio_id and resumo = h and situacao in ('Novo','Liberado')) then pr := 'Esse mesmo PDF já chegou antes.';
    elsif ap is null then pr := 'Não achei o apartamento no assunto.'; end if;
  end if;
  insert into boletos (condominio_id, apartamento_id, mensagem, anexo, remetente, assunto, recebido_em, arquivo, resumo, problema)
    values (k.condominio_id, ap, p_mensagem, p_anexo, lower(p_remetente), left(coalesce(nullif(btrim(p_assunto), ''), 'Sem assunto'), 200), p_recebido, arq, h, pr) on conflict do nothing;
end $$;

-- Administração
create function ligar_caixa(p_codigo text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); i bigint; begin
  select id into i from caixas where codigo = upper(regexp_replace(coalesce(p_codigo, ''), '[^A-Za-z0-9]', '', 'g')) and condominio_id is null and criada_em > now() - interval '1 hour';
  if i is null then raise exception 'Código não encontrado ou vencido. Gere outro.'; end if;
  delete from caixas where condominio_id = m.condominio_id;
  update caixas set condominio_id = m.condominio_id, ligada_em = now() where id = i;
end $$;
create function desligar_caixa() returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); begin delete from caixas where condominio_id = m.condominio_id; end $$;
create function mudar_remetente(p_email text, p_aceitar boolean) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); e text := lower(btrim(coalesce(p_email, ''))); begin
  if not p_aceitar then delete from boleto_remetentes where condominio_id = m.condominio_id and email = e; return; end if;
  if e !~ '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$' or length(e) > 120 then raise exception 'Escreva um e-mail válido.'; end if;
  if (select count(*) from boleto_remetentes where condominio_id = m.condominio_id) >= 10 then raise exception 'São até 10 e-mails.'; end if;
  insert into boleto_remetentes values (m.condominio_id, e) on conflict do nothing;
end $$;
create function liberar_boleto(p_id bigint, p_apartamento bigint, p_linha text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); b boletos; l record; begin
  if not exists (select 1 from apartamentos where id = p_apartamento and condominio_id = m.condominio_id) then raise exception 'Escolha o apartamento.'; end if;
  select * into l from interno.le_linha(p_linha);
  update boletos set situacao = 'Liberado', apartamento_id = p_apartamento, linha = l.linha, valor = l.valor, vencimento = l.vencimento, respondido_por = auth.uid(), respondido_em = now()
    where id = p_id and condominio_id = m.condominio_id and situacao = 'Novo' and arquivo is not null returning * into b;
  if b.id is null then raise exception 'Esse boleto já foi respondido ou não tem PDF.'; end if;
  perform interno.avisa(b.condominio_id, b.apartamento_id, 'Boleto disponível', 'Seu boleto do condomínio chegou' || case when b.valor is not null then ', no valor de ' || interno.reais(b.valor) else '' end ||
    case when b.vencimento is not null then ', com vencimento em ' || to_char(b.vencimento, 'DD/MM/YYYY') else '' end || '.', 'boletos');
end $$;
create function recusar_boleto(p_id bigint) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); b boletos; begin
  select * into b from boletos where id = p_id and condominio_id = m.condominio_id and situacao in ('Novo','Liberado') for update;
  if b.id is null then raise exception 'Esse boleto já foi respondido.'; end if;
  update boletos set situacao = case b.situacao when 'Novo' then 'Recusado' else 'Retirado' end, arquivo = null, respondido_por = auth.uid(), respondido_em = now() where id = b.id;
  if b.situacao = 'Liberado' then perform interno.avisa(b.condominio_id, b.apartamento_id, 'Boleto retirado', 'A administração retirou um boleto do app. Não pague esse boleto antes de falar com ela.', 'boletos'); end if;
end $$;

create function ver_boletos() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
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
    'ligada', a and exists (select 1 from caixas where condominio_id = m.condominio_id),
    'vista', case when a then (select date_trunc('minute', vista_em) from caixas where condominio_id = m.condominio_id) end);
end $$;
create function boleto_pdf(p_id bigint) returns text language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m membros; begin
  select * into m from membros where usuario_id = auth.uid();
  return (select arquivo from boletos where id = p_id and condominio_id = m.condominio_id and (m.papel = 'adm' or (situacao = 'Liberado' and apartamento_id = m.apartamento_id)));
end $$;

do $$ declare f text; begin
  foreach f in array array['ligar_caixa(text)','desligar_caixa()','mudar_remetente(text,boolean)','liberar_boleto(bigint,bigint,text)','recusar_boleto(bigint)','ver_boletos()','boleto_pdf(bigint)','caixa_pedir(text,text)','caixa_consultar(text,text[])','caixa_entregar(text,text,int,text,text,timestamptz,boolean,text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || f || ' to ' || case when f like 'caixa\_%' then 'anon' else 'authenticated' end;
  end loop;
end $$;
revoke all on function interno.acha_apartamento(bigint, text), interno.le_linha(text), interno.caixa(text) from public;
