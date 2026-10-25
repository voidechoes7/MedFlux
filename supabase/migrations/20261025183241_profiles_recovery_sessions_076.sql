-- Service-only data. JWT identity, live session and owner MFA are verified by Worker.
create table public.qynx_profiles (
 user_id uuid primary key references public.qynx_accounts(user_id) on delete cascade,
 display_name text not null check(char_length(display_name) between 1 and 60 and display_name !~ '[[:cntrl:]]'),
 exam_goal text not null check(exam_goal in ('step1','step2ck','step3')),
 updated_at timestamptz not null default now()
);
alter table public.qynx_profiles enable row level security;
revoke all on public.qynx_profiles from public,anon,authenticated;
grant all on public.qynx_profiles to service_role;

create or replace function public.qynx_profile(p_user_id uuid,p_name text default null,p_exam text default null)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare v public.qynx_profiles%rowtype;
begin
 if p_user_id is null then return jsonb_build_object('error','INVALID_REQUEST'); end if;
 if p_name is not null or p_exam is not null then
  if p_name is null or char_length(trim(p_name)) not between 1 and 60 or p_name ~ '[[:cntrl:]]'
   or p_exam is null or p_exam not in ('step1','step2ck','step3') then
   return jsonb_build_object('error','INVALID_REQUEST');
  end if;
  insert into public.qynx_accounts(user_id) values(p_user_id) on conflict do nothing;
  insert into public.qynx_profiles(user_id,display_name,exam_goal) values(p_user_id,trim(p_name),p_exam)
   on conflict(user_id) do update set display_name=excluded.display_name,exam_goal=excluded.exam_goal,updated_at=now();
 end if;
 select * into v from public.qynx_profiles where user_id=p_user_id;
 return jsonb_build_object('profile',case when found then jsonb_build_object('displayName',v.display_name,'examGoal',v.exam_goal) else null end);
end; $$;

-- Revocation is enforced for every QYNX API request, including refreshed JWTs.
-- Auth-managed tables remain read-only; no broad auth schema grants are added.
create table public.qynx_device_sessions (
 session_id uuid primary key,user_id uuid not null references public.qynx_accounts(user_id) on delete cascade,
 platform text not null default 'unknown' check(platform in ('android','windows','ios','macos','linux','web','unknown')),
 last_seen_at timestamptz not null default now(),revoked_at timestamptz
);
create index qynx_device_sessions_user on public.qynx_device_sessions(user_id);
alter table public.qynx_device_sessions enable row level security;
revoke all on public.qynx_device_sessions from public,anon,authenticated;
grant all on public.qynx_device_sessions to service_role;

create or replace function public.qynx_session_active(p_user_id uuid,p_session_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from auth.sessions s join auth.users u on u.id=s.user_id
 where s.id=p_session_id and s.user_id=p_user_id
 and (s.not_after is null or s.not_after>now()) and u.deleted_at is null
 and (u.banned_until is null or u.banned_until<=now())
 and not exists(select 1 from public.qynx_device_sessions d where d.session_id=s.id and d.user_id=p_user_id and d.revoked_at is not null));
$$;

