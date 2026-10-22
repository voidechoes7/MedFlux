-- Access changes are serialized and audited in one transaction. The Worker
-- verifies the bearer identity and MFA before passing the actor here.
create or replace function public.qynx_change_access(
  p_actor uuid,
  p_owner uuid,
  p_subject uuid,
  p_action text,
  p_months smallint default null,
  p_reference text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_before timestamptz;
  v_after timestamptz;
  v_old public.qynx_paid_access%rowtype;
  v_trial public.qynx_trial_grants%rowtype;
  v_has_paid boolean;
  v_has_trial boolean;
  v_start timestamptz;
begin
  if p_actor is null or p_actor <> p_owner or p_subject is null
     or p_subject = p_owner or p_action not in
       ('approve_trial','grant','renew','suspend','resume','revoke')
     or (p_action in ('grant','renew')
       and (p_months is null or p_months not in (1,3,6)))
     or (p_action not in ('grant','renew') and p_months is not null)
     or (p_action in ('grant','renew')
       and (p_reference is null or char_length(p_reference) < 3))
     or char_length(p_reference) > 100 then
    return jsonb_build_object('error', 'INVALID_REQUEST');
  end if;
  if not exists (select 1 from public.qynx_admins
    where user_id=p_actor and active) then
    return jsonb_build_object('error', 'ADMIN_REQUIRED');
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_subject::text, 818347));
  if not exists (select 1 from public.qynx_accounts
    where user_id=p_subject) then
    return jsonb_build_object('error', 'ACCOUNT_NOT_FOUND');
  end if;

  if p_action='approve_trial' then
    if exists (select 1 from public.qynx_trial_grants
      where user_id=p_subject) then
      return jsonb_build_object('error', 'TRIAL_ALREADY_GRANTED');
    end if;
    insert into public.qynx_trial_grants(
      user_id, approved_by, starts_at, expires_at, status
    ) values (p_subject,p_actor,v_now,v_now + interval '24 hours','active');
    v_after := v_now + interval '24 hours';
  else
    select * into v_old from public.qynx_paid_access
      where user_id=p_subject for update;
    v_has_paid := found;
    select * into v_trial from public.qynx_trial_grants
      where user_id=p_subject for update;
    v_has_trial := found;
    v_before := case when v_has_paid then v_old.expires_at
      when v_has_trial then v_trial.expires_at else null end;
    if p_action in ('grant','renew') then
      if p_action='grant' and v_has_paid and v_old.status='active'
         and v_old.expires_at > v_now then
        return jsonb_build_object('error', 'USE_RENEW');
      end if;
      v_start := case when p_action='renew' and v_has_paid
        and v_old.status='active' and v_old.expires_at > v_now
        then v_old.expires_at else v_now end;
      v_after := v_start + pg_catalog.make_interval(months => p_months);
      insert into public.qynx_paid_access(
        user_id,plan_months,starts_at,expires_at,status,changed_by
      ) values (p_subject,p_months,v_now,v_after,'active',p_actor)
      on conflict (user_id) do update set
        plan_months=excluded.plan_months,
        starts_at=case when p_action='renew'
          and public.qynx_paid_access.status='active'
          and public.qynx_paid_access.expires_at>v_now
          then public.qynx_paid_access.starts_at else v_now end,
        expires_at=excluded.expires_at,status='active',
        changed_by=p_actor,updated_at=v_now;
      if v_has_trial then
        update public.qynx_trial_grants set status='revoked'
          where user_id=p_subject;
      end if;
    elsif p_action='suspend' then
      if not ((v_has_paid and v_old.status='active'
          and v_old.expires_at>v_now) or
        (v_has_trial and v_trial.status='active'
          and v_trial.expires_at>v_now)) then
        return jsonb_build_object('error', 'NO_ACCESS');
      end if;
      if v_has_paid and v_old.status='active' then
        update public.qynx_paid_access set status='suspended',
          changed_by=p_actor,updated_at=v_now where user_id=p_subject;
      end if;
      if v_has_trial and v_trial.status='active' then
        update public.qynx_trial_grants set status='suspended'
          where user_id=p_subject;
      end if;
      v_after := v_before;
    elsif p_action='resume' then
      if not ((v_has_paid and v_old.status='suspended'
          and v_old.expires_at>v_now) or
        (v_has_trial and v_trial.status='suspended'
          and v_trial.expires_at>v_now)) then
        return jsonb_build_object('error', 'CANNOT_RESUME');
      end if;
      if v_has_paid and v_old.status='suspended'
          and v_old.expires_at>v_now then
        update public.qynx_paid_access set status='active',
          changed_by=p_actor,updated_at=v_now where user_id=p_subject;
      end if;
      if v_has_trial and v_trial.status='suspended'
          and v_trial.expires_at>v_now then
        update public.qynx_trial_grants set status='active'
          where user_id=p_subject;
      end if;
      v_after := v_before;
    else
      if not v_has_paid and not v_has_trial then
        return jsonb_build_object('error', 'NO_ACCESS');
      end if;
      if v_has_paid then
        update public.qynx_paid_access set status='revoked',
          changed_by=p_actor,updated_at=v_now where user_id=p_subject;
      end if;
      if v_has_trial then
        update public.qynx_trial_grants set status='revoked'
          where user_id=p_subject;
      end if;
      v_after := v_before;
    end if;
  end if;

  insert into public.qynx_access_events(actor_id,subject_id,action,
    plan_months,before_expires_at,after_expires_at,payment_reference)
  values (p_actor,p_subject,p_action,p_months,v_before,v_after,p_reference);
  return jsonb_build_object('subjectId',p_subject,'action',p_action,
    'expiresAt',v_after,'changedAt',v_now);
end;
$$;

revoke all on function public.qynx_change_access(uuid,uuid,uuid,text,smallint,text)
  from public, anon, authenticated;
grant execute on function public.qynx_change_access(uuid,uuid,uuid,text,smallint,text)
  to service_role;

