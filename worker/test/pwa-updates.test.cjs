const {test}=require('node:test');const assert=require('node:assert/strict');
const vm=require('node:vm');const fs=require('node:fs');
const source=fs.readFileSync(require('node:path').join(__dirname,'../../tools/web-shell/qynx-updates.js'),'utf8');
function fixture({remote='bbbbbbbbbbbbbbbb',fail=false,navigator={}}={}){
 const nodes=[],events={},navigations=[];let calls=0;
 class Node{constructor(tag){this.tag=tag;this.style={};this.events={};nodes.push(this);}setAttribute(){}append(){}remove(){this.removed=true;}addEventListener(name,cb){this.events[name]=cb;}}
 const document={visibilityState:'visible',querySelector:()=>({content:'aaaaaaaaaaaaaaaa'}),createElement:tag=>new Node(tag),body:{append(){}},addEventListener:(name,cb)=>events[name]=cb};
 vm.runInNewContext(source,{document,window:{addEventListener:(name,cb)=>events[name]=cb},location:{href:'https://qynx.test/',replace:url=>navigations.push(url)},fetch:async(url,options)=>{calls++;assert.equal(options.cache,'no-store');assert.equal(options.credentials,'omit');if(fail)throw Error('offline');return {ok:true,json:async()=>({revision:remote})};},navigator,Date,URL,AbortController,setTimeout,clearTimeout,setInterval:()=>0});
 return {nodes,events,navigations,calls:()=>calls};
}
const tick=()=>new Promise(resolve=>setImmediate(resolve));
test('update check waits for first frame and never reloads an active study session',async()=>{
 const f=fixture();assert.equal(f.calls(),0);f.events['flutter-first-frame']();await tick();
 assert.equal(f.calls(),1);assert.equal(f.nodes.some(n=>n.id==='qynx-update-notice'),true);assert.deepEqual(f.navigations,[]);
});
test('only the Update button starts a cache-busted navigation',async()=>{
 const f=fixture();f.events['flutter-first-frame']();await tick();
 f.nodes.find(n=>n.textContent==='Update MedFlux').events.click();await tick();assert.equal(f.navigations.length,1);assert.equal(new URL(f.navigations[0]).searchParams.get('qynx-update'),'bbbbbbbbbbbbbbbb');
});
test('current, malformed and offline releases never show update warnings',async()=>{
 for(const opts of [{remote:'aaaaaaaaaaaaaaaa'},{remote:'invalid'}, {fail:true}]){
 const f=fixture(opts);f.events['flutter-first-frame']();await tick();assert.equal(f.nodes.length,0);assert.equal(f.navigations.length,0);
 }
});
test('Later dismisses the notice without touching the session or navigating',async()=>{
 const f=fixture();f.events['flutter-first-frame']();await tick();f.nodes.find(n=>n.textContent==='Later').events.click();assert.equal(f.nodes.find(n=>n.id==='qynx-update-notice').removed,true);assert.deepEqual(f.navigations,[]);
});

test('Update activates the waiting worker and waits for controller handoff before navigating',async()=>{
 const listeners={},messages=[];let updates=0;
 const registration={update:async()=>{updates++;},waiting:{postMessage:data=>messages.push(data)}};
 const navigator={serviceWorker:{getRegistration:async()=>registration,addEventListener:(name,fn)=>listeners[name]=fn,removeEventListener:name=>delete listeners[name]}};
 const f=fixture({navigator});f.events['flutter-first-frame']();await tick();
 const button=f.nodes.find(n=>n.textContent==='Update MedFlux');const action=button.events.click();await tick();
 assert.equal(button.disabled,true);assert.equal(updates,2);assert.equal(messages[0].revision,'bbbbbbbbbbbbbbbb');assert.deepEqual(f.navigations,[]);
 listeners.controllerchange();await action;assert.equal(f.navigations.length,1);
});
test('failed update remains recoverable without navigating or clearing the session',async()=>{
 const navigator={serviceWorker:{getRegistration:async()=>({update:async()=>{throw Error('offline');}})}};
 const f=fixture({navigator});f.events['flutter-first-frame']();await tick();
 const button=f.nodes.find(n=>n.textContent==='Update MedFlux');await button.events.click();
 assert.equal(button.disabled,false);assert.equal(button.textContent,'Update MedFlux');assert.deepEqual(f.navigations,[]);
});
test('an already-new page can finish the older updater handoff',async()=>{
 const navigator={serviceWorker:{getRegistration:async()=>({waiting:{},update:async()=>{}})}};
 const f=fixture({navigator,remote:'aaaaaaaaaaaaaaaa'});f.events['flutter-first-frame']();await tick();
 assert.equal(f.nodes.some(n=>n.id==='qynx-update-notice'),true);
});