create or replace function public.qynx_sessions(p_user_id uuid,p_current uuid,p_action text default 'list',p_target uuid default null,p_platform text default 'unknown')
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_count integer;
begin
 if not public.qynx_session_active(p_user_id,p_current) then return jsonb_build_object('error','UNAUTHORIZED'); end if;
 if p_action is null or p_action not in ('list','revoke','others','all') or
   (p_action='revoke' and p_target is null) or (p_action<>'revoke' and p_target is not null) then
   return jsonb_build_object('error','INVALID_REQUEST');
 end if;
 insert into public.qynx_accounts(user_id) values(p_user_id) on conflict do nothing;
 insert into public.qynx_device_sessions(session_id,user_id,platform) values(p_current,p_user_id,
  case when p_platform in ('android','windows','ios','macos','linux','web') then p_platform else 'unknown' end)
 on conflict(session_id) do update set last_seen_at=now(),platform=case when excluded.platform='unknown' then public.qynx_device_sessions.platform else excluded.platform end
 where public.qynx_device_sessions.user_id=p_user_id and public.qynx_device_sessions.revoked_at is null;
 if p_action<>'list' then
  if p_action='revoke' and not exists(select 1 from auth.sessions where id=p_target and user_id=p_user_id) then
   return jsonb_build_object('error','NOT_FOUND');
  end if;
  insert into public.qynx_device_sessions(session_id,user_id,revoked_at)
   select s.id,p_user_id,now() from auth.sessions s where s.user_id=p_user_id
    and (p_action='all' or (p_action='others' and s.id<>p_current) or (p_action='revoke' and s.id=p_target))
   on conflict(session_id) do update set revoked_at=now() where public.qynx_device_sessions.user_id=p_user_id;
  get diagnostics v_count=row_count;
  return jsonb_build_object('ok',true,'revoked',v_count,'currentClosed',p_action='all' or (p_action='revoke' and p_target=p_current));
 end if;
 return jsonb_build_object('sessions',coalesce((select jsonb_agg(jsonb_build_object(
  'id',s.id,'current',s.id=p_current,'platform',coalesce(d.platform,'unknown'),
  'createdAt',s.created_at,'lastSeen',greatest(d.last_seen_at,s.updated_at,s.created_at)) order by (s.id=p_current) desc,s.created_at desc)
  from auth.sessions s left join public.qynx_device_sessions d on d.session_id=s.id and d.user_id=s.user_id
  where s.user_id=p_user_id and (s.not_after is null or s.not_after>now()) and d.revoked_at is null),'[]'::jsonb));
end; $$;

create table public.qynx_progress_checkpoints (
 id uuid primary key default gen_random_uuid(),user_id uuid not null references public.qynx_accounts(user_id) on delete cascade,
 created_at timestamptz not null default clock_timestamp(),reason text not null,
 summary jsonb not null,payload jsonb not null check(octet_length(payload::text)<=8388608)
);
create index qynx_checkpoints_user_recent on public.qynx_progress_checkpoints(user_id,created_at desc);
alter table public.qynx_progress_checkpoints enable row level security;
revoke all on public.qynx_progress_checkpoints from public,anon,authenticated;
grant all on public.qynx_progress_checkpoints to service_role;

create or replace function public.qynx_capture_checkpoint(p_user_id uuid,p_reason text default 'automatic')
returns uuid language plpgsql security invoker set search_path='' as $$
declare v_payload jsonb;v_id uuid;v_previous public.qynx_progress_checkpoints%rowtype;
begin
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text,818347));
 if p_user_id is null or not exists(select 1 from public.qynx_accounts where user_id=p_user_id) then return null; end if;
 v_payload:=jsonb_build_object('format','qynx-progress','version',1,'userId',p_user_id,'capturedAt',now(),
  'blocks',coalesce((select jsonb_agg(to_jsonb(b)-'user_id'-'idempotency_key' order by b.created_at,b.id)
    from public.qynx_blocks b where b.user_id=p_user_id and b.deleted_at is null),'[]'::jsonb),
  'items',coalesce((select jsonb_agg(to_jsonb(i) order by i.block_id,i.position) from public.qynx_block_items i join public.qynx_blocks b on b.id=i.block_id
    where b.user_id=p_user_id and b.deleted_at is null),'[]'::jsonb),
  'attempts',coalesce((select jsonb_agg(to_jsonb(a) order by a.block_id,a.position) from public.qynx_attempts a join public.qynx_blocks b on b.id=a.block_id
    where b.user_id=p_user_id and b.deleted_at is null),'[]'::jsonb),
  'bookmarks',coalesce((select jsonb_agg(jsonb_build_object('question_id',question_id,'created_at',created_at) order by question_id)
    from public.qynx_bookmarks where user_id=p_user_id),'[]'::jsonb));
 if p_reason in ('heartbeat','answer','finish','automatic') then
  select * into v_previous from public.qynx_progress_checkpoints where user_id=p_user_id order by created_at desc,id desc limit 1;
  if found and (v_previous.payload-'capturedAt')=(v_payload-'capturedAt') then return v_previous.id; end if;
 end if;
 insert into public.qynx_progress_checkpoints(user_id,reason,summary,payload)
  values(p_user_id,left(p_reason,40),public.qynx_progress_summary(p_user_id),v_payload) returning id into v_id;
 delete from public.qynx_progress_checkpoints where user_id=p_user_id and id in
  (select id from public.qynx_progress_checkpoints where user_id=p_user_id order by created_at desc,id desc offset 10);
 return v_id;
