-- A bola de pilates saiu da lista até ser revisada.
alter table condominios alter column academia_aparelhos set default
  '[{"n":"Esteira","q":1},{"n":"Bicicleta","q":1},{"n":"Halteres","q":1},{"n":"Estação de musculação","q":1}]';
