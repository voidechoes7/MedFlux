import test from 'node:test';
import assert from 'node:assert/strict';
import {summarizeProgress} from '../src/progress-summary.mjs';
import {handle,tokenFor} from './fixtures/session.mjs';
const user='11111111-1111-4111-8111-111111111111';
const block='22222222-2222-4222-8222-222222222222';
const q='33333333-3333-4333-8333-333333333333';
const env={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'public',SUPABASE_SECRET_KEY:'secret',
 QYNX_RATE:{limit:async()=>({success:true})},CONTENT:{get:async()=>({size:100,json:async()=>({id:q,title:'Topic after completion',correctAnswerId:8,explanationHtml:'PRIVATE SOLUTION'})})}};
const request=path=>new Request('https://test.invalid'+path,{headers:{Authorization:'Bearer '+tokenFor(user)}});
function upstream({finished=true,other=false,expired=false,calls=[]}={}) {return async(input)=>{
 const u=new URL(input);calls.push(u);
 if(u.pathname==='/auth/v1/user')return Response.json({id:user});
 if(u.pathname.endsWith('qynx_blocks')) {
  assert.equal(u.searchParams.get('user_id'),'eq.'+user);
  return Response.json(other?[]:[{id:block,user_id:user,mode:'exam',access_source:'paid',question_count:2,status:finished?'finished':'active'}]);
 }
 if(u.pathname.endsWith('qynx_paid_access'))return Response.json(expired?[]:[{user_id:user,status:'active',starts_at:'2020-01-01',expires_at:'2099-01-01'}]);
 if(u.pathname.endsWith('qynx_attempts'))return Response.json([{position:0,selected_answer:8,is_correct:true,answered_at:'2026-01-01'}]);
 if(u.pathname.endsWith('qynx_block_items'))return Response.json([{position:0,question_id:q},{position:1,question_id:q}]);
 if(u.pathname.endsWith('qynx_catalog_questions'))return Response.json([{id:q,source_id:45,subject_id:1,system_id:2,published:true,r2_object_key:`private/v1/questions/${q}.json`}]);
 if(u.pathname.endsWith('qynx_catalog_subjects'))return Response.json([{id:1,name:'Pathology'}]);
 if(u.pathname.endsWith('qynx_catalog_systems'))return Response.json([{id:2,name:'Cardiovascular'}]);
 return Response.json([]);
};}
test('completion deduplicates repeats and active exams never expose correctness',()=>{
 const row=(id,correct,mode='tutor',status='finished')=>({question_id:id,qynx_blocks:{mode,status},qynx_attempts:{is_correct:correct},qynx_catalog_questions:{subject_id:1,system_id:2}});
 const result=summarizeProgress({blocks:3,finishedBlocks:2},[row('a',true),row('a',false),row('b',true,'exam','active')],[{id:1,name:'Pathology',question_count:10}],[{id:2,name:'Heart',question_count:10}]);
 assert.equal(result.answered,3);assert.equal(result.uniqueAnswered,2);assert.equal(result.correct,1);assert.equal(result.incorrect,1);
 assert.equal(result.subjects[0].uniqueAnswered,2);assert.equal(result.subjects[0].scored,2);
});
test('active exam block summary omits scores, IDs, topic and solution',async()=>{
 const calls=[];const response=await handle(request(`/v1/blocks/${block}`),env,upstream({finished:false,calls}));
 assert.equal(response.status,200);const data=await response.json();assert.equal(data.items,undefined);
 assert.equal(JSON.stringify(data).includes('is_correct'),false);assert.equal(calls.some(u=>u.pathname.endsWith('qynx_catalog_questions')),false);
});
test('finished results identify omissions and expose only review metadata',async()=>{
 const response=await handle(request(`/v1/blocks/${block}`),env,upstream());
 assert.equal(response.status,200);const data=await response.json();
 assert.equal(data.items[0].sourceId,45);assert.equal(data.items[0].subject,'Pathology');assert.equal(data.items[0].correct,true);
 assert.equal(data.items[1].answered,false);assert.equal(data.items[1].correct,null);
 assert.equal(data.items[0].topic,'Topic after completion');assert.equal(JSON.stringify(data).includes('PRIVATE SOLUTION'),false);
 assert.equal(JSON.stringify(data).includes('private/v1'),false);
});
test('another account and expired access cannot retrieve finished question metadata',async()=>{
 const missing=await handle(request(`/v1/blocks/${block}`),env,upstream({other:true}));assert.equal(missing.status,404);
 const expired=await handle(request(`/v1/blocks/${block}`),env,upstream({expired:true}));assert.equal((await expired.json()).items,undefined);
});
test('progress reads filter the verified owner and exclude deleted sessions',async()=>{
 const fetcher=async(input)=>{
  const u=new URL(input);
  if(u.pathname==='/auth/v1/user')return Response.json({id:user});
  if(u.pathname.endsWith('qynx_progress_summary'))return Response.json({blocks:1,answered:0,subjects:[]});
  if(u.pathname.endsWith('qynx_block_items')) {
   assert.equal(u.searchParams.get('qynx_blocks.user_id'),'eq.'+user);
   assert.equal(u.searchParams.get('qynx_blocks.deleted_at'),'is.null');
   assert.equal(u.searchParams.get('limit'),'1000');
  }
  return Response.json([]);
 };
 const response=await handle(request('/v1/progress'),env,fetcher);assert.equal(response.status,200);assert.equal((await response.json()).uniqueAnswered,0);
});
