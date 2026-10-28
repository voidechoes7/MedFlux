import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';
import {webcrypto} from 'node:crypto';
function fixture(){
 const events={},calls=[];
 const context={URL,Headers,Response,Date,crypto:webcrypto,Map,self:{location:{origin:'https://qynx-iphone-preview.isa007.chatgpt.site'},addEventListener:(name,fn)=>events[name]=fn},fetch:async(url,options)=>{calls.push({url,options});return new Response(new Uint8Array([1,2,3]),{status:206,headers:{'Content-Type':'video/mp4','Content-Range':'bytes 0-2/3','Accept-Ranges':'bytes'}});}};
 vm.runInNewContext(readFileSync(new URL('../../tools/qynx-media-worker.js',import.meta.url),'utf8'),context);
 const client={id:'tab-1',url:context.self.location.origin+'/'};
 let path;
 const open=(url='https://qynx-medical-qbank.voidrunner-812.workers.dev/v1/blocks/11111111-1111-4111-8111-111111111111/items/0/media/22222222-2222-4222-8222-222222222222')=>{events.message({source:client,data:{type:'qynx-media-open',url,token:'private-token'},ports:[{postMessage:d=>path=d.url}]});return path;};
 const get=async(id='tab-1')=>{let result;events.fetch({clientId:id,request:new Request(context.self.location.origin+path,{headers:{Range:'bytes=0-2'}}),respondWith:r=>result=r});return result;};
 return{events,calls,client,open,get};
}
test('web media proxies authorized ranges without token URLs or caches',async()=>{const f=fixture();const path=f.open();assert(!path.includes('private-token'));const r=await f.get();assert.equal(r.status,206);assert.equal(r.headers.get('Content-Range'),'bytes 0-2/3');assert.equal(r.headers.get('Cache-Control'),'no-store');assert.deepEqual([...new Uint8Array(await r.arrayBuffer())],[1,2,3]);assert.equal(f.calls[0].options.headers.Authorization,'Bearer private-token');assert.equal(f.calls[0].options.headers.Range,'bytes=0-2');assert.equal(f.calls[0].options.credentials,'omit');});
test('other tabs and revoked handles cannot replay media',async()=>{const f=fixture(),path=f.open();assert.equal((await f.get('other-tab')).status,403);assert.equal(f.calls.length,0);f.events.message({source:f.client,data:{type:'qynx-media-close',path}});assert.equal((await f.get()).status,403);assert.equal(f.calls.length,0);});
test('only fixed Worker media routes can be registered',()=>{const f=fixture();assert.equal(f.open('https://evil.invalid/video'),undefined);assert.equal(f.open('https://qynx-medical-qbank.voidrunner-812.workers.dev/v1/admin/users'),undefined);});
