alter table private.players add column played int not null default 0, add column locked text[] not null default '{}';
update private.players set played = 10;

create table private.friends (a uuid not null references private.players(id) on delete cascade, b uuid not null references private.players(id) on delete cascade, ok boolean not null default false, at timestamptz not null default now(), primary key (a, b), check (a <> b));
create index on private.friends (b);
create table private.blocks (by_ uuid not null references private.players(id) on delete cascade, who uuid not null references private.players(id) on delete cascade, primary key (by_, who));
create index on private.blocks (who);
create table private.dms (id bigint generated always as identity primary key, a uuid not null references private.players(id) on delete cascade, b uuid not null references private.players(id) on delete cascade, body text not null check (length(body) between 1 and 200), at timestamptz not null default now(), seen boolean not null default false);
create index on private.dms (a, b, id);
create index on private.dms (b, seen);
create table private.trades (id bigint generated always as identity primary key, a uuid not null references private.players(id) on delete cascade, b uuid not null references private.players(id) on delete cascade, give text[] not null, get text[] not null, at timestamptz not null default now());
create index on private.trades (a);
create index on private.trades (b);
create table private.trade_log (id bigint generated always as identity primary key, a_name text, b_name text, give text[], get text[], at timestamptz not null default now());
create table private.reports (id bigint generated always as identity primary key, by_name text not null, who_name text not null, msgs jsonb not null, at timestamptz not null default now());
do $$ declare t text; begin foreach t in array array['friends','blocks','dms','trades','trade_log','reports'] loop execute format('alter table private.%I enable row level security', t); end loop; end $$;

-- skins carried over from an old device save could have been edited, so they can be worn but not traded
do $do$ declare d text; begin
  d := pg_get_functiondef('public.import_save(jsonb)'::regprocedure);
  if position('own = bring,' in d) = 0 then raise exception 'import_save text not found'; end if;
  execute replace(d, 'own = bring,', 'own = bring, locked = bring,');
  d := pg_get_functiondef('public.claim_result(boolean,boolean,int,jsonb)'::regprocedure);
  if position('set wins = p.wins,' in d) = 0 then raise exception 'claim_result text not found'; end if;
  execute replace(d, 'set wins = p.wins,', 'set played = played + 1, wins = p.wins,');
end $do$;

-- how many of every skin exist, for everybody to see
create function public.world_skins() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('n', coalesce(sum(n), 0), 'by', coalesce(jsonb_object_agg(s, n), '{}')) from (select s, count(*) n from private.players p, unnest(p.own) s group by s) q
$$;

create function private.find(p_name text) returns uuid language sql stable set search_path = '' as $$ select id from private.players where uname = lower(trim(p_name)) $$;
create function private.are_friends(x uuid, y uuid) returns boolean language sql stable set search_path = '' as $$ select exists (select 1 from private.friends where ok and ((a = x and b = y) or (a = y and b = x))) $$;
create function private.blocked(x uuid, y uuid) returns boolean language sql stable set search_path = '' as $$ select exists (select 1 from private.blocks where (by_ = x and who = y) or (by_ = y and who = x)) $$;
create function private.poke(p_to uuid, p_what text, p_from text) returns void language sql set search_path = '' as $$ select realtime.send(jsonb_build_object('t', p_what, 'n', p_from), 'news', 'user:' || p_to, true) $$;
create function private.can_trade(p private.players) returns text[] language sql stable set search_path = '' as $$ select coalesce(array_agg(s order by s), '{}') from unnest(p.own) s where s <> all(p.locked) $$;

create function public.social() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare me private.players;
begin
  select * into me from private.players where id = auth.uid(); if not found then raise exception 'no account'; end if;
  return jsonb_build_object('played', me.played, 'mine', to_jsonb(private.can_trade(me)),
    'friends', (select coalesce(jsonb_agg(jsonb_build_object('n', p.username, 'f', p.fav, 't', p.title, 'new', (select count(*) from private.dms d where d.a = p.id and d.b = me.id and not d.seen)) order by p.uname), '[]') from private.friends r join private.players p on p.id = case when r.a = me.id then r.b else r.a end where r.ok and me.id in (r.a, r.b)),
    'asks', (select coalesce(jsonb_agg(jsonb_build_object('n', p.username, 'f', p.fav) order by r.at), '[]') from private.friends r join private.players p on p.id = r.a where not r.ok and r.b = me.id),
    'sent', (select coalesce(jsonb_agg(p.username order by r.at), '[]') from private.friends r join private.players p on p.id = r.b where not r.ok and r.a = me.id),
    'blocked', (select coalesce(jsonb_agg(p.username order by p.uname), '[]') from private.blocks k join private.players p on p.id = k.who where k.by_ = me.id),
    'trades', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'mine', t.a = me.id, 'n', p.username, 'give', to_jsonb(case when t.a = me.id then t.give else t.get end), 'get', to_jsonb(case when t.a = me.id then t.get else t.give end)) order by t.id desc), '[]') from private.trades t join private.players p on p.id = case when t.a = me.id then t.b else t.a end where me.id in (t.a, t.b) and t.at > now() - interval '3 days'));
