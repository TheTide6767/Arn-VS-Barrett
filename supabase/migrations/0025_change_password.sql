-- used by the account function after it has checked who is logged in: swaps the recovery code for a new one
create function public.svc_new_code(p_id uuid, p_new text) returns boolean language sql security definer set search_path = '' as $$ with u as (update private.players set recovery = p_new where id = p_id returning 1) select exists(select 1 from u) $$;
revoke execute on function public.svc_new_code(uuid, text) from public, anon, authenticated;
grant execute on function public.svc_new_code(uuid, text) to service_role;
