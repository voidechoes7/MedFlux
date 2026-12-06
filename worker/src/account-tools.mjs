const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX=12*1024*1024;
export function currentSessionId(request){
  const token=request.headers.get('Authorization').slice(7);
  return JSON.parse(atob(token.split('.')[1].replace(/-/g,'+').replace(/_/g,'/'))).session_id;
}
async function body(request,max=2048){
  if(Number(request.headers.get('content-length')||0)>max) throw new Error('INVALID_REQUEST');
  const reader=request.body?.getReader();if(!reader) throw new Error('INVALID_REQUEST');
  const chunks=[];let length=0;
  while(true){const {done,value}=await reader.read();if(done) break;length+=value.length;
    if(length>max){await reader.cancel();throw new Error('INVALID_REQUEST');}chunks.push(value);}
  const all=new Uint8Array(length);let offset=0;for(const chunk of chunks){all.set(chunk,offset);offset+=chunk.length;}
  const value=JSON.parse(new TextDecoder().decode(all));
  if(!value||Array.isArray(value)||typeof value!=='object') throw new Error('INVALID_REQUEST');return value;
}
async function rpc(name,data,env,base,fetcher){
  const r=await fetcher(new URL('/rest/v1/rpc/'+name,base),{method:'POST',headers:{apikey:env.SUPABASE_SECRET_KEY,'Content-Type':'application/json'},body:JSON.stringify(data),cache:'no-store'});
  if(!r.ok) throw new Error('UPSTREAM');return r.json();
}
const platform=request=>['android','windows','ios','macos','linux','web'].includes(request.headers.get('X-Qynx-Platform'))?request.headers.get('X-Qynx-Platform'):'unknown';
export async function accountProfile(request,userId,env,base,fetcher){
  let values={};
  if(request.method==='POST'){
    values=await body(request);
    if(typeof values.displayName!=='string'||!values.displayName.trim()||[...values.displayName.trim()].length>60||/[\x00-\x1f\x7f]/.test(values.displayName)
      ||!['step1','step2ck','step3'].includes(values.examGoal)) throw new Error('INVALID_REQUEST');
  }
  // Register only a generic OS label, not a fingerprint or IP address.
  await rpc('qynx_sessions',{p_user_id:userId,p_current:currentSessionId(request),p_platform:platform(request)},env,base,fetcher);
  const data=await rpc('qynx_profile',{p_user_id:userId,p_name:values.displayName?.trim()??null,p_exam:values.examGoal??null},env,base,fetcher);
  if(data.error) throw new Error('INVALID_REQUEST');
  const p=data.profile;
  return {profile:p?{displayName:p.displayName,examGoal:p.examGoal}:null};
}
export async function accountSessions(request,userId,env,base,fetcher){
  const data=request.method==='POST'?await body(request):{action:'list'};
  if(!['list','revoke','others','all'].includes(data.action)||
    (data.action==='revoke'&&!UUID.test(data.sessionId??''))||
    (data.action!=='list'&&data.confirmation!=='SIGN_OUT')) throw new Error('INVALID_REQUEST');
  const result=await rpc('qynx_sessions',{p_user_id:userId,p_current:currentSessionId(request),p_platform:platform(request),p_action:data.action,p_target:data.action==='revoke'?data.sessionId:null},env,base,fetcher);
  if(result.error) return result;
  if(data.action!=='list') return {ok:result.ok===true,currentClosed:result.currentClosed===true};
  return {sessions:(result.sessions??[]).map(s=>({id:s.id,current:s.current===true,platform:s.platform,createdAt:s.createdAt,lastSeen:s.lastSeen}))};
}
const b64=bytes=>{let s='';for(let i=0;i<bytes.length;i+=8192)s+=String.fromCharCode(...bytes.subarray(i,i+8192));return btoa(s);};
const un64=s=>{if(typeof s!=='string'||s.length>MAX||!/^[A-Za-z0-9+/]*={0,2}$/.test(s))throw new Error('INVALID_BACKUP');return Uint8Array.from(atob(s),c=>c.charCodeAt(0));};
async function key(password,salt){
  if(typeof password!=='string'||password.length<20||password.length>256)throw new Error('INVALID_PASSPHRASE');
  const material=await crypto.subtle.importKey('raw',new TextEncoder().encode(password),'PBKDF2',false,['deriveKey']);
  return crypto.subtle.deriveKey({name:'PBKDF2',hash:'SHA-256',salt,iterations:100000},material,{name:'AES-GCM',length:256},false,['encrypt','decrypt']);
}
export async function encryptBackup(payload,password){
  const salt=crypto.getRandomValues(new Uint8Array(16)),iv=crypto.getRandomValues(new Uint8Array(12));
  const data=new TextEncoder().encode(JSON.stringify(payload));if(data.length>8*1024*1024)throw new Error('BACKUP_TOO_LARGE');
  const ciphertext=await crypto.subtle.encrypt({name:'AES-GCM',iv,additionalData:new TextEncoder().encode('QYNX-PROGRESS-1')},await key(password,salt),data);
  return {format:'qynx-encrypted-progress',version:1,kdf:'PBKDF2-SHA256',iterations:100000,cipher:'AES-256-GCM',salt:b64(salt),iv:b64(iv),ciphertext:b64(new Uint8Array(ciphertext))};
}
export async function decryptBackup(data,password){
  if(data?.format!=='qynx-encrypted-progress'||data.version!==1||data.kdf!=='PBKDF2-SHA256'||data.iterations!==100000||data.cipher!=='AES-256-GCM') throw new Error('INVALID_BACKUP');
  const salt=un64(data.salt),iv=un64(data.iv),cipher=un64(data.ciphertext);
  if(salt.length!==16||iv.length!==12||cipher.length>8*1024*1024+16)throw new Error('INVALID_BACKUP');
  try{
    const clear=await crypto.subtle.decrypt({name:'AES-GCM',iv,additionalData:new TextEncoder().encode('QYNX-PROGRESS-1')},await key(password,salt),cipher);
    return JSON.parse(new TextDecoder().decode(clear));
  }catch{throw new Error('INVALID_BACKUP');}
}
export async function ownerRecovery(request,userId,subject,env,base,fetcher){
  const data=await body(request,MAX);
  if(!['list','capture','export','restore'].includes(data.action))throw new Error('INVALID_REQUEST');
  if(data.checkpointId!=null&&!UUID.test(data.checkpointId))throw new Error('INVALID_REQUEST');
  let payload=null;
  if(data.action==='restore'){
    if(data.confirmation!=='RESTORE_PROGRESS'||(Boolean(data.checkpointId)===Boolean(data.backup))) throw new Error('INVALID_REQUEST');
    if(data.backup){payload=await decryptBackup(data.backup,data.passphrase);if(payload.userId!==subject)throw new Error('INVALID_BACKUP');}
  }
  const result=await rpc('qynx_owner_recovery',{p_actor:userId,p_owner:env.OWNER_USER_ID,p_subject:subject,p_action:data.action,p_checkpoint:data.checkpointId??null,p_payload:payload},env,base,fetcher);
  if(result.error)return result;
  if(data.action==='export')return {backup:await encryptBackup(result.backup,data.passphrase),filename:'MedFlux-progress-'+subject.slice(0,8)+'.qynxbackup'};
  return result;
}
export async function checkpointAfterAnswer(userId,reason,env,base,fetcher){
  try{await rpc('qynx_checkpoint_if_due',{p_user_id:userId,p_reason:reason},env,base,fetcher);}
  catch{console.warn('MedFlux progress checkpoint deferred');}
}
