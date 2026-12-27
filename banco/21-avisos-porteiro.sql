-- O porteiro recebe no celular o que vai chegar hoje: visitas e encomendas. O que é para outro dia fica só na lista dele.
create function interno.ao_avisar_porteiro() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare a text; begin
  if new.dia <> interno.hoje() then return null; end if;
  select nome into a from apartamentos where id = new.apartamento_id;
  if tg_table_name = 'visitas' then
    perform interno.fila_papel(new.condominio_id, 'porteiro', 'Visita liberada para hoje', new.nome || ' (' || lower(new.tipo) || '), apto ' || a || '.', 'visitas', '');
  else
    perform interno.fila_papel(new.condominio_id, 'porteiro', 'Encomenda chega hoje', new.descricao || ', apto ' || a || '.', 'encomendas', '');
  end if;
  return null;
exception when others then raise warning 'aviso no celular: %', sqlerrm; return null; -- nunca desfaz a visita nem a encomenda
end $$;
create trigger push after insert on visitas for each row execute function interno.ao_avisar_porteiro();
create trigger push after insert on encomendas_esperadas for each row execute function interno.ao_avisar_porteiro();
revoke all on function interno.ao_avisar_porteiro() from public;
