create table public.qynx_inactive_account_deletions (
  subject_id uuid primary key,
  owner_id uuid not null,
  deleted_at timestamptz not null default now()
);

alter table public.qynx_inactive_account_deletions enable row level security;
revoke all on public.qynx_inactive_account_deletions from public, anon, authenticated, service_role;

create function public.qynx_owner_delete_inactive(
  p_actor uuid, p_owner uuid, p_session uuid, p_subject uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  cutoff timestamptz := now() - interval '90 days';
  member auth.users%rowtype;
  activity timestamptz;
begin
  if p_actor is null or p_actor is distinct from p_owner
      or not public.qynx_session_active(p_actor, p_session)
      or not exists (
        select 1 from auth.sessions s
        where s.id = p_session and s.user_id = p_actor and s.aal = 'aal2'
      ) then
    return jsonb_build_object('error', 'FORBIDDEN');
  end if;
  perform 1 from public.qynx_admins where user_id = p_actor and active for share;
  if not found then return jsonb_build_object('error', 'FORBIDDEN'); end if;

  if p_subject is null or p_subject = p_owner
      or exists (select 1 from public.qynx_admins where user_id = p_subject) then
    return jsonb_build_object('error', 'PROTECTED_ACCOUNT');
  end if;

  select * into member from auth.users where id = p_subject and deleted_at is null for update;
  if not found then
    if exists (select 1 from public.qynx_inactive_account_deletions
               where subject_id = p_subject and owner_id = p_actor) then
      return jsonb_build_object('deleted', true);
    end if;
    return jsonb_build_object('error', 'ACCOUNT_NOT_FOUND');
  end if;

  select last_seen_at into activity from public.qynx_accounts
    where user_id = p_subject for update;
  perform 1 from public.qynx_paid_access where user_id = p_subject for update;
  perform 1 from public.qynx_trial_grants where user_id = p_subject for update;
  perform 1 from public.qynx_trial_requests where user_id = p_subject for update;
  perform 1 from auth.sessions where user_id = p_subject for update;

  if greatest(member.created_at, member.last_sign_in_at, activity) is null
      or greatest(member.created_at, member.last_sign_in_at, activity) > cutoff
      or exists (select 1 from auth.sessions s where s.user_id = p_subject
        and greatest(s.created_at, s.updated_at, s.refreshed_at at time zone 'UTC') > cutoff)
      or exists (select 1 from public.qynx_paid_access p where p.user_id = p_subject
        and p.status in ('active', 'suspended') and p.expires_at > now())
      or exists (select 1 from public.qynx_trial_grants t where t.user_id = p_subject
        and t.status in ('active', 'suspended') and t.expires_at > now())
      or exists (select 1 from public.qynx_trial_requests r where r.user_id = p_subject
        and r.code_expires_at > now() and r.redeemed_at is null) then
    return jsonb_build_object('error', 'ACCOUNT_NOT_INACTIVE');
  end if;

  delete from public.qynx_attempts a using public.qynx_blocks b
    where a.block_id = b.id and b.user_id = p_subject;
  delete from public.qynx_block_items i using public.qynx_blocks b
    where i.block_id = b.id and b.user_id = p_subject;
  delete from public.qynx_blocks where user_id = p_subject;
  delete from public.qynx_bookmarks where user_id = p_subject;
  delete from public.qynx_notes where user_id = p_subject;
  delete from public.qynx_paid_access where user_id = p_subject;
  delete from public.qynx_trial_grants where user_id = p_subject;
  delete from public.qynx_access_events where subject_id = p_subject;
  delete from public.qynx_accounts where user_id = p_subject;
  delete from auth.users where id = p_subject;

  insert into public.qynx_inactive_account_deletions(subject_id, owner_id)
    values (p_subject, p_actor);
  return jsonb_build_object('deleted', true);
end;
$$;

revoke execute on function public.qynx_owner_delete_inactive(uuid, uuid, uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.qynx_owner_delete_inactive(uuid, uuid, uuid, uuid)
  to service_role;
