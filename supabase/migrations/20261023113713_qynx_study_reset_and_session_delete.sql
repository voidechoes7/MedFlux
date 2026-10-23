-- Keep only a block tombstone for rate limits and consumed trial entitlements.
-- Recorded answers and question pointers are deleted; access is never changed.
alter table public.qynx_blocks add column if not exists deleted_at timestamptz;

create or replace function public.qynx_manage_study(
  p_user_id uuid, p_action text, p_block_id uuid default null
) returns jsonb language plpgsql security invoker set search_path = ''
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_deleted integer;
begin
  if p_user_id is null or p_action is null or p_action not in ('reset','delete_session') or
     (p_action='delete_session' and p_block_id is null) or
     (p_action='reset' and p_block_id is not null) then
    return jsonb_build_object('error','INVALID_REQUEST');
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_user_id::text, 818347));
  perform 1 from public.qynx_accounts where user_id=p_user_id for update;
  if not found then return jsonb_build_object('error','NOT_FOUND'); end if;
  perform 1 from public.qynx_blocks
    where user_id=p_user_id and (p_block_id is null or id=p_block_id)
    order by id for update;
  if p_action='delete_session' and not exists (
    select 1 from public.qynx_blocks where id=p_block_id and user_id=p_user_id
  ) then return jsonb_build_object('error','NOT_FOUND'); end if;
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
$$;
revoke all on function public.qynx_manage_study(uuid,text,uuid)
  from public, anon, authenticated;
grant execute on function public.qynx_manage_study(uuid,text,uuid) to service_role;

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
    where b.user_id=p_user_id and b.deleted_at is null
  )
  select pg_catalog.jsonb_build_object(
    'blocks', (select count(*) from public.qynx_blocks
      where user_id=p_user_id and deleted_at is null),
    'finishedBlocks', (select count(*) from public.qynx_blocks
      where user_id=p_user_id and deleted_at is null and status='finished'),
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
