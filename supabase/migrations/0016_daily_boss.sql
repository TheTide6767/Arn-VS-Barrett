create table private.boss (day int primary key, ch text not null, max int not null, hp int not null check (hp >= 0), beaten timestamptz);
create table private.boss_hits (day int not null references private.boss(day) on delete cascade, player uuid not null references private.players(id) on delete cascade, dmg int not null default 0, tries int not null default 0, at timestamptz, primary key (day, player));
create index on private.boss_hits (player);
alter table private.boss enable row level security;
alter table private.boss_hits enable row level security;

create function private.today() returns int language sql stable set search_path = '' as $$ select floor(extract(epoch from now()) / 86400)::int $$;
-- makes today's boss the first time anybody looks. Its health follows how many people fought in the last few days
create function private.boss_row() returns private.boss language plpgsql security definer set search_path = '' as $$
declare d int := private.today(); b private.boss; n int; m int;
begin
  select * into b from private.boss where day = d; if found then return b; end if;
  select coalesce(max(c), 0) into n from (select count(*) c from private.boss_hits where day between d - 3 and d - 1 and dmg > 0 group by day) q;
  m := least(200000, greatest(2400, n * 900));
  insert into private.boss(day, ch, max, hp) values (d, substr('bjcralgmtzsnoxhdkeqf', 1 + (d * 11 + 5) % 20, 1), m, m) on conflict do nothing;
  select * into b from private.boss where day = d; return b;
end $$;

create function public.boss_now() returns jsonb language plpgsql security definer set search_path = '' as $$
declare b private.boss := private.boss_row();
begin
  return jsonb_build_object('day', b.day, 'ch', b.ch, 'max', b.max, 'hp', b.hp, 'beaten', b.beaten is not null,
    'top', (select coalesce(jsonb_agg(jsonb_build_object('n', username, 'd', dmg) order by dmg desc, username), '[]') from (select p.username, h.dmg from private.boss_hits h join private.players p on p.id = h.player where h.day = b.day and h.dmg > 0 order by h.dmg desc, p.username limit 20) q),
    'me', (select jsonb_build_object('d', dmg, 'tries', tries) from private.boss_hits where day = b.day and player = auth.uid()));
end $$;

create function public.boss_go() returns jsonb language plpgsql security definer set search_path = '' as $$
declare b private.boss := private.boss_row(); h private.boss_hits;
begin
  if not exists (select 1 from private.players where id = auth.uid()) then raise exception 'no account'; end if;
  if b.beaten is not null then return jsonb_build_object('why', 'The boss is already down! A new one comes tomorrow.'); end if;
  insert into private.boss_hits(day, player) values (b.day, auth.uid()) on conflict do nothing;
  select * into h from private.boss_hits where day = b.day and player = auth.uid() for update;
  if h.tries >= 3 then return jsonb_build_object('why', 'You used all 3 tries today. Come back tomorrow!'); end if;
  update private.boss_hits set tries = tries + 1, at = now() where day = b.day and player = auth.uid();
  return jsonb_build_object('ok', true, 'hp', b.hp, 'max', b.max);
end $$;

-- one try, one result. The damage has to fit the time that really passed
create function public.boss_hit(p_dmg int) returns jsonb language plpgsql security definer set search_path = '' as $$
declare b private.boss; h private.boss_hits; p private.players; d int; secs numeric; pay int; won boolean := false; best uuid; bonus int := 0;
begin
  select * into h from private.boss_hits where player = auth.uid() and at is not null order by day desc limit 1 for update;
  if not found then return jsonb_build_object('why', 'none'); end if;
  secs := extract(epoch from now() - h.at);
  update private.boss_hits set at = null where day = h.day and player = h.player;
  select * into b from private.boss where day = h.day for update;
  if secs > 400 then return jsonb_build_object('why', 'late'); end if;
  d := greatest(0, least(coalesce(p_dmg, 0), 1200, floor(secs * 22)::int));
  update private.boss_hits set dmg = dmg + d where day = h.day and player = h.player;
  pay := least(200, d / 4);
  if b.beaten is null then
    update private.boss set hp = greatest(0, hp - d), beaten = case when hp - d <= 0 then now() end where day = b.day returning * into b;
    if b.beaten is not null then
      won := true;
      select player into best from private.boss_hits where day = b.day and dmg > 0 order by dmg desc, player limit 1;
      perform 1 from private.players where id in (select player from private.boss_hits where day = b.day and dmg > 0) order by id for update;
      update private.players set coins = coins + 500 + case when id = best then 500 else 0 end where id in (select player from private.boss_hits where day = b.day and dmg > 0);
      bonus := 500 + case when best = auth.uid() then 500 else 0 end;
    end if;
  end if;
  update private.players set coins = coins + pay where id = auth.uid() returning * into p;
  if won then perform realtime.send(jsonb_build_object('n', p.username, 'ch', b.ch), 'boss', 'pulls', true); end if;
  return jsonb_build_object('d', d, 'pay', pay, 'bonus', bonus, 'won', won, 'hp', b.hp, 'max', b.max, 'me', private.shape(p));
end $$;
revoke execute on function private.today(), private.boss_row() from public, anon, authenticated;
revoke execute on function public.boss_now(), public.boss_go(), public.boss_hit(int) from public, anon;
grant execute on function public.boss_now() to anon;
grant execute on function public.boss_now(), public.boss_go(), public.boss_hit(int) to authenticated;
