-- MedFlux Security Hardening & Academic Taxonomy Migration (2026-12-14)
-- Addresses: MF-01 (step1-main anti-scraping quotas), MF-10 (passkey rp_id migration),
-- MF-12 (finish_block deleted check, drop legacy v1 answer RPC, owner username search),
-- and LIB-01/LIB-02 (topic/subtopic/difficulty taxonomy + multi-pool block creation).

-- 1. Ensure passkey origin scope columns exist in tracked migrations (MF-10)
alter table public.qynx_owner_passkeys
  add column if not exists rp_id text not null default 'qynx-iphone-preview.isa007.chatgpt.site';
alter table public.qynx_passkey_challenges
  add column if not exists rp_id text not null default 'qynx-iphone-preview.isa007.chatgpt.site';

-- 2. Drop obsolete v1 qynx_answer_item missing blocked check (MF-12)
drop function if exists public.qynx_answer_item(uuid, uuid, integer, integer);

-- 3. Fix qynx_finish_block to ignore soft-deleted blocks (MF-12)
create or replace function public.qynx_finish_block(
  p_user_id uuid,
  p_block_id uuid,
  p_owner_user_id uuid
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
    where id=p_block_id and user_id=p_user_id and deleted_at is null for update;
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
  if exists(select 1 from public.qynx_accounts where user_id=p_user_id and blocked) then
    return jsonb_build_object('error','ACCESS_REQUIRED');
  end if;
  update public.qynx_blocks set status='finished',finished_at=v_now,session_state='paused'
    where id=p_block_id and deleted_at is null;
  return jsonb_build_object('id',p_block_id,'finishedAt',v_now,'replay',false);
end;
$$;

revoke all on function public.qynx_finish_block(uuid,uuid,uuid)
  from public, anon, authenticated;
grant execute on function public.qynx_finish_block(uuid,uuid,uuid)
  to service_role;

-- 4. Update qynx_owner_users to search and return username alongside email (MF-12)
create or replace function public.qynx_owner_users(
  p_actor uuid,
  p_owner uuid,
  p_search text default ''::text,
  p_offset integer default 0
) returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_users jsonb;
  v_total integer;
  v_term text := lower(left(coalesce(p_search,''),100));
begin
  if p_actor is null or p_owner is null or p_actor<>p_owner
     or not exists(select 1 from public.qynx_admins where user_id=p_actor and active) then
    return jsonb_build_object('error','FORBIDDEN');
  end if;
  select count(*) into v_total
    from auth.users u
    left join public.qynx_usernames un on un.user_id=u.id
    where u.deleted_at is null
      and (position(v_term in lower(coalesce(u.email,'')))>0
           or position(v_term in lower(coalesce(un.username,'')))>0);
  select coalesce(jsonb_agg(row_data order by created desc),'[]'::jsonb) into v_users from (
    select u.created_at as created, jsonb_build_object(
      'userId', u.id,
      'email', u.email,
      'username', un.username,
      'createdAt', u.created_at,
      'confirmed', u.email_confirmed_at is not null,
      'lastSignIn', u.last_sign_in_at,
      'lastSeen', a.last_seen_at,
      'onlineRecently', a.last_seen_at > now() - interval '90 seconds',
      'firstIp', a.first_ip,
      'lastIp', coalesce(a.last_ip,(select s.ip::text from auth.sessions s where s.user_id=u.id order by s.created_at desc limit 1)),
      'firstCountry', a.first_country,
      'lastCountry', a.last_country,
      'sessionCount', (select count(*) from auth.sessions s where s.user_id=u.id and (s.not_after is null or s.not_after>now())),
      'access', case
        when u.id=p_owner then 'owner'
        when coalesce(a.blocked,false) then case when p.status='suspended' or t.status='suspended' then 'suspended' else 'revoked' end
        when p.status='active' and p.starts_at<=now() and p.expires_at>now() then 'paid'
        when t.status='active' and t.starts_at<=now() and t.expires_at>now() then 'trial'
        when (p.status='active' and p.expires_at<=now()) or (t.status='active' and t.expires_at<=now()) then 'expired'
        when p.status='suspended' or t.status='suspended' then 'suspended'
        when p.status='revoked' or t.status='revoked' then 'revoked'
        when p.user_id is not null or t.user_id is not null then 'expired'
        else 'free' end,
      'expiresAt', case when p.status='active' then p.expires_at else t.expires_at end,
      'planMonths', p.plan_months
    ) as row_data
    from auth.users u
    left join public.qynx_usernames un on un.user_id=u.id
    left join public.qynx_accounts a on a.user_id=u.id
    left join public.qynx_paid_access p on p.user_id=u.id
    left join public.qynx_trial_grants t on t.user_id=u.id
    where u.deleted_at is null
      and (position(v_term in lower(coalesce(u.email,'')))>0
           or position(v_term in lower(coalesce(un.username,'')))>0)
    order by u.created_at desc limit 50 offset greatest(0,least(coalesce(p_offset,0),100000))
  ) entries;
  return jsonb_build_object('users',v_users,'total',v_total);
end;
$function$;

revoke all on function public.qynx_owner_users(uuid,uuid,text,integer) from public,anon,authenticated;
grant execute on function public.qynx_owner_users(uuid,uuid,text,integer) to service_role;

-- 5. Academic taxonomy extensions: topics, subtopics, editorial difficulty, bank metadata (LIB-01)
create table if not exists public.qynx_catalog_topics (
  id integer primary key,
  name text not null,
  system_id integer references public.qynx_catalog_systems(id),
  question_count integer not null default 0 check (question_count >= 0)
);
alter table public.qynx_catalog_topics enable row level security;
revoke all on table public.qynx_catalog_topics from public, anon, authenticated;
grant select, insert, update, delete on table public.qynx_catalog_topics to service_role;

alter table public.qynx_catalog_questions
  add column if not exists topic_id integer references public.qynx_catalog_topics(id),
  add column if not exists subtopic text,
  add column if not exists editorial_difficulty text not null default 'unclassified';

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'qynx_catalog_questions_editorial_difficulty_check'
  ) then
    alter table public.qynx_catalog_questions
      add constraint qynx_catalog_questions_editorial_difficulty_check
      check (editorial_difficulty in ('easy', 'medium', 'hard', 'unclassified'));
  end if;
