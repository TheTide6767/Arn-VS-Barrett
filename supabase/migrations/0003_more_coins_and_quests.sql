alter table private.players add column q jsonb not null default '{}';

-- today's three quests and this week's two. Everyone gets the same ones. The game holds the same list, so change both together
create function private.quest_list(d int) returns table(slot int, kind text, goal int, pay int, ch text) language sql immutable set search_path = '' as $$
  select 0, (array['play','win','ult','play','ult'])[1 + d % 5], (array[3,2,3,4,4])[1 + d % 5], 150, null::text
  union all select 1, 'as', 1, 200, substr('bjcralgmtzsnoxhdkeq', 1 + (d * 7) % 19, 1)
  union all select 2, (array['fin','perfect','win','hard','fin','combo','hard'])[1 + d % 7], (array[2,1,5,2,3,5,3])[1 + d % 7], 300, null
  union all select 3, (array['win','play','ult'])[1 + ((d + 3) / 7) % 3], (array[15,25,20])[1 + ((d + 3) / 7) % 3], 1000, null
  union all select 4, (array['fin','combo','hard'])[1 + ((d + 3) / 7) % 3], (array[8,20,6])[1 + ((d + 3) / 7) % 3], 1000, null
$$;

create function private.num(j jsonb, k text, top int) returns int language sql immutable set search_path = '' as $$
  select case when j->>k ~ '^\d{1,6}$' then least(top, (j->>k)::int) else 0 end
$$;

-- one finished match moves the quests along. Returns the new progress, the coins earned and which quests got finished
create function private.quest_step(q0 jsonb, d int, won boolean, hard boolean, st jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$
declare w int := (d + 3) / 7; p int[] := '{0,0,0,0,0}'; bonus boolean := false; first_ int := private.num(q0, 'fw', 999999); pay int := 0; done jsonb := '[]'; r record; was int; add_ int; i int;
begin
  if private.num(q0, 'd', 999999) = d then for i in 0..2 loop p[i+1] := least(99, coalesce((q0->'p'->>i)::int, 0)); end loop; bonus := coalesce((q0->>'b')::int, 0) = 1; end if;
  if private.num(q0, 'w', 999999) = w then for i in 3..4 loop p[i+1] := least(99, coalesce((q0->'p'->>i)::int, 0)); end loop; end if;
  if won and first_ <> d then first_ := d; pay := pay + 250; done := done || '"first"'::jsonb; end if;
  for r in select * from private.quest_list(d) order by slot loop
    was := p[r.slot+1];
    add_ := case r.kind when 'play' then 1 when 'win' then won::int when 'hard' then (won and hard)::int when 'as' then (won and st->>'ch' = r.ch)::int
      when 'fin' then case when won then private.num(st, 'f', 1) else 0 end when 'ult' then private.num(st, 'u', 6) when 'combo' then private.num(st, 'c', 6) when 'perfect' then private.num(st, 'p', 2) else 0 end;
    p[r.slot+1] := least(r.goal, was + coalesce(add_, 0));
    if was < r.goal and p[r.slot+1] >= r.goal then pay := pay + r.pay; done := done || to_jsonb(r.slot); end if;
  end loop;
  if not bonus and not exists (select 1 from private.quest_list(d) l where l.slot < 3 and p[l.slot+1] < l.goal) then bonus := true; pay := pay + 350; done := done || '"all"'::jsonb; end if;
  return jsonb_build_object('q', jsonb_build_object('d', d, 'w', w, 'p', to_jsonb(p), 'b', bonus::int, 'fw', first_), 'pay', pay, 'done', done);
end $$;

create or replace function private.shape(p private.players) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('n',p.username,'c',p.coins,'x',p.xp,'w',p.wins,'l',p.losses,'s',p.streak,'b',p.best,'f',p.fav,'t',p.title,'own',to_jsonb(p.own),'eq',p.eq,'imported',p.imported,'q',p.q)
$$;

drop function public.claim_result(boolean, boolean, int);
create function public.claim_result(p_won boolean, p_online boolean, p_diff int, p_stats jsonb default '{}') returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; pay int; pts int := 0; s jsonb; day_ int := floor(extract(epoch from now()) / 86400);
begin
  select * into p from private.players where id = auth.uid() for update;
  if not found then raise exception 'no account'; end if;
  p_won := coalesce(p_won, false); p_online := coalesce(p_online, false); p_diff := least(2, greatest(0, coalesce(p_diff, 0)));
  if (case when p_online then p.last_net > now() - interval '20 seconds' else p.last_ai > now() - interval '15 seconds' end) then return jsonb_build_object('pay', 0, 'pts', 0, 'qpay', 0, 'done', '[]'::jsonb, 'me', private.shape(p)); end if;
  if p.day <> current_date then p.day := current_date; p.day_coins := 0; end if;
  if p_online then
    p.last_net := now();
    if p_won then p.wins := p.wins + 1; p.streak := p.streak + 1; p.best := greatest(p.best, p.streak); pay := 200 + private.roll(51); pts := 50 + least(20, p.streak * 2);
    else p.losses := p.losses + 1; p.streak := 0; pay := 50; pts := 15; end if;
  else
    p.last_ai := now(); pay := case when p_won then 60 + 15 * p_diff + private.roll(11) else 15 end;
  end if;
  pay := greatest(0, least(pay, 15000 - p.day_coins));
  s := private.quest_step(p.q, day_, p_won, p_diff = 2 or p_online, case when jsonb_typeof(p_stats) = 'object' then p_stats else '{}' end);
  update private.players set wins = p.wins, losses = p.losses, streak = p.streak, best = p.best, xp = xp + pts, coins = coins + pay + (s->>'pay')::int, last_ai = p.last_ai, last_net = p.last_net, day = p.day, day_coins = p.day_coins + pay, q = s->'q' where id = p.id returning * into p;
  return jsonb_build_object('pay', pay, 'pts', pts, 'qpay', (s->>'pay')::int, 'done', s->'done', 'me', private.shape(p));
end $$;
revoke execute on function public.claim_result(boolean, boolean, int, jsonb) from public, anon;
grant execute on function public.claim_result(boolean, boolean, int, jsonb) to authenticated;