end; $$;

create or replace function public.qynx_checkpoint_if_due(p_user_id uuid,p_reason text default 'heartbeat')
returns void language plpgsql security invoker set search_path='' as $$
declare v_last public.qynx_progress_checkpoints%rowtype;v_answers integer;
begin
 select * into v_last from public.qynx_progress_checkpoints where user_id=p_user_id order by created_at desc,id desc limit 1;
 if p_reason='heartbeat' and found and v_last.created_at>now()-interval '5 minutes' then return; end if;
 if not exists(select 1 from public.qynx_blocks where user_id=p_user_id and deleted_at is null) then return; end if;
 if p_reason='answer' and v_last.created_at>now()-interval '5 minutes' then
  select count(*) into v_answers from public.qynx_attempts a join public.qynx_blocks b on b.id=a.block_id where b.user_id=p_user_id and b.deleted_at is null;
  if v_answers<coalesce((v_last.summary->>'answered')::integer,0)+10 then return; end if;
 end if;
 perform public.qynx_capture_checkpoint(p_user_id,p_reason);
end; $$;

create or replace function public.qynx_owner_recovery(p_actor uuid,p_owner uuid,p_subject uuid,p_action text default 'list',p_checkpoint uuid default null,p_payload jsonb default null)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare v_payload jsonb;v_checkpoint uuid;v_restored integer:=0;v_items integer:=0;v_answers integer:=0;r record;v_data public.qynx_blocks%rowtype;v_trial uuid;v_replace boolean;
begin
 if p_actor is null or p_actor is distinct from p_owner or not exists(select 1 from public.qynx_admins where user_id=p_actor and active)
  then return jsonb_build_object('error','FORBIDDEN'); end if;
 if p_subject is null or p_action is null or p_action not in ('list','capture','export','restore') or
  not exists(select 1 from public.qynx_accounts where user_id=p_subject) then return jsonb_build_object('error','INVALID_REQUEST'); end if;
 if p_action in ('list','capture') then
  if p_action='capture' then v_checkpoint:=public.qynx_capture_checkpoint(p_subject,'owner_manual'); end if;
  return jsonb_build_object('totalQuestions',(select count(*) from public.qynx_catalog_questions where published),'progress',public.qynx_progress_summary(p_subject)||jsonb_build_object('tutorSessions',(select count(*) from public.qynx_blocks where user_id=p_subject and deleted_at is null and mode='tutor'),'examSessions',(select count(*) from public.qynx_blocks where user_id=p_subject and deleted_at is null and mode='exam')),'checkpoints',coalesce((select jsonb_agg(jsonb_build_object(
   'id',c.id,'createdAt',c.created_at,'reason',c.reason,'answered',c.summary->'answered','uniqueAnswered',c.summary->'uniqueAnswered','sessions',c.summary->'blocks') order by c.created_at desc,c.id desc)
   from public.qynx_progress_checkpoints c where c.user_id=p_subject),'[]'::jsonb));
 end if;
 if p_checkpoint is not null and p_payload is null then
  select payload into v_payload from public.qynx_progress_checkpoints where id=p_checkpoint and user_id=p_subject;
 elsif p_checkpoint is null and p_payload is not null and p_action='restore' then v_payload:=p_payload;
 end if;
 if v_payload is null then return jsonb_build_object('error','NOT_FOUND'); end if;
 if p_action='export' then return jsonb_build_object('backup',v_payload); end if;
 if v_payload->>'format' is distinct from 'qynx-progress' or v_payload->>'version' is distinct from '1' or v_payload->>'userId' is distinct from p_subject::text
  or octet_length(v_payload::text)>8388608 or jsonb_typeof(v_payload->'blocks') is distinct from 'array'
  or jsonb_typeof(v_payload->'items') is distinct from 'array' or jsonb_typeof(v_payload->'attempts') is distinct from 'array'
  or jsonb_typeof(v_payload->'bookmarks') is distinct from 'array' then return jsonb_build_object('error','INVALID_BACKUP'); end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_subject::text,818347));
 if exists(select 1 from jsonb_to_recordset(v_payload->'blocks') as x(id uuid) join public.qynx_blocks b on b.id=x.id where b.user_id<>p_subject)
  then return jsonb_build_object('error','INVALID_BACKUP'); end if;
 -- Capture a way back before merging. The restore cannot alter identity or access grants.
 perform public.qynx_capture_checkpoint(p_subject,'before_restore');
 for r in select value from jsonb_array_elements(v_payload->'blocks') loop
  select * into v_data from jsonb_populate_record(null::public.qynx_blocks,r.value);
  v_replace:=not exists(select 1 from public.qynx_blocks where id=v_data.id and user_id=p_subject and deleted_at is null);
  if not v_replace then continue; end if;
  v_trial:=null;
  if v_data.access_source='trial' then
   select id into v_trial from public.qynx_trial_grants where user_id=p_subject order by starts_at desc limit 1;
   if v_trial is null then raise exception 'QYNX_RESTORE_ACCOUNT_REQUIRED'; end if;
  end if;
  insert into public.qynx_blocks(id,user_id,mode,access_source,trial_grant_id,question_count,idempotency_key,status,created_at,finished_at,
   subject_filter,system_filter,current_position,deleted_at,elapsed_seconds,session_state,clock_updated_at)
  values(v_data.id,p_subject,v_data.mode,v_data.access_source,v_trial,v_data.question_count,'recovery-'||v_data.id::text,v_data.status,v_data.created_at,v_data.finished_at,
   v_data.subject_filter,v_data.system_filter,v_data.current_position,null,v_data.elapsed_seconds,'paused',now())
  on conflict(id) do update set deleted_at=null,status=excluded.status,finished_at=excluded.finished_at,current_position=excluded.current_position,
   elapsed_seconds=excluded.elapsed_seconds,session_state='paused',clock_updated_at=now() where public.qynx_blocks.user_id=p_subject;
  v_restored:=v_restored+1;
 end loop;
 -- Reject orphan, mismatched or cross-account item pointers before any insertion.
 if exists(select 1 from jsonb_to_recordset(v_payload->'items') as x(block_id uuid,position smallint,question_id uuid)
  left join public.qynx_blocks b on b.id=x.block_id and b.user_id=p_subject and b.deleted_at is null
  left join jsonb_to_recordset(v_payload->'blocks') as s(id uuid) on s.id=x.block_id
  left join public.qynx_catalog_questions q on q.id=x.question_id
  where b.id is null or s.id is null or q.id is null or x.position<0 or x.position>=b.question_count)
  then raise exception 'QYNX_INVALID_BACKUP'; end if;
 if exists(select 1 from jsonb_to_recordset(v_payload->'items') as x(block_id uuid,position smallint,question_id uuid)
  join public.qynx_block_items i on i.block_id=x.block_id and i.position=x.position where i.question_id<>x.question_id)
  then raise exception 'QYNX_INVALID_BACKUP'; end if;
 insert into public.qynx_block_items(block_id,position,question_id)
  select block_id,position,question_id from jsonb_to_recordset(v_payload->'items') as x(block_id uuid,position smallint,question_id uuid)
  on conflict do nothing;
 get diagnostics v_items=row_count;
 if exists(select 1 from jsonb_to_recordset(v_payload->'attempts') as x(block_id uuid,position smallint)
  left join jsonb_to_recordset(v_payload->'items') as i(block_id uuid,position smallint) on i.block_id=x.block_id and i.position=x.position
  where i.block_id is null) then raise exception 'QYNX_INVALID_BACKUP'; end if;
 insert into public.qynx_attempts(block_id,position,selected_answer,answered_at,is_correct)
  select block_id,position,selected_answer,answered_at,is_correct from jsonb_to_recordset(v_payload->'attempts')
   as x(block_id uuid,position smallint,selected_answer integer,answered_at timestamptz,is_correct boolean)
  on conflict do nothing;
 get diagnostics v_answers=row_count;
 insert into public.qynx_bookmarks(user_id,question_id,created_at)
  select p_subject,x.question_id,x.created_at from jsonb_to_recordset(v_payload->'bookmarks') as x(question_id uuid,created_at timestamptz)
  join public.qynx_catalog_questions q on q.id=x.question_id on conflict do nothing;
 perform public.qynx_capture_checkpoint(p_subject,'after_restore');
 return jsonb_build_object('ok',true,'sessionsRestored',v_restored,'itemsRestored',v_items,'answersRestored',v_answers);
