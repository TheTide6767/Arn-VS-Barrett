alter table private.players add column mv text[] not null default '{}', add column mv_on jsonb not null default '{}';
-- t = taunts, d = win dances. Bought with coins at a fixed price. The game shows the same prices
create table private.moves (id text primary key check (id ~ '^[td][1-9]$'), price int not null);
insert into private.moves values ('t2',400),('t3',600),('t4',600),('t5',800),('t6',1000),('d1',600),('d2',800),('d3',1200),('d4',1200),('d5',2000);
alter table private.moves enable row level security;
create or replace function private.shape(p private.players) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('n',p.username,'c',p.coins,'x',p.xp,'w',p.wins,'l',p.losses,'s',p.streak,'b',p.best,'f',p.fav,'t',p.title,'own',to_jsonb(p.own),'eq',p.eq,'imported',p.imported,'q',p.q,'tb',p.tw_best,'mv',to_jsonb(p.mv),'mvon',p.mv_on)
$$;
create function public.move_buy(p_id text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; c int;
begin
  select * into p from private.players where id = auth.uid() for update; if not found then raise exception 'no account'; end if;
  select price into c from private.moves where id = p_id; if not found then return jsonb_build_object('why', 'That one does not exist.'); end if;
  if p_id = any(p.mv) then return jsonb_build_object('why', 'You already own that.'); end if;
  if p.coins < c then return jsonb_build_object('why', 'You need ' || (c - p.coins) || ' more coins.'); end if;
  update private.players set coins = coins - c, mv = mv || p_id, mv_on = mv_on || jsonb_build_object(left(p_id, 1), p_id) where id = p.id returning * into p;
  return jsonb_build_object('ok', true, 'me', private.shape(p));
end $$;
-- '' takes it off. t1, the wave, is free for everybody
create function public.move_wear(p_kind text, p_id text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players;
begin
  select * into p from private.players where id = auth.uid() for update; if not found then raise exception 'no account'; end if;
  if p_kind not in ('t','d') or not (p_id = '' or p_id = 't1' and p_kind = 't' or p_id = any(p.mv) and left(p_id, 1) = p_kind) then return jsonb_build_object('why', 'You do not own that.'); end if;
  update private.players set mv_on = case when p_id = '' then mv_on - p_kind else mv_on || jsonb_build_object(p_kind, p_id) end where id = p.id returning * into p;
  return jsonb_build_object('ok', true, 'me', private.shape(p));
end $$;
revoke execute on function public.move_buy(text), public.move_wear(text, text) from public, anon;
grant execute on function public.move_buy(text), public.move_wear(text, text) to authenticated;
