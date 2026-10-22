-- Private review metadata and server-scored attempts. No question text is stored here.
alter table public.qynx_attempts add column if not exists is_correct boolean;

create table if not exists public.qynx_notes (
  user_id uuid not null references public.qynx_accounts(user_id) on delete restrict,
  question_id uuid not null references public.qynx_catalog_questions(id) on delete restrict,
  body text not null check (char_length(body) <= 4000),
  updated_at timestamptz not null default now(),
  primary key (user_id, question_id)
);
alter table public.qynx_notes enable row level security;
revoke all on table public.qynx_notes from public, anon, authenticated;
grant select, insert, update, delete on table public.qynx_notes to service_role;

-- Server verified answers are immutable. Retried writes of the same selection
-- are idempotent; changing a previous selection is an explicit conflict.
create or replace function public.qynx_answer_item_v2(
  p_user_id uuid,
  p_owner_user_id uuid,
  p_block_id uuid,
  p_position integer,
  p_selected_answer integer,
  p_correct_answer integer
) returns jsonb
language plpgsql
security definer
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
    or (v_block.access_source='paid' and exists (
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
returns jsonb language sql security definer set search_path = ''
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
create or replace function public.qynx_review_items(
  p_user_id uuid, p_kind text
) returns jsonb language sql security definer set search_path = ''
as $$
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'blockId', item.block_id, 'position', item.position,
    'questionId', item.question_id, 'correct', item.is_correct,
    'bookmarked', item.bookmarked, 'hasNote', item.has_note,
    'createdAt', item.created_at
  ) order by item.created_at desc), '[]'::jsonb)
  from (
    select distinct on (i.question_id)
      b.id as block_id, i.position, i.question_id, a.is_correct,
      (m.question_id is not null) as bookmarked,
      (n.question_id is not null) as has_note, b.created_at
    from public.qynx_blocks b
    join public.qynx_block_items i on i.block_id=b.id
    left join public.qynx_attempts a
      on a.block_id=b.id and a.position=i.position
    left join public.qynx_bookmarks m
      on m.user_id=p_user_id and m.question_id=i.question_id
    left join public.qynx_notes n
      on n.user_id=p_user_id and n.question_id=i.question_id
    where b.user_id=p_user_id and (
      (p_kind='marked' and m.question_id is not null)
      or (p_kind='incorrect' and a.is_correct=false)
      or (p_kind='notes' and n.question_id is not null)
      or (p_kind='unused' and a.position is null)
    )
    order by i.question_id, b.created_at desc
    limit 100
  ) item;
$$;
revoke all on function public.qynx_review_items(uuid,text)
  from public, anon, authenticated;
grant execute on function public.qynx_review_items(uuid,text) to service_role;
