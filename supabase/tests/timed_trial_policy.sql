-- Transaction-scoped fixtures; the final exception rolls back every test change.
do $$
declare u uuid:=gen_random_uuid(); o uuid; result jsonb; expiry timestamptz; trial uuid; i integer;
begin
 select user_id into strict o from public.qynx_admins where active limit 1;
 begin
  insert into auth.users(id,email) values(u,u::text||'@example.invalid');
  perform public.qynx_register_visit(u,o,'192.0.2.1','ZZ');
  select id,expires_at into trial,expiry from public.qynx_trial_grants where user_id=u;
  assert trial is not null,'Automatic trial absent';
  assert (select expires_at-starts_at=interval '3 days' from public.qynx_trial_grants where user_id=u),'Not three days';
  perform public.qynx_register_visit(u,o,'192.0.2.2','ZZ');
  assert (select expires_at=expiry from public.qynx_trial_grants where user_id=u),'Sign-in extended trial';
  -- More than the former 12-per-day quota, focused variable-sized blocks.
  for i in 1..13 loop
   result:=public.qynx_create_filtered_block(u,'tutor',1,'timed-policy-'||u::text||'-'||i::text,o,array[115],null);
   assert not result ? 'error',result::text;
  end loop;
  result:=public.qynx_set_trial_duration(o,o,u,300);
  assert not result ? 'error',result::text;
  assert (select expires_at-starts_at=interval '5 minutes' from public.qynx_trial_grants where user_id=u),'Five-minute duration incorrect';
  result:=public.qynx_set_trial_duration(u,o,u,3600);
  assert result ? 'error','Non-owner changed access';
  result:=public.qynx_set_trial_duration(o,o,u,59);
  assert result ? 'error','Invalid duration accepted';
  update public.qynx_trial_grants set starts_at=now()-interval '10 minutes',expires_at=now()-interval '5 minutes' where user_id=u;
  select expires_at into expiry from public.qynx_trial_grants where user_id=u;
  perform public.qynx_register_visit(u,o,'192.0.2.1','ZZ');
  assert (select expires_at=expiry from public.qynx_trial_grants where user_id=u),'Expired trial restarted';
  result:=public.qynx_create_filtered_block(u,'exam',1,'expired-policy-'||u::text,o,null,null);
  assert result->>'error'='ACCESS_REQUIRED','Expired trial read allowed';
  result:=public.qynx_change_access(o,o,u,'grant',1::smallint,'Rolled-back test');
  assert not result ? 'error',result::text;
  result:=public.qynx_set_trial_duration(o,o,u,300);
  assert not result ? 'error',result::text;
  assert (select status='active' and expires_at-starts_at=interval '5 minutes' from public.qynx_paid_access where user_id=u),'Timed paid account lost access early';
  assert (select status='revoked' from public.qynx_trial_grants where user_id=u),'Old trial can revive after paid expiry';
  assert not has_function_privilege('authenticated','public.qynx_set_trial_duration(uuid,uuid,uuid,integer)','execute'),'Timed admin RPC exposed';
  assert not has_function_privilege('anon','public.qynx_register_visit(uuid,uuid,text,text)','execute'),'Automatic trial RPC exposed';
  raise exception using errcode='ZX001',message='Fixture rollback';
 exception when sqlstate 'ZX001' then null;
 end;
 assert not exists(select 1 from auth.users where id=u),'Fixture persisted';
end $$;
select 'PASS: automatic 72-hour trial, no block quota, 5-minute expiry, no restart, owner-only changes, fixtures rolled back' as result;
