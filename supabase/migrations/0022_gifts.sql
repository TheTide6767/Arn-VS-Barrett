-- a note that pops up once, the next time the player opens the game. The coins are added when the gift is sent
create table private.gifts (id bigint generated always as identity primary key, player uuid not null references private.players(id) on delete cascade, coins int not null check (coins between 1 and 100000), sender text not null, at timestamptz not null default now(), seen boolean not null default false);
create index on private.gifts (player) where not seen;
alter table private.gifts enable row level security;
-- run by the owner from the dashboard only
create function private.gift_all(p_coins int, p_from text) returns int language plpgsql set search_path = '' as $$
declare n int; begin
  with g as (insert into private.gifts(player, coins, sender) select id, p_coins, p_from from private.players returning player)
  update private.players set coins = coins + p_coins where id in (select player from g);
  get diagnostics n = row_count; return n; end $$;
revoke execute on function private.gift_all(int, text) from public, anon, authenticated;
create function public.gift_look() returns jsonb language sql volatile security definer set search_path = '' as $$
  with g as (update private.gifts set seen = true where player = auth.uid() and not seen returning coins, sender)
  select jsonb_build_object('coins', coalesce(sum(coins), 0), 'from', max(sender)) from g $$;
revoke execute on function public.gift_look() from public, anon;
grant execute on function public.gift_look() to authenticated;
