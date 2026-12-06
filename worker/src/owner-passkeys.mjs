import {generateRegistrationOptions, verifyRegistrationResponse,
  generateAuthenticationOptions, verifyAuthenticationResponse} from '@simplewebauthn/server';

export const PASSKEY_ORIGIN = 'https://qynx-iphone-preview.isa007.chatgpt.site';
export const PASSKEY_ORIGINS = new Set([PASSKEY_ORIGIN, 'https://qynx-pwa-web.voidrunner-812.workers.dev', 'https://medflux-pwa-web.voidrunner-812.workers.dev']);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const B64 = /^[A-Za-z0-9_-]{1,2048}$/;
const encode = value => btoa(String.fromCharCode(...value)).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
const decode = value => Uint8Array.from(atob(value.replace(/-/g,'+').replace(/_/g,'/')),c=>c.charCodeAt(0));
const result = (body,status=200)=>({body,status});
function claims(request) {
  return JSON.parse(new TextDecoder().decode(decode(request.headers.get('Authorization').slice(7).split('.')[1])));
}
function recentMfa(claim) {
  const now=Date.now()/1000;
  return Array.isArray(claim.amr) && claim.amr.some(a=>['totp','mfa/totp'].includes(a.method) &&
    Number.isInteger(a.timestamp) && a.timestamp<=now+30 && a.timestamp>=now-600);
}
function safeClientData(response, expectedOrigin) {
  try {
    const raw=response?.response?.clientDataJSON;
    if(typeof raw!=='string'||raw.length>8192)return false;
    const data=JSON.parse(new TextDecoder().decode(decode(raw)));
    return data.origin===expectedOrigin && data.crossOrigin!==true;
  } catch {return false;}
}
async function db(base,env,fetcher,table,{method='GET',filter={},body}={}) {
  const url=new URL('/rest/v1/'+table,base);
  for(const [key,value] of Object.entries(filter))url.searchParams.set(key,value);
  const r=await fetcher(url,{method,headers:{apikey:env.SUPABASE_SECRET_KEY,
    'Content-Type':'application/json',Prefer:'return=representation'},
    ...(body===undefined?{}:{body:JSON.stringify(body)}),cache:'no-store'});
  if(!r.ok)throw new Error('Passkey storage unavailable');
  return r.status===204?[]:r.json();
}

