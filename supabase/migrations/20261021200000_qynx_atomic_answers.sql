-- Server verified answers are immutable. Retried writes of the same selection
-- are idempotent; changing a previous selection is an explicit conflict.
create or replace function public.qynx_answer_item(
  p_user_id uuid,
  p_owner_user_id uuid,
  p_block_id uuid,
  p_position integer,
  p_selected_answer integer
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
     or p_selected_answer is null or p_selected_answer < 0 then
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
    return jsonb_build_object('selectedAnswer',p_selected_answer,
      'answeredAt',v_existing.answered_at,'replay',true);
  end if;
  insert into public.qynx_attempts(block_id,position,selected_answer)
    values (p_block_id,p_position,p_selected_answer);
  return jsonb_build_object('selectedAnswer',p_selected_answer,
    'answeredAt',v_now,'replay',false);
end;
$$;

revoke all on function public.qynx_answer_item(uuid,uuid,uuid,integer,integer)
  from public, anon, authenticated;
grant execute on function public.qynx_answer_item(uuid,uuid,uuid,integer,integer)
  to service_role;
