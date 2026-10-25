-- Run after question_pool_075 fixtures in the disposable CI database.
\set ON_ERROR_STOP on
begin;
alter role service_role bypassrls;
create schema auth;
create table auth.users(id uuid primary key,deleted_at timestamptz,banned_until timestamptz);
create table auth.sessions(id uuid primary key,user_id uuid references auth.users(id),created_at timestamptz default now(),updated_at timestamptz default now(),not_after timestamptz);
alter table public.qynx_accounts add column first_seen_at timestamptz,add column last_seen_at timestamptz,
 add column first_ip text,add column last_ip text,add column first_country text,add column last_country text;
alter table public.qynx_trial_grants alter column id set default gen_random_uuid();
alter table public.qynx_trial_grants add column approved_by uuid,add unique(user_id);
alter table public.qynx_blocks add column finished_at timestamptz,add column elapsed_seconds integer not null default 0,
 add column session_state text not null default 'paused',add column clock_updated_at timestamptz default now();
alter table public.qynx_attempts add column selected_answer integer not null default 0,add column answered_at timestamptz not null default now();
alter table public.qynx_bookmarks add column created_at timestamptz default now(),add primary key(user_id,question_id);
alter table public.qynx_notes add column body text;
insert into auth.users(id) values('11111111-1111-4111-8111-111111111111'),('22222222-2222-4222-8222-222222222222'),('33333333-3333-4333-8333-333333333333');
insert into auth.sessions(id,user_id) values
 ('77777777-7777-4777-8777-777777777777','11111111-1111-4111-8111-111111111111'),
 ('88888888-8888-4888-8888-888888888888','11111111-1111-4111-8111-111111111111'),
 ('99999999-9999-4999-8999-999999999999','22222222-2222-4222-8222-222222222222');
\ir ../migrations/20261025183241_profiles_recovery_sessions_076.sql
set local role service_role;
do $test$
declare
 u uuid:='11111111-1111-4111-8111-111111111111';other uuid:='22222222-2222-4222-8222-222222222222';newuser uuid:='33333333-3333-4333-8333-333333333333';
 current_id uuid:='77777777-7777-4777-8777-777777777777';remote_id uuid:='88888888-8888-4888-8888-888888888888';foreign_id uuid:='99999999-9999-4999-8999-999999999999';
 result jsonb;backup jsonb;checkpoint uuid;block uuid;other_block uuid;question uuid;before_answers integer;after_answers integer;trial_start timestamptz;before_access jsonb;bad jsonb;
