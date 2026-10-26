import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {webcrypto} from 'node:crypto';
import {passwordResetPage} from '../src/password-reset.mjs';
globalThis.crypto??=webcrypto;
const env={SUPABASE_URL:'https://synthetic.supabase.co',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_synthetic',SUPABASE_SECRET_KEY:'NEVER_PUBLIC'};
async function page({token='synthetic-token',failVerify=false}={}) {
 const response=passwordResetPage(env),html=await response.text();
 const script=html.match(/<script nonce="[^"]+">([\s\S]*?)<\/script>/)[1];
 const calls=[],form={elements:{password:{value:'Synthetic-only-pass-123'},again:{value:'Synthetic-only-pass-123'}},hidden:false,reset(){this.elements.password.value='';this.elements.again.value='';},addEventListener(type,fn){this.submit=fn;}};
 const message={textContent:''},button={disabled:false},history={replaceState(...args){this.args=args;}};
 vm.runInNewContext(script,{URLSearchParams,location:{hash:token?'#token_hash='+token:'',pathname:'/auth/reset'},history,Date,document:{querySelector:s=>({'form':form,'#message':message,'button':button})[s]},fetch:async(url,options)=>{calls.push({url,...options});return {ok:!failVerify,status:failVerify?403:200,text:async()=>url.endsWith('/verify')?JSON.stringify({access_token:'synthetic-access'}):''};}});
 return {response,html,calls,form,message,button,history};
}
test('recovery page exposes only public configuration, strips fragment and does not consume on GET',async()=>{
 const p=await page();assert.equal(p.calls.length,0);assert.equal(p.history.args[2],'/auth/reset');
 assert(!p.html.includes(env.SUPABASE_SECRET_KEY));assert.equal(p.response.headers.get('Cache-Control'),'no-store');
 const csp=p.response.headers.get('Content-Security-Policy');assert(csp.includes("frame-ancestors 'none'"));assert(csp.includes('connect-src https://synthetic.supabase.co'));
 assert(!/localStorage|sessionStorage|document.cookie/.test(p.html));
});
test('valid recovery verifies token before updating password, then revokes sessions',async()=>{
 const p=await page();await p.form.submit({preventDefault(){}});
 assert.deepEqual(p.calls.map(c=>c.method),['POST','PUT','POST']);
 assert.deepEqual(JSON.parse(p.calls[0].body),{token_hash:'synthetic-token',type:'recovery'});
 assert.equal(p.calls[1].headers.Authorization,'Bearer synthetic-access');assert(p.calls[2].url.endsWith('/logout?scope=global'));
 assert.equal(p.form.elements.password.value,'');assert(p.form.hidden);assert(p.message.textContent.startsWith('Password updated'));
});
test('mismatched or expired token cannot change a password',async()=>{
 const mismatch=await page();mismatch.form.elements.again.value='different';await mismatch.form.submit({preventDefault(){}});assert.equal(mismatch.calls.length,0);
 const expired=await page({failVerify:true});await expired.form.submit({preventDefault(){}});assert.equal(expired.calls.length,1);assert.equal(expired.calls[0].method,'POST');assert(!expired.form.hidden);assert(expired.message.textContent.includes('Unable to update'));
 const absent=await page({token:''});assert(absent.button.disabled);assert.equal(absent.calls.length,0);
});

test('refuses unsafe URLs and keys before generating public HTML',()=>{
 assert.throws(()=>passwordResetPage({...env,SUPABASE_URL:'http://synthetic.supabase.co'}));
 assert.throws(()=>passwordResetPage({...env,SUPABASE_PUBLISHABLE_KEY:'sb_secret_synthetic'}));
 assert.throws(()=>passwordResetPage({...env,SUPABASE_URL:'https://synthetic.supabase.co/other'}));
});
