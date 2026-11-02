import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const shell=readFileSync(new URL('../../tools/web-shell/qynx-sw.js',import.meta.url),'utf8');
function fixture(){
 const listeners={},store=new Map();let requests=0;
 const cache={match:async request=>store.get(request.url),put:async(request,response)=>store.set(request.url,response),addAll:async()=>{}};
 const context={importScripts(){},Headers,self:{location:{origin:'https://app.test'},addEventListener:(type,fn)=>listeners[type]=fn},URL,Promise,
  caches:{open:async()=>cache,keys:async()=>[],match:async()=>undefined},fetch:async request=>{requests++;return {ok:true,type:'basic',headers:new Headers(),clone(){return this;}}}};
 vm.runInNewContext(shell,context);
 return {get requests(){return requests;},store,async request(path,headers={}){let response;const waits=[];
  listeners.fetch({request:new Request('https://app.test'+path,{headers}),respondWith:r=>response=r,waitUntil:p=>waits.push(p)});
  if(response)await response;await Promise.all(waits);return !!response;}};
}
test('public compiled shell is reused without caching questions, media, tokens or arbitrary files',async()=>{
 const f=fixture();assert.equal(await f.request('/main.dart.js?v=releasehash'),true);
 assert.equal(await f.request('/main.dart.js?v=releasehash'),true);assert.equal(f.requests,1);
 for(const p of ['/v1/blocks','/__qynx_media/handle','/private/v1/questions/123.json','/DB.db','/main.dart.js','/assets/secret.json'])
  assert.equal(await f.request(p),false,p);
 assert.equal(await f.request('/main.dart.js?v=releasehash',{Authorization:'Bearer synthetic'}),false);
 assert.equal(f.store.size,1);
});

