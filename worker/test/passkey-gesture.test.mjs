import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';
const src=readFileSync(new URL('../../tools/qynx-passkeys.js',import.meta.url),'utf8');
function fixture(ios=false) {
 const nodes=[];let calls=0;
 class Node {
  constructor(tag){this.tag=tag;this.style={};this.events={};nodes.push(this);}
  setAttribute(){} append(){} showModal(){this.visible=true;} close(){this.visible=false;}
  remove(){this.removed=true;} focus(){}
  addEventListener(name,handler){this.events[name]=handler;}
 }
 const document={createElement:tag=>new Node(tag),body:{append(){}}};
 const window={isSecureContext:true,PublicKeyCredential:function(){}};window.top=window;
 const bytes=new Uint8Array([1,2,3]);
 const navigator={userAgent:ios?'iPhone':'',userActivation:{isActive:ios},credentials:{create:async()=>{
  calls++;return {id:'AQID',rawId:bytes.buffer,type:'public-key',getClientExtensionResults:()=>({}),response:{clientDataJSON:bytes.buffer,attestationObject:bytes.buffer,getTransports:()=>['internal']}};
 }}};
 vm.runInNewContext(src,{window,navigator,document,Uint8Array,atob,btoa,JSON,Error,Promise,setTimeout,clearTimeout});
 return {bridge:window.qynxPasskeys,nodes,calls:()=>calls};
}
const options=JSON.stringify({challenge:'AQID',rp:{id:'example.test'},user:{id:'AQID'}});
test('Safari waits for a fresh explicit tap before opening the native passkey dialog',async()=>{
 const f=fixture();const pending=f.bridge.create(options);
 assert.equal(f.calls(),0);
 const dialog=f.nodes.find(n=>n.tag==='dialog');assert.equal(dialog.visible,true);
 f.nodes.find(n=>n.textContent==='Continue with Face ID / passkey').events.click();
 assert.equal(f.calls(),1);
 assert.equal(JSON.parse(await pending).id,'AQID');assert.equal(dialog.removed,true);
});
test('cancelling the confirmation never creates a credential',async()=>{
 const f=fixture();const pending=f.bridge.create(options);
 f.nodes.find(n=>n.textContent==='Cancel').events.click();
 await assert.rejects(pending,/cancelled/);assert.equal(f.calls(),0);
});

test('iPhone requires a direct tap even with stale active gesture state',async()=>{
 const f=fixture(true);const pending=f.bridge.create(options);
 assert.equal(f.calls(),0);
 f.nodes.find(n=>n.textContent==='Continue with Face ID / passkey').events.click();
 assert.equal(JSON.parse(await pending).id,'AQID');assert.equal(f.calls(),1);
});
