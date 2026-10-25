import test from 'node:test';
import assert from 'node:assert/strict';
import {handle,tokenFor} from './fixtures/session.mjs';
const user='11111111-1111-4111-8111-111111111111';
const env={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test',
  SUPABASE_SECRET_KEY:'sb_secret_test',CONTENT:{},QYNX_RATE:{limit:async()=>({success:true})}};
const request=()=>new Request('https://api.example.test/v1/catalog',{headers:{Authorization:'Bearer '+tokenFor(user)}});
const cell={subjectId:1,systemId:10,total:10,answered:2,reserved:3,available:5};
const fetcher=(pool)=>async(input,options)=>{
  const url=new URL(input);
  if(url.pathname==='/auth/v1/user') return Response.json({id:user});
  if(url.pathname.endsWith('qynx_available_catalog')) {
    assert.deepEqual(JSON.parse(options.body),{p_user_id:user});
    assert.equal(options.cache,'no-store');
    return pool instanceof Response?pool:Response.json(pool);
  }
  return Response.json([]);
};
test('unused catalog is scoped to the authenticated account and exposes aggregates only',async()=>{
  const pool={version:1,...cell,subjectSystemCounts:[{...cell,questionId:'private-id'}],questionIds:['secret']};
  const response=await handle(request(),env,fetcher(pool));
  assert.equal(response.status,200);
  const result=await response.json();
  assert.deepEqual(result.availability,{version:1,total:10,answered:2,reserved:3,available:5,subjectSystemCounts:[cell]});
  assert.equal(JSON.stringify(result).includes('private-id'),false);
  assert.equal(JSON.stringify(result).includes('secret'),false);
});
test('missing or inconsistent unused counts fail closed instead of showing the entire bank',async()=>{
  for(const pool of [new Response('',{status:503}),{version:1,...cell,available:11,subjectSystemCounts:[cell]},
    {version:1,...cell,subjectSystemCounts:[{...cell,available:-1}]}]) {
    const response=await handle(request(),env,fetcher(pool));
    assert.equal(response.status,503);
    assert.deepEqual(await response.json(),{error:'SERVICE_UNAVAILABLE'});
  }
});
