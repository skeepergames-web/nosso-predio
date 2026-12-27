-- Academia: o morador só marca horário para hoje.
alter table condominios alter column academia_dias set default 1;
update condominios set academia_dias = 1 where academia_dias <> 1;
