-- Keep the exact question position across devices without storing study
-- content locally. The Worker validates ownership and entitlement first.
alter table public.qynx_blocks
  add column current_position smallint not null default 0,
  add constraint qynx_current_position_in_block check
    (current_position >= 0 and current_position < question_count);

-- Aggregate only published question mappings. The private Worker sends these
-- counts to the client for subject-dependent system choices.
create view public.qynx_catalog_subject_system_counts
with (security_invoker = true) as
select subject_id, system_id, count(*)::integer as question_count
from public.qynx_catalog_questions
where published
group by subject_id, system_id;

revoke all on public.qynx_catalog_subject_system_counts
  from public, anon, authenticated;
grant select on public.qynx_catalog_subject_system_counts to service_role;
