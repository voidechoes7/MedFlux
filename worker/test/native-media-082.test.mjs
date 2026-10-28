import test from 'node:test';
import assert from 'node:assert/strict';
import {nativeMedia,MAX_NATIVE_MEDIA} from '../src/native-media.mjs';
const record={key:'private/v1/media/test.mp4',mime:'video/mp4'};
const safe={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'};
function bucket(size=29_027_890) {
 const reads=[];
 return {reads,head:async()=>({size,etag:'fixed'}),get:async(key,options)=>{
  reads.push({key,options}); assert.equal(options.onlyIf.etagMatches,'fixed');
  const range=options.range;
  return {size,range,body:new ReadableStream({start(c){c.close();}})};
 }};
}
test('native players can initialize a large authorized video without Range',async()=>{
 const b=bucket(),r=await nativeMedia(b,record,null,safe);
 assert.equal(r.status,200);assert.equal(r.headers.get('Content-Length'),'29027890');
 assert.equal(r.headers.get('Cache-Control'),'no-store');assert.equal(b.reads.length,1);
});
for(const [header,start,end] of [['bytes=0-',0,29027889],['bytes=10000000-',10000000,29027889],['bytes=0-2000000',0,2000000],['bytes=-16384',29011506,29027889],['bytes=29027000-99999999',29027000,29027889]]){
 test(`native seeking respects ${header}`,async()=>{
  const b=bucket(),r=await nativeMedia(b,record,header,safe);
  assert.equal(r.status,206);assert.equal(r.headers.get('Content-Range'),`bytes ${start}-${end}/29027890`);
  assert.equal(r.headers.get('Content-Length'),String(end-start+1));
  assert.deepEqual(b.reads[0].options.range,{offset:start,length:end-start+1});
 });
}
for(const header of ['bytes=','bytes=-0','bytes=5-4','bytes=29027890-','bytes=0-1,4-5','bytes=9007199254740992-']){
 test(`invalid range never reads media: ${header}`,async()=>{const b=bucket();assert.equal((await nativeMedia(b,record,header,safe)).status,416);assert.equal(b.reads.length,0);});
}
test('size bound and object replacement fail closed',async()=>{
 const oversized=bucket(MAX_NATIVE_MEDIA+1);assert.equal((await nativeMedia(oversized,record,null,safe)).status,404);assert.equal(oversized.reads.length,0);
 const changed=bucket();changed.get=async()=>({size:1,body:null});assert.equal((await nativeMedia(changed,record,null,safe)).status,503);
});
import {handle,tokenFor} from './fixtures/session.mjs';
const uid='11111111-1111-4111-8111-111111111111',block='22222222-2222-4222-8222-222222222222',qid='33333333-3333-4333-8333-333333333333',mid='44444444-4444-4444-8444-444444444444';
test('new native protocol preserves authorization and supports authenticated browser playback',async()=>{
 let paid=true,answered=false,reads=0;
 const obj={id:qid,stemHtml:'Stem',choices:[],explanationHtml:`<a href="qynx-media:${mid}">Video</a>`,media:[{id:mid,mime:'video/mp4',key:`private/v1/media/${mid}.mp4`}]};
 const b=bucket();const get=b.get;b.get=async(key,options)=>key.includes('/questions/')?{size:100,json:async()=>obj}:(reads++,get(key,options));
 const env={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'public',SUPABASE_SECRET_KEY:'private',CONTENT:b,QYNX_RATE:{limit:async()=>({success:true})}};
 const fetcher=async(input)=>{const p=new URL(input).pathname;
  if(p==='/auth/v1/user')return Response.json({id:uid});
  if(p.endsWith('qynx_paid_access'))return Response.json(paid?[{user_id:uid,starts_at:'2026-01-01',expires_at:'2099-01-01',status:'active'}]:[]);
  if(p.endsWith('qynx_blocks'))return Response.json([{id:block,user_id:uid,mode:'tutor',access_source:'paid',status:'active',question_count:1}]);
  if(p.endsWith('qynx_block_items'))return Response.json([{question_id:qid}]);
  if(p.endsWith('qynx_catalog_questions'))return Response.json([{id:qid,published:true,r2_object_key:`private/v1/questions/${qid}.json`}]);
  if(p.endsWith('qynx_attempts'))return Response.json(answered?[{position:0}]:[]);
  return Response.json([]);
 };
 const make=(headers={},auth=true)=>new Request(`https://worker.invalid/v1/blocks/${block}/items/0/media/${mid}`,{headers:{...(auth?{Authorization:`Bearer ${tokenFor(uid)}`} : {}),'X-Qynx-Native-Media':'1',...headers}});
 assert.equal((await handle(make({},false),env,fetcher)).status,401);assert.equal(reads,0);
 assert.equal((await handle(make(),env,fetcher)).status,403);assert.equal(reads,0);
 answered=true;assert.equal((await handle(make(),env,fetcher)).status,200);
 assert.equal((await handle(make({Range:'bytes=-16384'}),env,fetcher)).status,206);
 assert.equal((await handle(make({Origin:'https://qynx-iphone-preview.isa007.chatgpt.site'}),env,fetcher)).status,200);
 assert.equal((await handle(make({Origin:'https://qynx-iphone-preview.isa007.chatgpt.site',Range:'bytes=0-'}),env,fetcher)).status,206);
 assert.equal((await handle(make({Origin:'https://evil.invalid'}),env,fetcher)).status,403);
 assert.equal((await handle(make({Origin:'https://qynx-iphone-preview.isa007.chatgpt.site'},false),env,fetcher)).status,401);
 paid=false;assert.equal((await handle(make(),env,fetcher)).status,403);
});

