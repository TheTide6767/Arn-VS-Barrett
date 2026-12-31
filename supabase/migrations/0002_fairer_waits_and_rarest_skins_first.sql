do $do$
declare d text;
begin
  d := pg_get_functiondef('public.claim_result(boolean,boolean,int)'::regprocedure);
  d := replace(replace(d, '''40 seconds''', '''20 seconds'''), '''25 seconds''', '''15 seconds''');
  execute d;
  d := pg_get_functiondef('public.import_save(jsonb)'::regprocedure);
  if position('select distinct s.id from' in d) = 0 or position('order by s.id limit 12' in d) = 0 then raise exception 'import_save text not found'; end if;
  d := replace(replace(d, 'select distinct s.id from', 'select s.id from'), 'order by s.id limit 12', 'order by position(s.rarity in ''eruc''), s.id limit 12');
  execute d;
end $do$;
