insert into private.skins values ('v0','c'),('v1','u'),('v2','r'),('v3','e'),('vg','g') on conflict do nothing;
do $do$ declare a text; b text; begin
  a := pg_get_functiondef('public.claim_result(boolean,boolean,integer,jsonb)'::regprocedure); b := replace(a, '[bjcralgmtzsnoxhdkeqf]', '[bjcralgmtzsnoxhdkeqfv]'); if a = b then raise exception 'claim'; end if; execute b;
  a := pg_get_functiondef('private.boss_row'::regproc); b := replace(a, '''bjcralgmtzsnoxhdkeqf'', 1 + (d * 11 + 5) % 20', '''bjcralgmtzsnoxhdkeqfv'', 1 + (d * 11 + 5) % 21'); if a = b then raise exception 'boss'; end if; execute b;
end $do$;
