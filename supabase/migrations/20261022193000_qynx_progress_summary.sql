-- Only the Worker can request a scoped summary for the verified user.
create or replace function public.qynx_progress_summary(p_user_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select pg_catalog.jsonb_build_object(
    'blocks', (select count(*) from public.qynx_blocks b
      where b.user_id = p_user_id),
    'finishedBlocks', (select count(*) from public.qynx_blocks b
      where b.user_id = p_user_id and b.status = 'finished'),
    'answered', (select count(*) from public.qynx_attempts a
      join public.qynx_blocks b on b.id = a.block_id
      where b.user_id = p_user_id),
    'subjects', coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'id', per_subject.id, 'name', per_subject.name,
        'answered', per_subject.answered) order by per_subject.name)
      from (
        select s.id, s.name, count(a.position) as answered
        from public.qynx_catalog_subjects s
        left join public.qynx_catalog_questions q on q.subject_id = s.id
        left join public.qynx_block_items i on i.question_id = q.id
        left join public.qynx_blocks b
          on b.id = i.block_id and b.user_id = p_user_id
        left join public.qynx_attempts a
          on a.block_id = b.id and a.position = i.position
        group by s.id, s.name
      ) per_subject
    ), '[]'::jsonb)
  );
$$;

revoke all on function public.qynx_progress_summary(uuid)
  from public, anon, authenticated;
grant execute on function public.qynx_progress_summary(uuid) to service_role;
