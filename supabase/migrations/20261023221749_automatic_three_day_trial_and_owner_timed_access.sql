-- Owner explicitly authorized three-day automatic trials, no block quota, and configurable timed access.
drop index if exists public.qynx_one_trial_block_per_mode;
alter table public.qynx_blocks drop constraint if exists qynx_trial_block_size;
alter table public.qynx_trial_grants drop constraint if exists qynx_trial_exact_duration;
alter table public.qynx_trial_grants add constraint qynx_trial_exact_duration
 check(expires_at>starts_at and expires_at-starts_at<=interval '30 days');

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
 select expires_at into v_before from public.qynx_trial_grants where user_id=p_subject for update;
 v_after:=v_now+pg_catalog.make_interval(secs=>p_seconds);
 insert into public.qynx_trial_grants(user_id,approved_by,starts_at,expires_at,status)
 values(p_subject,p_actor,v_now,v_after,'active') on conflict(user_id) do update set
 approved_by=excluded.approved_by,starts_at=excluded.starts_at,expires_at=excluded.expires_at,status='active';
 update public.qynx_paid_access set status='revoked',changed_by=p_actor,updated_at=v_now where user_id=p_subject and status<>'revoked';
 update public.qynx_accounts set blocked=false where user_id=p_subject;
 insert into public.qynx_access_events(actor_id,subject_id,action,before_expires_at,after_expires_at,payment_reference)
 values(p_actor,p_subject,'correct',v_before,v_after,'Owner timed trial: '||p_seconds::text||' seconds');
 return jsonb_build_object('subjectId',p_subject,'action','set_trial','expiresAt',v_after,'changedAt',v_now);
end; $$;
revoke all on function public.qynx_set_trial_duration(uuid,uuid,uuid,integer) from public,anon,authenticated;
grant execute on function public.qynx_set_trial_duration(uuid,uuid,uuid,integer) to service_role;

