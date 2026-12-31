create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table private.skins (id text primary key, rarity text not null check (rarity in ('c','u','r','e','m')));
insert into private.skins
  select f || n, (array['c','u','r','e'])[n+1] from unnest(string_to_array('b,j,c,r,a,l,g,m,t,z,s,n,o,x,h,d,k,e,q', ',')) f, generate_series(0,3) n
  union all select unnest(array['zm','bm','em']), 'm';

create table private.players (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null, uname text generated always as (lower(username)) stored unique,
  coins int not null default 0 check (coins >= 0), xp int not null default 0, wins int not null default 0, losses int not null default 0,
  streak int not null default 0, best int not null default 0, fav text not null default 'b', title text not null default 'rookie',
  own text[] not null default '{}', eq jsonb not null default '{}', recovery text not null, imported boolean not null default false,
  last_ai timestamptz, last_net timestamptz, day date not null default current_date, day_coins int not null default 0, created timestamptz not null default now()
);
create table private.attempts (key text not null, at timestamptz not null default now());
create index on private.attempts (key, at);
alter table private.skins enable row level security;
alter table private.players enable row level security;
alter table private.attempts enable row level security;

create function private.shape(p private.players) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('n',p.username,'c',p.coins,'x',p.xp,'w',p.wins,'l',p.losses,'s',p.streak,'b',p.best,'f',p.fav,'t',p.title,'own',to_jsonb(p.own),'eq',p.eq,'imported',p.imported)
$$;

create function public.my_player() returns jsonb language sql stable security definer set search_path = '' as $$
  select private.shape(p) from private.players p where p.id = (select auth.uid())
$$;

