import test from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../src/index.mjs';
const user='11111111-1111-4111-8111-111111111111';
const block='22222222-2222-4222-8222-222222222222';
const question='33333333-3333-4333-8333-333333333333';
const owner='44444444-4444-4444-8444-444444444444';
const env={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'public',SUPABASE_SECRET_KEY:'secret',OWNER_USER_ID:owner,QYNX_RATE:{limit:async()=>({success:true})}};
const token=(id,aal='aal1')=>`a.${Buffer.from(JSON.stringify({sub:id,aal})).toString('base64url')}.b`;
const req=(path,id=user,aal='aal1',body)=>new Request('https://example.test'+path,{method:body?'POST':'GET',headers:{Authorization:'Bearer '+token(id,aal)},body:body?JSON.stringify(body):undefined});
function upstream({id=user,blocked=false,sent=[]}={}){return async(input,options)=>{
 const u=new URL(input); sent.push([u.pathname,options.body?JSON.parse(options.body):null]);
 if(u.pathname==='/auth/v1/user') return Response.json({id});
 if(u.pathname.endsWith('qynx_admins'))return Response.json([{active:true}]);
 if(u.pathname.endsWith('qynx_accounts')) return Response.json([{blocked}]);
 if(u.pathname.endsWith('qynx_paid_access')) return Response.json([{user_id:id,status:'active',starts_at:'2020-01-01',expires_at:'2099-01-01'}]);
 if(u.pathname.endsWith('qynx_blocks')) return Response.json([{id:block,user_id:user,mode:'exam',access_source:'paid',question_count:1,status:'active'}]);
 if(u.pathname.endsWith('qynx_block_items'))return Response.json([{position:0,question_id:question}]);
 if(u.pathname.endsWith('qynx_catalog_questions'))return Response.json([{id:question,source_id:88,published:true,r2_object_key:`private/v1/questions/${question}.json`}]);
 if(u.pathname.endsWith('qynx_owner_users'))return Response.json({users:[{userId:user,email:'student@example.invalid',access:'trial'}],total:1});
 if(u.pathname.endsWith('qynx_change_access'))return Response.json({subjectId:user,action:'grant'});
 if(u.pathname.endsWith('qynx_save_clock'))return Response.json({ok:true});
 return Response.json([]);
};}
test('prefetch strips solution fields, scopes block to caller and sends no public bucket URL',async()=>{
 const r=await handle(req(`/v1/blocks/${block}/prefetch`),{...env,CONTENT:{get:async()=>({size:500,json:async()=>({id:question,stemHtml:'<p>Question</p>',choices:[{id:9,html:'A',secret:'no'}],correctAnswerId:9,explanationHtml:'SECRET',references:['SECRET'],media:[]})})}},upstream());
 assert.equal(r.status,200); const data=await r.json();
 assert.equal(data.questions.length,1); assert.equal(data.questions[0].sourceId,88);
 assert.equal(JSON.stringify(data).includes('SECRET'),false); assert.equal(JSON.stringify(data).includes('private/v1'),false);
 assert.deepEqual(data.questions[0].choices,[{id:9,html:'A'}]);
});
test('a linked stem exhibit is authorized before an exam answer; feedback images remain locked',async()=>{
 const clinical='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',feedback='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
 const q={id:question,stemHtml:`<a href="qynx-media:${clinical}">exhibit</a>`,choices:[{id:1,html:'Answer'}],mediaRoleVersion:2,attachedMediaIds:[],explanationMediaIds:[feedback],media:[clinical,feedback].map(id=>({id,mime:'image/png',key:`private/v1/media/${id}.png`}))};
 const content={get:async(key)=>key.endsWith('.json')?{size:1000,json:async()=>q}:{size:1,body:new Uint8Array([1])}};
 const response=await handle(req(`/v1/blocks/${block}/items/0`),{...env,CONTENT:content},upstream());
 const data=await response.json();assert.deepEqual(data.media,[{id:clinical,mime:'image/png'}]);
 assert.equal((await handle(req(`/v1/blocks/${block}/items/0/media/${clinical}`),{...env,CONTENT:content},upstream())).status,200);
 assert.equal((await handle(req(`/v1/blocks/${block}/items/0/media/${feedback}`),{...env,CONTENT:content},upstream())).status,403);
});
test('upstream read errors return safe JSON instead of escaping as a Worker crash',async()=>{
 const response=await handle(req('/v1/catalog'),{...env,CONTENT:{}},async(input,options)=>{
  if(new URL(input).pathname==='/auth/v1/user')return Response.json({id:user});
  throw new Error('SECRET backend diagnostic');
 });
 assert.equal(response.status,503);assert.deepEqual(await response.json(),{error:'SERVICE_UNAVAILABLE'});
});
test('one broken case does not discard the remaining prefetched questions',async()=>{
 const second='55555555-5555-4555-8555-555555555555';
 const base=upstream();
 const fetcher=async(input,options)=>{
  const u=new URL(input);
  if(u.pathname.endsWith('qynx_blocks'))return Response.json([{id:block,user_id:user,mode:'exam',access_source:'paid',question_count:2,status:'active'}]);
  if(u.pathname.endsWith('qynx_block_items'))return Response.json([{position:0,question_id:question},{position:1,question_id:second}]);
  if(u.pathname.endsWith('qynx_catalog_questions'))return Response.json([question,second].map(id=>({id,source_id:88,published:true,r2_object_key:`private/v1/questions/${id}.json`})));
  return base(input,options);
 };
 const content={get:async(key)=>({size:100,json:async()=>({id:key.includes(second)?second:question,stemHtml:'Question',choices:[{id:1,html:'A'}],parentQuestionId:key.includes(second)?'invalid-parent':null})})};
 const response=await handle(req(`/v1/blocks/${block}/prefetch`),{...env,CONTENT:content},fetcher);
 const data=await response.json();assert.equal(response.status,200);assert.equal(data.questions.length,1);assert.deepEqual(data.unavailablePositions,[1]);
});
test('revoked access cannot prefetch a block even with a previously paid period',async()=>{
 let reads=0; const r=await handle(req(`/v1/blocks/${block}/prefetch`),{...env,CONTENT:{get:async()=>{reads++;}}},upstream({blocked:true}));
 assert.equal(r.status,403); assert.equal(reads,0);
});
test('user directory requires real owner identity and MFA',async()=>{
 for(const [id,aal] of [[user,'aal2'],[owner,'aal1']]){
  const r=await handle(req('/v1/admin/users',id,aal),{...env,CONTENT:{}},upstream({id})); assert.equal(r.status,403);
 }
 const sent=[]; const r=await handle(req('/v1/admin/users?search=student%40example.invalid&offset=0',owner,'aal2'),{...env,CONTENT:{}},upstream({id:owner,sent}));
 assert.equal(r.status,200); assert.equal((await r.json()).total,1);
 assert.equal(sent.find(([p])=>p.endsWith('qynx_owner_users'))[1].p_actor,owner);
});
test('manual UUID-based grants use verified actor and supported calendar months',async()=>{
 const sent=[]; const r=await handle(req('/v1/admin/access',owner,'aal2',{userId:user,action:'grant',months:3,reference:'Owner authorization',actor:'forged'}),{...env,CONTENT:{}},upstream({id:owner,sent}));
 assert.equal(r.status,200); const body=sent.find(([p])=>p.endsWith('qynx_change_access'))[1];
 assert.equal(body.p_actor,owner); assert.equal(body.p_subject,user); assert.equal(body.p_months,3);
});
test('clock persistence accepts only bounded metadata and verified account identity',async()=>{
 const sent=[]; const r=await handle(req(`/v1/blocks/${block}/position`,user,'aal1',{position:0,elapsedSeconds:120,paused:true,userId:owner}),{...env,CONTENT:{}},upstream({sent}));
 assert.equal(r.status,200); assert.deepEqual(sent.find(([p])=>p.endsWith('qynx_save_clock'))[1],{p_user_id:user,p_block_id:block,p_position:0,p_elapsed:120,p_paused:true});
});


