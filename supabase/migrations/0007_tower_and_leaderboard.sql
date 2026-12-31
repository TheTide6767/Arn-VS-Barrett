alter table private.players add column tw_run int, add column tw_at timestamptz, add column tw_ch text, add column tw_best int not null default 0, add column tw_week int, add column tw_wbest int not null default 0, add column tw_wch text, add column tw_wat timestamptz;

create or replace function private.shape(p private.players) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('n',p.username,'c',p.coins,'x',p.xp,'w',p.wins,'l',p.losses,'s',p.streak,'b',p.best,'f',p.fav,'t',p.title,'own',to_jsonb(p.own),'eq',p.eq,'imported',p.imported,'q',p.q,'tb',p.tw_best)
$$;

create function public.tower_go(p_ch text) returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  update private.players set tw_run = 0, tw_at = now(), tw_ch = case when p_ch ~ '^[a-z]$' then p_ch else 'b' end where id = auth.uid();
  if not found then raise exception 'no account'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- floors must be cleared in order, and no faster than a real fight takes
create function public.tower_up(p_floor int) returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; pay int; wk int := (floor(extract(epoch from now()) / 86400)::int + 3) / 7;
begin
  select * into p from private.players where id = auth.uid() for update;
  if not found then raise exception 'no account'; end if;
  if p.tw_run is null or p_floor is distinct from p.tw_run + 1 or p.tw_at > now() - interval '5 seconds' then return jsonb_build_object('why', 'order', 'me', private.shape(p)); end if;
  if p.day <> current_date then p.day := current_date; p.day_coins := 0; end if;
  pay := greatest(0, least(case when p_floor % 10 = 0 then 250 else 25 end, 15000 - p.day_coins));
  if p.tw_week is distinct from wk then p.tw_wbest := 0; end if;
  if p_floor > p.tw_wbest then p.tw_wbest := p_floor; p.tw_wch := p.tw_ch; p.tw_wat := now(); end if;
  update private.players set tw_run = p_floor, tw_at = now(), tw_best = greatest(tw_best, p_floor), tw_week = wk, tw_wbest = p.tw_wbest, tw_wch = p.tw_wch, tw_wat = p.tw_wat, coins = coins + pay, day = p.day, day_coins = p.day_coins + pay where id = p.id returning * into p;
  return jsonb_build_object('pay', pay, 'me', private.shape(p));
end $$;

create function public.tower_top() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'week', (select coalesce(jsonb_agg(jsonb_build_object('n', username, 'f', tw_wbest, 'c', tw_wch) order by tw_wbest desc, tw_wat), '[]') from (select * from private.players where tw_week = (floor(extract(epoch from now()) / 86400)::int + 3) / 7 and tw_wbest > 0 order by tw_wbest desc, tw_wat limit 20) a),
    'ever', (select coalesce(jsonb_agg(jsonb_build_object('n', username, 'f', tw_best) order by tw_best desc, uname), '[]') from (select * from private.players where tw_best > 0 order by tw_best desc, uname limit 20) b))
$$;
revoke execute on function public.tower_go(text), public.tower_up(int), public.tower_top() from public, anon;
grant execute on function public.tower_top() to anon;
grant execute on function public.tower_go(text), public.tower_up(int), public.tower_top() to authenticated;
