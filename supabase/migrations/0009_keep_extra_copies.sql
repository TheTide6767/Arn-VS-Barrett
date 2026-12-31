-- "own" may now hold the same skin more than once
create or replace function public.open_crate() returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; x int; k text; s text; dup boolean; ids text[];
begin
  select * into p from private.players where id = auth.uid() for update;
  if not found then raise exception 'no account'; end if;
  if p.coins < 1000 then raise exception 'not enough coins'; end if;
  x := private.roll(1000);
  k := case when x < 1 then 'm' when x < 91 then 'e' when x < 191 then 'r' when x < 441 then 'u' else 'c' end;
  select array_agg(id order by id) into ids from private.skins where rarity = k;
  s := ids[1 + private.roll(array_length(ids, 1))];
  dup := s = any(p.own);
  update private.players set coins = coins - 1000, own = own || s where id = p.id returning * into p;
  if k in ('e','m') then perform realtime.send(jsonb_build_object('id', s, 'n', p.username), 'pull', 'pulls', true); end if;
  return jsonb_build_object('id', s, 'dup', dup, 'back', 0, 'me', private.shape(p));
end $$;

create or replace function private.can_trade(p private.players) returns text[] language sql stable set search_path = '' as $$
  select coalesce(array_agg(s order by s), '{}') from (select s, row_number() over (partition by s) k from unnest(p.own) s) q where k > (select count(*) from unnest(p.locked) l where l = q.s)
$$;
create or replace function private.trade_ok(a_ private.players, b_ private.players, give_ text[], get_ text[]) returns boolean language sql stable set search_path = '' as $$
  select give_ <@ private.can_trade(a_) and get_ <@ private.can_trade(b_)
$$;
-- hands over one copy of each. Clothes come off only when the last copy leaves
create or replace function private.swap(p private.players, minus text[], plus text[]) returns void language plpgsql set search_path = '' as $$
declare o text[];
begin
  o := array(select s from (select s, n, row_number() over (partition by s order by n) k from unnest(p.own) with ordinality u(s, n)) q where not (k = 1 and s = any(minus)) order by n) || plus;
  update private.players set own = o, eq = (select coalesce(jsonb_object_agg(k, v), '{}') from jsonb_each_text(p.eq) e(k, v) where v = any(o)) where id = p.id;
end $$;
revoke execute on function private.swap(private.players, text[], text[]) from public, anon, authenticated;

create function public.sell_extra(p_id text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; pay int;
begin
  select * into p from private.players where id = auth.uid() for update;
  if not found then raise exception 'no account'; end if;
  if (select count(*) from unnest(p.own) s where s = p_id) < 2 or not (p_id = any(private.can_trade(p))) then return jsonb_build_object('why', 'You have no extra of that skin.'); end if;
  select case rarity when 'c' then 100 when 'u' then 150 when 'r' then 300 when 'e' then 500 else 2500 end into pay from private.skins where id = p_id;
  perform private.swap(p, array[p_id], '{}');
  update private.players set coins = coins + pay where id = p.id returning * into p;
  return jsonb_build_object('pay', pay, 'me', private.shape(p));
end $$;
revoke execute on function public.sell_extra(text) from public, anon;
grant execute on function public.sell_extra(text) to authenticated;
