-- Isolated CI PostgreSQL database only. No production credentials or user data.
\set ON_ERROR_STOP on
begin;
create role anon;
create role authenticated;
create role service_role;
create table public.qynx_accounts(user_id uuid primary key,blocked boolean default false);
create table public.qynx_admins(user_id uuid primary key,active boolean);
create table public.qynx_paid_access(user_id uuid primary key,status text,starts_at timestamptz,expires_at timestamptz);
create table public.qynx_trial_grants(id uuid primary key,user_id uuid,status text,starts_at timestamptz,expires_at timestamptz);
create table public.qynx_catalog_questions(id uuid primary key,subject_id integer,system_id integer,published boolean);
create table public.qynx_catalog_subjects(id integer,name text);
create table public.qynx_catalog_systems(id integer,name text);
create table public.qynx_blocks(id uuid primary key default gen_random_uuid(),user_id uuid,mode text,
  status text default 'active',access_source text,trial_grant_id uuid,question_count integer,
  idempotency_key text,subject_filter integer[],system_filter integer[],created_at timestamptz default now(),
  deleted_at timestamptz,current_position integer default 0,unique(user_id,idempotency_key));
create table public.qynx_block_items(block_id uuid references public.qynx_blocks(id),position smallint,
  question_id uuid references public.qynx_catalog_questions(id),primary key(block_id,position),unique(block_id,question_id));
create table public.qynx_attempts(block_id uuid,position smallint,is_correct boolean,primary key(block_id,position));
create table public.qynx_bookmarks(user_id uuid,question_id uuid);
create table public.qynx_notes(user_id uuid,question_id uuid);
\ir ../migrations/20261023113713_qynx_study_reset_and_session_delete.sql
\ir ../migrations/20261025161416_unused_question_pool_075.sql
grant usage on schema public to service_role;
grant all on all tables in schema public to service_role;
insert into public.qynx_catalog_questions
  select ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,
    case when n<=6 then 1 else 2 end,case when n%2=1 then 10 else 11 end,true
  from generate_series(1,12) n;
insert into public.qynx_admins values('11111111-1111-4111-8111-111111111111',true);
insert into public.qynx_paid_access values('22222222-2222-4222-8222-222222222222','active',now()-interval '1 day',now()+interval '1 day');
set local role service_role;
do $test$
declare
  u uuid := '11111111-1111-4111-8111-111111111111';
  other uuid := '22222222-2222-4222-8222-222222222222';
  result jsonb; pool jsonb; b1 uuid; b2 uuid; b3 uuid; q1 uuid;
begin
  pool:=public.qynx_available_catalog(u);
  assert (pool->>'available')::int=12,'initial pool';
  result:=public.qynx_create_filtered_block(u,'exam',2,'pool-first-0000001',u,array[1],array[10]);
  b1:=(result->>'id')::uuid;
  assert b1 is not null,'first filtered exam created';
  assert not exists(select 1 from public.qynx_block_items i join public.qynx_catalog_questions q on q.id=i.question_id
    where i.block_id=b1 and (q.subject_id<>1 or q.system_id<>10)),'subject AND system intersection';
  pool:=public.qynx_available_catalog(u);
  assert (pool->>'reserved')::int=2 and (pool->>'available')::int=10,'active unanswered items reserved';
  result:=public.qynx_create_filtered_block(u,'exam',2,'pool-first-0000001',u,array[1],array[10]);
  assert (result->>'id')::uuid=b1 and (result->>'replay')::boolean,'idempotent replay';
  assert (public.qynx_available_catalog(u)->>'available')::int=10,'replay does not subtract twice';
  insert into public.qynx_attempts values(b1,0,false);
  select question_id into q1 from public.qynx_block_items where block_id=b1 and position=0;
  pool:=public.qynx_available_catalog(u);
  assert (pool->>'answered')::int=1 and (pool->>'reserved')::int=1,'answered and reserved disjoint';
  result:=public.qynx_create_filtered_block(u,'tutor',3,'pool-second-000001',u,array[1],null);
  b2:=(result->>'id')::uuid;
  assert b2 is not null,'tutor uses shared unused pool';
  assert not exists(select 1 from public.qynx_block_items a join public.qynx_block_items b using(question_id)
    where a.block_id=b1 and b.block_id=b2),'no duplicate QIDs across modes including pending items';
  assert (public.qynx_available_catalog(other)->>'available')::int=12,'account isolation';
  update public.qynx_blocks set status='finished' where id=b1;
  pool:=public.qynx_available_catalog(u);
  assert (pool->>'answered')::int=1 and (pool->>'reserved')::int=3 and (pool->>'available')::int=8,'finished omitted items released';
  result:=public.qynx_create_filtered_block(u,'exam',6,'pool-exhaust-00001',u,array[1],null);
  assert result->>'error'='NOT_ENOUGH_QUESTIONS','exhaustion refuses repeats';
  assert not exists(select 1 from public.qynx_blocks where idempotency_key='pool-exhaust-00001'),'no partial session on exhaustion';
  result:=public.qynx_create_block(other,'exam',2,'pool-other-000001',u);
  assert result->>'id' is not null,'legacy allocator and another account supported';
  assert (public.qynx_available_catalog(u)->>'available')::int=8,'other account allocation never subtracts owner counts';
  -- Historical duplicate answers count by QID, not attempt count.
  insert into public.qynx_blocks(user_id,mode,status,question_count,idempotency_key)
    values(u,'tutor','finished',1,'historical-duplicate') returning id into b3;
  insert into public.qynx_block_items values(b3,0,q1);
  insert into public.qynx_attempts values(b3,0,true);
  assert (public.qynx_available_catalog(u)->>'answered')::int=1,'unique QID deduction';
  perform public.qynx_manage_study(u,'delete_session',b2);
  assert (public.qynx_available_catalog(u)->>'available')::int=11,'deleted session releases its questions';
  perform public.qynx_manage_study(u,'reset',null);
  assert (public.qynx_available_catalog(u)->>'available')::int=12,'explicit reset restores full new pass';
  assert (public.qynx_available_catalog(other)->>'available')::int=10,'reset isolated to own account';
  assert not has_function_privilege('anon','public.qynx_question_pool(uuid)','execute'),'no anonymous pool access';
  assert not has_function_privilege('authenticated','public.qynx_available_catalog(uuid)','execute'),'no client-chosen account RPC';
  assert not has_function_privilege('authenticated','public.qynx_create_filtered_block(uuid,text,integer,text,uuid,integer[],integer[])','execute'),'no direct allocator access';
  raise notice 'QYNX pool: category counts, tutor/exam exclusion, reservations, omissions, exhaustion, replay, account isolation and reset passed';
end;
$test$;
reset role;
\ir ../migrations/20261204050000_qynx_personal_collections.sql
savepoint qynx_personal_fixture;
\ir personal_collections.sql
rollback to savepoint qynx_personal_fixture;
release savepoint qynx_personal_fixture;
rollback;
