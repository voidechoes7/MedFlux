// No plaintext invitation/recovery key is stored, logged, or put in a URL.
const UUID=/^[0-9a-f-]{36}$/i;
export function secret(length=32){
 const alphabet='ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
 return [...crypto.getRandomValues(new Uint8Array(length))].map(v=>alphabet[v&31]).join('');
}
export async function hashSecret(kind,value){
 const b=await crypto.subtle.digest('SHA-256',new TextEncoder().encode('qynx-'+kind+'-v1:'+value));
 return [...new Uint8Array(b)].map(v=>v.toString(16).padStart(2,'0')).join('');
}
export function normalizeSecret(value,length){
 const v=typeof value==='string'?value.toUpperCase().replace(/[\s-]/g,''):'';
 return v.length===length&&/^[A-HJ-NP-Z2-9]+$/.test(v)?v:null;
}
async function body(request, maxBytes=4096){
 const reader=request.body?.getReader();if(!reader)throw new Error('INVALID_REQUEST');
 const chunks=[];let n=0;
 while(true){const {done,value}=await reader.read();if(done)break;n+=value.length;if(n>maxBytes){await reader.cancel();throw new Error('INVALID_REQUEST');}chunks.push(value);}
 const bytes=new Uint8Array(n);let offset=0;for(const c of chunks){bytes.set(c,offset);offset+=c.length;}
 let data;try{data=JSON.parse(new TextDecoder().decode(bytes));}catch{throw new Error('INVALID_REQUEST');}
 if(!data||Array.isArray(data)||typeof data!=='object')throw new Error('INVALID_REQUEST');return data;
}
async function rpc(name,data,env,base,fetcher){
 const r=await fetcher(new URL('/rest/v1/rpc/'+name,base),{method:'POST',headers:{apikey:env.SUPABASE_SECRET_KEY,'Content-Type':'application/json'},body:JSON.stringify(data),cache:'no-store',signal:AbortSignal.timeout(10000)});
 if(!r.ok)throw new Error('UPSTREAM');return r.json();
}

function usernameOf(value){
 const name=typeof value==='string'?value.trim().toLowerCase():'';
 return /^[a-z0-9][a-z0-9_.-]{2,23}$/.test(name)?name:null;
}
function accountEmail(name,env,base,fetcher){
 return rpc('qynx_username_account',{p_username:name},env,base,fetcher);
}
function authAdminHeaders(env){
 const key=env.SUPABASE_SECRET_KEY;
 return {apikey:key,'Content-Type':'application/json',
   ...(key.startsWith('eyJ')?{Authorization:'Bearer '+key}:{})};
}
export async function usernameEntry(request,creating,env,base,fetcher){
 const data=await body(request),name=usernameOf(data.username);
 const size=typeof data.password==='string'?new TextEncoder().encode(data.password).length:0;
 if(!name)return {error:creating?'INVALID_USERNAME':'LOGIN_REJECTED'};
 if(size<1||size>72||(creating&&data.password.length<12))
   return {error:creating?'INVALID_PASSWORD':'LOGIN_REJECTED'};
 let email=await accountEmail(name,env,base,fetcher);
 if(creating){
   if(email)return {error:'USERNAME_UNAVAILABLE'};
   email=crypto.randomUUID()+'@login.qynx.invalid';
   const created=await fetcher(new URL('/auth/v1/admin/users',base),{
     method:'POST',headers:authAdminHeaders(env),cache:'no-store',signal:AbortSignal.timeout(10000),
     body:JSON.stringify({email,password:data.password,email_confirm:true,app_metadata:{qynx_username:name}}),
   });
   if(!created.ok){
     if(await accountEmail(name,env,base,fetcher))return {error:'USERNAME_UNAVAILABLE'};
     if(created.status===429)return {error:'RATE_LIMITED'};
     if(created.status===422)return {error:'INVALID_PASSWORD'};
     throw new Error('UPSTREAM');
   }
 }
 if(typeof email!=='string'||!email)return {error:'LOGIN_REJECTED'};
 const signed=await fetcher(new URL('/auth/v1/token?grant_type=password',base),{
   method:'POST',headers:{apikey:env.SUPABASE_PUBLISHABLE_KEY,'Content-Type':'application/json'},
   body:JSON.stringify({email,password:data.password}),cache:'no-store',signal:AbortSignal.timeout(10000),
 });
 if(signed.status===429)return {error:'RATE_LIMITED'};
 if(!signed.ok){
   if(signed.status>=500)throw new Error('UPSTREAM');
   return {error:creating?'SIGN_IN_AFTER_REGISTRATION':'LOGIN_REJECTED'};
 }
 const token=await signed.json();
 if(typeof token.refresh_token!=='string')throw new Error('UPSTREAM');
 return {refreshToken:token.refresh_token};
}