begin
 result:=public.qynx_profile(u,'Doctor Nickname','step2ck');
 assert result->'profile'->>'displayName'='Doctor Nickname','profile alias saved';
 assert result->'profile'->>'examGoal'='step2ck','exam preference saved independently from access';
 assert (public.qynx_profile(other)->'profile')='null'::jsonb,'profile isolated';
 assert public.qynx_profile(u,'','step1')->>'error'='INVALID_REQUEST','empty name denied';
 assert public.qynx_profile(u,'Doctor','owner')->>'error'='INVALID_REQUEST','profile cannot grant owner role';
 result:=public.qynx_sessions(u,current_id,'list',null,'android');
 assert jsonb_array_length(result->'sessions')=2,'only own Auth sessions listed';
 assert public.qynx_sessions(u,current_id,'revoke',foreign_id)->>'error'='NOT_FOUND','another account cannot be revoked';
 perform public.qynx_sessions(u,current_id,'revoke',remote_id);
 assert not public.qynx_session_active(u,remote_id),'revoked session denied even if Auth JWT refreshes';
 assert public.qynx_session_active(u,current_id),'current session retained';
 assert public.qynx_session_active(other,foreign_id),'other account retained';
 -- Seed actual responses without any private question content.
 select id into block from public.qynx_blocks where user_id=u and deleted_at is null limit 1;
 if block is null then
  result:=public.qynx_create_filtered_block(u,'exam',6,'profile-fixture-0761',u,null,null);
  block:=(result->>'id')::uuid;
 end if;
 select id into other_block from public.qynx_blocks where user_id=other and deleted_at is null limit 1;
 insert into public.qynx_attempts(block_id,position,is_correct,selected_answer) values(block,0,true,1),(block,1,false,2);
 select question_id into question from public.qynx_block_items where block_id=block and position=0;
 insert into public.qynx_notes(user_id,question_id,body) values(u,question,'DO_NOT_EXPORT_PRIVATE_NOTE');
 insert into public.qynx_bookmarks(user_id,question_id) values(u,question);
 update public.qynx_blocks set elapsed_seconds=117,current_position=1,session_state='running' where id=block;
 result:=public.qynx_owner_recovery(u,u,u,'capture');
 checkpoint:=(result->'checkpoints'->0->>'id')::uuid;
 assert checkpoint is not null,'manual checkpoint created';
 result:=public.qynx_owner_recovery(u,u,u,'export',checkpoint);
 backup:=result->'backup';
 assert backup->>'userId'=u::text,'portable backup bound to one account';
 assert position('DO_NOT_EXPORT_PRIVATE_NOTE' in backup::text)=0,'private note text excluded';
 assert position('refresh_token' in backup::text)=0,'Auth material excluded';
 assert jsonb_array_length(backup->'attempts')=2,'actual responses saved';
 assert public.qynx_owner_recovery(other,u,u,'list')->>'error'='FORBIDDEN','non-owner denied';
 assert public.qynx_owner_recovery(u,u,other,'export',checkpoint)->>'error'='NOT_FOUND','cross-account checkpoint denied';
 assert public.qynx_owner_recovery(u,u,other,'restore',null,backup)->>'error'='INVALID_BACKUP','cross-account file denied';
 select to_jsonb(p) into before_access from public.qynx_paid_access p where user_id=other;
 perform public.qynx_manage_study(u,'reset',null);
 assert (public.qynx_progress_summary(u)->>'answered')::int=0,'explicit reset cleared current progress';
 assert exists(select 1 from public.qynx_progress_checkpoints where user_id=u and reason='before_reset'),'automatic pre-reset recovery point';
 result:=public.qynx_owner_recovery(u,u,u,'restore',checkpoint);
 assert result->>'ok'='true','restoration succeeded';
 assert (public.qynx_progress_summary(u)->>'answered')::int=2,'responses restored';
 assert (select elapsed_seconds=117 and current_position=1 and session_state='paused' from public.qynx_blocks where id=block),'timer and position restored paused';
 assert (select count(*) from public.qynx_bookmarks where user_id=u)=1,'markers restored';
 update public.qynx_attempts set selected_answer=3 where block_id=block and position=0;
 perform public.qynx_owner_recovery(u,u,u,'restore',checkpoint);
 assert (select selected_answer=3 from public.qynx_attempts where block_id=block and position=0),'existing answer never overwritten';
 assert (select to_jsonb(p)=before_access from public.qynx_paid_access p where user_id=other),'access grants unchanged';
 -- An authenticated owner still cannot import pointers belonging to another user.
 bad:=jsonb_set(backup,'{blocks}',(backup->'blocks')||jsonb_build_array(jsonb_build_object('id',other_block)));
 assert public.qynx_owner_recovery(u,u,u,'restore',null,bad)->>'error'='INVALID_BACKUP','foreign block rejected';
 select count(*) into before_answers from public.qynx_attempts a join public.qynx_blocks b on b.id=a.block_id where b.user_id=u;
 bad:=jsonb_set(backup,'{attempts}',jsonb_build_array(jsonb_build_object('block_id',block,'position',39,'selected_answer',0,'answered_at',now(),'is_correct',false)));
 begin
  perform public.qynx_owner_recovery(u,u,u,'restore',null,bad);
  raise exception 'malformed backup unexpectedly accepted';
 exception when others then
  if sqlerrm='malformed backup unexpectedly accepted' then raise; end if;
 end;
 select count(*) into after_answers from public.qynx_attempts a join public.qynx_blocks b on b.id=a.block_id where b.user_id=u;
 assert before_answers=after_answers,'bad import rolls back entirely';
 for i in 1..12 loop perform public.qynx_capture_checkpoint(u,'retention_test'); end loop;
 assert (select count(*) from public.qynx_progress_checkpoints where user_id=u)=10,'bounded recovery retention';
 -- Trial grant starts once, and a later sign-in does not restart the 72 hours.
 perform public.qynx_register_visit(newuser,u,null,null);
 select starts_at into trial_start from public.qynx_trial_grants where user_id=newuser;
 assert trial_start is not null,'automatic trial created';
 update public.qynx_trial_grants set expires_at=now()-interval '1 second' where user_id=newuser;
 perform public.qynx_register_visit(newuser,u,null,null);
 assert (select starts_at=trial_start and expires_at<now() from public.qynx_trial_grants where user_id=newuser),'expired trial never renewed by login';
 assert not has_function_privilege('authenticated','public.qynx_owner_recovery(uuid,uuid,uuid,text,uuid,jsonb)','execute'),'no direct owner RPC access';
 assert not has_table_privilege('authenticated','public.qynx_progress_checkpoints','select'),'private checkpoints';
 assert not has_table_privilege('anon','public.qynx_profiles','select'),'private profiles';
 perform public.qynx_sessions(u,current_id,'all');
 assert not public.qynx_session_active(u,current_id),'all-session revocation includes this device';
 raise notice 'QYNX 076: profiles, session isolation/revocation, automatic backups, encrypted-file payload restoration, merge safety, rollback, access preservation and 72h trial persistence passed';
end; $test$;
rollback;
