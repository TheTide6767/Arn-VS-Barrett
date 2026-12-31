do $do$ declare d text := pg_get_functiondef('public.boss_hit(integer)'::regprocedure); begin
  d := replace(replace(replace(replace(d, 'best uuid;', 'v_top uuid;'), 'into best from', 'into v_top from'), 'when id = best then', 'when id = v_top then'), 'when best = auth.uid()', 'when v_top = auth.uid()');
  if d ~ '\mbest\M' then raise exception 'still there'; end if; execute d; end $do$;