create function public.save_look(p_fav text, p_title text, p_eq jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; e jsonb;
begin
  select * into p from private.players where id = auth.uid() for update;
  if not found then raise exception 'no account'; end if;
  select coalesce(jsonb_object_agg(k, v), '{}') into e from jsonb_each_text(case when jsonb_typeof(p_eq) = 'object' then p_eq else '{}' end) t(k, v) where v = any(p.own) and left(v, 1) = k;
  update private.players set fav = case when p_fav ~ '^[a-z]$' then p_fav else fav end, title = case when p_title ~ '^[a-z]{1,12}$' then p_title else title end, eq = e where id = p.id returning * into p;
  return private.shape(p);
end $$;

-- a fair number from 0 to n-1
create function private.roll(n int) returns int language plpgsql volatile set search_path = '' as $$
declare b bytea; v bigint; lim bigint := (4294967296 / n) * n;
begin
  loop
    b := extensions.gen_random_bytes(4);
    v := get_byte(b,0)::bigint * 16777216 + get_byte(b,1) * 65536 + get_byte(b,2) * 256 + get_byte(b,3);
    if v < lim then return (v % n)::int; end if;
  end loop;
end $$;

create function public.open_crate() returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; x int; k text; s text; dup boolean; back int := 0; ids text[];
begin
  select * into p from private.players where id = auth.uid() for update;
  if not found then raise exception 'no account'; end if;
  if p.coins < 1000 then raise exception 'not enough coins'; end if;
  x := private.roll(1000);
  k := case when x < 1 then 'm' when x < 91 then 'e' when x < 191 then 'r' when x < 441 then 'u' else 'c' end;
  select array_agg(id order by id) into ids from private.skins where rarity = k;
  s := ids[1 + private.roll(array_length(ids, 1))];
  dup := s = any(p.own);
  if dup then back := case k when 'c' then 100 when 'u' then 150 when 'r' then 300 when 'e' then 500 else 2500 end; end if;
  update private.players set coins = coins - 1000 + back, own = case when dup then own else own || s end where id = p.id returning * into p;
  if k in ('e','m') and not dup then perform realtime.send(jsonb_build_object('id', s, 'n', p.username), 'pull', 'pulls', true); end if;
  return jsonb_build_object('id', s, 'dup', dup, 'back', back, 'me', private.shape(p));
end $$;

-- wins pay out on the server, with a wait between them and a daily limit, so they can't be spammed
create function public.claim_result(p_won boolean, p_online boolean, p_diff int) returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; pay int := 0; pts int := 0;
begin
  select * into p from private.players where id = auth.uid() for update;
  if not found then raise exception 'no account'; end if;
  if p.day <> current_date then p.day := current_date; p.day_coins := 0; end if;
  if p_online then
    if p.last_net is not null and p.last_net > now() - interval '40 seconds' then return jsonb_build_object('pay', 0, 'pts', 0, 'me', private.shape(p)); end if;
    p.last_net := now();
    if p_won then p.wins := p.wins + 1; p.streak := p.streak + 1; p.best := greatest(p.best, p.streak); pay := 100 + private.roll(26); pts := 50 + least(20, p.streak * 2);
    else p.losses := p.losses + 1; p.streak := 0; pts := 15; end if;
  elsif p_won then
    if p.last_ai is not null and p.last_ai > now() - interval '25 seconds' then return jsonb_build_object('pay', 0, 'pts', 0, 'me', private.shape(p)); end if;
    p.last_ai := now(); pay := (array[30,37,44])[1 + least(2, greatest(0, coalesce(p_diff, 0)))] + private.roll(7);
  end if;
  pay := greatest(0, least(pay, 8000 - p.day_coins));
  update private.players set wins = p.wins, losses = p.losses, streak = p.streak, best = p.best, xp = xp + pts, coins = coins + pay, last_ai = p.last_ai, last_net = p.last_net, day = p.day, day_coins = p.day_coins + pay where id = p.id returning * into p;
  return jsonb_build_object('pay', pay, 'pts', pts, 'me', private.shape(p));
end $$;

-- once per account: bring over what was saved on the device. Those saves can be edited, so there is a limit
create function public.import_save(p_save jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; bring text[];
begin
  select * into p from private.players where id = auth.uid() for update;
  if not found then raise exception 'no account'; end if;
  if p.imported or jsonb_typeof(p_save) is distinct from 'object' then return private.shape(p); end if;
  select coalesce(array_agg(id), '{}') into bring from (select distinct s.id from private.skins s where s.rarity <> 'm' and jsonb_typeof(p_save->'own') = 'array' and p_save->'own' ? s.id order by s.id limit 12) q;
  update private.players set imported = true, own = bring,
    coins = coins + least(3000, greatest(0, case when p_save->>'c' ~ '^\d{1,8}$' then (p_save->>'c')::int else 0 end)),
    xp = least(20000, greatest(0, case when p_save->>'x' ~ '^\d{1,8}$' then (p_save->>'x')::int else 0 end)),
    wins = least(300, greatest(0, case when p_save->>'w' ~ '^\d{1,8}$' then (p_save->>'w')::int else 0 end)),
    best = least(50, greatest(0, case when p_save->>'b' ~ '^\d{1,8}$' then (p_save->>'b')::int else 0 end))
  where id = p.id returning * into p;
  return private.shape(p);
end $$;

create function public.delete_my_account() returns void language plpgsql security definer set search_path = '' as $$
begin if auth.uid() is null then raise exception 'no account'; end if; delete from auth.users where id = auth.uid(); end $$;

-- only the sign-up service may call these
create function public.svc_limit(p_key text, p_max int, p_secs int) returns boolean language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  delete from private.attempts where at < now() - interval '1 day';
  select count(*) into n from private.attempts where key = p_key and at > now() - make_interval(secs => p_secs);
  if n >= p_max then return false; end if;
  insert into private.attempts(key) values (p_key); return true;
end $$;
create function public.svc_taken(p_name text) returns boolean language sql stable security definer set search_path = '' as $$ select exists(select 1 from private.players where uname = lower(p_name)) $$;
create function public.svc_add(p_id uuid, p_name text, p_recovery text) returns void language sql security definer set search_path = '' as $$ insert into private.players(id, username, recovery) values (p_id, p_name, p_recovery) $$;
create function public.svc_recover(p_name text, p_old text, p_new text) returns uuid language sql security definer set search_path = '' as $$ update private.players set recovery = p_new where uname = lower(p_name) and recovery = p_old returning id $$;

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.my_player(), public.save_look(text,text,jsonb), public.open_crate(), public.claim_result(boolean,boolean,int), public.import_save(jsonb), public.delete_my_account() to authenticated;
grant execute on function public.svc_limit(text,int,int), public.svc_taken(text), public.svc_add(uuid,text,text), public.svc_recover(text,text,text) to service_role;

-- everyone may listen for big pulls, nobody but the server may send them
create policy "anyone can hear pulls" on realtime.messages for select to anon, authenticated using (realtime.topic() = 'pulls' and extension = 'broadcast');
