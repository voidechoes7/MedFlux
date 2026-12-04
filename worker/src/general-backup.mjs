const digest=async value=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(value))),b=>b.toString(16).padStart(2,'0')).join('');
const random=()=>Array.from(crypto.getRandomValues(new Uint8Array(32)),b=>b.toString(16).padStart(2,'0')).join('');
export async function smallBody(request){
 const reader=request.body?.getReader();if(!reader)throw new Error('INVALID_REQUEST');
 let text='',size=0;const decoder=new TextDecoder();
 while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>512){await reader.cancel();throw new Error('INVALID_REQUEST');}text+=decoder.decode(value,{stream:true});}
 text+=decoder.decode();try{return JSON.parse(text);}catch{throw new Error('INVALID_REQUEST');}
}

async function rpc(name,data,env,base,fetcher){
 const response=await fetcher(new URL('/rest/v1/rpc/'+name,base),{method:'POST',headers:{apikey:env.SUPABASE_SECRET_KEY,'Content-Type':'application/json'},body:JSON.stringify(data),cache:'no-store'});
 if(!response.ok) throw new Error('BACKUP_UNAVAILABLE');return response.json();
}
export function recentMfa(request,now=Date.now()){
 try{
  const claims=JSON.parse(atob(request.headers.get('Authorization').slice(7).split('.')[1].replace(/-/g,'+').replace(/_/g,'/')));
  return claims.aal==='aal2'&&Array.isArray(claims.amr)&&claims.amr.some(a=>['totp','mfa/totp'].includes(a.method)&&Number.isInteger(a.timestamp)&&a.timestamp*1000<=now+30000&&a.timestamp*1000>=now-600000);
 }catch{return false;}
}
export async function generalBackup(request,userId,env,base,fetcher){
 let action='status';
 if(request.method==='POST'){
  const data=await smallBody(request);
  action=data?.action;
  if(!['create','pair','revoke'].includes(action)||data?.confirmation!=='OWNER_BACKUP')throw new Error('INVALID_REQUEST');
  if(!recentMfa(request))return {error:'MFA_REVERIFY_REQUIRED'};
 }
 const code=action==='pair'?random():null;
 const data=await rpc('qynx_general_backup',{p_actor:userId,p_owner:env.OWNER_USER_ID,p_action:action,p_pair_hash:code?await digest(code):null},env,base,fetcher);
 return code&&!data.error?{...data,pairingCode:code}:data;
}
export async function computerBackup(request,path,env,base,fetcher){
 if(request.method!=='POST')return {error:'METHOD_NOT_ALLOWED'};
 const data=await smallBody(request);
 if(path==='/v1/backups/pair'){
  if(!/^[a-f0-9]{64}$/.test(data?.code??''))return {error:'UNAUTHORIZED'};
  const token=random();
  const result=await rpc('qynx_backup_collect',{p_code_hash:await digest(data.code),p_token_hash:null,p_new_token_hash:await digest(token)},env,base,fetcher);
  return result.error?result:{...result,token};
 }
 const token=request.headers.get('X-Qynx-Backup-Token')??'';
 if(!/^[a-f0-9]{64}$/.test(token))return {error:'UNAUTHORIZED'};
 return rpc('qynx_backup_collect',{p_code_hash:null,p_token_hash:await digest(token),p_new_token_hash:null},env,base,fetcher);
}