end $$;

alter table public.qynx_collections
  add column if not exists bank_family text,
  add column if not exists assessment_blocks jsonb;

create index if not exists qynx_catalog_questions_topic_idx
  on public.qynx_catalog_questions (collection_id, topic_id) where published;
create index if not exists qynx_catalog_questions_diff_idx
  on public.qynx_catalog_questions (collection_id, editorial_difficulty) where published;

-- 6. Hardened block creation with MF-01 anti-scraping quotas on step1-main + multi-pool/topic/difficulty filters
drop function if exists public.qynx_create_collection_block(uuid, text, integer, text, uuid, integer[], integer[], text);

create or replace function public.qynx_create_collection_block(
  p_user_id uuid,
  p_mode text,
  p_size integer,
  p_idempotency_key text,
  p_owner_user_id uuid,
  p_subject_ids integer[] default null,
  p_system_ids integer[] default null,
  p_collection text default 'step1-main',
  p_pool text default 'unused',
  p_topic_ids integer[] default null,
  p_difficulties text[] default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_existing public.qynx_blocks%rowtype;
  v_collection public.qynx_collections%rowtype;
  v_trial public.qynx_trial_grants%rowtype;
  v_source text;
  v_trial_id uuid;
  v_available integer;
  v_selected integer;
  v_block_id uuid;
  v_trial_used integer;
  v_daily_used integer;
begin
  if p_user_id is null or p_mode not in ('tutor', 'exam') or p_size is null
     or p_size < 1 or p_size > 40 or p_idempotency_key is null
     or length(p_idempotency_key) < 16 or length(p_idempotency_key) > 100
     or p_collection is null or p_collection !~ '^[a-z0-9][a-z0-9-]{1,63}$'
     or coalesce(p_pool, 'unused') not in ('unused', 'incorrect', 'correct', 'omitted', 'marked', 'all')
     or (p_subject_ids is not null and (cardinality(p_subject_ids) = 0 or cardinality(p_subject_ids) > 20))
     or (p_system_ids is not null and (cardinality(p_system_ids) = 0 or cardinality(p_system_ids) > 200))
     or (p_topic_ids is not null and (cardinality(p_topic_ids) = 0 or cardinality(p_topic_ids) > 200))
     or (p_difficulties is not null and (cardinality(p_difficulties) = 0 or cardinality(p_difficulties) > 4
         or not (p_difficulties <@ array['easy','medium','hard','unclassified']::text[]))) then
    return jsonb_build_object('error', 'INVALID_REQUEST');
  end if;

  perform pg_advisory_xact_lock(hashtextextended('qynx_block:' || p_user_id::text, 0));

  select * into v_collection from public.qynx_collections
    where id = p_collection and published;
  if not found then
    return jsonb_build_object('error', 'COLLECTION_NOT_FOUND');
  end if;

  if v_collection.owner_only and not (
    p_user_id = p_owner_user_id and exists (
      select 1 from public.qynx_admins where user_id = p_user_id and active
    )
  ) then
    return jsonb_build_object('error', 'ACCESS_REQUIRED');
  end if;

  if v_collection.kind = 'assessment' and (
    p_mode <> 'exam' or p_size <> 40 or p_subject_ids is not null
    or p_system_ids is not null or p_topic_ids is not null
    or p_difficulties is not null or coalesce(p_pool, 'unused') <> 'unused'
  ) then
    return jsonb_build_object('error', 'INVALID_REQUEST');
  end if;

  select * into v_existing from public.qynx_blocks
    where user_id = p_user_id and idempotency_key = p_idempotency_key;
  if found then
    if v_existing.deleted_at is not null or v_existing.mode <> p_mode
       or v_existing.question_count <> p_size or v_existing.collection_id <> p_collection
       or v_existing.subject_filter is distinct from p_subject_ids
       or v_existing.system_filter is distinct from p_system_ids then
      return jsonb_build_object('error', 'IDEMPOTENCY_CONFLICT');
    end if;
    return jsonb_build_object(
      'id', v_existing.id, 'mode', v_existing.mode, 'size', v_existing.question_count,
      'source', v_existing.access_source, 'createdAt', v_existing.created_at, 'replay', true
    );
  end if;

  if p_user_id = p_owner_user_id and exists (
    select 1 from public.qynx_admins where user_id = p_user_id and active
  ) then
    v_source := 'owner';
  else
    if exists (
      select 1 from public.qynx_paid_access
      where user_id = p_user_id and status = 'active'
        and starts_at <= v_now and expires_at > v_now
    ) then
      v_source := 'paid';
    else
      select * into v_trial from public.qynx_trial_grants
        where user_id = p_user_id and status = 'active'
          and starts_at <= v_now and expires_at > v_now;
      if found then
        v_source := 'trial';
        v_trial_id := v_trial.id;
      end if;
    end if;
  end if;
  if exists(select 1 from public.qynx_accounts where user_id = p_user_id and blocked) then
    v_source := null;
  end if;
  if v_source is null then
    return jsonb_build_object('error', 'ACCESS_REQUIRED');
  end if;

  -- MF-01: Enforce strict anti-scraping budgets on step1-main for trial & paid accounts,
  -- counting soft-deleted blocks so deleting blocks cannot reset quota.
  if v_source = 'trial' then
    select coalesce(sum(b.question_count), 0) into v_trial_used
      from public.qynx_blocks b
      where b.user_id = p_user_id and b.trial_grant_id = v_trial_id;
    if v_trial_used + p_size > 120 then
      return jsonb_build_object('error', 'BLOCK_RATE_LIMIT');
    end if;
  elsif v_source = 'paid' then
    select coalesce(sum(b.question_count), 0) into v_daily_used
      from public.qynx_blocks b
      where b.user_id = p_user_id and b.created_at >= v_now - interval '24 hours';
    if v_daily_used + p_size > 240 then
      return jsonb_build_object('error', 'BLOCK_RATE_LIMIT');
    end if;
  elsif v_collection.owner_only then
    if p_size + (
      select coalesce(sum(b.question_count), 0) from public.qynx_blocks b
      join public.qynx_collections c on c.id = b.collection_id
      where b.user_id = p_user_id and c.owner_only and b.created_at >= v_now - interval '24 hours'
    ) > 320 then
      return jsonb_build_object('error', 'BLOCK_RATE_LIMIT');
    end if;
  end if;

  with candidates as (
    select q.question_id as id, record.collection_position
    from public.qynx_question_pool_for(p_user_id, p_collection) q
    join public.qynx_catalog_questions record on record.id = q.question_id
    where (p_subject_ids is null or q.subject_id = any(p_subject_ids))
      and (p_system_ids is null or q.system_id = any(p_system_ids))
      and (p_topic_ids is null or record.topic_id = any(p_topic_ids))
      and (p_difficulties is null or record.editorial_difficulty = any(p_difficulties))
      and (
        (coalesce(p_pool, 'unused') = 'unused' and q.pool_state = 'available')
        or (p_pool = 'all' and q.pool_state <> 'reserved')
        or (p_pool = 'marked' and q.pool_state <> 'reserved' and exists (
            select 1 from public.qynx_bookmarks bm
            where bm.user_id = p_user_id and bm.question_id = q.question_id))
        or (p_pool = 'incorrect' and q.pool_state = 'answered' and exists (
            select 1 from public.qynx_attempts a
            join public.qynx_blocks b on b.id = a.block_id
            where a.user_id = p_user_id and a.question_id = q.question_id
              and b.deleted_at is null
              and (b.mode = 'tutor' or b.status = 'finished')
              and a.is_correct = false
            order by a.answered_at desc limit 1))
        or (p_pool = 'correct' and q.pool_state = 'answered' and exists (
            select 1 from public.qynx_attempts a
            join public.qynx_blocks b on b.id = a.block_id
            where a.user_id = p_user_id and a.question_id = q.question_id
              and b.deleted_at is null
              and (b.mode = 'tutor' or b.status = 'finished')
              and a.is_correct = true
            order by a.answered_at desc limit 1))
        or (p_pool = 'omitted' and q.pool_state <> 'reserved' and exists (
            select 1 from public.qynx_block_items bi
            join public.qynx_blocks b on b.id = bi.block_id
            left join public.qynx_attempts a on a.block_id = bi.block_id and a.position = bi.position
            where b.user_id = p_user_id and b.deleted_at is null and b.status = 'finished'
              and bi.question_id = q.question_id and a.block_id is null))
      )
  )
  select count(*) into v_available from candidates;

  if v_available < p_size then
    return jsonb_build_object('error', 'NOT_ENOUGH_QUESTIONS', 'available', v_available);
  end if;

  insert into public.qynx_blocks(
    user_id, mode, access_source, trial_grant_id,
    question_count, idempotency_key, subject_filter, system_filter, collection_id
  ) values (
    p_user_id, p_mode, v_source, v_trial_id, p_size, p_idempotency_key,
    p_subject_ids, p_system_ids, p_collection
  ) returning id into v_block_id;

  with candidates as (
    select q.question_id as id,
      case when v_collection.kind = 'assessment' then record.collection_position else 0 end as ordinal,
      case when v_collection.kind = 'assessment' then 0 else random() end as shuffle
    from public.qynx_question_pool_for(p_user_id, p_collection) q
    join public.qynx_catalog_questions record on record.id = q.question_id
    where (p_subject_ids is null or q.subject_id = any(p_subject_ids))
      and (p_system_ids is null or q.system_id = any(p_system_ids))
      and (p_topic_ids is null or record.topic_id = any(p_topic_ids))
      and (p_difficulties is null or record.editorial_difficulty = any(p_difficulties))
      and (
        (coalesce(p_pool, 'unused') = 'unused' and q.pool_state = 'available')
        or (p_pool = 'all' and q.pool_state <> 'reserved')
        or (p_pool = 'marked' and q.pool_state <> 'reserved' and exists (
            select 1 from public.qynx_bookmarks bm
            where bm.user_id = p_user_id and bm.question_id = q.question_id))
        or (p_pool = 'incorrect' and q.pool_state = 'answered' and exists (
            select 1 from public.qynx_attempts a
            join public.qynx_blocks b on b.id = a.block_id
            where a.user_id = p_user_id and a.question_id = q.question_id
              and b.deleted_at is null
              and (b.mode = 'tutor' or b.status = 'finished')
              and a.is_correct = false
            order by a.answered_at desc limit 1))
        or (p_pool = 'correct' and q.pool_state = 'answered' and exists (
            select 1 from public.qynx_attempts a
            join public.qynx_blocks b on b.id = a.block_id
            where a.user_id = p_user_id and a.question_id = q.question_id
              and b.deleted_at is null
              and (b.mode = 'tutor' or b.status = 'finished')
              and a.is_correct = true
            order by a.answered_at desc limit 1))
        or (p_pool = 'omitted' and q.pool_state <> 'reserved' and exists (
            select 1 from public.qynx_block_items bi
            join public.qynx_blocks b on b.id = bi.block_id
            left join public.qynx_attempts a on a.block_id = bi.block_id and a.position = bi.position
            where b.user_id = p_user_id and b.deleted_at is null and b.status = 'finished'
              and bi.question_id = q.question_id and a.block_id is null))
      )
    order by ordinal, shuffle, id limit p_size
  )
  insert into public.qynx_block_items(block_id, position, question_id)
    select v_block_id, (row_number() over (order by ordinal, shuffle, id) - 1)::smallint, id
    from candidates;

  get diagnostics v_selected = row_count;
  if v_selected <> p_size then
    raise exception 'MedFlux catalog changed during allocation';
  end if;

  return jsonb_build_object(
    'id', v_block_id, 'mode', p_mode, 'size', p_size,
    'source', v_source, 'createdAt', v_now, 'replay', false
  );
end;
$$;

revoke all on function public.qynx_create_collection_block(
  uuid, text, integer, text, uuid, integer[], integer[], text, text, integer[], text[]
) from public, anon, authenticated;
grant execute on function public.qynx_create_collection_block(
  uuid, text, integer, text, uuid, integer[], integer[], text, text, integer[], text[]
) to service_role;

-- Keep qynx_create_filtered_block delegating to the hardened collection block RPC
create or replace function public.qynx_create_filtered_block(
  p_user_id uuid,
  p_mode text,
  p_size integer,
  p_idempotency_key text,
  p_owner_user_id uuid,
  p_subject_ids integer[] default null,
  p_system_ids integer[] default null
) returns jsonb
language sql
security definer
set search_path = ''
as $$
  select public.qynx_create_collection_block(
    p_user_id, p_mode, p_size, p_idempotency_key,
    p_owner_user_id, p_subject_ids, p_system_ids, 'step1-main',
    'unused', null, null
  );
$$;

revoke all on function public.qynx_create_filtered_block(uuid, text, integer, text, uuid, integer[], integer[])
  from public, anon, authenticated;
grant execute on function public.qynx_create_filtered_block(uuid, text, integer, text, uuid, integer[], integer[])
  to service_role;