end; $$;

revoke all on function public.qynx_profile(uuid,text,text),public.qynx_sessions(uuid,uuid,text,uuid,text),public.qynx_capture_checkpoint(uuid,text),
 public.qynx_checkpoint_if_due(uuid,text),public.qynx_owner_recovery(uuid,uuid,uuid,text,uuid,jsonb),public.qynx_session_active(uuid,uuid) from public,anon,authenticated;
grant execute on function public.qynx_profile(uuid,text,text),public.qynx_sessions(uuid,uuid,text,uuid,text),public.qynx_capture_checkpoint(uuid,text),
 public.qynx_checkpoint_if_due(uuid,text),public.qynx_owner_recovery(uuid,uuid,uuid,text,uuid,jsonb),public.qynx_session_active(uuid,uuid) to service_role;

CREATE OR REPLACE FUNCTION public.qynx_manage_study(p_user_id uuid, p_action text, p_block_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_now timestamptz := clock_timestamp();
  v_deleted integer;
begin
  if p_user_id is null or p_action is null or p_action not in ('reset','delete_session') or
     (p_action='delete_session' and p_block_id is null) or
     (p_action='reset' and p_block_id is not null) then
    return jsonb_build_object('error','INVALID_REQUEST');
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text, 818347));
  perform 1 from public.qynx_accounts where user_id=p_user_id for update;
  if not found then return jsonb_build_object('error','NOT_FOUND'); end if;
  perform 1 from public.qynx_blocks
    where user_id=p_user_id and (p_block_id is null or id=p_block_id)
    order by id for update;
  if p_action='delete_session' and not exists (
    select 1 from public.qynx_blocks where id=p_block_id and user_id=p_user_id
  ) then return jsonb_build_object('error','NOT_FOUND'); end if;
  perform public.qynx_capture_checkpoint(p_user_id,case when p_action='reset' then 'before_reset' else 'before_delete_session' end);
  delete from public.qynx_attempts a using public.qynx_blocks b
    where a.block_id=b.id and b.user_id=p_user_id
      and (p_block_id is null or b.id=p_block_id);
  delete from public.qynx_block_items i using public.qynx_blocks b
    where i.block_id=b.id and b.user_id=p_user_id
      and (p_block_id is null or b.id=p_block_id);
  update public.qynx_blocks set deleted_at=v_now, current_position=0
    where user_id=p_user_id and deleted_at is null
      and (p_block_id is null or id=p_block_id);
  get diagnostics v_deleted = row_count;
  if p_action='reset' then
    delete from public.qynx_bookmarks where user_id=p_user_id;
    delete from public.qynx_notes where user_id=p_user_id;
  end if;
  return jsonb_build_object('ok',true,'sessionsRemoved',v_deleted);
end;
$function$;

CREATE OR REPLACE FUNCTION public.qynx_register_visit(p_user_id uuid, p_owner uuid, p_ip text, p_country text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
 begin
  perform public.qynx_checkpoint_if_due(p_user_id,'heartbeat');
 exception when others then
  raise warning 'QYNX progress checkpoint deferred';
 end;
end; $function$;
