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
test('case 7215 shows clinical history and only the current item prompt',async()=>{
 const first={id:parent,parentQuestionId:parent,stemHtml:'<p>The following vignette applies to the next 2 items.</p><p>A shared clinical history.</p><table><tr><td>Hemoglobin</td><td>9.7</td></tr></table><p><strong>Item 1 of 2</strong></p><p>Histopathologic examination of the spleen?</p>',choices:[{id:1,html:'PREVIOUS ANSWER'}]};
 const second=await withCaseContext({id:child,parentQuestionId:parent,stemHtml:'<p>Item 2 of 2</p><p>After initial stabilization, which peptide decreases portal pressure?</p>',choices:[{id:9,html:'CURRENT ANSWER'}]},async()=>first);
 assert.match(second.stemHtml,/Shared clinical history/);assert.match(second.stemHtml,/Hemoglobin/);
 assert.match(second.stemHtml,/After initial stabilization/);assert(!second.stemHtml.includes('Item 1 of 2'));
 assert(!second.stemHtml.includes('Histopathologic'));assert(!second.stemHtml.includes('next 2'));
 assert.deepEqual(second.choices,[{id:9,html:'CURRENT ANSWER'}]);
});
