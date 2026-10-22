-- Restore the source question number without putting a content index in the APK.
-- The UUID namespace was used by the one-time private R2 conversion.
alter table public.qynx_catalog_questions
  add column if not exists source_id integer unique;

with source_ids as (
  select n as source_id,
    extensions.uuid_generate_v5(
      'c912bdf1-6f80-4105-ba3b-ca6766a1fd8c'::uuid,
      'question:' || n::text
    ) as question_id
  from pg_catalog.generate_series(1,118742) as n
)
update public.qynx_catalog_questions q
  set source_id = s.source_id
from source_ids s
where q.id=s.question_id and q.source_id is null;

do $$
begin
  if exists (select 1 from public.qynx_catalog_questions
    where source_id is null) then
    raise exception 'QYNX question ID mapping is incomplete';
  end if;
end;
$$;
alter table public.qynx_catalog_questions
  alter column source_id set not null;

create or replace function public.qynx_find_question(
  p_user_id uuid, p_source_id integer
) returns jsonb language sql security definer set search_path = ''
as $$
  select coalesce((
    select pg_catalog.jsonb_build_object(
      'blockId',b.id,'position',i.position,'sourceId',q.source_id)
    from public.qynx_blocks b
    join public.qynx_block_items i on i.block_id=b.id
    join public.qynx_catalog_questions q on q.id=i.question_id
    where b.user_id=p_user_id and q.source_id=p_source_id
    order by b.created_at desc limit 1
  ), '{}'::jsonb);
$$;
revoke all on function public.qynx_find_question(uuid,integer)
  from public, anon, authenticated;
grant execute on function public.qynx_find_question(uuid,integer)
  to service_role;
