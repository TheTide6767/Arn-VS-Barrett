do $do$ declare d text; o text; begin
  o := pg_get_functiondef('public.import_save(jsonb)'::regprocedure); d := o;
  d := replace(d, 'own = bring, locked = bring,', 'own = own || array(select b from unnest(bring) b where b <> all(own)), locked = locked || array(select b from unnest(bring) b where b <> all(own)),');
  d := replace(d, 'xp = least(', 'xp = xp + least(');
  d := replace(d, 'wins = least(', 'wins = wins + least(');
  d := replace(d, 'best = least(50, greatest(0,', 'best = least(50, greatest(best,');
  if d not like '%own = own ||%' or d not like '%xp = xp + least(%' or d not like '%wins = wins + least(%' or d not like '%greatest(best,%' then raise exception 'text not found: %', o; end if;
  execute d;
end $do$;
