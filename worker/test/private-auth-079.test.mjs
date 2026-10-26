import test from 'node:test';
import assert from 'node:assert/strict';
import {handle,tokenFor} from './fixtures/session.mjs';
import {hashSecret,normalizeSecret} from '../src/private-auth.mjs';
const owner='44444444-4444-4444-8444-444444444444',student='11111111-1111-4111-8111-111111111111';
const env={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'public',SUPABASE_SECRET_KEY:'sb_secret_fixture',OWNER_USER_ID:owner,QYNX_RATE:{limit:async()=>({success:true})},CONTENT:{}};
const req=(path,user=student,data,aal='aal1')=>new Request('https://test.invalid'+path,{method:data?'POST':'GET',headers:user?{Authorization:'Bearer '+tokenFor(user,aal)}:{},body:data?JSON.stringify(data):undefined});
function upstream(user,calls,overrides={}){return async(input,options={})=>{
 const p=new URL(input).pathname,d=options.body?JSON.parse(options.body):null;calls.push({p,d,options});
 if(overrides[p])return overrides[p](d,options);
 if(p==='/auth/v1/user')return Response.json({id:user,email:'student@example.invalid'});
 if(p.endsWith('qynx_admins'))return Response.json([{active:true}]);
 if(p.endsWith('qynx_trial_invitation'))return Response.json({ok:true,expiresAt:'2099-01-01'});
 if(p.endsWith('qynx_redeem_trial'))return Response.json({ok:true});
 if(p.endsWith('qynx_recovery_key'))return Response.json(d.p_action==='status'?{exempt:false,ready:false}:{ok:true});
 if(p.endsWith('qynx_claim_recovery'))return Response.json({userId:student});
 if(p==='/auth/v1/token')return Response.json({user:{id:user},access_token:'temporary-token'});
 if(p==='/auth/v1/logout')return new Response(null,{status:204});
 if(p==='/auth/v1/admin/users/'+student)return Response.json({id:student});
 throw new Error('Unexpected '+p);
};}
test('trial creation requires the actual owner and MFA; public recovery only accepts POST',async()=>{
 for(const [user,aal] of [[student,'aal2'],[owner,'aal1']]){
  const calls=[],r=await handle(req('/v1/admin/trials',user,{action:'issue',userId:student},aal),env,upstream(user,calls));
  assert.equal(r.status,403);assert.equal(calls.some(c=>c.p.endsWith('qynx_trial_invitation')),false);
 }
 assert.equal((await handle(req('/v1/auth/recover',null),env,()=>{throw Error('not called');})).status,405);
 assert.equal((await handle(req('/v1/recovery-key',null),env,()=>{throw Error('not called');})).status,401);
});
test('owner sees invitation once, only its domain-separated hash is stored',async()=>{
 const calls=[],r=await handle(req('/v1/admin/trials',owner,{action:'issue',userId:student,p_actor:student},'aal2'),env,upstream(owner,calls)),d=await r.json();
 assert.equal(r.status,200);assert.match(d.code,/^[A-HJ-NP-Z2-9]{16}$/);
 const b=calls.find(c=>c.p.endsWith('qynx_trial_invitation')).d;
 assert.equal(b.p_actor,owner);assert.equal(b.p_subject,student);assert.equal(b.p_hash,await hashSecret('trial',d.code));assert(!JSON.stringify(b).includes(d.code));
 assert.equal(r.headers.get('Cache-Control'),'no-store, max-age=0');
});
test('redemption is bound to verified caller, ignores forged account IDs, and malformed codes never reach DB',async()=>{
 const calls=[],r=await handle(req('/v1/trial/redeem',student,{code:'ABCD-EFGH-JKLM-NPQR',userId:owner}),env,upstream(student,calls));
 assert.equal(r.status,200);const b=calls.find(c=>c.p.endsWith('qynx_redeem_trial')).d;assert.equal(b.p_user_id,student);
 const before=calls.filter(c=>c.p.endsWith('qynx_redeem_trial')).length;
 assert.equal((await handle(req('/v1/trial/redeem',student,{code:'123456'}),env,upstream(student,calls))).status,400);
 assert.equal(calls.filter(c=>c.p.endsWith('qynx_redeem_trial')).length,before);
});
test('recovery-key replacement requires current password; temporary session is closed and never returned',async()=>{
 const calls=[],r=await handle(req('/v1/recovery-key',student,{action:'issue',password:'current-password'}),env,upstream(student,calls)),d=await r.json();
 assert.equal(r.status,200);assert.equal(d.key.length,52);assert(!JSON.stringify(d).includes('temporary-token'));
 assert(calls.some(c=>c.p==='/auth/v1/logout'));
 const b=calls.find(c=>c.p.endsWith('qynx_recovery_key')&&c.d.p_action==='issue').d;
 assert.equal(b.p_hash,await hashSecret('recovery',d.key));
 const denied=[];const result=await handle(req('/v1/recovery-key',student,{action:'issue',password:'wrong'}),env,upstream(student,denied,{'/auth/v1/token':()=>Response.json({error:'invalid'},{status:400})}));
 assert.equal(result.status,400);assert(!denied.some(c=>c.d?.p_action==='issue'));
});
test('public recovery uses secret-key admin API, rotates the key, and finalizes the exact claimed lease',async()=>{
 const calls=[],key='A'.repeat(52),password='new-password-123';
 const r=await handle(req('/v1/auth/recover',null,{email:'student@example.invalid',key,password,userId:owner}),env,upstream(student,calls)),d=await r.json();
 assert.equal(r.status,200);assert.equal(d.key.length,52);assert.notEqual(d.key,key);
 const claim=calls.find(c=>c.p.endsWith('qynx_claim_recovery')).d,change=calls.find(c=>c.p==='/auth/v1/admin/users/'+student),finish=calls.find(c=>c.d?.p_action==='finish').d;
 assert.equal(finish.p_lease,claim.p_lease);assert.equal(finish.p_user_id,student);assert.equal(finish.p_hash,await hashSecret('recovery',d.key));
 assert.deepEqual(change.d,{password});assert.equal(change.options.headers.apikey,'sb_secret_fixture');assert.equal(change.options.headers.Authorization,undefined);
 assert.equal(claim.p_hash,await hashSecret('recovery',key));assert.notEqual(claim.p_hash,await hashSecret('trial',key));
});
test('invalid recovery key and upstream failure never return a replacement key or finalize recovery',async()=>{
 const calls=[],input={email:'student@example.invalid',key:'A'.repeat(52),password:'new-password-123'};
 const bad=await handle(req('/v1/auth/recover',null,input),env,upstream(student,calls,{'/rest/v1/rpc/qynx_claim_recovery':()=>Response.json({error:'INVALID_RECOVERY_KEY'})}));
 assert.equal(bad.status,400);assert(!calls.some(c=>c.p.includes('/admin/users/')));
 const fail=[];const r=await handle(req('/v1/auth/recover',null,input),env,upstream(student,fail,{['/auth/v1/admin/users/'+student]:()=>Response.json({error:'internal'},{status:500})}));
 assert.equal(r.status,503);assert.deepEqual(await r.json(),{error:'SERVICE_UNAVAILABLE'});assert(!fail.some(c=>c.d?.p_action==='finish'));
});
test('recovery normalization accepts separators but rejects short codes and request bodies are bounded',async()=>{
 assert.equal(normalizeSecret('a'.repeat(26)+'-'+ 'a'.repeat(26),52),'A'.repeat(52));assert.equal(normalizeSecret('123456',52),null);
 const r=await handle(req('/v1/auth/recover',null,{key:'A'.repeat(5000)}),env,()=>{throw Error('not called');});assert.equal(r.status,400);
});

test('passwords above Supabase byte limit are rejected before consuming a recovery lease',async()=>{
 for(const password of ['A'.repeat(73),'é'.repeat(37)]){
  const calls=[],r=await handle(req('/v1/auth/recover',null,{email:'student@example.invalid',key:'A'.repeat(52),password}),env,upstream(student,calls));
  assert.equal(r.status,400);assert.deepEqual(await r.json(),{error:'INVALID_PASSWORD'});assert.equal(calls.length,0);
 }
});
