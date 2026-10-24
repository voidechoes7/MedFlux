import test from 'node:test';import assert from 'node:assert/strict';import {withCaseContext} from '../src/case-context.mjs';
const parent='11111111-1111-4111-8111-111111111111',child='22222222-2222-4222-8222-222222222222';
test('dependent case gets preceding clinical stem without preceding solution or choices',async()=>{
 const q=await withCaseContext({id:child,parentQuestionId:parent,stemHtml:'SECOND',choices:[],media:[]},async()=>({id:parent,stemHtml:'FIRST',choices:[{html:'SECRET CHOICE'}],explanationHtml:'SECRET EXPLANATION',media:[]}));
 assert(q.stemHtml.indexOf('FIRST')<q.stemHtml.indexOf('SECOND'));assert(!JSON.stringify(q).includes('SECRET'));
});
test('cyclic or unavailable case context fails closed',async()=>{
 await assert.rejects(()=>withCaseContext({id:child,parentQuestionId:parent},async()=>({id:parent,parentQuestionId:child})),/Invalid case/);
 await assert.rejects(()=>withCaseContext({id:child,parentQuestionId:parent},async()=>null),/unavailable/);
});
test('self-parent first-item markers terminate cases 7214/7215 without losing context',async()=>{
 const first={id:parent,parentQuestionId:parent,stemHtml:'CLINICAL HISTORY',choices:[{html:'SECRET'}],explanationHtml:'SECRET'};
 assert.equal(await withCaseContext(first,()=>assert.fail('root must not load itself')),first);
 let calls=0;
 const second=await withCaseContext({id:child,parentQuestionId:parent,stemHtml:'FOLLOW UP'},async()=>{calls++;return first;});
 assert.equal(calls,1);assert.match(second.stemHtml,/CLINICAL HISTORY.*FOLLOW UP/s);
 assert(!JSON.stringify(second).includes('SECRET'));
});
