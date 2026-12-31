-- wins and losses are not shown on the board any more, so they are not sent either
create or replace function public.rank_top() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'top', (select coalesce(jsonb_agg(jsonb_build_object('n', username, 'x', xp, 't', title, 'c', fav) order by xp desc, wins desc, username), '[]') from (select * from private.players order by xp desc, wins desc, username limit 50) q),
    'all', (select count(*) from private.players),
    'me', (select 1 + count(*) from private.players p, private.players m where m.id = auth.uid() and (p.xp > m.xp or p.xp = m.xp and (p.wins > m.wins or p.wins = m.wins and p.username < m.username))))
$$;
