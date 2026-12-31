alter table private.players add column seen timestamptz, add column doing text not null default 'off';

-- called about once a minute while the game is open. Only friends can see who is on
create function public.here(p_doing text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  update private.players set seen = now(), doing = case when p_doing in ('menu','fight','watch','off') then p_doing else 'menu' end where id = me;
  if not found then raise exception 'no account'; end if;
  return (select coalesce(jsonb_object_agg(p.username, p.doing), '{}') from private.friends r join private.players p on p.id = case when r.a = me then r.b else r.a end where r.ok and me in (r.a, r.b) and p.doing <> 'off' and p.seen > now() - interval '100 seconds');
end $$;

-- p_room is a random one-time address that only the invited friend gets
create function public.invite(p_name text, p_room text, p_v text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); my text; o private.players;
begin
  select username into my from private.players where id = me; if not found then raise exception 'no account'; end if;
  select * into o from private.players where id = private.find(p_name);
  if not found or not private.are_friends(me, o.id) or private.blocked(me, o.id) then return jsonb_build_object('why', 'You can only invite friends.'); end if;
  if p_room !~ '^[a-z0-9]{16}$' or p_v !~ '^[0-9a-f]{4,16}$' then return jsonb_build_object('why', 'Refresh the page and try again.'); end if;
  if o.doing = 'off' or o.seen is null or o.seen < now() - interval '100 seconds' then return jsonb_build_object('why', o.username || ' is not online right now.'); end if;
  if o.doing = 'fight' then return jsonb_build_object('why', o.username || ' is in a fight. Try again in a minute.'); end if;
  if not public.svc_limit('inv:' || me || o.id, 4, 60) then return jsonb_build_object('why', 'Give them a minute before inviting again.'); end if;
  perform realtime.send(jsonb_build_object('t', 'invite', 'n', my, 'k', p_room, 'v', p_v), 'news', 'user:' || o.id, true);
  return jsonb_build_object('ok', true);
end $$;
create function public.invite_no(p_name text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); my text; o uuid := private.find(p_name);
begin
  select username into my from private.players where id = me;
  if my is not null and o is not null and private.are_friends(me, o) and public.svc_limit('ino:' || me, 20, 60) then perform private.poke(o, 'nope', my); end if;
end $$;
revoke execute on function public.here(text), public.invite(text,text,text), public.invite_no(text) from public, anon;
grant execute on function public.here(text), public.invite(text,text,text), public.invite_no(text) to authenticated;
