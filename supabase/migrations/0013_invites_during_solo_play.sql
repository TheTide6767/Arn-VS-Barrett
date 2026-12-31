do $do$ declare d text := pg_get_functiondef('public.here(text)'::regprocedure); begin
  if position('''menu'',''fight'',''watch'',''off''' in d) = 0 then raise exception 'not found'; end if;
  execute replace(d, '''menu'',''fight'',''watch'',''off''', '''menu'',''solo'',''fight'',''watch'',''off'''); end $do$;
