const {test}=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
function harness({put=()=>Promise.resolve(),openFail=false,fetchImpl=async()=>({ok:true,type:'basic',headers:new Headers(),clone(){return this;}})}={}) {
 const events={},puts=[];
 const cache={match:async()=>undefined,put:(...args)=>{puts.push(args);return put(...args);},addAll:async()=>{throw new Error('offline icon');}};
 const self={registration:{active:{}},location:{origin:'https://qynx.test'},addEventListener:(name,cb)=>{events[name]=cb;},skipWaiting(){},clients:{matchAll:async()=>[],claim:async()=>{}}};
 vm.runInNewContext(fs.readFileSync(require('node:path').join(__dirname,'../../tools/web-shell/qynx-sw.js'),'utf8').replaceAll('__QYNX_RELEASE__','cccccccccccccccc'),{self,importScripts(){},URL,Promise,caches:{open:async()=>{if(openFail)throw new Error('quota');return cache;},keys:async()=>[],delete:async()=>true,match:async()=>undefined},fetch:fetchImpl});
 return {events,puts,fetch(path,headers={}) { let response;const waits=[];events.fetch({request:{method:'GET',url:'https://qynx.test'+path,headers:new Headers(headers)},respondWith:p=>{response=p;},waitUntil:p=>waits.push(p)});return {response,waits};}};
}
test('runtime is delivered while its disk write is still pending',async()=>{
 let finish;const h=harness({put:()=>new Promise(r=>{finish=r;})});
 const e=h.fetch('/canvaskit/canvaskit.wasm');
 assert.equal((await e.response).ok,true);assert.equal(h.puts.length,1);
 let saved=false;e.waits[0].then(()=>{saved=true;});await Promise.resolve();assert.equal(saved,false);
 finish();await e.waits[0];
});
test('cache quota/read/write failures do not break successful network responses',async()=>{
 for(const options of [{openFail:true},{put:()=>Promise.reject(new Error('quota'))}]) {
  const e=harness(options).fetch('/main.dart.js?v=perf6-20261031');assert.equal((await e.response).ok,true);await Promise.all(e.waits);
 }
});
test('authenticated requests, media, API routes and range requests are never shell-cached',()=>{
 const h=harness();for(const [path,headers] of [['/main.dart.js?v=x',{Authorization:'Bearer fake'}],['/__qynx_media/handle',{}],['/v1/blocks',{}],['/canvaskit/canvaskit.wasm',{Range:'bytes=0-10'}]])assert.equal(h.fetch(path,headers).response,undefined);
});
test('responses marked no-store are not written to public caches',async()=>{
 const h=harness({fetchImpl:async()=>({ok:true,type:'basic',headers:new Headers({'Cache-Control':'no-store'}),clone(){throw new Error('must not clone');}})});
 const e=h.fetch('/main.dart.js?v=x');await e.response;await Promise.all(e.waits);assert.equal(h.puts.length,0);
});
test('missing shell resources do not prevent service-worker installation',async()=>{
 const h=harness();let work;h.events.install({waitUntil:p=>{work=p;}});await work;
});
