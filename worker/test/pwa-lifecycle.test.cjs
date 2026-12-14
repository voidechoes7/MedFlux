const {test}=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const source=fs.readFileSync(require('node:path').join(__dirname,'../../tools/web-shell/qynx-sw.js'),'utf8').replaceAll('__QYNX_RELEASE__','cccccccccccccccc');
const revision=/qynx-shell-([a-f0-9]{16})/.exec(source)[1];
function fixture({active=true,clients=[{url:'https://qynx.test/'}],offline=false}={}) {
  const handlers={},deleted=[],opened=[],network=[];let skips=0,claims=0;
  const cachesByName=new Map();
  const caches={open:async name=>{
    opened.push(name);
    if(!cachesByName.has(name))cachesByName.set(name,new Map());
    const entries=cachesByName.get(name);
    return {match:async r=>entries.get(r.url||r),put:async(r,v)=>entries.set(r.url||r,v),
      addAll:async paths=>{for(const path of paths)entries.set('https://qynx.test'+path,new Response('cached:'+path));}};
  },keys:async()=>['qynx-shell-aaaaaaaaaaaaaaaa','qynx-shell-'+revision],delete:async name=>deleted.push(name)};
  const self={location:{origin:'https://qynx.test'},registration:{active:active?{}:null},clients:{matchAll:async()=>clients,claim:async()=>claims++},skipWaiting:async()=>skips++,addEventListener:(name,fn)=>handlers[name]=fn};
  vm.runInNewContext(source,{self,URL,caches,importScripts(){},fetch:async(r,options)=>{
    network.push({url:r.url,options});if(offline)throw Error('offline');
    return new Response('network:'+r.url,{headers:{'Content-Type':'text/javascript'}});
  },Promise});
  return {handlers,deleted,opened,network,cachesByName,skips:()=>skips,claims:()=>claims,
    async event(name,data={}) {const waits=[];handlers[name]({...data,waitUntil:p=>waits.push(p)});await Promise.all(waits);},
    async fetch(path) {let response;const waits=[];handlers.fetch({request:{method:'GET',url:'https://qynx.test'+path,headers:new Headers()},respondWith:p=>response=p,waitUntil:p=>waits.push(p)});const result=await response;await Promise.all(waits);return result;}};
}
test('an upgrade waits while first installation activates immediately',async()=>{
 const upgrade=fixture();await upgrade.event('install');assert.equal(upgrade.skips(),0);
 const first=fixture({active:false});await first.event('install');assert.equal(first.skips(),1);
});
test('activation preserves caches while any installed app or tab is still open',async()=>{
 const f=fixture();await f.event('activate');assert.deepEqual(f.deleted,[]);assert.equal(f.claims(),1);
 const closed=fixture({clients:[]});await closed.event('activate');assert.deepEqual(closed.deleted,['qynx-shell-aaaaaaaaaaaaaaaa']);
});
test('only same-origin approval for the waiting release activates it',async()=>{
 const f=fixture();for(const [origin,rev] of [['https://evil.test',revision],['https://qynx.test','aaaaaaaaaaaaaaaa']])
 await f.event('message',{source:{url:origin+'/'},data:{type:'qynx-activate-update',revision:rev}});
 assert.equal(f.skips(),0);
 await f.event('message',{source:{url:'https://qynx.test/'},data:{type:'qynx-activate-update',revision}});assert.equal(f.skips(),1);
});
test('an old client request reads its own cache under a newer worker',async()=>{
 const f=fixture();const old='aaaaaaaaaaaaaaaa',path='/main.dart.js?v='+old;
 f.cachesByName.set('qynx-shell-'+old,new Map([['https://qynx.test'+path,new Response('old code')]]));
 assert.equal(await (await f.fetch(path)).text(),'old code');assert.equal(f.network.length,0);
 await f.fetch('/qynx-builds/'+old+'/assets/AssetManifest.bin');assert.equal(f.opened.at(-1),'qynx-shell-'+old);
});
test('Home Screen navigations bypass HTTP cache, including update query strings',async()=>{
 const f=fixture();await f.fetch('/?qynx-update='+revision);assert.equal(f.network[0].options.cache,'no-store');
});
test('an installed shell opens the public app and renderer without private data after losing connectivity',async()=>{
 const f=fixture({active:false,offline:true});
 await f.event('install');
 for(const path of ['/', '/canvaskit/chromium/canvaskit.wasm',
   '/qynx-builds/'+revision+'/main.dart.js?v='+revision,
   '/qynx-builds/'+revision+'/assets/AssetManifest.bin',
   '/qynx-builds/'+revision+'/assets/assets/branding/medflux_icon.jpg']) {
   assert.equal(await (await f.fetch(path)).text(),'cached:'+path);
 }
 for(const path of ['/v1/blocks','/v1/reading/catalog','/v1/reading/a123']) {
   assert.equal(await f.fetch(path),undefined);
 }
 for(const entries of f.cachesByName.values())
   for(const url of entries.keys()) assert.doesNotMatch(url,/assets\/study|\.mfl|\/v1\//);
 assert.deepEqual(f.network.map(({url})=>url),['https://qynx.test/']);
});
