-- Session metadata only; question and media bytes remain in private R2.
alter table public.qynx_accounts
 add column if not exists blocked boolean not null default false,
 add column if not exists first_seen_at timestamptz,
 add column if not exists last_seen_at timestamptz,
 add column if not exists first_ip text,
 add column if not exists last_ip text,
 add column if not exists first_country text,
 add column if not exists last_country text;
alter table public.qynx_blocks
 add column if not exists elapsed_seconds integer not null default 0 check(elapsed_seconds between 0 and 604800),
 add column if not exists session_state text not null default 'paused' check(session_state in ('running','paused')),
 add column if not exists clock_updated_at timestamptz;
drop index if exists public.qynx_one_trial_block_per_mode;
alter table public.qynx_blocks drop constraint if exists qynx_trial_block_size;

create or replace function public.qynx_register_visit(p_user_id uuid,p_owner uuid,p_ip text,p_country text)
returns void language plpgsql security invoker set search_path='' as $$
begin
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,818347));
 insert into public.qynx_accounts(user_id,first_seen_at,last_seen_at,first_ip,last_ip,first_country,last_country)
 values(p_user_id,now(),now(),left(p_ip,64),left(p_ip,64),left(p_country,2),left(p_country,2))
 on conflict(user_id) do update set first_seen_at=coalesce(public.qynx_accounts.first_seen_at,now()),
 first_ip=coalesce(public.qynx_accounts.first_ip,excluded.first_ip),
 first_country=coalesce(public.qynx_accounts.first_country,excluded.first_country),
 last_seen_at=now(),last_ip=excluded.last_ip,last_country=excluded.last_country;
 if p_user_id<>p_owner and exists(select 1 from public.qynx_admins where user_id=p_owner and active)
 and not exists(select 1 from public.qynx_accounts where user_id=p_user_id and blocked)
 and not exists(select 1 from public.qynx_paid_access where user_id=p_user_id)
 and not exists(select 1 from public.qynx_trial_grants where user_id=p_user_id) then
 insert into public.qynx_trial_grants(user_id,approved_by,starts_at,expires_at,status)
 values(p_user_id,p_owner,now(),now()+interval '3 days','active') on conflict(user_id) do nothing;
 end if;
