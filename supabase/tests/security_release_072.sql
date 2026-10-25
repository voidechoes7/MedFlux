-- Transaction-scoped test accounts and sessions; no fixture may persist.
do $$
declare u uuid:=gen_random_uuid(); other_user uuid:=gen_random_uuid(); sid uuid:=gen_random_uuid(); o uuid; result jsonb; directory jsonb; original_expiry timestamptz; months integer;
begin
 select user_id into strict o from public.qynx_admins where active limit 1;
 begin
  insert into auth.users(id,email,email_confirmed_at) values(u,u::text||'@example.invalid',now()),(other_user,other_user::text||'@example.invalid',now());
  perform public.qynx_register_visit(u,o,'192.0.2.1','ZZ');
  select expires_at into strict original_expiry from public.qynx_trial_grants where user_id=u;
  assert (select expires_at-starts_at=interval '3 days' from public.qynx_trial_grants where user_id=u),'Trial must last 72 hours';
  perform public.qynx_register_visit(u,o,'192.0.2.2','ZZ');
  assert (select expires_at=original_expiry from public.qynx_trial_grants where user_id=u),'Second login extended trial';
  directory:=public.qynx_owner_users(o,o,u::text||'@example.invalid',0);
  assert directory->>'total'='1' and directory->'users'->0->>'access'='trial','New trial user missing from owner directory';
  assert not (directory->'users'->0 ? 'password'),'Password exposed';
  result:=public.qynx_owner_users(u,o,'',0);
  assert result->>'error'='FORBIDDEN','Student can list users';
  for months in select unnest(array[1,3,6]) loop
   result:=public.qynx_change_access(o,o,u,'revoke',null,null);
   assert (select blocked from public.qynx_accounts where user_id=u),'Revocation did not block';
   result:=public.qynx_change_access(o,o,u,'grant',months::smallint,'Rolled-back security test');
   assert not result ? 'error',result::text;
   assert (select plan_months=months and status='active' and expires_at>now() from public.qynx_paid_access where user_id=u),'Manual plan incorrect';
   assert not (select blocked from public.qynx_accounts where user_id=u),'Granted user blocked';
  end loop;
  result:=public.qynx_change_access(u,o,u,'grant',6::smallint,'Unauthorized test');
  assert result ? 'error','Student granted own plan';
  insert into auth.sessions(id,user_id,created_at,updated_at) values(sid,u,now(),now());
  assert public.qynx_session_active(u,sid),'Live session rejected';
  assert not public.qynx_session_active(other_user,sid),'Session can be borrowed';
  update auth.sessions set not_after=now()-interval '1 second' where id=sid;
  assert not public.qynx_session_active(u,sid),'Expired session accepted';
  delete from auth.sessions where id=sid;
  assert not public.qynx_session_active(u,sid),'Signed-out session accepted';
  assert not has_function_privilege('anon','public.qynx_session_active(uuid,uuid)','execute'),'Session RPC exposed to anon';
  assert not has_function_privilege('authenticated','public.qynx_session_active(uuid,uuid)','execute'),'Session RPC exposed to students';
  raise exception using errcode='ZX001',message='Fixture rollback';
 exception when sqlstate 'ZX001' then null;
 end;
 assert not exists(select 1 from auth.users where id in(u,other_user)),'Test users persisted';
end $$;
select 'PASS: 72-hour trial, owner directory, 1/3/6 month grants, revoke, no self-grant, session ownership/expiry/sign-out; all fixtures rolled back' as result;
