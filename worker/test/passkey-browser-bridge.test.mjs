import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';
const src=readFileSync(new URL('../../tools/qynx-passkeys.js',import.meta.url),'utf8');
test('browser passkey bridge converts credential bytes without tokens or private-key export',async()=>{
 const bytes=new Uint8Array([1,2,3]);let operation;
 const credential={id:'AQID',rawId:bytes.buffer,type:'public-key',getClientExtensionResults:()=>({}),response:{clientDataJSON:bytes.buffer,attestationObject:bytes.buffer,getTransports:()=>['internal']}};
 const window={isSecureContext:true,PublicKeyCredential:function(){}};window.top=window;
 const navigator={credentials:{create:async ({publicKey})=>{operation=publicKey;return credential;},get:async()=>{throw Error('cancelled');}}};
 vm.runInNewContext(src,{window,navigator,Uint8Array,atob,btoa,JSON,Error});
 assert.equal(window.qynxPasskeys.supported(),true);
 const json=await window.qynxPasskeys.create(JSON.stringify({challenge:'AQID',rp:{id:'example.test'},user:{id:'AQID'},excludeCredentials:[{id:'AQID',type:'public-key'}]}));
 assert.deepEqual(Array.from(operation.challenge),[1,2,3]);assert.deepEqual(Array.from(operation.user.id),[1,2,3]);
 assert.deepEqual(Array.from(operation.excludeCredentials[0].id),[1,2,3]);
 const out=JSON.parse(json);assert.equal(out.response.attestationObject,'AQID');assert.equal(out.rawId,'AQID');
 assert.equal(Object.hasOwn(out,'privateKey'),false);assert.equal(Object.hasOwn(out,'token'),false);
 await assert.rejects(window.qynxPasskeys.get(JSON.stringify({challenge:'AQID'})),/cancelled/);
});
