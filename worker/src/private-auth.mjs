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
async function body(request){
 const reader=request.body?.getReader();if(!reader)throw new Error('INVALID_REQUEST');
 const chunks=[];let n=0;
 while(true){const {done,value}=await reader.read();if(done)break;n+=value.length;if(n>4096){await reader.cancel();throw new Error('INVALID_REQUEST');}chunks.push(value);}
 const bytes=new Uint8Array(n);let offset=0;for(const c of chunks){bytes.set(c,offset);offset+=c.length;}
 let data;try{data=JSON.parse(new TextDecoder().decode(bytes));}catch{throw new Error('INVALID_REQUEST');}
 if(!data||Array.isArray(data)||typeof data!=='object')throw new Error('INVALID_REQUEST');return data;
}
async function rpc(name,data,env,base,fetcher){
 const r=await fetcher(new URL('/rest/v1/rpc/'+name,base),{method:'POST',headers:{apikey:env.SUPABASE_SECRET_KEY,'Content-Type':'application/json'},body:JSON.stringify(data),cache:'no-store',signal:AbortSignal.timeout(10000)});
 if(!r.ok)throw new Error('UPSTREAM');return r.json();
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
 if(typeof d.email!=='string'||d.email.length>254||!d.email.includes('@')||!key)return {error:'INVALID_RECOVERY_KEY'};
 if(typeof d.password!=='string'||d.password.length<12||new TextEncoder().encode(d.password).length>72)return {error:'INVALID_PASSWORD'};
 const lease=crypto.randomUUID();
 const claim=await rpc('qynx_claim_recovery',{p_email:d.email.trim(),p_hash:await hashSecret('recovery',key),p_owner:env.OWNER_USER_ID,p_lease:lease},env,base,fetcher);
 if(claim.error||!UUID.test(claim.userId??''))return {error:'INVALID_RECOVERY_KEY'};
 // Pending recovery blocks QYNX sessions until completion. An ambiguous failure
 // retains the old key for a retry after five minutes; it never unlocks old JWTs.
 const changed=await fetcher(new URL('/auth/v1/admin/users/'+claim.userId,base),{method:'PUT',headers:{apikey:env.SUPABASE_SECRET_KEY,...(env.SUPABASE_SECRET_KEY.startsWith('eyJ')?{Authorization:'Bearer '+env.SUPABASE_SECRET_KEY}:{}),'Content-Type':'application/json'},body:JSON.stringify({password:d.password}),cache:'no-store',signal:AbortSignal.timeout(10000)});
 if(!changed.ok)throw new Error('UPSTREAM');
 const next=secret(52),result=await recoveryRpc(claim.userId,'finish',env,base,fetcher,{p_hash:await hashSecret('recovery',next),p_lease:lease});
 if(result.error)throw new Error('UPSTREAM');
 return {ok:true,key:next};
}
