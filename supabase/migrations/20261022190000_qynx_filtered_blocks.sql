-- V2 keeps server allocation and the trial quota atomic while allowing
-- explicit subject/topic selection. The older RPC remains for installed clients.
alter table public.qynx_blocks
  add column if not exists subject_filter integer[],
  add column if not exists system_filter integer[];

create or replace function public.qynx_create_filtered_block(
  p_user_id uuid, p_mode text, p_size integer, p_idempotency_key text,
  p_owner_user_id uuid, p_subject_ids integer[], p_system_ids integer[]
) returns jsonb
language plpgsql
security definer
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
  if v_source is null then
    return jsonb_build_object('error', 'ACCESS_REQUIRED');
  end if;
  if v_source='trial' then
    if p_size<>40 then
      return jsonb_build_object('error', 'TRIAL_BLOCK_SIZE');
    end if;
    if exists (select 1 from public.qynx_blocks
      where trial_grant_id=v_trial_id and mode=p_mode) then
      return jsonb_build_object('error', 'TRIAL_MODE_USED');
    end if;
  elsif v_source='paid' and (
    select count(*) from public.qynx_blocks
    where user_id=p_user_id and created_at > v_now - interval '24 hours'
  ) >= 12 then
    return jsonb_build_object('error', 'BLOCK_RATE_LIMIT');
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
