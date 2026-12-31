do $do$ declare d text := pg_get_functiondef('public.tower_up(int)'::regprocedure); begin
  if position('5 seconds' in d) = 0 then raise exception 'not found'; end if; execute replace(d, '5 seconds', '4 seconds'); end $do$;