// Caller has already verified the live Supabase session, exact active owner,
// signed aal2 claim and per-user rate limit. A passkey only unlocks that same
// existing session: it never signs in, refreshes a session or bypasses MFA.
export async function ownerPasskeys(request,path,userId,env,base,fetcher) {
  const PASSKEY_ORIGIN=request.headers.get('Origin');
  if(!PASSKEY_ORIGINS.has(PASSKEY_ORIGIN))return result({error:'ORIGIN_NOT_ALLOWED'},403);
  const RP_ID=new URL(PASSKEY_ORIGIN).hostname;
  const claim=claims(request);
  if(!UUID.test(claim.session_id??''))return result({error:'UNAUTHORIZED'},401);
  const credentials=()=>db(base,env,fetcher,'qynx_owner_passkeys',{
    filter:{user_id:`eq.${userId}`,rp_id:`eq.${RP_ID}`,select:'credential_id,public_key,counter,transports',limit:'10'}});
  if(path==='status') {
    if(request.method!=='GET')return result({error:'METHOD_NOT_ALLOWED'},405);
    const records=await credentials();
    return result({count:records.length,credentialIds:records.map(r=>r.credential_id)});
  }
  if(request.method!=='POST')return result({error:'METHOD_NOT_ALLOWED'},405);
  let body;
  try {const raw=await request.text();if(raw.length>32768)throw Error();body=JSON.parse(raw);}catch{return result({error:'INVALID_REQUEST'},400);}
  if(path==='remove') {
    if(!B64.test(body.credentialId??''))return result({error:'INVALID_REQUEST'},400);
    await db(base,env,fetcher,'qynx_owner_passkeys',{method:'DELETE',
      filter:{user_id:`eq.${userId}`,rp_id:`eq.${RP_ID}`,credential_id:`eq.${body.credentialId}`}});
    return result({ok:true});
  }
  const register=path.startsWith('register/');
  if(register&&!recentMfa(claim))return result({error:'MFA_REVERIFY_REQUIRED'},403);
  if(path.endsWith('/options')) {
    const records=await credentials();
    if(register&&records.length>=5)return result({error:'PASSKEY_LIMIT'},400);
    if(!register&&!records.length)return result({error:'PASSKEY_NOT_CONFIGURED'},400);
    const options=register?await generateRegistrationOptions({rpName:'MedFlux',rpID:RP_ID,
      userID:new TextEncoder().encode(userId),userName:'MedFlux owner',userDisplayName:'MedFlux owner',
      attestationType:'none',supportedAlgorithmIDs:[-7,-257],
      authenticatorSelection:{authenticatorAttachment:'platform',residentKey:'required',userVerification:'required'},
      excludeCredentials:records.map(r=>({id:r.credential_id,transports:r.transports})),timeout:60000})
      :await generateAuthenticationOptions({rpID:RP_ID,userVerification:'required',timeout:60000,
        allowCredentials:records.map(r=>({id:r.credential_id,transports:r.transports}))});
    const id=crypto.randomUUID();
    // Keep at most one pending ceremony per owner session. Expired challenges
    // are also removed here; each verification consumes its row atomically.
    await db(base,env,fetcher,'qynx_passkey_challenges',{method:'DELETE',
      filter:{user_id:`eq.${userId}`,rp_id:`eq.${RP_ID}`,or:`(session_id.eq.${claim.session_id},expires_at.lt.${new Date().toISOString()})`}});
    await db(base,env,fetcher,'qynx_passkey_challenges',{method:'POST',body:{id,user_id:userId,
      session_id:claim.session_id,rp_id:RP_ID,kind:register?'register':'authenticate',challenge:options.challenge,
      expires_at:new Date(Date.now()+120000).toISOString()}});
    return result({challengeId:id,options});
  }
  if(!path.endsWith('/verify')||!UUID.test(body.challengeId??''))return result({error:'INVALID_REQUEST'},400);
  const pending=await db(base,env,fetcher,'qynx_passkey_challenges',{method:'DELETE',filter:{
    id:`eq.${body.challengeId}`,user_id:`eq.${userId}`,rp_id:`eq.${RP_ID}`,session_id:`eq.${claim.session_id}`,
    kind:`eq.${register?'register':'authenticate'}`,expires_at:`gt.${new Date().toISOString()}`}});
  if(pending.length!==1||!safeClientData(body.response,PASSKEY_ORIGIN))return result({error:'PASSKEY_REJECTED'},400);
  const records=await credentials();
  try {
    if(register) {
      if(records.length>=5)return result({error:'PASSKEY_LIMIT'},400);
      const verification=await verifyRegistrationResponse({response:body.response,
        expectedChallenge:pending[0].challenge,expectedOrigin:PASSKEY_ORIGIN,expectedRPID:RP_ID,
        requireUserVerification:true,supportedAlgorithmIDs:[-7,-257]});
      if(!verification.verified||!verification.registrationInfo?.userVerified)throw Error();
      const c=verification.registrationInfo.credential;
      await db(base,env,fetcher,'qynx_owner_passkeys',{method:'POST',body:{
        credential_id:c.id,user_id:userId,rp_id:RP_ID,public_key:encode(c.publicKey),counter:c.counter,
        transports:(c.transports??[]).filter(t=>['internal','hybrid','usb','ble','nfc'].includes(t))}});
      return result({ok:true,credentialId:c.id});
    }
    const c=records.find(r=>r.credential_id===body.response?.id);
    if(!c)throw Error();
    const verified=await verifyAuthenticationResponse({response:body.response,
      expectedChallenge:pending[0].challenge,expectedOrigin:PASSKEY_ORIGIN,expectedRPID:RP_ID,
      requireUserVerification:true,credential:{id:c.credential_id,publicKey:decode(c.public_key),
        counter:Number(c.counter),transports:c.transports}});
    if(!verified.verified||!verified.authenticationInfo.userVerified)throw Error();
    const updated=await db(base,env,fetcher,'qynx_owner_passkeys',{method:'PATCH',filter:{
      user_id:`eq.${userId}`,rp_id:`eq.${RP_ID}`,credential_id:`eq.${c.credential_id}`,counter:`eq.${c.counter}`},
      body:{counter:verified.authenticationInfo.newCounter,last_used_at:new Date().toISOString()}});
    if(updated.length!==1)throw Error();
    return result({ok:true});
  }catch{return result({error:'PASSKEY_REJECTED'},400);}
}

