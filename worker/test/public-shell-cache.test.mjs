import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const shell=readFileSync(new URL('../../tools/qynx-shell-worker.js',import.meta.url),'utf8');
function fixture({slowWrite=false,rejectWrite=false,slowRead=false,stalledNetwork=false}={}) {
 const listeners={},store=new Map(),background=[];let requests=0;
 const response={ok:true,type:'basic',clone(){return this;}};
 const cache={match:request=>slowRead?new Promise(()=>{}):Promise.resolve(store.get(request.url)),
  put:async(request,r)=>{if(slowWrite)await new Promise(()=>{});if(rejectWrite)throw Error('QuotaExceededError');store.set(request.url,r);}};
 const context={self:{location:{origin:'https://app.test'},addEventListener:(type,fn)=>listeners[type]=fn,
  skipWaiting:async()=>{},clients:{claim:async()=>{}}},URL,Promise,setTimeout,clearTimeout,AbortController,
  caches:{open:async()=>cache,keys:async()=>[],delete:async()=>true},fetch:async()=>{requests++;if(stalledNetwork)await new Promise(()=>{});return response;}};
 vm.runInNewContext(shell,context);
 return {get requests(){return requests;},store,background,response,request(path,headers={}){let out;
  listeners.fetch({request:new Request('https://app.test'+path,{headers}),respondWith:r=>out=r,waitUntil:p=>{background.push(p);}});return out;}};
}
const path='/main.dart.js?v=0123456789abcdef';
async function promptly(promise){let timer;try{return await Promise.race([promise,new Promise((_,reject)=>{timer=setTimeout(()=>reject(Error('response waited for cache write')),100);})]);}finally{clearTimeout(timer);}}
test('public runtime reuses cached code and engine; private/authorization requests are never intercepted',async()=>{
 const f=fixture();await f.request(path);await Promise.all(f.background);await f.request(path);assert.equal(f.requests,1);
 for(const p of ['/canvaskit/canvaskit.wasm','/canvaskit/chromium/canvaskit.wasm','/flutter_bootstrap.js?v=0123456789abcdef']){
  assert.ok(f.request(p));
 }
 for(const p of ['/v1/blocks','/__qynx_media/handle','/private/v1/questions/123.json','/DB.db','/main.dart.js','/assets/secret.json','/?access_token=secret'])assert.equal(f.request(p),undefined,p);
 assert.equal(f.request(path,{Authorization:'Bearer synthetic'}),undefined);
});
test('slow cache writes do not delay the streaming response',async()=>{
 const f=fixture({slowWrite:true});assert.equal(await promptly(f.request(path)),f.response);
});
test('full storage cannot turn a successful network response into a failed app load',async()=>{
 const f=fixture({rejectWrite:true});assert.equal(await f.request(path),f.response);await Promise.all(f.background);
});
test('cached shell responds immediately while revalidation network is stalled',async()=>{
 const f=fixture({stalledNetwork:true});f.store.set('https://app.test/',f.response);assert.equal(await promptly(f.request('/')),f.response);
});
test('stalled CacheStorage lookup falls back to networking within a bounded interval',async()=>{
 const f=fixture({slowRead:true});const start=Date.now();assert.equal(await f.request(path),f.response);assert.ok(Date.now()-start<1200);assert.equal(f.requests,1);
});
