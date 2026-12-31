alter table private.moves drop constraint moves_id_check;
alter table private.moves add constraint moves_id_check check (id ~ '^[td][1-9][0-9]?$');
insert into private.moves select 't' || i, case when i <= 20 then 600 when i <= 33 then 800 else 1200 end from generate_series(7, 40) i;
insert into private.moves values ('d6',1000),('d7',1000),('d8',1200),('d9',1500),('d10',1800);
-- 600 coins for a random taunt or win dance. Always one you do not own yet, each with the same chance
create function public.move_crate() returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; ids text[]; m text;
begin
  select * into p from private.players where id = auth.uid() for update; if not found then raise exception 'no account'; end if;
  select array_agg(id order by id) into ids from private.moves where not id = any(p.mv);
  if ids is null then return jsonb_build_object('why', 'You own every single one already!'); end if;
  if p.coins < 600 then return jsonb_build_object('why', 'You need ' || (600 - p.coins) || ' more coins.'); end if;
  m := ids[1 + private.roll(array_length(ids, 1))];
  update private.players set coins = coins - 600, mv = mv || m where id = p.id returning * into p;
  return jsonb_build_object('ok', true, 'id', m, 'me', private.shape(p));
end $$;
revoke execute on function public.move_crate() from public, anon;
grant execute on function public.move_crate() to authenticated;
