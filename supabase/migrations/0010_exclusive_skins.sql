-- 'x' skins never come from crates and cannot be carried in from an edited device save. The owner gives them out by hand
alter table private.skins drop constraint skins_rarity_check;
alter table private.skins add constraint skins_rarity_check check (rarity in ('c','u','r','e','m','x'));
insert into private.skins values ('zb', 'x');
do $do$ declare d text := pg_get_functiondef('public.import_save(jsonb)'::regprocedure); begin
  if position('s.rarity <> ''m''' in d) = 0 then raise exception 'not found'; end if;
  execute replace(d, 's.rarity <> ''m''', 's.rarity not in (''m'',''x'')'); end $do$;
