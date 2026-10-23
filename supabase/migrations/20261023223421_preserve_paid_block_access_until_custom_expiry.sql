create or replace function public.qynx_set_trial_duration(p_actor uuid,p_owner uuid,p_subject uuid,p_seconds integer)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare v_now timestamptz:=clock_timestamp(); v_before timestamptz; v_after timestamptz;
begin
 if p_actor is null or p_actor<>p_owner or p_subject is null or p_subject=p_owner
 or p_seconds is null or p_seconds not between 60 and 2592000 then
 return jsonb_build_object('error','INVALID_REQUEST'); end if;
 if not exists(select 1 from public.qynx_admins where user_id=p_actor and active) then
 return jsonb_build_object('error','ADMIN_REQUIRED'); end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_subject::text,818347));
 insert into public.qynx_accounts(user_id) values(p_subject) on conflict(user_id) do nothing;
 select expires_at into v_before from public.qynx_paid_access where user_id=p_subject for update;
 v_after:=v_now+pg_catalog.make_interval(secs=>p_seconds);
 if found then
  -- A custom expiry on a paid account keeps its existing paid blocks usable
  -- until the chosen deadline; no plan is silently reactivated afterward.
  update public.qynx_paid_access set starts_at=v_now,expires_at=v_after,status='active',
   changed_by=p_actor,updated_at=v_now where user_id=p_subject;
  update public.qynx_trial_grants set status='revoked' where user_id=p_subject;
 else
  select expires_at into v_before from public.qynx_trial_grants where user_id=p_subject for update;
  insert into public.qynx_trial_grants(user_id,approved_by,starts_at,expires_at,status)
  values(p_subject,p_actor,v_now,v_after,'active') on conflict(user_id) do update set
  approved_by=excluded.approved_by,starts_at=excluded.starts_at,expires_at=excluded.expires_at,status='active';
 end if;
 update public.qynx_accounts set blocked=false where user_id=p_subject;
 insert into public.qynx_access_events(actor_id,subject_id,action,before_expires_at,after_expires_at,payment_reference)
 values(p_actor,p_subject,'correct',v_before,v_after,'Owner timed access: '||p_seconds::text||' seconds');
 return jsonb_build_object('subjectId',p_subject,'action','set_trial','expiresAt',v_after,'changedAt',v_now);
end; $$;
revoke all on function public.qynx_set_trial_duration(uuid,uuid,uuid,integer) from public,anon,authenticated;
grant execute on function public.qynx_set_trial_duration(uuid,uuid,uuid,integer) to service_role;
