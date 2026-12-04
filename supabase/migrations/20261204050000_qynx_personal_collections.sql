-- Additional collections are private by default. Existing identifiers and
-- the legacy Step 1 RPC signatures are kept for installed clients.
create table public.qynx_collections (
  id text primary key check (id ~ '^[a-z0-9][a-z0-9-]{0,79}$'),
  exam text not null check (exam in ('step1', 'step2ck', 'step3')),
  title text not null check (char_length(title) between 1 and 100),
  kind text not null check (kind in ('practice', 'assessment')),
  owner_only boolean not null default true,
  published boolean not null default false,
  check (owner_only or id = 'step1-main')
);
alter table public.qynx_collections enable row level security;
revoke all on public.qynx_collections from public, anon, authenticated;
grant select, insert, update, delete on public.qynx_collections to service_role;
create policy qynx_collections_worker_read on public.qynx_collections
  for select to service_role using (true);

insert into public.qynx_collections (id, exam, title, kind, owner_only, published)
values ('step1-main', 'step1', 'Step 1 QBank', 'practice', false, true);

alter table public.qynx_catalog_questions
  add column collection_id text not null default 'step1-main'
    references public.qynx_collections(id),
  add column collection_position integer check (collection_position >= 0),
  add constraint qynx_personal_collection_position
    check (collection_id = 'step1-main' or collection_position is not null);
alter table public.qynx_blocks
  add column collection_id text not null default 'step1-main'
    references public.qynx_collections(id);
create unique index qynx_collection_positions on public.qynx_catalog_questions
  (collection_id, collection_position) where collection_position is not null;
create index qynx_published_collection on public.qynx_catalog_questions
  (collection_id, subject_id, system_id, id) where published;

create or replace function public.qynx_question_pool_for(p_user_id uuid, p_collection text)
returns table(question_id uuid, subject_id integer, system_id integer, pool_state text)
language sql stable security invoker set search_path = ''
as $function$
  with used as (
    select i.question_id, bool_or(a.block_id is not null) as answered,
      bool_or(b.status='active') as reserved
    from public.qynx_blocks b
    join public.qynx_block_items i on i.block_id=b.id
    left join public.qynx_attempts a on a.block_id=i.block_id and a.position=i.position
    where b.user_id=p_user_id and b.deleted_at is null
    group by i.question_id
  )
  select q.id,q.subject_id,q.system_id,
    case when u.answered then 'answered' when u.reserved then 'reserved'
      else 'available' end
  from public.qynx_catalog_questions q left join used u on u.question_id=q.id
  where q.published and q.collection_id = p_collection and p_user_id is not null;
$function$;