export async function usernameProfile(request,user,env,base,fetcher){
 const name=request.method==='GET'?null:usernameOf((await body(request)).username);
 if(request.method!=='GET'&&!name)return {error:'INVALID_USERNAME'};
 return rpc('qynx_username_profile',{p_user:user,p_username:name},env,base,fetcher);
}

export async function flashcards(request,user,env,base,fetcher){
 if(request.method==='GET')return rpc('qynx_flashcard_action',
   {p_user:user,p_action:'list',p_card:{}},env,base,fetcher);
 const card=await body(request,12000);
 if(!['create','edit','delete','review'].includes(card.action)||
    (card.action!=='create'&&(!UUID.test(card.id??'')||!Number.isSafeInteger(card.revision)||
      card.revision<0||card.revision>2147483647)))return {error:'INVALID_REQUEST'};
 if(['create','edit'].includes(card.action)&&(
   !['step1','step2ck','step3'].includes(card.exam)||
   typeof card.front!=='string'||typeof card.back!=='string'||
   !card.front.trim()||card.front.length>500||!card.back.trim()||card.back.length>2000))
   return {error:'INVALID_REQUEST'};
 if(card.action==='create')card.id=crypto.randomUUID();
 const sanitized={
   id:card.id,
   ...(card.revision!==undefined?{revision:card.revision}:{}),
   ...(card.exam!==undefined?{exam:card.exam}:{}),
   ...(card.front!==undefined?{front:card.front}:{}),
   ...(card.back!==undefined?{back:card.back}:{}),
   ...(typeof card.grade==='string'&&['again','hard','good','easy'].includes(card.grade)?{grade:card.grade}:{}),
 };
 return rpc('qynx_flashcard_action',{p_user:user,p_action:card.action,p_card:sanitized},env,base,fetcher);
}
const recoveryRpc=(user,action,env,base,fetcher,extra={})=>rpc('qynx_recovery_key',{p_user_id:user,p_owner:env.OWNER_USER_ID,p_action:action,...extra},env,base,fetcher);
export async function trialInvitation(request,user,env,base,fetcher){
 const d=request.method==='GET'?{action:'list'}:await body(request);
 if(!['list','issue','decline'].includes(d.action)||(d.action!=='list'&&!UUID.test(d.userId??'')))throw new Error('INVALID_REQUEST');
 const code=d.action==='issue'?secret(16):null;
 const result=await rpc('qynx_trial_invitation',{p_actor:user,p_owner:env.OWNER_USER_ID,p_action:d.action,p_subject:d.userId??null,p_hash:code?await hashSecret('trial',code):null},env,base,fetcher);
 return result.error?result:{...result,...(code?{code}: {})};
}
export async function redeemTrial(request,user,env,base,fetcher){
 const d=await body(request),code=normalizeSecret(d.code,16);
 if(!code)return {error:'INVALID_TRIAL_CODE'};
 return rpc('qynx_redeem_trial',{p_user_id:user,p_hash:await hashSecret('trial',code)},env,base,fetcher);
}
async function verifyPassword(request,user,password,env,base,fetcher){
 if(typeof password!=='string'||password.length<1||password.length>256)return false;
 const r=await fetcher(new URL('/auth/v1/user',base),{headers:{apikey:env.SUPABASE_PUBLISHABLE_KEY,Authorization:request.headers.get('Authorization')},cache:'no-store',signal:AbortSignal.timeout(10000)});
 if(!r.ok)throw new Error('UPSTREAM');const u=await r.json();if(u.id!==user||typeof u.email!=='string')return false;
 const token=await fetcher(new URL('/auth/v1/token?grant_type=password',base),{method:'POST',headers:{apikey:env.SUPABASE_PUBLISHABLE_KEY,'Content-Type':'application/json'},body:JSON.stringify({email:u.email,password}),cache:'no-store',signal:AbortSignal.timeout(10000)});
 if(!token.ok)return false;const t=await token.json();
 if(t.access_token){const out=await fetcher(new URL('/auth/v1/logout?scope=local',base),{method:'POST',headers:{apikey:env.SUPABASE_PUBLISHABLE_KEY,Authorization:'Bearer '+t.access_token},cache:'no-store',signal:AbortSignal.timeout(10000)});if(!out.ok)throw new Error('UPSTREAM');}
 return t.user?.id===user&&typeof t.access_token==='string';
}
export async function recoveryKey(request,user,env,base,fetcher){
 if(request.method==='GET')return recoveryRpc(user,'status',env,base,fetcher);
 const d=await body(request);
 if(d.action==='ack'){
  const key=normalizeSecret(d.key,52);if(!key)return {error:'INVALID_RECOVERY_KEY'};
  return recoveryRpc(user,'ack',env,base,fetcher,{p_hash:await hashSecret('recovery',key)});
 }
 if(d.action!=='issue')throw new Error('INVALID_REQUEST');
 // Authenticate again before replacing the recovery credential.
 const status=await recoveryRpc(user,'status',env,base,fetcher);
 if(status.exempt)return {error:'RECOVERY_UNAVAILABLE'};
 if(!await verifyPassword(request,user,d.password,env,base,fetcher))return {error:'PASSWORD_REJECTED'};
 const key=secret(52),result=await recoveryRpc(user,'issue',env,base,fetcher,{p_hash:await hashSecret('recovery',key)});
 return result.error?result:{ok:true,key};
}
export async function recoverPassword(request,env,base,fetcher){
 const d=await body(request),key=normalizeSecret(d.key,52);
 if(!key)return {error:'INVALID_RECOVERY_KEY'};
 if(typeof d.password!=='string'||d.password.length<12||new TextEncoder().encode(d.password).length>72)return {error:'INVALID_PASSWORD'};
 const name=usernameOf(d.username);
 const email=name?await accountEmail(name,env,base,fetcher):d.email;
 if(typeof email!=='string'||email.length>254||!email.includes('@'))return {error:'INVALID_RECOVERY_KEY'};
 const lease=crypto.randomUUID();
 const claim=await rpc('qynx_claim_recovery',{p_email:email.trim(),p_hash:await hashSecret('recovery',key),p_owner:env.OWNER_USER_ID,p_lease:lease},env,base,fetcher);
 if(claim.error||!UUID.test(claim.userId??''))return {error:'INVALID_RECOVERY_KEY'};
 // Pending recovery blocks MedFlux sessions until completion. An ambiguous failure
 // retains the old key for a retry after five minutes; it never unlocks old JWTs.
 const changed=await fetcher(new URL('/auth/v1/admin/users/'+claim.userId,base),{method:'PUT',headers:{apikey:env.SUPABASE_SECRET_KEY,...(env.SUPABASE_SECRET_KEY.startsWith('eyJ')?{Authorization:'Bearer '+env.SUPABASE_SECRET_KEY}:{}),'Content-Type':'application/json'},body:JSON.stringify({password:d.password}),cache:'no-store',signal:AbortSignal.timeout(10000)});
 if(!changed.ok)throw new Error('UPSTREAM');
 const next=secret(52),result=await recoveryRpc(claim.userId,'finish',env,base,fetcher,{p_hash:await hashSecret('recovery',next),p_lease:lease});
 if(result.error)throw new Error('UPSTREAM');
 return {ok:true,key:next};
}

