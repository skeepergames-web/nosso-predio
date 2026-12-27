-- Trava no próprio banco: nada pode juntar o apartamento de um prédio com outro prédio,
-- mesmo que uma função tenha erro no futuro.
alter table apartamentos add constraint apartamentos_id_predio unique (id, condominio_id);
do $$ declare t record; begin
  for t in select c.table_name n from information_schema.columns c join information_schema.columns d on d.table_schema = c.table_schema and d.table_name = c.table_name and d.column_name = 'condominio_id'
      join information_schema.tables b on b.table_schema = c.table_schema and b.table_name = c.table_name and b.table_type = 'BASE TABLE'
      where c.table_schema = 'public' and c.column_name = 'apartamento_id' order by 1 loop
    execute format('alter table public.%I add constraint %I foreign key (apartamento_id, condominio_id) references public.apartamentos (id, condominio_id) on delete cascade', t.n, t.n || '_mesmo_predio');
  end loop;
end $$;