end; $$;
revoke all on function public.qynx_register_visit(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.qynx_register_visit(uuid,uuid,text,text) to service_role;

create or replace function public.qynx_save_clock(p_user_id uuid,p_block_id uuid,p_position integer,p_elapsed integer,p_paused boolean)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare v public.qynx_blocks%rowtype;
begin
 select * into v from public.qynx_blocks where id=p_block_id and user_id=p_user_id and deleted_at is null for update;
 if not found then return jsonb_build_object('error','NOT_FOUND'); end if;
 if v.status<>'active' or p_position<0 or p_position>=v.question_count or p_elapsed<0 or p_elapsed>604800 or p_paused is null then
 return jsonb_build_object('error','INVALID_REQUEST'); end if;
 update public.qynx_blocks set current_position=p_position,
 elapsed_seconds=greatest(elapsed_seconds,least(p_elapsed,case when mode='exam' then question_count*90 else 604800 end)),
 session_state=case when p_paused then 'paused' else 'running' end,clock_updated_at=now()
 where id=p_block_id;
 return jsonb_build_object('ok',true);
end; $$;
revoke all on function public.qynx_save_clock(uuid,uuid,integer,integer,boolean) from public,anon,authenticated;
grant execute on function public.qynx_save_clock(uuid,uuid,integer,integer,boolean) to service_role;

-- Reading Auth registration/session metadata needs a narrowly scoped definer:
-- service_role has no direct auth.users or auth.sessions SELECT permission.
-- No password hash, token, session ID or MFA secret leaves this function.
create or replace function public.qynx_owner_users(p_actor uuid,p_owner uuid,p_search text default '',p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_users jsonb; v_total integer;
begin
 if p_actor is null or p_owner is null or p_actor<>p_owner or not exists(select 1 from public.qynx_admins where user_id=p_actor and active) then
 return jsonb_build_object('error','FORBIDDEN'); end if;
 select count(*) into v_total from auth.users u where u.deleted_at is null and position(lower(left(coalesce(p_search,''),100)) in lower(coalesce(u.email,'')))>0;
 select coalesce(jsonb_agg(row_data order by created desc),'[]'::jsonb) into v_users from (
 select u.created_at as created,jsonb_build_object('userId',u.id,'email',u.email,'createdAt',u.created_at,
 'confirmed',u.email_confirmed_at is not null,'lastSignIn',u.last_sign_in_at,
 'lastSeen',a.last_seen_at,'onlineRecently',a.last_seen_at>now()-interval '90 seconds',
 'firstIp',a.first_ip,'lastIp',coalesce(a.last_ip,(select s.ip::text from auth.sessions s where s.user_id=u.id order by s.created_at desc limit 1)),
 'firstCountry',a.first_country,'lastCountry',a.last_country,
 'sessionCount',(select count(*) from auth.sessions s where s.user_id=u.id and (s.not_after is null or s.not_after>now())),
 'access',case when u.id=p_owner then 'owner' when coalesce(a.blocked,false) then 'revoked'
 when p.status='active' and p.starts_at<=now() and p.expires_at>now() then 'paid'
 when t.status='active' and t.starts_at<=now() and t.expires_at>now() then 'trial'
 when p.status='suspended' or t.status='suspended' then 'suspended'
 when p.status='revoked' or t.status='revoked' then 'revoked'
 when p.user_id is not null or t.user_id is not null then 'expired' else 'free' end,
 'expiresAt',case when p.status='active' then p.expires_at else t.expires_at end,
 'planMonths',p.plan_months) as row_data
 from auth.users u left join public.qynx_accounts a on a.user_id=u.id
 left join public.qynx_paid_access p on p.user_id=u.id
 left join public.qynx_trial_grants t on t.user_id=u.id
 where u.deleted_at is null and position(lower(left(coalesce(p_search,''),100)) in lower(coalesce(u.email,'')))>0
 order by u.created_at desc limit 50 offset greatest(0,least(coalesce(p_offset,0),100000))) entries;
 return jsonb_build_object('users',v_users,'total',v_total);
end; $$;
revoke all on function public.qynx_owner_users(uuid,uuid,text,integer) from public,anon,authenticated;
grant execute on function public.qynx_owner_users(uuid,uuid,text,integer) to service_role;

create or replace function public.qynx_create_filtered_block(
  p_user_id uuid, p_mode text, p_size integer, p_idempotency_key text,
  p_owner_user_id uuid, p_subject_ids integer[], p_system_ids integer[]
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_existing public.qynx_blocks%rowtype;
  v_paid public.qynx_paid_access%rowtype;
  v_trial public.qynx_trial_grants%rowtype;
  v_source text;
  v_trial_id uuid;
  v_block_id uuid;
  v_available integer;
  v_selected integer;
  v_now timestamptz := clock_timestamp();
begin
  if p_user_id is null or p_mode not in ('tutor', 'exam')
    or p_size not between 1 and 40
    or char_length(p_idempotency_key) not between 16 and 100
    or coalesce(cardinality(p_subject_ids), 0) > 20
    or coalesce(cardinality(p_system_ids), 0) > 200
    or exists (select 1 from unnest(coalesce(p_subject_ids, '{}'::integer[])) s where s < 0)
    or exists (select 1 from unnest(coalesce(p_system_ids, '{}'::integer[])) s where s < 0)
  then
    return jsonb_build_object('error', 'INVALID_REQUEST');
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_user_id::text, 818347));
  select * into v_existing from public.qynx_blocks
    where user_id = p_user_id and idempotency_key = p_idempotency_key;
  if found then
    if v_existing.mode <> p_mode or v_existing.question_count <> p_size
       or v_existing.subject_filter is distinct from p_subject_ids
       or v_existing.system_filter is distinct from p_system_ids then
      return jsonb_build_object('error', 'IDEMPOTENCY_CONFLICT');
    end if;
    return jsonb_build_object('id', v_existing.id, 'mode', v_existing.mode,
      'size', v_existing.question_count, 'source', v_existing.access_source,
      'createdAt', v_existing.created_at, 'replay', true);
  end if;

  insert into public.qynx_accounts(user_id) values (p_user_id)
    on conflict (user_id) do nothing;
  if p_user_id = p_owner_user_id and exists (
    select 1 from public.qynx_admins where user_id=p_user_id and active
  ) then
    v_source := 'owner';
  else
    select * into v_paid from public.qynx_paid_access
      where user_id=p_user_id and status='active'
        and starts_at<=v_now and expires_at>v_now;
    if found then
      v_source := 'paid';
    else
      select * into v_trial from public.qynx_trial_grants
        where user_id=p_user_id and status='active'
          and starts_at<=v_now and expires_at>v_now;
      if found then
        v_source := 'trial';
        v_trial_id := v_trial.id;
      end if;
    end if;
  end if;
  if exists(select 1 from public.qynx_accounts where user_id=p_user_id and blocked) then v_source:=null; end if;
  if v_source is null then
    return jsonb_build_object('error', 'ACCESS_REQUIRED');
  end if;
  if v_source in ('trial','paid') and (
    select count(*) from public.qynx_blocks
    where user_id=p_user_id and created_at>v_now-interval '24 hours'
  )>=12 then return jsonb_build_object('error','BLOCK_RATE_LIMIT'); end if;

  select count(*) into v_available from public.qynx_catalog_questions q
    where q.published
      and (p_subject_ids is null or q.subject_id = any(p_subject_ids))
      and (p_system_ids is null or q.system_id = any(p_system_ids));
  if v_available < p_size then
    return jsonb_build_object('error', 'NOT_ENOUGH_QUESTIONS',
      'available', v_available);
  end if;

  insert into public.qynx_blocks(
    user_id, mode, access_source, trial_grant_id,
    question_count, idempotency_key, subject_filter, system_filter
  ) values (
    p_user_id, p_mode, v_source, v_trial_id, p_size, p_idempotency_key,
    p_subject_ids, p_system_ids
  ) returning id into v_block_id;

  insert into public.qynx_block_items(block_id, position, question_id)
    select v_block_id, (row_number() over () - 1)::smallint, id
    from (
      select q.id from public.qynx_catalog_questions q
        where q.published
          and (p_subject_ids is null or q.subject_id = any(p_subject_ids))
          and (p_system_ids is null or q.system_id = any(p_system_ids))
        order by random() limit p_size
    ) selected;
  get diagnostics v_selected = row_count;
  if v_selected <> p_size then
    raise exception 'QYNX catalog changed during allocation';
  end if;
  return jsonb_build_object('id', v_block_id, 'mode', p_mode, 'size', p_size,
    'source', v_source, 'createdAt', v_now, 'replay', false);
end;
$$;

revoke all on function public.qynx_create_filtered_block(
  uuid,text,integer,text,uuid,integer[],integer[]) from public, anon, authenticated;
grant execute on function public.qynx_create_filtered_block(
  uuid,text,integer,text,uuid,integer[],integer[]) to service_role;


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
security invoker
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
  insert into public.qynx_accounts(user_id) values(p_subject) on conflict(user_id) do nothing;

  if p_action='approve_trial' then
    if exists (select 1 from public.qynx_trial_grants
      where user_id=p_subject) then
      return jsonb_build_object('error', 'TRIAL_ALREADY_GRANTED');
    end if;
    insert into public.qynx_trial_grants(
      user_id, approved_by, starts_at, expires_at, status
    ) values (p_subject,p_actor,v_now,v_now + interval '3 days','active');
    v_after := v_now + interval '3 days';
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

  if p_action in ('grant','renew','resume','approve_trial') then
    update public.qynx_accounts set blocked=false where user_id=p_subject;
  elsif p_action in ('revoke','suspend') then
    update public.qynx_accounts set blocked=true where user_id=p_subject;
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



create or replace function public.qynx_finish_block(
  p_user_id uuid,
  p_owner_user_id uuid,
  p_block_id uuid
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_block public.qynx_blocks%rowtype;
  v_now timestamptz := clock_timestamp();
begin
  if p_user_id is null or p_block_id is null then
    return jsonb_build_object('error','INVALID_REQUEST');
  end if;
  select * into v_block from public.qynx_blocks
    where id=p_block_id and user_id=p_user_id for update;
  if not found then return jsonb_build_object('error','NOT_FOUND'); end if;
  if v_block.status='finished' then
    return jsonb_build_object('id',p_block_id,'finishedAt',
      v_block.finished_at,'replay',true);
  end if;
  if not (
    (p_user_id=p_owner_user_id and exists (
      select 1 from public.qynx_admins
        where user_id=p_user_id and active))
    or (v_block.access_source='trial' and exists (
      select 1 from public.qynx_trial_grants
      where id=v_block.trial_grant_id and user_id=p_user_id
      and status='active' and starts_at<=v_now and expires_at>v_now))
    or (exists (
      select 1 from public.qynx_paid_access
      where user_id=p_user_id and status='active'
      and starts_at<=v_now and expires_at>v_now))
  ) then
    return jsonb_build_object('error','ACCESS_REQUIRED');
  end if;
  if exists(select 1 from public.qynx_accounts where user_id=p_user_id and blocked) then return jsonb_build_object('error','ACCESS_REQUIRED'); end if;
  update public.qynx_blocks set status='finished',finished_at=v_now,session_state='paused'
    where id=p_block_id;
  return jsonb_build_object('id',p_block_id,'finishedAt',v_now,
    'replay',false);
end;
$$;

revoke all on function public.qynx_finish_block(uuid,uuid,uuid)
  from public, anon, authenticated;
grant execute on function public.qynx_finish_block(uuid,uuid,uuid)
  to service_role;


create or replace function public.qynx_answer_item_v2(
  p_user_id uuid,
  p_owner_user_id uuid,
  p_block_id uuid,
  p_position integer,
  p_selected_answer integer,
  p_correct_answer integer
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_block public.qynx_blocks%rowtype;
  v_existing public.qynx_attempts%rowtype;
  v_now timestamptz := clock_timestamp();
begin
  if p_user_id is null or p_block_id is null or
     p_position is null or p_position not between 0 and 39
     or p_selected_answer is null or p_selected_answer < 0 or p_correct_answer is null then
    return jsonb_build_object('error','INVALID_REQUEST');
  end if;
  select * into v_block from public.qynx_blocks
    where id=p_block_id and user_id=p_user_id for update;
  if not found then return jsonb_build_object('error','NOT_FOUND'); end if;
  if exists(select 1 from public.qynx_accounts where user_id=p_user_id and blocked) then return jsonb_build_object('error','ACCESS_REQUIRED'); end if;
  if v_block.status <> 'active' or p_position >= v_block.question_count then
    return jsonb_build_object('error','BLOCK_UNAVAILABLE');
  end if;
  if not (
    (p_user_id=p_owner_user_id and exists (
      select 1 from public.qynx_admins
        where user_id=p_user_id and active))
    or (v_block.access_source='trial' and exists (
      select 1 from public.qynx_trial_grants
      where id=v_block.trial_grant_id and user_id=p_user_id
      and status='active' and starts_at<=v_now and expires_at>v_now))
    or (exists (
      select 1 from public.qynx_paid_access
      where user_id=p_user_id and status='active'
      and starts_at<=v_now and expires_at>v_now))
  ) then
    return jsonb_build_object('error','ACCESS_REQUIRED');
  end if;
  if not exists (select 1 from public.qynx_block_items
      where block_id=p_block_id and position=p_position) then
    return jsonb_build_object('error','NOT_FOUND');
  end if;
  select * into v_existing from public.qynx_attempts
    where block_id=p_block_id and position=p_position;
  if found then
    if v_existing.selected_answer <> p_selected_answer then
      return jsonb_build_object('error','ANSWER_CONFLICT');
    end if;
    if v_existing.is_correct is null then
      update public.qynx_attempts set is_correct=(p_selected_answer=p_correct_answer)
        where block_id=p_block_id and position=p_position;
    end if;
    return jsonb_build_object('selectedAnswer',p_selected_answer,
      'answeredAt',v_existing.answered_at,'replay',true);
  end if;
  insert into public.qynx_attempts(block_id,position,selected_answer,is_correct)
    values (p_block_id,p_position,p_selected_answer,
      p_selected_answer=p_correct_answer);
  return jsonb_build_object('selectedAnswer',p_selected_answer,
    'answeredAt',v_now,'replay',false);
end;
$$;

revoke all on function public.qynx_answer_item_v2(uuid,uuid,uuid,integer,integer,integer)
  from public, anon, authenticated;
grant execute on function public.qynx_answer_item_v2(uuid,uuid,uuid,integer,integer,integer)
  to service_role;

create or replace function public.qynx_progress_summary(p_user_id uuid)
returns jsonb language sql security invoker set search_path = ''
as $$
  with responses as (
    select i.question_id, a.is_correct, q.subject_id, q.system_id
    from public.qynx_attempts a
    join public.qynx_blocks b on b.id=a.block_id
    join public.qynx_block_items i
      on i.block_id=a.block_id and i.position=a.position
    join public.qynx_catalog_questions q on q.id=i.question_id
    where b.user_id=p_user_id
  )
  select pg_catalog.jsonb_build_object(
    'blocks', (select count(*) from public.qynx_blocks
      where user_id=p_user_id),
    'finishedBlocks', (select count(*) from public.qynx_blocks
      where user_id=p_user_id and status='finished'),
    'answered', (select count(*) from responses),
    'uniqueAnswered', (select count(distinct question_id) from responses),
    'correct', (select count(*) from responses where is_correct),
    'incorrect', (select count(*) from responses where is_correct=false),
    'subjects', coalesce((select pg_catalog.jsonb_agg(
      pg_catalog.jsonb_build_object('id',s.id,'name',s.name,
        'answered',(select count(*) from responses r where r.subject_id=s.id),
        'correct',(select count(*) from responses r
          where r.subject_id=s.id and r.is_correct))
      order by s.name) from public.qynx_catalog_subjects s), '[]'::jsonb),
    'systems', coalesce((select pg_catalog.jsonb_agg(
      pg_catalog.jsonb_build_object('id',s.id,'name',s.name,
        'answered',(select count(*) from responses r where r.system_id=s.id),
        'correct',(select count(*) from responses r
          where r.system_id=s.id and r.is_correct))
      order by s.name) from public.qynx_catalog_systems s), '[]'::jsonb)
  );
$$;
revoke all on function public.qynx_progress_summary(uuid)
  from public, anon, authenticated;
grant execute on function public.qynx_progress_summary(uuid) to service_role;

-- Every item is a pointer into one of this account's existing blocks.
-- "unused" means unused among questions already allocated to this account.
