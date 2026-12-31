insert into private.skins values ('cb', 'x') on conflict do nothing;
alter table private.gifts add column skin text references private.skins(id);
alter table private.gifts drop constraint gifts_coins_check;
alter table private.gifts add constraint gifts_something check (coins between 0 and 100000 and (coins > 0 or skin is not null));
-- pages from before this change only know about coins, so they leave skins for the new one
create or replace function public.gift_look() returns jsonb language sql volatile security definer set search_path = '' as $$
  with g as (update private.gifts set seen = true where player = auth.uid() and not seen and skin is null returning coins, sender)
  select jsonb_build_object('coins', coalesce(sum(coins), 0), 'from', max(sender)) from g $$;
create function public.gift_open() returns jsonb language sql volatile security definer set search_path = '' as $$
  with n as (select id from private.gifts where player = auth.uid() and not seen and skin is not null order by id limit 1),
  g as (update private.gifts set seen = true where player = auth.uid() and not seen and (skin is null or id in (select id from n)) returning coins, sender, skin)
  select jsonb_build_object('coins', coalesce(sum(coins), 0), 'skin', max(skin), 'from', max(sender)) from g $$;
revoke execute on function public.gift_open() from public, anon;
grant execute on function public.gift_open() to authenticated;
-- run by the owner from the dashboard only
create function private.gift_skin(p_name text, p_skin text, p_from text) returns text language plpgsql set search_path = '' as $$
declare v uuid; begin
  select id into v from private.players where uname = lower(p_name); if v is null then raise exception 'no player %', p_name; end if;
  if exists (select 1 from private.players where id = v and p_skin = any(own)) then return 'already has it'; end if;
  insert into private.gifts(player, coins, sender, skin) values (v, 0, p_from, p_skin); update private.players set own = own || p_skin where id = v; return 'given'; end $$;
revoke execute on function private.gift_skin(text, text, text) from public, anon, authenticated;
