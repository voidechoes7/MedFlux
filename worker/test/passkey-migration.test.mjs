import test from 'node:test';
import assert from 'node:assert/strict';
import {ownerPasskeys} from '../src/owner-passkeys.mjs';
const origins=['https://qynx-iphone-preview.isa007.chatgpt.site','https://qynx-pwa-web.voidrunner-812.workers.dev','https://medflux-pwa-web.voidrunner-812.workers.dev'];
const uid='11111111-1111-4111-8111-111111111111',sid='77777777-7777-4777-8777-777777777777';
const token='a.'+Buffer.from(JSON.stringify({session_id:sid,amr:[{method:'totp',timestamp:Math.floor(Date.now()/1000)}]})).toString('base64url')+'.b';
for(const origin of origins) test('passkey records and challenges stay scoped to '+new URL(origin).hostname,async()=>{
 const rp=new URL(origin).hostname, calls=[];
 const fetcher=async(input,options)=>{const u=new URL(input);calls.push({u,options});
  if(options.method==='POST'){assert.equal(JSON.parse(options.body).rp_id,rp);return Response.json([JSON.parse(options.body)]);}
  assert.equal(u.searchParams.get('rp_id'),'eq.'+rp);return Response.json([]);
 };
 const request=new Request('https://api.test/',{method:'POST',headers:{Origin:origin,Authorization:'Bearer '+token},body:'{}'});
 const r=await ownerPasskeys(request,'register/options',uid,{SUPABASE_SECRET_KEY:'test'},new URL('https://example.supabase.co'),fetcher);
 assert.equal(r.status,200);assert.equal(r.body.options.rp.id,rp);assert.equal(calls.length,3);
});
test('a different origin is rejected before any database call',async()=>{
 const request=new Request('https://api.test/',{headers:{Origin:'https://evil.test'}});
 const r=await ownerPasskeys(request,'status',uid,{},new URL('https://example.supabase.co'),()=>{throw Error('Database must not run');});
 assert.equal(r.status,403);
});
