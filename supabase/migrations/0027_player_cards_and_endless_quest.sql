-- what anybody may see about a player. No coins, no record, nothing about their login. People who blocked you stay hidden
create function public.player_card(p_name text) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('n', p.username, 'x', p.xp, 't', p.title, 'f', p.fav, 'eq', p.eq, 'own', (select coalesce(jsonb_agg(distinct s), '[]') from unnest(p.own) s),
    'tb', p.tw_best, 'b', p.best, 'mv', cardinality(p.mv), 'mvon', p.mv_on, 'days', greatest(0, floor(extract(epoch from now() - p.created) / 86400))::int, 'played', p.played,
    'rank', (select 1 + count(*) from private.players o where o.xp > p.xp or o.xp = p.xp and (o.wins > p.wins or o.wins = p.wins and o.username < p.username)))
  from private.players p where p.uname = lower(p_name) and (auth.uid() is null or auth.uid() = p.id or not private.blocked(auth.uid(), p.id))
$$;
revoke execute on function public.player_card(text) from public;
grant execute on function public.player_card(text) to anon, authenticated;

-- the endless quest: win 3 matches for 200 coins, then it starts over. r is how far along you are, rn is how often you finished it
do $do$ declare a text; b text; begin
  a := pg_get_functiondef('private.quest_step(jsonb,integer,boolean,boolean,jsonb)'::regprocedure);
  b := replace(a, 'add_ int; i int;', 'add_ int; i int; lr int := private.num(q0, ''r'', 2); ln int := private.num(q0, ''rn'', 999998); lp int := 0;');
  b := replace(b, '  return jsonb_build_object(''q'',', '  if won then lr := lr + 1; if lr >= 3 then lr := 0; ln := ln + 1; lp := 200; done := done || ''"loop"''::jsonb; end if; end if;' || chr(10) || '  return jsonb_build_object(''loop'', lp, ''q'',');
  b := replace(b, '''fw'', first_)', '''fw'', first_, ''r'', lr, ''rn'', ln)');
  if b not like '%lp := 200%' or b not like '%''rn'', ln%' or b not like '%''loop'', lp%' then raise exception 'step not changed'; end if; execute b;
  -- its coins count towards the daily limit, like coins from matches
  a := pg_get_functiondef('public.claim_result(boolean,boolean,integer,jsonb)'::regprocedure);
  b := replace(a, 'pts int := 0; s jsonb;', 'pts int := 0; lp int; s jsonb;');
  b := replace(b, '  update private.players set played', '  lp := greatest(0, least((s->>''loop'')::int, 15000 - p.day_coins - pay));' || chr(10) || '  update private.players set played');
  b := replace(b, 'coins + pay + (s->>''pay'')::int,', 'coins + pay + lp + (s->>''pay'')::int,'); b := replace(b, 'day_coins = p.day_coins + pay,', 'day_coins = p.day_coins + pay + lp,');
  b := replace(b, '''qpay'', (s->>''pay'')::int', '''qpay'', lp + (s->>''pay'')::int');
  if b not like '%+ pay + lp + (s%' or b not like '%lp := greatest%' or b not like '%''qpay'', lp + (s%' or b not like '%+ pay + lp, q%' and b not like '%day_coins + pay + lp,%' then raise exception 'claim not changed'; end if; execute b;
end $do$;
