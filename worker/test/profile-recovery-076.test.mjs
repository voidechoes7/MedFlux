import test from 'node:test';
import assert from 'node:assert/strict';
import {handle,tokenFor,sessionId} from './fixtures/session.mjs';
import {encryptBackup,decryptBackup} from '../src/account-tools.mjs';
const user='11111111-1111-4111-8111-111111111111',other='22222222-2222-4222-8222-222222222222';
const env={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test',SUPABASE_SECRET_KEY:'sb_secret_test',OWNER_USER_ID:user,CONTENT:{},QYNX_RATE:{limit:async()=>({success:true})}};
const req=(path,data,aal='aal1')=>new Request('https://api.example.test'+path,{method:data?'POST':'GET',headers:{Authorization:'Bearer '+tokenFor(user,aal),'X-Qynx-Platform':'android'},...(data?{body:JSON.stringify(data)}:{})});
test('basic profile is scoped to verified identity and stores only display name and exam goal',async()=>{
 let saved;
 const result=await handle(req('/v1/profile',{displayName:'  Isaías  ',examGoal:'step2ck',userId:other,owner:true}),env,async(input,options)=>{
  const p=new URL(input).pathname;if(p==='/auth/v1/user')return Response.json({id:user});
  const data=JSON.parse(options.body);assert.equal(data.p_user_id,user);
  if(p.endsWith('qynx_sessions')){assert.equal(data.p_current,sessionId);assert.equal(data.p_platform,'android');return Response.json({sessions:[]});}
  saved=data;return Response.json({profile:{displayName:data.p_name,examGoal:data.p_exam,access:'owner',password:'never'}});
 });
 assert.equal(result.status,200);assert.deepEqual(saved,{p_user_id:user,p_name:'Isaías',p_exam:'step2ck'});
 assert.deepEqual(await result.json(),{profile:{displayName:'Isaías',examGoal:'step2ck'}});
});
test('invalid profile inputs never write to the database',async()=>{
 for(const data of [{displayName:'',examGoal:'step1'},{displayName:'A'.repeat(61),examGoal:'step1'},{displayName:'Bob\nadmin',examGoal:'step1'},{displayName:'Bob',examGoal:'owner'}]){
  let writes=0;const r=await handle(req('/v1/profile',data),env,async(input)=>new URL(input).pathname==='/auth/v1/user'?Response.json({id:user}):(writes++,Response.json({})));
  assert.equal(r.status,400);assert.equal(writes,0);
 }
});
test('session list hides tokens, raw agents and IPs and revocation requires explicit confirmation',async()=>{
 const fetcher=async(input,options)=>{
  const p=new URL(input).pathname;if(p==='/auth/v1/user')return Response.json({id:user});
  const body=JSON.parse(options.body);assert.equal(body.p_user_id,user);assert.equal(body.p_current,sessionId);
  return Response.json({sessions:[{id:sessionId,current:true,platform:'android',createdAt:'2026-01-01',lastSeen:'2026-01-02',ip:'secret',refresh_token_hmac_key:'secret'}]});
 };
 const r=await handle(req('/v1/sessions'),env,fetcher);assert.equal(r.status,200);assert.equal(JSON.stringify(await r.json()).includes('secret'),false);
 assert.equal((await handle(req('/v1/sessions',{action:'revoke',sessionId:other}),env,fetcher)).status,400);
});
test('recovery reads, exports and restores all require actual owner MFA before fetching study metadata',async()=>{
 for(const action of ['list','capture','export','restore']){
  let calls=0;const r=await handle(req('/v1/admin/users/'+other+'/recovery',{action}),env,async input=>{
   if(new URL(input).pathname==='/auth/v1/user')return Response.json({id:user});calls++;return Response.json([]);
  });
  assert.equal(r.status,403);assert.equal(calls,0);
 }
});
test('owner recovery derives actor and subject from authenticated route and ignores forged payload identities',async()=>{
 let body;
 const result=await handle(req('/v1/admin/users/'+other+'/recovery',{action:'capture',p_actor:other,p_subject:user},'aal2'),env,async(input,options)=>{
  const p=new URL(input).pathname;if(p==='/auth/v1/user')return Response.json({id:user});
  if(p.endsWith('qynx_admins'))return Response.json([{user_id:user,active:true}]);
  body=JSON.parse(options.body);return Response.json({progress:{uniqueAnswered:22},checkpoints:[]});
 });
 assert.equal(result.status,200);assert.equal(body.p_actor,user);assert.equal(body.p_owner,user);assert.equal(body.p_subject,other);
});
test('portable backup encryption round trips and rejects wrong passphrases and modified ciphertext',async()=>{
 const payload={format:'qynx-progress',version:1,userId:user,blocks:[],items:[],attempts:[],bookmarks:[]};
 const password='random orchard river lantern';const encrypted=await encryptBackup(payload,password);
 assert(!JSON.stringify(encrypted).includes(user));assert.deepEqual(await decryptBackup(encrypted,password),payload);
 await assert.rejects(decryptBackup(encrypted,'incorrect orchard river lantern'));
 const tampered={...encrypted,ciphertext:(encrypted.ciphertext[0]==='A'?'B':'A')+encrypted.ciphertext.slice(1)};
 await assert.rejects(decryptBackup(tampered,password));await assert.rejects(encryptBackup(payload,'short'));
});
test('encrypted backup from another account is rejected before a restore transaction',async()=>{
 const passphrase='random orchard river lantern';const backup=await encryptBackup({format:'qynx-progress',version:1,userId:user},passphrase);let restores=0;
 const result=await handle(req('/v1/admin/users/'+other+'/recovery',{action:'restore',backup,passphrase,confirmation:'RESTORE_PROGRESS'},'aal2'),env,async input=>{
  const p=new URL(input).pathname;if(p==='/auth/v1/user')return Response.json({id:user});
  if(p.endsWith('qynx_admins'))return Response.json([{user_id:user,active:true}]);restores++;return Response.json({ok:true});
 });assert.equal(result.status,400);assert.equal(restores,0);
});
