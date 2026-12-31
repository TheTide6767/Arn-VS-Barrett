alter table private.players add column ms jsonb not null default '{}', add column free int not null default 0 check (free >= 0), add column lg_day int not null default 0, add column lg_n int not null default 0;
-- 'g' skins are gold: earned at mastery level 10 with that fighter, never pulled, sold or traded
alter table private.skins drop constraint skins_rarity_check;
alter table private.skins add constraint skins_rarity_check check (rarity in ('c','u','r','e','m','x','g'));
insert into private.skins select c || 'g', 'g' from regexp_split_to_table('bjcralgmtzsnoxhdkeqf', '') c;
-- level 1 to 10. Going from level n to the next one takes 30 + 10 x n points, 720 in all. The game does the same sums
create function private.ms_level(p int) returns int language sql immutable set search_path = '' as $$ select coalesce(max(n), 1) from generate_series(1, 10) n where p >= 30 * (n - 1) + 5 * n * (n - 1) $$;

create or replace function private.shape(p private.players) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('n',p.username,'c',p.coins,'x',p.xp,'w',p.wins,'l',p.losses,'s',p.streak,'b',p.best,'f',p.fav,'t',p.title,'own',to_jsonb(p.own),'eq',p.eq,'imported',p.imported,'q',p.q,'tb',p.tw_best,'mv',to_jsonb(p.mv),'mvon',p.mv_on,'ms',p.ms,'fc',p.free,'lg',jsonb_build_object('d',p.lg_day,'n',p.lg_n))
$$;
-- exclusive and gold skins stay with whoever has them
create or replace function private.can_trade(p private.players) returns text[] language sql stable set search_path = '' as $$
  select coalesce(array_agg(s order by s), '{}') from (select s, row_number() over (partition by s) k from unnest(p.own) s) q
  where k > (select count(*) from unnest(p.locked) l where l = q.s) and not exists (select 1 from private.skins z where z.id = q.s and z.rarity in ('x','g'))
$$;

-- one reward a day. Miss a day and it starts over. Day 7 is a free crate
create function public.daily_claim() returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; d int := private.today(); n int; k int; pay int;
begin
  select * into p from private.players where id = auth.uid() for update; if not found then raise exception 'no account'; end if;
  if p.lg_day >= d then return jsonb_build_object('why', 'You already got today''s reward. Come back tomorrow!', 'me', private.shape(p)); end if;
  n := case when p.lg_day = d - 1 then p.lg_n + 1 else 1 end; k := (n - 1) % 7 + 1; pay := (array[50,75,100,150,200,300,0])[k];
  update private.players set lg_day = d, lg_n = n, coins = coins + pay, free = free + (k = 7)::int where id = p.id returning * into p;
  return jsonb_build_object('ok', true, 'day', k, 'pay', pay, 'crate', k = 7, 'me', private.shape(p));
end $$;
revoke execute on function public.daily_claim() from public, anon;
grant execute on function public.daily_claim() to authenticated;

do $do$ declare a text; b text; begin
  -- a free crate is used before coins are
  a := pg_get_functiondef('public.open_crate()'::regprocedure);
  b := replace(a, 'if p.coins < 1000 then', 'if p.free = 0 and p.coins < 1000 then'); b := replace(b, 'set coins = coins - 1000,', 'set coins = coins - case when free > 0 then 0 else 1000 end, free = greatest(0, free - 1),');
  if b not like '%p.free = 0 and%' or b not like '%greatest(0, free - 1)%' then raise exception 'crate'; end if; execute b;
  -- gold skins cannot be carried in from a device save
  a := pg_get_functiondef('public.import_save(jsonb)'::regprocedure); b := replace(a, 's.rarity not in (''m'',''x'')', 's.rarity not in (''m'',''x'',''g'')'); if a = b then raise exception 'import'; end if; execute b;
  a := pg_get_functiondef('public.player_card(text)'::regprocedure); b := replace(a, '''played'', p.played,', '''played'', p.played, ''ms'', p.ms,'); if a = b then raise exception 'card'; end if; execute b;
  -- every finished match teaches the fighter you used
  a := pg_get_functiondef('public.claim_result(boolean,boolean,integer,jsonb)'::regprocedure);
  b := replace(a, 'lp int; s jsonb;', 'lp int; mc text; m0 int; m1 int; ml int := 0; s jsonb;');
  b := replace(b, '  update private.players set played', '  mc := case when p_stats->>''ch'' ~ ''^[bjcralgmtzsnoxhdkeqf]$'' then p_stats->>''ch'' end;' || chr(10) ||
    '  if mc is not null then m0 := private.num(p.ms, mc, 999999); m1 := least(720, m0 + case when p_online then case when p_won then 25 else 10 end when p_won then 8 + 2 * p_diff else 3 end); p.ms := p.ms || jsonb_build_object(mc, m1); ml := 50 * (private.ms_level(m1) - private.ms_level(m0));' || chr(10) ||
    '    if m1 >= 720 and not (mc || ''g'') = any(p.own) then p.own := p.own || (mc || ''g''); end if; end if;' || chr(10) || '  update private.players set ms = p.ms, own = p.own, played');
  b := replace(b, 'coins + pay + lp +', 'coins + pay + lp + ml +'); b := replace(b, '''pts'', pts, ''qpay'', lp', '''pts'', pts, ''mpay'', ml, ''qpay'', lp');
  if b not like '%lp + ml +%' or b not like '%ms = p.ms, own%' or b not like '%''mpay'', ml%' or b not like '%mc text;%' then raise exception 'claim'; end if; execute b;
end $do$;
