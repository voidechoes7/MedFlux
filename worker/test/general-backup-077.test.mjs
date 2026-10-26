import test from 'node:test';
import assert from 'node:assert/strict';
import {handle,sessionId} from './fixtures/session.mjs';
import {recentMfa} from '../src/general-backup.mjs';
const owner='11111111-1111-4111-8111-111111111111',other='22222222-2222-4222-8222-222222222222';
const env={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test',SUPABASE_SECRET_KEY:'sb_secret_test',OWNER_USER_ID:owner,CONTENT:{},QYNX_RATE:{limit:async()=>({success:true})}};
function request(path,body,{sub=owner,aal='aal2',age=0,token=null}={}){
 const claims={sub,aal,session_id:sessionId,amr:[{method:'totp',timestamp:Math.floor(Date.now()/1000)-age}]};
 return new Request('https://api.test'+path,{method:body?'POST':'GET',headers:{Authorization:'Bearer a.'+Buffer.from(JSON.stringify(claims)).toString('base64url')+'.b',...(token?{'X-Qynx-Backup-Token':token}:{})},...(body?{body:JSON.stringify(body)}:{})});
}
test('general status and mutations require exact owner and verified MFA before export access',async()=>{
 for(const identity of [{sub:other},{aal:'aal1'}]){
  let exports=0;const r=await handle(request('/v1/admin/backups',null,identity),env,async(input)=>{
   const p=new URL(input).pathname;if(p==='/auth/v1/user')return Response.json({id:identity.sub??owner});
   if(p.endsWith('qynx_admins'))return Response.json([{active:true}]);exports++;return Response.json({});
  });assert.equal(r.status,403);assert.equal(exports,0);
 }
});
test('manual general export requires a fresh totp and a specific confirmation',async()=>{
 let exports=0;const fetcher=async(input,options)=>{
  const p=new URL(input).pathname;if(p==='/auth/v1/user')return Response.json({id:owner});
  if(p.endsWith('qynx_admins'))return Response.json([{active:true}]);
  exports++;const data=JSON.parse(options.body);assert.equal(data.p_actor,owner);assert.equal(data.p_owner,owner);return Response.json({ciphertext:'encrypted'});
 };
 const stale=await handle(request('/v1/admin/backups',{action:'create',confirmation:'OWNER_BACKUP'},{age:700}),env,fetcher);
 assert.equal(stale.status,403);assert.equal(exports,0);
 assert.equal((await handle(request('/v1/admin/backups',{action:'create'}),env,fetcher)).status,400);assert.equal(exports,0);
 const ok=await handle(request('/v1/admin/backups',{action:'create',confirmation:'OWNER_BACKUP',userId:other}),env,fetcher);
 assert.equal(ok.status,200);assert.equal(exports,1);
});
test('pairing exchanges only hashed codes and creates an export-only token',async()=>{
 const code='a'.repeat(64);let posted;
 const response=await handle(request('/v1/backups/pair',{code}),env,async(input,options)=>{
  assert.equal(new URL(input).pathname,'/rest/v1/rpc/qynx_backup_collect');posted=JSON.parse(options.body);
  assert.notEqual(posted.p_code_hash,code);assert.equal(posted.p_token_hash,null);return Response.json({ok:true,fingerprint:'A'.repeat(40)});
 });
 assert.equal(response.status,200);const out=await response.json();assert.match(out.token,/^[a-f0-9]{64}$/);assert.notEqual(posted.p_new_token_hash,out.token);
});
test('computer export cannot be used without its independent capability and cannot mutate users',async()=>{
 let calls=0;
 assert.equal((await handle(request('/v1/backups/collect',{}),env,async()=>{calls++;return Response.json({});})).status,401);assert.equal(calls,0);
 const response=await handle(request('/v1/backups/collect',{action:'revoke',userId:other},{token:'b'.repeat(64)}),env,async(input,options)=>{
  assert.equal(new URL(input).pathname,'/rest/v1/rpc/qynx_backup_collect');const data=JSON.parse(options.body);
  assert.equal(data.p_code_hash,null);assert.match(data.p_token_hash,/^[a-f0-9]{64}$/);assert.equal(data.p_actor,undefined);return Response.json({error:'UNAUTHORIZED'});
 });assert.equal(response.status,401);
 assert.equal((await handle(request('/v1/backups/collect'),env,async()=>{throw Error();})).status,405);
});
test('MFA timestamps cannot be replaced by a fresh token issue time or user-editable claims',()=>{
 assert.equal(recentMfa(request('/v1/admin/backups',{}, {age:700})),false);
 assert.equal(recentMfa(request('/v1/admin/backups',{}, {age:-3600})),false);
 assert.equal(recentMfa(request('/v1/admin/backups',{})),true);
});
