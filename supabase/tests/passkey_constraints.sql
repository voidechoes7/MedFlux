begin;
create temporary table challenge_constraint_probe (like public.qynx_passkey_challenges including constraints including defaults) on commit drop;
create temporary table credential_constraint_probe (like public.qynx_owner_passkeys including constraints including defaults) on commit drop;
do $$
declare sample text; n integer;
begin
 foreach n in array array[32,43,255,256] loop
  insert into challenge_constraint_probe(id,user_id,session_id,kind,challenge,expires_at) values(gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),'register',repeat('A',n),now()+interval '120 seconds');
 end loop;
 foreach sample in array array['',repeat('A',31),repeat('A',257),repeat('A',42)||'+',repeat('A',42)||'/'] loop
  begin
   insert into challenge_constraint_probe(id,user_id,session_id,kind,challenge,expires_at) values(gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),'register',sample,now()+interval '120 seconds');
   raise exception 'Invalid challenge accepted';
  exception when check_violation then null; end;
 end loop;
 foreach n in array array[1,255,256,2048] loop
  insert into credential_constraint_probe(credential_id,user_id,public_key,counter,transports) values(repeat('A',n),gen_random_uuid(),repeat('A',64),0,array['internal']);
 end loop;
 foreach sample in array array['',repeat('A',2049),'invalid+','invalid/'] loop
  begin
   insert into credential_constraint_probe(credential_id,user_id,public_key,counter,transports) values(sample,gen_random_uuid(),repeat('A',64),0,array['internal']);
   raise exception 'Invalid credential ID accepted';
  exception when check_violation then null; end;
 end loop;
end $$;
select 'passkey length and character constraint regressions passed' as verification;
rollback;
