import {test} from 'node:test';
import assert from 'node:assert/strict';
import {handle} from '../src/index.mjs';
const origin='https://qynx-iphone-preview.isa007.chatgpt.site';
test('PWA preflight allows only its exact origin and supported headers',async()=>{
 const result=await handle(new Request('https://worker.invalid/v1/me',{method:'OPTIONS',headers:{Origin:origin,'Access-Control-Request-Method':'GET','Access-Control-Request-Headers':'authorization,x-qynx-platform'}}),{});
 assert.equal(result.status,204);assert.equal(result.headers.get('Access-Control-Allow-Origin'),origin);
 for(const other of ['null','https://evil.invalid',origin+'.evil.invalid']){
  assert.equal((await handle(new Request('https://worker.invalid/v1/me',{headers:{Origin:other}}),{})).status,403);
 }
});
test('CORS does not turn authentication errors into authorization',async()=>{
 const result=await handle(new Request('https://worker.invalid/v1/me',{headers:{Origin:origin}}),{});
 assert.notEqual(result.status,200);assert.equal(result.headers.get('Access-Control-Allow-Origin'),origin);
 assert.equal(result.headers.get('Cache-Control'),'no-store');
});