CREATE OR REPLACE FUNCTION public.qynx_create_collection_block(p_user_id uuid, p_mode text, p_size integer, p_idempotency_key text, p_owner_user_id uuid, p_subject_ids integer[], p_system_ids integer[], p_collection text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_existing public.qynx_blocks%rowtype;
  v_collection public.qynx_collections%rowtype;
  v_paid public.qynx_paid_access%rowtype;
  v_trial public.qynx_trial_grants%rowtype;
  v_source text;
  v_trial_id uuid;
  v_block_id uuid;
  v_available integer;
  v_selected integer;
  v_now timestamptz := clock_timestamp();
begin
  if p_user_id is null or p_mode is null or p_size is null or p_idempotency_key is null or p_mode not in ('tutor', 'exam')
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
  select * into v_collection from public.qynx_collections
    where id = p_collection and published;
  if not found then
    return jsonb_build_object('error', 'COLLECTION_NOT_FOUND');
  end if;
  if v_collection.owner_only and not (
    coalesce(p_user_id = p_owner_user_id, false)
    and exists (select 1 from public.qynx_admins where user_id=p_user_id and active)
    and not exists (select 1 from public.qynx_accounts where user_id=p_user_id and blocked)
  ) then
    return jsonb_build_object('error', 'ACCESS_REQUIRED');
  end if;
  if v_collection.kind = 'assessment' and (p_mode <> 'exam' or p_subject_ids is not null or p_system_ids is not null) then
    return jsonb_build_object('error', 'INVALID_REQUEST');
  end if;

  select * into v_existing from public.qynx_blocks
    where user_id = p_user_id and idempotency_key = p_idempotency_key;
  if found then
    if v_existing.collection_id <> p_collection or v_existing.mode <> p_mode or v_existing.question_count <> p_size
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


  -- The existing core policies still govern invite and paid access. Personal
  -- content also has a per-account rolling budget, including deleted blocks.
  if v_collection.owner_only and p_size + (
    select coalesce(sum(b.question_count), 0) from public.qynx_blocks b
    join public.qynx_collections c on c.id=b.collection_id
    where b.user_id=p_user_id and c.owner_only and b.created_at >= v_now - interval '24 hours'
  ) > 320 then
    return jsonb_build_object('error', 'BLOCK_RATE_LIMIT');
  end if;

  select count(*) into v_available from public.qynx_question_pool_for(p_user_id, p_collection) q
    where q.pool_state='available'
      and (p_subject_ids is null or q.subject_id = any(p_subject_ids))
      and (p_system_ids is null or q.system_id = any(p_system_ids));
  if v_available < p_size then
    return jsonb_build_object('error', 'NOT_ENOUGH_QUESTIONS',
      'available', v_available);
  end if;

  insert into public.qynx_blocks(
    user_id, mode, access_source, trial_grant_id,
    question_count, idempotency_key, subject_filter, system_filter, collection_id
  ) values (
    p_user_id, p_mode, v_source, v_trial_id, p_size, p_idempotency_key,
    p_subject_ids, p_system_ids, p_collection
  ) returning id into v_block_id;

  insert into public.qynx_block_items(block_id, position, question_id)
    select v_block_id, (row_number() over (order by ordinal, shuffle, id) - 1)::smallint, id
    from (
      select q.question_id as id,
        case when v_collection.kind = 'assessment' then record.collection_position else 0 end as ordinal,
        case when v_collection.kind = 'assessment' then 0 else random() end as shuffle
      from public.qynx_question_pool_for(p_user_id, p_collection) q
      join public.qynx_catalog_questions record on record.id=q.question_id
        where q.pool_state='available'
          and (p_subject_ids is null or q.subject_id = any(p_subject_ids))
          and (p_system_ids is null or q.system_id = any(p_system_ids))
        order by ordinal, shuffle, id limit p_size
    ) selected;
  get diagnostics v_selected = row_count;
  if v_selected <> p_size then
    raise exception 'QYNX catalog changed during allocation';
  end if;
  return jsonb_build_object('id', v_block_id, 'mode', p_mode, 'size', p_size,
    'source', v_source, 'createdAt', v_now, 'replay', false);
end;
$function$;

create or replace function public.qynx_question_pool(p_user_id uuid)
returns table(question_id uuid, subject_id integer, system_id integer, pool_state text)
language sql stable security invoker set search_path = ''
as $function$
  select * from public.qynx_question_pool_for(p_user_id, 'step1-main');
$function$;

create or replace function public.qynx_create_filtered_block(
  p_user_id uuid, p_mode text, p_size integer, p_idempotency_key text,
  p_owner_user_id uuid, p_subject_ids integer[], p_system_ids integer[])
returns jsonb language sql security invoker set search_path = ''
as $function$
  select public.qynx_create_collection_block(p_user_id, p_mode, p_size, p_idempotency_key,
    p_owner_user_id, p_subject_ids, p_system_ids, 'step1-main');
$function$;

revoke all on function public.qynx_question_pool_for(uuid,text) from public,anon,authenticated;
grant execute on function public.qynx_question_pool_for(uuid,text) to service_role;
revoke all on function public.qynx_create_collection_block(uuid,text,integer,text,uuid,integer[],integer[],text) from public,anon,authenticated;
grant execute on function public.qynx_create_collection_block(uuid,text,integer,text,uuid,integer[],integer[],text) to service_role;
notify pgrst, 'reload schema';

create or replace function public.qynx_personal_catalog(
  p_user_id uuid, p_owner_user_id uuid, p_collection text)
returns jsonb language sql stable security invoker set search_path = ''
as $function$
  with permitted as (
    select c.* from public.qynx_collections c
    where c.owner_only and c.published
      and (p_collection is null or c.id = p_collection)
      and p_user_id = p_owner_user_id
      and exists (select 1 from public.qynx_admins where user_id=p_user_id and active)
      and not exists (select 1 from public.qynx_accounts where user_id=p_user_id and blocked)
  ), visible as (
    select c.id,c.exam,c.title,c.kind,count(q.id)::integer as "questionCount"
    from permitted c join public.qynx_catalog_questions q
      on q.collection_id=c.id and q.published
    group by c.id,c.exam,c.title,c.kind
  ), counts as (
    select subject_id, system_id, count(*)::integer as total,
      count(*) filter(where pool_state='answered')::integer as answered,
      count(*) filter(where pool_state='reserved')::integer as reserved,
      count(*) filter(where pool_state='available')::integer as available
    from visible c cross join lateral public.qynx_question_pool_for(p_user_id,c.id)
    where p_collection is not null
    group by subject_id,system_id
  ), overview as (
    select jsonb_build_object('version',1,
      'total',coalesce(sum(total),0),'answered',coalesce(sum(answered),0),
      'reserved',coalesce(sum(reserved),0),'available',coalesce(sum(available),0),
      'subjectSystemCounts',coalesce(jsonb_agg(jsonb_build_object(
        'subjectId',subject_id,'systemId',system_id,'total',total,
        'answered',answered,'reserved',reserved,'available',available)
        order by subject_id,system_id),'[]'::jsonb)) as data
    from counts
  )
  select jsonb_build_object(
    'collections',coalesce((select jsonb_agg(to_jsonb(v) order by exam,kind,title,id) from visible v),'[]'::jsonb),
    'subjects',coalesce((select jsonb_agg(to_jsonb(x) order by x.name) from (
      select s.id,s.name,sum(c.total)::integer as "questionCount"
      from counts c join public.qynx_catalog_subjects s on s.id=c.subject_id group by s.id,s.name
    ) x),'[]'::jsonb),
    'systems',coalesce((select jsonb_agg(to_jsonb(x) order by x.name) from (
      select s.id,s.name,sum(c.total)::integer as "questionCount"
      from counts c join public.qynx_catalog_systems s on s.id=c.system_id group by s.id,s.name
    ) x),'[]'::jsonb),
    'subjectSystemCounts',coalesce((select jsonb_agg(jsonb_build_object(
      'subjectId',subject_id,'systemId',system_id,'questionCount',total)) from counts),'[]'::jsonb),
    'availability',(select data from overview));
$function$;
revoke all on function public.qynx_personal_catalog(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.qynx_personal_catalog(uuid,uuid,text) to service_role;
