do $do$ declare d text := pg_get_functiondef('public.tower_up(int)'::regprocedure); begin
  if position('when p_floor % 10 = 0 then 250 else 25 end' in d) = 0 then raise exception 'not found'; end if;
  execute replace(d, 'when p_floor % 10 = 0 then 250 else 25 end', 'when p_floor % 10 = 0 then 400 when p_floor % 5 = 0 then 100 else 40 end'); end $do$;
