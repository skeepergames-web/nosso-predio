-- A administração pode baixar ou perdoar uma cobrança. O valor original e quem mudou ficam gravados.
alter table cobrancas drop constraint cobrancas_valor_check;
alter table cobrancas add constraint cobrancas_valor_check check (valor >= 0);
alter table cobrancas add column valor_original numeric(10,2), add column ajuste_motivo text not null default '', add column ajustada_por uuid, add column ajustada_em timestamptz;

create function flexibilizar_cobranca(p_id bigint, p_valor numeric, p_motivo text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare m membros := interno.quem('adm'); k cobrancas; cheio numeric; novo numeric := round(p_valor, 2); porque text := btrim(coalesce(p_motivo, '')); begin
  select * into k from cobrancas where id = p_id and condominio_id = m.condominio_id and cobrada_em is null for update;
  if k.id is null then raise exception 'Essa cobrança já foi concluída.'; end if;
  cheio := coalesce(k.valor_original, k.valor);
  if novo is null or novo < 0 or novo > cheio then raise exception 'O valor vai de R$ 0 até %.', interno.reais(cheio); end if;
  if novo = k.valor then raise exception 'Esse já é o valor da cobrança.'; end if;
  if length(porque) > 60 then raise exception 'Texto muito longo.'; end if;
  update cobrancas set valor = novo, valor_original = cheio, ajuste_motivo = porque, ajustada_por = auth.uid(), ajustada_em = now(),
    cobrada_em = case when novo = 0 then now() end where id = k.id;
  perform interno.avisa(k.condominio_id, k.apartamento_id, case when novo = 0 then 'Cobrança perdoada' else 'Valor da cobrança mudou' end,
    k.descricao || ', dia ' || to_char(k.dia, 'DD/MM') || case when novo = 0 then ': a administração perdoou a cobrança de ' || interno.reais(k.valor) || '.'
      else ': o valor passou de ' || interno.reais(k.valor) || ' para ' || interno.reais(novo) || '.' end || case when porque <> '' then ' Motivo: ' || porque || '.' else '' end, 'reservas');
end $$;
revoke all on function flexibilizar_cobranca(bigint, numeric, text) from public, anon, authenticated;
grant execute on function flexibilizar_cobranca(bigint, numeric, text) to authenticated;

create or replace function ver_reservas() returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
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
    'cob', (select coalesce(json_agg(linha), '[]') from (select k.id, p.nome u, k.motivo t, k.descricao x, k.dia d, k.valor v, k.valor_original vo, k.ajuste_motivo mo from cobrancas k join apartamentos p on p.id = k.apartamento_id
      where k.condominio_id = c.id and k.cobrada_em is null and (a or k.apartamento_id = m.apartamento_id) and (k.motivo = 'Multa' or k.dia <= interno.hoje()) order by k.dia, k.id) linha));
end $$;