test('supplementary attachments never enter stems or prefetch, including legacy imports',async()=>{
 const stem='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 const option='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
 const gallery='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
 for(const version of [undefined,2]) {
  const q={id:question,stemHtml:`<img src="qynx-media:${stem}">`,choices:[{id:1,html:`<img src="qynx-media:${option}">`}],
   mediaRoleVersion:version,attachedMediaIds:version===2?[]:[stem,gallery],explanationMediaIds:[gallery],
   media:[stem,option,gallery].map(id=>({id,mime:'image/png',key:`private/v1/media/${id}.png`}))};
  const content={get:async()=>({size:1000,json:async()=>q})};
  const r=await handle(req(`/v1/blocks/${block}/prefetch`),{...env,CONTENT:content},upstream());
  const data=await r.json();assert.equal(r.status,200);
  assert.deepEqual(data.questions[0].media.map(m=>m.id),[stem,option]);
  assert.equal(JSON.stringify(data).includes(gallery),false);
  assert.equal(data.expiresAt,'2099-01-01');
  const denied=await handle(req(`/v1/blocks/${block}/items/0/media/${gallery}`),{...env,CONTENT:content},upstream());
  assert.equal(denied.status,403);
 }
});

test('custom timed access validates duration and uses owner identity after MFA',async()=>{
 const sent=[];
 const r=await handle(req('/v1/admin/access',owner,'aal2',{userId:user,action:'set_trial',durationSeconds:300,p_actor:user}),{...env,CONTENT:{}},upstream({id:owner,sent}));
 assert.equal(r.status,200);
 assert.deepEqual(sent.find(([p])=>p.endsWith('qynx_set_trial_duration'))[1],{p_actor:owner,p_owner:owner,p_subject:user,p_seconds:300});
 for(const seconds of [0,59,2592001,'300',null]) {
  const calls=[];const bad=await handle(req('/v1/admin/access',owner,'aal2',{userId:user,action:'set_trial',durationSeconds:seconds}),{...env,CONTENT:{}},upstream({id:owner,sent:calls}));
  assert.equal(bad.status,400);assert.equal(calls.some(([p])=>p.endsWith('qynx_set_trial_duration')),false);
 }
 const denied=await handle(req('/v1/admin/access',owner,'aal1',{userId:user,action:'set_trial',durationSeconds:300}),{...env,CONTENT:{}},upstream({id:owner}));assert.equal(denied.status,403);
});
