create or replace function public.qynx_finish_block(
  p_user_id uuid,
  p_owner_user_id uuid,
  p_block_id uuid
) returns jsonb
language plpgsql
security definer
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
    where id=p_block_id and user_id=p_user_id for update;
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
    or (v_block.access_source='paid' and exists (
      select 1 from public.qynx_paid_access
      where user_id=p_user_id and status='active'
      and starts_at<=v_now and expires_at>v_now))
  ) then
    return jsonb_build_object('error','ACCESS_REQUIRED');
  end if;
  update public.qynx_blocks set status='finished',finished_at=v_now
    where id=p_block_id;
  return jsonb_build_object('id',p_block_id,'finishedAt',v_now,
    'replay',false);
end;
$$;

revoke all on function public.qynx_finish_block(uuid,uuid,uuid)
  from public, anon, authenticated;
grant execute on function public.qynx_finish_block(uuid,uuid,uuid)
  to service_role;
