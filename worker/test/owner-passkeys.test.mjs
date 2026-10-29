import test from 'node:test';
import assert from 'node:assert/strict';
import {encodeCBOR} from '@levischuck/tiny-cbor';
import {ownerPasskeys,PASSKEY_ORIGIN} from '../src/owner-passkeys.mjs';
import {handle,tokenFor} from './fixtures/session.mjs';
const uid='11111111-1111-4111-8111-111111111111',sid='77777777-7777-4777-8777-777777777777';
const base=new URL('https://example.supabase.co'),env={SUPABASE_SECRET_KEY:'sb_secret_test',OWNER_USER_ID:uid,
  SUPABASE_URL:base.href,SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test',CONTENT:{},QYNX_RATE:{limit:async()=>({success:true})}};
const b64=b=>Buffer.from(b).toString('base64url');
const token=(fresh=true)=>`a.${b64(JSON.stringify({sub:uid,aal:'aal2',session_id:sid,amr:[{method:'totp',timestamp:Math.floor(Date.now()/1000)-(fresh?0:1000)}]}))}.b`;
const req=(body={},origin=PASSKEY_ORIGIN,t=token())=>new Request('https://api.test/v1/admin/passkeys/register/options',{
  method:'POST',headers:{Authorization:`Bearer ${t}`,Origin:origin},body:JSON.stringify(body)});
function database(){
 const credentials=[],challenges=[];
 return {credentials,challenges,async fetch(input,options){
  const u=new URL(input),p=u.pathname.split('/').pop();
  if(p==='qynx_owner_passkeys'){
   assert.equal(options.headers.apikey,env.SUPABASE_SECRET_KEY);
   if(options.method==='POST'){const c=JSON.parse(options.body);credentials.push(c);return Response.json([c]);}
   if(options.method==='PATCH'){const c=credentials.find(c=>`eq.${c.credential_id}`===u.searchParams.get('credential_id')&&`eq.${c.counter}`===u.searchParams.get('counter'));
    if(!c)return Response.json([]);Object.assign(c,JSON.parse(options.body));return Response.json([c]);}
   return Response.json(credentials);
  }
  if(p==='qynx_passkey_challenges'){
   if(options.method==='POST'){const c=JSON.parse(options.body);challenges.push(c);return Response.json([c]);}
   const id=u.searchParams.get('id');
   const i=challenges.findIndex(c=>`eq.${c.id}`===id&&`eq.${c.user_id}`===u.searchParams.get('user_id')&&`eq.${c.session_id}`===u.searchParams.get('session_id')&&`eq.${c.kind}`===u.searchParams.get('kind')&&Date.parse(c.expires_at)>Date.now());
   return Response.json(i<0?[]:challenges.splice(i,1));
  }
  throw Error('Unexpected database request');
 }};
}
const call=(path,body,db,t=token(),origin=PASSKEY_ORIGIN)=>ownerPasskeys(req(body,origin,t),path,uid,env,base,db.fetch);
const hash=async b=>new Uint8Array(await crypto.subtle.digest('SHA-256',b));
const concat=(...b)=>new Uint8Array(Buffer.concat(b.map(x=>Buffer.from(x))));
const pair=await crypto.subtle.generateKey({name:'RSASSA-PKCS1-v1_5',modulusLength:2048,publicExponent:new Uint8Array([1,0,1]),hash:'SHA-256'},true,['sign','verify']);
const jwk=await crypto.subtle.exportKey('jwk',pair.publicKey),id=crypto.getRandomValues(new Uint8Array(32));
const cose=encodeCBOR(new Map([[1,3],[3,-257],[-1,Buffer.from(jwk.n,'base64url')],[-2,Buffer.from(jwk.e,'base64url')]]));
const rpHash=await hash(new TextEncoder().encode(new URL(PASSKEY_ORIGIN).hostname));
function clientData(challenge,type='webauthn.create',origin=PASSKEY_ORIGIN){return b64(JSON.stringify({challenge,type,origin,crossOrigin:false}));}
async function register(db){
 const options=await call('register/options',{},db);assert.equal(options.status,200);
 assert.equal(options.body.options.attestation,'none');assert.equal(options.body.options.authenticatorSelection.userVerification,'required');
 const authData=concat(rpHash,[0x45],[0,0,0,0],new Uint8Array(16),[0,id.length],id,cose);
 const response={id:b64(id),rawId:b64(id),type:'public-key',clientExtensionResults:{},response:{
  clientDataJSON:clientData(options.body.options.challenge),attestationObject:b64(encodeCBOR(new Map([['fmt','none'],['attStmt',new Map()],['authData',authData]]))),transports:['internal']}};
 const v=await call('register/verify',{challengeId:options.body.challengeId,response},db);
 assert.equal(v.status,200);assert.equal(db.credentials.length,1);return response;
}
async function assertion(db,{uv=true,origin=PASSKEY_ORIGIN,badSignature=false}={}){
 const options=await call('authenticate/options',{},db);assert.equal(options.status,200);
 const data=clientData(options.body.options.challenge,'webauthn.get',origin);
 const authData=concat(rpHash,[uv?5:1],[0,0,0,1]);
 const signature=new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5',pair.privateKey,concat(authData,await hash(Buffer.from(data,'base64url')))));
 if(badSignature)signature[0]^=255;
 return {challengeId:options.body.challengeId,response:{id:b64(id),rawId:b64(id),type:'public-key',clientExtensionResults:{},response:{clientDataJSON:data,authenticatorData:b64(authData),signature:b64(signature),userHandle:b64(uid)}}};
}

test('registration requires real recent TOTP time and exact origin',async()=>{
 const db=database();assert.equal((await call('register/options',{},db,token(false))).status,403);
 assert.equal((await call('register/options',{},db,token(),'https://evil.test')).status,403);
 assert.equal(db.challenges.length,0);
});
test('actual registration and RSA signature verification succeed; a challenge is single use',async()=>{
 const db=database();await register(db);const body=await assertion(db);
 assert.equal((await call('authenticate/verify',body,db)).status,200);
 assert.equal(db.credentials[0].counter,1);
 assert.equal((await call('authenticate/verify',body,db)).status,400);
});
for(const [name,opts]of Object.entries({signature:{badSignature:true},verification:{uv:false},origin:{origin:'https://evil.test'}}))
 test(`passkey rejects invalid ${name} and consumes challenge`,async()=>{
  const db=database();await register(db);const body=await assertion(db,opts);
  assert.equal((await call('authenticate/verify',body,db)).status,400);assert.equal(db.credentials[0].counter,0);
  assert.equal((await call('authenticate/verify',body,db)).status,400);
 });
test('another session cannot consume a challenge',async()=>{
 const db=database();await register(db);const body=await assertion(db);
 const other=`a.${b64(JSON.stringify({sub:uid,aal:'aal2',session_id:'66666666-6666-4666-8666-666666666666'}))}.b`;
 assert.equal((await call('authenticate/verify',body,db,other)).status,400);assert.equal(db.challenges.length,1);
});
test('HTTP passkey endpoints deny a student and owner without MFA before accessing credentials',async()=>{
 for(const [who,aal]of [[uid,'aal1'],['22222222-2222-4222-8222-222222222222','aal2']]){
  const r=new Request('https://api.test/v1/admin/passkeys/status',{headers:{Authorization:`Bearer ${tokenFor(who,aal)}`,Origin:PASSKEY_ORIGIN}});
  const result=await handle(r,env,async input=>{
   if(new URL(input).pathname==='/auth/v1/user')return Response.json({id:who});
   throw Error('Unauthorized request reached admin storage');
  });assert.equal(result.status,403);
 }
});

test('iPhone-style ES256 registration and signed assertion are verified with real P256 cryptography',async()=>{
 const db=database();
 const kp=await crypto.subtle.generateKey({name:'ECDSA',namedCurve:'P-256'},true,['sign','verify']);
 const key=await crypto.subtle.exportKey('jwk',kp.publicKey);
 const pk=encodeCBOR(new Map([[1,2],[3,-7],[-1,1],[-2,Buffer.from(key.x,'base64url')],[-3,Buffer.from(key.y,'base64url')]]));
 const registration=await call('register/options',{},db);
 const data=concat(rpHash,[0x45],[0,0,0,0],new Uint8Array(16),[0,id.length],id,pk);
 const response={id:b64(id),rawId:b64(id),type:'public-key',clientExtensionResults:{},response:{
  clientDataJSON:clientData(registration.body.options.challenge),transports:['internal'],
  attestationObject:b64(encodeCBOR(new Map([['fmt','none'],['attStmt',new Map()],['authData',data]])))}};
 assert.equal((await call('register/verify',{challengeId:registration.body.challengeId,response},db)).status,200);
 const authentication=await call('authenticate/options',{},db);
 const cd=clientData(authentication.body.options.challenge,'webauthn.get');
 const ad=concat(rpHash,[5],[0,0,0,1]);
 const raw=new Uint8Array(await crypto.subtle.sign({name:'ECDSA',hash:'SHA-256'},kp.privateKey,concat(ad,await hash(Buffer.from(cd,'base64url')))));
 function integer(b){let a=Buffer.from(b);while(a.length>1&&a[0]===0)a=a.subarray(1);if(a[0]&128)a=Buffer.concat([Buffer.from([0]),a]);return Buffer.concat([Buffer.from([2,a.length]),a]);}
 const rs=concat(integer(raw.slice(0,32)),integer(raw.slice(32)));
 const signature=concat([0x30,rs.length],rs);
 const assertion={id:b64(id),rawId:b64(id),type:'public-key',clientExtensionResults:{},response:{clientDataJSON:cd,authenticatorData:b64(ad),signature:b64(signature),userHandle:b64(uid)}};
 assert.equal((await call('authenticate/verify',{challengeId:authentication.body.challengeId,response:assertion},db)).status,200);
 assert.equal(db.credentials[0].counter,1);
});
