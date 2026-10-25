CREATE OR REPLACE FUNCTION public.qynx_owner_users(p_actor uuid, p_owner uuid, p_search text DEFAULT ''::text, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_users jsonb; v_total integer;
begin
 if p_actor is null or p_owner is null or p_actor<>p_owner or not exists(select 1 from public.qynx_admins where user_id=p_actor and active) then
 return jsonb_build_object('error','FORBIDDEN'); end if;
 select count(*) into v_total from auth.users u where u.deleted_at is null and position(lower(left(coalesce(p_search,''),100)) in lower(coalesce(u.email,'')))>0;
 select coalesce(jsonb_agg(row_data order by created desc),'[]'::jsonb) into v_users from (
 select u.created_at as created,jsonb_build_object('userId',u.id,'email',u.email,'createdAt',u.created_at,
 'confirmed',u.email_confirmed_at is not null,'lastSignIn',u.last_sign_in_at,
 'lastSeen',a.last_seen_at,'onlineRecently',a.last_seen_at>now()-interval '90 seconds',
 'firstIp',a.first_ip,'lastIp',coalesce(a.last_ip,(select s.ip::text from auth.sessions s where s.user_id=u.id order by s.created_at desc limit 1)),
 'firstCountry',a.first_country,'lastCountry',a.last_country,
 'sessionCount',(select count(*) from auth.sessions s where s.user_id=u.id and (s.not_after is null or s.not_after>now())),
 'access',case when u.id=p_owner then 'owner' when coalesce(a.blocked,false) then case when p.status='suspended' or t.status='suspended' then 'suspended' else 'revoked' end
 when p.status='active' and p.starts_at<=now() and p.expires_at>now() then 'paid'
 when t.status='active' and t.starts_at<=now() and t.expires_at>now() then 'trial'
 when (p.status='active' and p.expires_at<=now()) or (t.status='active' and t.expires_at<=now()) then 'expired'
 when p.status='suspended' or t.status='suspended' then 'suspended'
 when p.status='revoked' or t.status='revoked' then 'revoked'
 when p.user_id is not null or t.user_id is not null then 'expired' else 'free' end,
 'expiresAt',case when p.status='active' then p.expires_at else t.expires_at end,
 'planMonths',p.plan_months) as row_data
 from auth.users u left join public.qynx_accounts a on a.user_id=u.id
 left join public.qynx_paid_access p on p.user_id=u.id
 left join public.qynx_trial_grants t on t.user_id=u.id
 where u.deleted_at is null and position(lower(left(coalesce(p_search,''),100)) in lower(coalesce(u.email,'')))>0
 order by u.created_at desc limit 50 offset greatest(0,least(coalesce(p_offset,0),100000))) entries;
 return jsonb_build_object('users',v_users,'total',v_total);
end; $function$

;
revoke all on function public.qynx_owner_users(uuid,uuid,text,integer) from public,anon,authenticated;
grant execute on function public.qynx_owner_users(uuid,uuid,text,integer) to service_role;

