-- the codes themselves are added by hand and never written in the public repo
create table private.codes (code text primary key check (code = upper(code)), pay int not null check (pay between 1 and 100000), max_uses int, ends timestamptz, created timestamptz not null default now());
create table private.code_uses (code text not null references private.codes(code) on delete cascade, player uuid not null references private.players(id) on delete cascade, at timestamptz not null default now(), primary key (code, player));
create index on private.code_uses (player);
alter table private.codes enable row level security;
alter table private.code_uses enable row level security;

create function public.redeem_code(p_code text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.players; c private.codes;
begin
  select * into p from private.players where id = auth.uid() for update;
  if not found then raise exception 'no account'; end if;
  if not public.svc_limit('code:' || p.id, 15, 3600) then return jsonb_build_object('why', 'wait'); end if;
  select * into c from private.codes where code = upper(regexp_replace(left(coalesce(p_code, ''), 60), '\s', '', 'g')) for update;
  if not found then return jsonb_build_object('why', 'bad'); end if;
  if exists (select 1 from private.code_uses u where u.code = c.code and u.player = p.id) then return jsonb_build_object('why', 'used'); end if;
  if c.ends < now() or (select count(*) from private.code_uses u where u.code = c.code) >= c.max_uses then return jsonb_build_object('why', 'over'); end if;
  insert into private.code_uses(code, player) values (c.code, p.id);
  update private.players set coins = coins + c.pay where id = p.id returning * into p;
  return jsonb_build_object('pay', c.pay, 'me', private.shape(p));
end $$;
revoke execute on function public.redeem_code(text) from public, anon;
grant execute on function public.redeem_code(text) to authenticated;
