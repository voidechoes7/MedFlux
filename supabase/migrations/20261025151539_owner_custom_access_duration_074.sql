-- Custom access replaces the current deadline, including a live automatic trial.
-- NULL identifies a custom duration; existing standard plans are unchanged.
alter table public.qynx_paid_access alter column plan_months drop not null;
create or replace function public.qynx_set_custom_access(
 p_actor uuid,p_owner uuid,p_subject uuid,p_seconds integer default null,p_months integer default null
) returns jsonb language plpgsql security invoker set search_path='' as $$
declare v_now timestamptz:=clock_timestamp(); v_after timestamptz; v_before timestamptz;
begin
 if p_actor is null or p_owner is null or p_actor<>p_owner or p_subject is null or p_subject=p_owner
 or (p_seconds is null)=(p_months is null)
 or (p_seconds is not null and p_seconds not between 60 and 316224000)
 or (p_months is not null and p_months not between 1 and 120) then
  return jsonb_build_object('error','INVALID_REQUEST');
 end if;
 if not exists(select 1 from public.qynx_admins where user_id=p_actor and active) then
  return jsonb_build_object('error','ADMIN_REQUIRED');
 end if;
 if not exists(select 1 from auth.users where id=p_subject and deleted_at is null) then
  return jsonb_build_object('error','ACCOUNT_NOT_FOUND');
 end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_subject::text,818347));
 insert into public.qynx_accounts(user_id) values(p_subject) on conflict(user_id) do nothing;
 select coalesce(p.expires_at,t.expires_at) into v_before from public.qynx_accounts a
 left join public.qynx_paid_access p on p.user_id=a.user_id
 left join public.qynx_trial_grants t on t.user_id=a.user_id where a.user_id=p_subject;
 v_after:=v_now+case when p_months is not null then pg_catalog.make_interval(months=>p_months)
  else pg_catalog.make_interval(secs=>p_seconds) end;
 insert into public.qynx_paid_access(user_id,plan_months,starts_at,expires_at,status,changed_by)
 values(p_subject,null,v_now,v_after,'active',p_actor)
 on conflict(user_id) do update set plan_months=null,starts_at=v_now,expires_at=v_after,
  status='active',changed_by=p_actor,updated_at=v_now;
 update public.qynx_trial_grants set status='revoked' where user_id=p_subject and status<>'revoked';
 update public.qynx_accounts set blocked=false where user_id=p_subject;
 insert into public.qynx_access_events(actor_id,subject_id,action,before_expires_at,after_expires_at,payment_reference)
 values(p_actor,p_subject,'correct',v_before,v_after,
  case when p_months is not null then 'Owner custom access: '||p_months::text||' calendar months'
   else 'Owner custom access: '||p_seconds::text||' seconds' end);
 return jsonb_build_object('subjectId',p_subject,'action','set_custom','expiresAt',v_after,'changedAt',v_now);
end $$;
revoke all on function public.qynx_set_custom_access(uuid,uuid,uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.qynx_set_custom_access(uuid,uuid,uuid,integer,integer) to service_role;
