import test from 'node:test';
import assert from 'node:assert/strict';
import {handle} from '../src/index.mjs';
import {sessionId,tokenFor} from './fixtures/session.mjs';
const user='11111111-1111-4111-8111-111111111111';
const other='22222222-2222-4222-8222-222222222222';
const env={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'public',SUPABASE_SECRET_KEY:'server-secret',CONTENT:{},QYNX_RATE:{limit:async()=>({success:true})}};
const req=(token=tokenFor(user))=>new Request('https://example.test/v1/catalog',{headers:{Authorization:`Bearer ${token}`}});
test('signed-out JWT is denied even when Auth still recognizes its subject',async()=>{
 const calls=[];
 const response=await handle(req(),env,async(url,options)=>{
  const path=new URL(url).pathname;calls.push(path);
  if(path==='/auth/v1/user') return Response.json({id:user});
  assert.equal(path,'/rest/v1/rpc/qynx_session_active');
  assert.deepEqual(JSON.parse(options.body),{p_user_id:user,p_session_id:sessionId});
  assert.equal(options.headers.apikey,'server-secret');
  return Response.json(false);
 });
 assert.equal(response.status,401);assert.equal(calls.length,2);
 assert(!JSON.stringify(await response.json()).includes('server-secret'));
});
test('active exact session permits aggregate catalog reads, check failure fails closed',async()=>{
 for(const status of [200,503]){
  let reads=0;
  const response=await handle(req(),env,async(url)=>{
   const path=new URL(url).pathname;
   if(path==='/auth/v1/user') return Response.json({id:user});
   if(path.endsWith('qynx_session_active')) return Response.json(true,{status});
   if(path.endsWith('qynx_available_catalog')) return Response.json({version:1,total:0,answered:0,reserved:0,available:0,subjectSystemCounts:[]});
   reads++;return Response.json([]);
  });
  assert.equal(response.status,status===200?200:503);assert.equal(reads,status===200?3:0);
 }
});
test('missing session and forged subject claims never reach a privileged session lookup',async()=>{
 for(const claims of [{sub:user},{sub:other,session_id:sessionId},{sub:user,session_id:'invalid'}]){
  let calls=0;
  const token=`a.${Buffer.from(JSON.stringify(claims)).toString('base64url')}.b`;
  const response=await handle(req(token),env,async(url)=>{
   calls++;assert.equal(new URL(url).pathname,'/auth/v1/user');return Response.json({id:user});
  });
  assert.equal(response.status,401);assert.equal(calls,1);
 }
});
