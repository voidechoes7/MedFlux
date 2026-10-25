-- No client may call this privileged, minimal session check.
-- The Worker first validates the same JWT with Supabase Auth, then supplies
-- only its verified subject and session_id. No session details are returned.
create or replace function public.qynx_session_active(p_user_id uuid,p_session_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from auth.sessions s join auth.users u on u.id=s.user_id
 where s.id=p_session_id and s.user_id=p_user_id
 and (s.not_after is null or s.not_after>now())
 and u.deleted_at is null and (u.banned_until is null or u.banned_until<=now()));
$$;
revoke all on function public.qynx_session_active(uuid,uuid) from public,anon,authenticated;
grant execute on function public.qynx_session_active(uuid,uuid) to service_role;
