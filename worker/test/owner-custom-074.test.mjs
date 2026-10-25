import test from 'node:test';
import assert from 'node:assert/strict';
import {handle,tokenFor} from './fixtures/session.mjs';
const owner='44444444-4444-4444-8444-444444444444',student='11111111-1111-4111-8111-111111111111';
const block='22222222-2222-4222-8222-222222222222',question='33333333-3333-4333-8333-333333333333';
const env={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'public',SUPABASE_SECRET_KEY:'secret',OWNER_USER_ID:owner,QYNX_RATE:{limit:async()=>({success:true})},CONTENT:{}};
function request(path,user=owner,aal='aal2',body){return new Request('https://test.invalid'+path,{method:body?'POST':'GET',headers:{Authorization:'Bearer '+tokenFor(user,aal)},body:body?JSON.stringify(body):undefined});}
function upstream(user=owner,calls=[]) {return async(input,options)=>{
 const url=new URL(input),p=url.pathname;calls.push({url,body:options.body?JSON.parse(options.body):null});
 if(p==='/auth/v1/user')return Response.json({id:user});
 if(p.endsWith('qynx_admins'))return Response.json([{active:true}]);
 if(p.endsWith('qynx_accounts'))return Response.json([{blocked:false}]);
 if(p.endsWith('qynx_paid_access'))return Response.json([{user_id:user,status:'active',starts_at:'2020-01-01',expires_at:'2099-01-01'}]);
 if(p.endsWith('qynx_set_custom_access'))return Response.json({subjectId:student,action:'set_custom',expiresAt:'2099-01-01'});
 if(p.endsWith('qynx_owner_users'))return Response.json({users:[{userId:student,email:'student@example.invalid',access:'paid',expiresAt:'2099-01-01',encrypted_password:'SECRET',refresh_token:'SECRET'}],total:1});
 if(p.endsWith('qynx_review_items'))return Response.json([{blockId:block,position:3,questionId:question,correct:false,createdAt:'2026-01-01'}]);
 if(p.endsWith('qynx_blocks')) {assert.equal(url.searchParams.get('user_id'),'eq.'+user);return Response.json([{id:block,mode:'exam',status:'finished',question_count:20,created_at:'2026-01-01'}]);}
 if(p.endsWith('qynx_catalog_questions'))return Response.json([{id:question,source_id:99}]);
 return Response.json([]);
};}
test('owner MFA is mandatory for custom access; a forged actor never grants access',async()=>{
 for(const [id,aal] of [[student,'aal2'],[owner,'aal1']]){
  const calls=[];const r=await handle(request('/v1/admin/access',id,aal,{userId:student,action:'set_custom',durationSeconds:1800,p_actor:owner}),env,upstream(id,calls));
  assert.equal(r.status,403);assert.equal(calls.some(c=>c.url.pathname.endsWith('qynx_set_custom_access')),false);
 }
});
test('30 minutes, 1 hour, 1 day and custom calendar months are sent as one server transaction',async()=>{
 for(const duration of [{durationSeconds:1800},{durationSeconds:3600},{durationSeconds:86400},{months:12}]){
  const calls=[];const r=await handle(request('/v1/admin/access',owner,'aal2',{userId:student,action:'set_custom',...duration,p_actor:student}),env,upstream(owner,calls));
  assert.equal(r.status,200);const payload=calls.find(c=>c.url.pathname.endsWith('qynx_set_custom_access')).body;
  assert.deepEqual(payload,{p_actor:owner,p_owner:owner,p_subject:student,p_seconds:duration.durationSeconds??null,p_months:duration.months??null});
 }
});
test('invalid, ambiguous and excessive custom durations are rejected before any grant',async()=>{
 for(const duration of [{},{durationSeconds:0},{durationSeconds:59},{durationSeconds:1.5},{durationSeconds:316224001},{durationSeconds:'1800'},{months:0},{months:121},{durationSeconds:1800,months:1}]){
  const calls=[];const r=await handle(request('/v1/admin/access',owner,'aal2',{userId:student,action:'set_custom',...duration}),env,upstream(owner,calls));
  assert.equal(r.status,400);assert.equal(calls.some(c=>c.url.pathname.endsWith('qynx_set_custom_access')),false);
 }
});
test('directory contains remaining-time metadata and never forwards password hashes or tokens',async()=>{
 const response=await handle(request('/v1/admin/users'),env,upstream());const data=await response.json();
 assert.equal(response.status,200);assert.ok(Number.isFinite(Date.parse(data.serverTime)));assert.equal(data.users[0].expiresAt,'2099-01-01');
 assert.equal(JSON.stringify(data).includes('SECRET'),false);assert.equal(data.users[0].encrypted_password,undefined);
 const denied=await handle(request('/v1/admin/users',student,'aal2'),env,upstream(student));assert.equal(denied.status,403);
});
test('review rows carry scoped session identity, date, ordinal and source ID',async()=>{
 const response=await handle(request('/v1/review/incorrect',student,'aal1'),env,upstream(student));const data=await response.json();
 assert.equal(response.status,200);assert.equal(data.items[0].blockId,block);assert.equal(data.items[0].blockMode,'exam');assert.equal(data.items[0].sourceId,99);assert.equal(data.items[0].position,3);
});
test('an active exam never leaks its incorrect answers through review',async()=>{
 const base=upstream(student);const fetcher=async(input,options)=>new URL(input).pathname.endsWith('qynx_blocks')?Response.json([{id:block,mode:'exam',status:'active',question_count:20}]):base(input,options);
 const response=await handle(request('/v1/review/incorrect',student,'aal1'),env,fetcher);assert.deepEqual((await response.json()).items,[]);
});
