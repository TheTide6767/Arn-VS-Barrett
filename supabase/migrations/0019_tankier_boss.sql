-- about four times the health: at least 10,000, and more when many people fought in the last few days
do $do$ declare d text := pg_get_functiondef('private.boss_row()'::regprocedure); n text; begin
  n := replace(d, 'greatest(2400, n * 900)', 'greatest(10000, n * 2500)');
  if n = d then raise exception 'nothing changed'; end if; execute n; end $do$;
-- today's boss too, keeping the damage it already took
update private.boss set hp = 10000 - (max - hp), max = 10000 where day = private.today() and beaten is null and max < 10000;
