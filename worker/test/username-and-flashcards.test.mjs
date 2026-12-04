import {test} from 'node:test';
import assert from 'node:assert/strict';
import {usernameEntry, usernameProfile, flashcards} from '../src/private-auth.mjs';

const base = new URL('https://example.supabase.co');
const env = {SUPABASE_SECRET_KEY:'sb_secret_fixture', SUPABASE_PUBLISHABLE_KEY:'sb_publishable_fixture'};
const actor = '11111111-1111-4111-8111-111111111111';
const post = body => new Request('https://qynx.example', {method:'POST',body:JSON.stringify(body)});

test('registration uses a private auth alias and returns only the session handoff', async () => {
 const calls=[];
 const result=await usernameEntry(post({username:' Studier_1 ',password:'testing-long-pass'}),
   true,env,base,async (url,init)=>{
     const data=JSON.parse(init.body);
     calls.push({path:url.pathname,data,headers:init.headers});
     if(url.pathname.endsWith('qynx_username_account'))return Response.json(null);
     if(url.pathname.endsWith('admin/users'))return Response.json({id:actor});
     return Response.json({refresh_token:'fixture-refresh',user:{email:data.email}});
   });
 assert.deepEqual(result,{refreshToken:'fixture-refresh'});
 assert.equal(calls[0].data.p_username,'studier_1');
 assert.match(calls[1].data.email,/^[0-9a-f-]{36}@login\.qynx\.invalid$/);
 assert.equal(calls[1].data.email_confirm,true);
 assert.equal(calls[1].data.app_metadata.qynx_username,'studier_1');
 assert.equal(calls[2].data.email,calls[1].data.email);
 assert.equal(calls[2].headers.apikey,env.SUPABASE_PUBLISHABLE_KEY);
});

test('username migration and flashcard access bind to the verified actor', async () => {
 const checks=[];
 const send=async (url,options) => {
   const body=JSON.parse(options.body);
   checks.push(body);
   assert.equal(body.p_user,actor);
   return Response.json({ok:true});
 };
 await usernameProfile(post({username:'legacy_owner',userId:'another-user'}),actor,env,base,send);
 await flashcards(post({action:'create',exam:'step3',front:'Test',back:'Answer',
   user_id:'another-user'}),actor,env,base,send);
 assert.equal(checks[0].p_username,'legacy_owner');
 assert.equal(checks[1].p_card.exam,'step3');
 assert.match(checks[1].p_card.id,/^[0-9a-f-]{36}$/);
 await assert.doesNotReject(async () => {
   const result=await flashcards(post({action:'edit',id:actor,revision:-1}),actor,env,base,
     async()=>assert.fail('Invalid revision must not reach persistence'));
   assert.equal(result.error,'INVALID_REQUEST');
 });
});