end $$;

create function public.friend_do(p_name text, p_do text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); my text; o uuid := private.find(p_name);
begin
  select username into my from private.players where id = me; if not found then raise exception 'no account'; end if;
  if p_do = 'add' and not public.svc_limit('fr:' || me, 30, 3600) then return jsonb_build_object('why', 'Too many requests. Wait an hour.'); end if;
  if o is null then return jsonb_build_object('why', 'No account has that username.'); end if;
  if o = me then return jsonb_build_object('why', 'That is you!'); end if;
  if p_do = 'add' then
    if exists (select 1 from private.blocks where by_ = me and who = o) then return jsonb_build_object('why', 'You blocked them. Unblock them first.'); end if;
    if private.blocked(me, o) then return jsonb_build_object('ok', true); end if;      -- never tells people they are blocked
    if (select count(*) from private.friends where me in (a, b)) >= 100 then return jsonb_build_object('why', 'Your friends list is full.'); end if;
    if private.are_friends(me, o) then return jsonb_build_object('why', 'You are already friends.'); end if;
    update private.friends set ok = true where a = o and b = me;
    if found then perform private.poke(o, 'friend', my); else insert into private.friends(a, b) values (me, o) on conflict do nothing; if found then perform private.poke(o, 'ask', my); end if; end if;
  elsif p_do = 'accept' then
    update private.friends set ok = true where a = o and b = me and not ok; if not found then return jsonb_build_object('why', 'That request is gone.'); end if; perform private.poke(o, 'friend', my);
  elsif p_do = 'remove' then delete from private.friends where (a = me and b = o) or (a = o and b = me);
  elsif p_do = 'block' then
    delete from private.friends where (a = me and b = o) or (a = o and b = me); delete from private.trades where (a = me and b = o) or (a = o and b = me); insert into private.blocks values (me, o) on conflict do nothing;
  elsif p_do = 'unblock' then delete from private.blocks where by_ = me and who = o;
  elsif p_do = 'report' then
    if not public.svc_limit('rep:' || me, 5, 86400) then return jsonb_build_object('why', 'You already sent a few reports today.'); end if;
    insert into private.reports(by_name, who_name, msgs) select my, (select username from private.players where id = o), coalesce(jsonb_agg(jsonb_build_object('from', q.f, 'x', q.body, 'at', q.at) order by q.id), '[]') from (select d.id, d.body, d.at, p.username f from private.dms d join private.players p on p.id = d.a where (d.a = me and d.b = o) or (d.a = o and d.b = me) order by d.id desc limit 50) q;
  else return jsonb_build_object('why', 'Unknown.'); end if;
  return jsonb_build_object('ok', true);
end $$;

-- messages only pass between two accounts that both said yes to being friends. They are erased after 30 days
create function public.dm_list(p_name text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); o uuid := private.find(p_name);
begin
  if me is null or o is null or not private.are_friends(me, o) then return jsonb_build_object('why', 'You can only message friends.'); end if;
  update private.dms set seen = true where a = o and b = me and not seen;
  return jsonb_build_object('msgs', (select coalesce(jsonb_agg(jsonb_build_object('me', q.a = me, 'x', q.body, 'at', q.at) order by q.id), '[]') from (select * from private.dms d where ((d.a = me and d.b = o) or (d.a = o and d.b = me)) and d.at > now() - interval '30 days' order by d.id desc limit 60) q));
end $$;
create function public.dm_send(p_name text, p_text text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); my text; o uuid := private.find(p_name); x text := trim(regexp_replace(left(coalesce(p_text, ''), 400), '[[:cntrl:]]', ' ', 'g'));
begin
  select username into my from private.players where id = me; if not found then raise exception 'no account'; end if;
  if o is null or not private.are_friends(me, o) or private.blocked(me, o) then return jsonb_build_object('why', 'You can only message friends.'); end if;
  if x = '' then return jsonb_build_object('why', 'Type something first.'); end if;
  if length(x) > 200 then return jsonb_build_object('why', 'That is too long.'); end if;
  if x ~* '(https?:|www\.|\w\.(com|net|org|gg|io|co|me|tv|app|xyz|ru|link)\M|@\w+\.)' then return jsonb_build_object('why', 'No links or emails.'); end if;
  if regexp_replace(x, '[\s().+-]', '', 'g') ~ '\d{7}' then return jsonb_build_object('why', 'No phone numbers. Keep personal info private.'); end if;
  if not public.svc_limit('dm:' || me, 20, 60) then return jsonb_build_object('why', 'Slow down a little.'); end if;
  delete from private.dms where at < now() - interval '30 days';
  insert into private.dms(a, b, body) values (me, o, x); perform private.poke(o, 'dm', my);
  return jsonb_build_object('ok', true);
end $$;

