create index on private.players (xp desc, username);
-- the 50 highest levels, plus where you are if you are further down. Only what other players can already see
create function public.rank_top() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'top', (select coalesce(jsonb_agg(jsonb_build_object('n', username, 'x', xp, 'w', wins, 'l', losses, 't', title, 'c', fav) order by xp desc, wins desc, username), '[]') from (select * from private.players order by xp desc, wins desc, username limit 50) q),
    'all', (select count(*) from private.players),
    'me', (select 1 + count(*) from private.players p, private.players m where m.id = auth.uid() and (p.xp > m.xp or p.xp = m.xp and (p.wins > m.wins or p.wins = m.wins and p.username < m.username))))
$$;
revoke execute on function public.rank_top() from public;
grant execute on function public.rank_top() to anon, authenticated;
