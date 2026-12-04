-- Run after the question pool fixture and the personal collections migration.
do $test$
declare
  owner_id uuid := '50000000-0000-4000-8000-000000000001';
  guest_id uuid := '50000000-0000-4000-8000-000000000002';
  result jsonb;
  v_block_id uuid;
  v_original_count integer;
begin
  v_original_count := (public.qynx_available_catalog(owner_id)->>'total')::integer;
  insert into public.qynx_admins values (owner_id,true);
  insert into public.qynx_accounts(user_id) values (guest_id);
  insert into public.qynx_paid_access values (guest_id,'active',now()-interval '1 hour',now()+interval '1 day');
  insert into public.qynx_catalog_subjects values (590,'Synthetic subject');
  insert into public.qynx_catalog_systems values (591,'Synthetic system');
  insert into public.qynx_collections(id,exam,title,kind,published) values
    ('fixture-form','step2ck','Synthetic CK form','assessment',true),
    ('fixture-private','step3','Synthetic Step 3','practice',false);
  insert into public.qynx_catalog_questions(id,subject_id,system_id,published,collection_id,collection_position) values
    ('50000000-0000-4000-8000-000000000101',590,591,true,'step1-main',null),
    ('50000000-0000-4000-8000-000000000102',590,591,true,'fixture-form',0),
    ('50000000-0000-4000-8000-000000000103',590,591,true,'fixture-form',1),
    ('50000000-0000-4000-8000-000000000104',590,591,true,'fixture-private',0);

  assert (public.qynx_available_catalog(owner_id)->>'total')::int=v_original_count+1, 'legacy Step 1 scope';
  assert jsonb_array_length(public.qynx_personal_catalog(guest_id,owner_id,null)->'collections')=0, 'guests cannot list personal banks';
  assert jsonb_array_length(public.qynx_personal_catalog(owner_id,owner_id,null)->'collections')=1, 'only published collections listed';
  assert (public.qynx_personal_catalog(owner_id,owner_id,'fixture-form')->'availability'->>'total')::int=2, 'collection-specific availability';
  result := public.qynx_create_collection_block(guest_id,'exam',1,'guest-personal-0001',owner_id,null,null,'fixture-form');
  assert result->>'error'='ACCESS_REQUIRED', 'a paid grant cannot expose personal collections';
  result := public.qynx_create_collection_block(owner_id,'tutor',1,'personal-tutor-0001',owner_id,null,null,'fixture-form');
  assert result->>'error'='INVALID_REQUEST', 'assessments must use exam mode';
  result := public.qynx_create_collection_block(owner_id,'exam',2,'personal-exam-0001',owner_id,null,null,'fixture-form');
  v_block_id := (result->>'id')::uuid;
  assert v_block_id is not null, 'owner can start a private exam block';
  assert exists(select 1 from public.qynx_block_items i where i.block_id=v_block_id
    and i.position=0 and i.question_id='50000000-0000-4000-8000-000000000102'), 'fixed form order preserved';
  result := public.qynx_create_filtered_block(owner_id,'exam',2,'personal-exam-0001',owner_id,null,null);
  assert result->>'error'='IDEMPOTENCY_CONFLICT', 'cannot replay keys across collections';
  delete from public.qynx_catalog_questions where id='50000000-0000-4000-8000-000000000101';
  assert not has_function_privilege('authenticated','public.qynx_personal_catalog(uuid,uuid,text)','EXECUTE'), 'RPC restricted to Worker role';
end
$test$;