create function public.trade_look(p_name text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); o private.players;
begin
  if not exists (select 1 from private.players where id = me) then raise exception 'no account'; end if;
  if not public.svc_limit('look:' || me, 60, 600) then return jsonb_build_object('why', 'Slow down a little.'); end if;
  select * into o from private.players where id = private.find(p_name);
  if not found or private.blocked(me, o.id) then return jsonb_build_object('why', 'No account has that username.'); end if;
  if o.id = me then return jsonb_build_object('why', 'That is you!'); end if;
  if o.played < 10 then return jsonb_build_object('why', o.username || ' has to finish 10 matches before trading.'); end if;
  return jsonb_build_object('n', o.username, 'skins', to_jsonb(private.can_trade(o)), 'own', to_jsonb(o.own));
end $$;
create function private.trade_ok(a_ private.players, b_ private.players, give_ text[], get_ text[]) returns boolean language sql stable set search_path = '' as $$
  select give_ <@ private.can_trade(a_) and get_ <@ private.can_trade(b_) and not (give_ && b_.own) and not (get_ && a_.own)
$$;
create function public.trade_send(p_name text, p_give text[], p_get text[]) returns jsonb language plpgsql security definer set search_path = '' as $$
declare me private.players; o private.players;
begin
  select * into me from private.players where id = auth.uid(); if not found then raise exception 'no account'; end if;
  select * into o from private.players where id = private.find(p_name);
  if not found or private.blocked(me.id, o.id) or o.id = me.id then return jsonb_build_object('why', 'No account has that username.'); end if;
  if me.played < 10 then return jsonb_build_object('why', 'Finish 10 matches on your account to unlock trading.'); end if;
  if o.played < 10 then return jsonb_build_object('why', o.username || ' has to finish 10 matches before trading.'); end if;
  p_give := array(select distinct unnest(p_give)); p_get := array(select distinct unnest(p_get));
  if cardinality(p_give) not between 1 and 5 or cardinality(p_get) not between 1 and 5 then return jsonb_build_object('why', 'Pick 1 to 5 skins on each side.'); end if;
  if not private.trade_ok(me, o, p_give, p_get) then return jsonb_build_object('why', 'One of those skins can no longer be traded.'); end if;
  delete from private.trades where at < now() - interval '3 days';
  if (select count(*) from private.trades where a = me.id) >= 10 then return jsonb_build_object('why', 'You have 10 offers waiting. Cancel one first.'); end if;
  if not public.svc_limit('tr:' || me.id, 30, 3600) then return jsonb_build_object('why', 'Too many offers. Wait an hour.'); end if;
  insert into private.trades(a, b, give, get) values (me.id, o.id, p_give, p_get); perform private.poke(o.id, 'trade', me.username);
  return jsonb_build_object('ok', true);
end $$;
create function private.swap(p private.players, minus text[], plus text[]) returns void language sql set search_path = '' as $$
  update private.players set own = array(select s from unnest(p.own) s where s <> all(minus)) || plus, eq = (select coalesce(jsonb_object_agg(k, v), '{}') from jsonb_each_text(p.eq) e(k, v) where v <> all(minus)) where id = p.id
$$;
create function public.trade_do(p_id bigint, p_do text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); t private.trades; x private.players; y private.players;
begin
  select * into t from private.trades where id = p_id and me in (a, b) and at > now() - interval '3 days' for update;
  if not found then return jsonb_build_object('why', 'That offer is gone.'); end if;
  if p_do = 'no' then delete from private.trades where id = t.id; return jsonb_build_object('ok', true); end if;
  if p_do <> 'yes' or t.b <> me then return jsonb_build_object('why', 'Only the other player can accept.'); end if;
  perform 1 from private.players where id in (t.a, t.b) order by id for update;
  select * into x from private.players where id = t.a; select * into y from private.players where id = t.b;
  if x.id is null or y.id is null or y.played < 10 or private.blocked(t.a, t.b) or not private.trade_ok(x, y, t.give, t.get) then delete from private.trades where id = t.id; return jsonb_build_object('why', 'One of those skins can no longer be traded, so the offer was removed.'); end if;
  perform private.swap(x, t.give, t.get); perform private.swap(y, t.get, t.give);
  delete from private.trades where id = t.id;
  insert into private.trade_log(a_name, b_name, give, get) values (x.username, y.username, t.give, t.get);
  perform private.poke(t.a, 'traded', y.username);
  select * into y from private.players where id = me;
  return jsonb_build_object('ok', true, 'me', private.shape(y));
end $$;

revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.world_skins(), public.social(), public.friend_do(text,text), public.dm_list(text), public.dm_send(text,text), public.trade_look(text), public.trade_send(text,text[],text[]), public.trade_do(bigint,text) from public, anon;
grant execute on function public.world_skins() to anon;
grant execute on function public.world_skins(), public.social(), public.friend_do(text,text), public.dm_list(text), public.dm_send(text,text), public.trade_look(text), public.trade_send(text,text[],text[]), public.trade_do(bigint,text) to authenticated;
create policy "players hear their own news" on realtime.messages for select to authenticated using (extension = 'broadcast' and realtime.topic() = 'user:' || (select auth.uid())::text);
