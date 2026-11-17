const {test}=require('node:test');const assert=require('node:assert/strict');
const vm=require('node:vm'),fs=require('node:fs');
const source=fs.readFileSync(require('node:path').join(__dirname,'../../tools/web-shell/qynx-startup.js'),'utf8');
function fixture({ios=true,standalone=true,ipad=false,media=false,viewport=true}={}) {
 const bindings=[],frames=[],resizes=[],scrolls=[];
 function target(extra={}) {return Object.assign({style:{},scrollTop:0,scrollLeft:0,addEventListener(name,fn,options){bindings.push({target:this,name,fn,options});}},extra);}
 const root=target(),body=target(),vv=viewport?target({height:800,scale:1,offsetTop:0,offsetLeft:0}):undefined;
 const win=target({innerHeight:800,scrollX:0,scrollY:0,visualViewport:vv,matchMedia:()=>({matches:media}),scrollTo(x,y){scrolls.push([x,y]);this.scrollX=x;this.scrollY=y;if(vv)vv.offsetTop=vv.offsetLeft=0;},dispatchEvent(event){resizes.push(event.type);emit(win,event.type);}});
 const boot={isConnected:true,remove(){this.isConnected=false;}};
 const doc=target({visibilityState:'visible',documentElement:root,body,activeElement:{tagName:'INPUT'},querySelector:()=>({content:'test-release'}),getElementById:id=>id==='boot'?boot:target(),createElement:()=>target(),head:{append(){}}});
 const nav={userAgent:ios?'iPhone':'Android',platform:ipad?'MacIntel':'',maxTouchPoints:ipad?5:0,standalone};if(ipad)nav.userAgent='Mac OS X';
 function emit(t,name,extra={}) {for(const b of [...bindings])if(b.target===t&&b.name===name)b.fn({type:name,...extra});}
 vm.runInNewContext(source,{window:win,document:doc,navigator:nav,Math,Event:class{constructor(type){this.type=type;}},setTimeout:()=>1,clearTimeout(){},location:{reload(){throw Error('must not reload');}},requestAnimationFrame:fn=>frames.push(fn)});
 return {win,doc,root,body,vv,bindings,resizes,scrolls,emit,flush(){const count=frames.length;for(let i=0;i<count;i++)frames.shift()();},pending:()=>frames.length};
}
test('repair is restricted to installed iOS apps, including iPad desktop identification',()=>{
 for(const opts of [{ios:false},{standalone:false}]){const f=fixture(opts);assert.equal(f.win.qynxTouchStatus,undefined);assert.equal(f.frames,undefined);assert.equal(f.pending(),0);}
 for(const opts of [{},{ipad:true,standalone:false,media:true}]){const f=fixture(opts);assert.equal(typeof f.win.qynxTouchStatus,'function');assert.equal(f.root.style.touchAction,'manipulation');}
});
test('coalesces viewport changes and corrects stale document offsets once',()=>{
 const f=fixture();f.win.scrollY=160;f.root.scrollTop=160;f.body.scrollTop=160;f.vv.offsetTop=160;
 for(const name of ['resize','pageshow','focusout','flutter-first-frame'])f.emit(f.win,name);
 assert.equal(f.pending(),1);f.flush();assert.equal(f.win.scrollY,0);assert.equal(f.root.scrollTop,0);assert.equal(f.body.scrollTop,0);assert.equal(f.vv.offsetTop,0);
 assert.equal(f.scrolls.length,1);assert.deepEqual(f.resizes,['resize']);assert.equal(f.pending(),0);assert.equal(f.win.qynxTouchStatus().repairs,1);
});
test('normal scroll inside Flutter is untouched when the document has not drifted',()=>{
 const f=fixture();f.flush();for(let i=0;i<5;i++){f.emit(f.vv,'resize');f.flush();}assert.equal(f.scrolls.length,0);assert.equal(f.resizes.length,0);
});
test('preserves keyboard panning, then repairs on keyboard dismissal even if input keeps focus',()=>{
 const f=fixture();f.vv.height=420;f.win.scrollY=120;f.vv.offsetTop=120;f.flush();assert.equal(f.scrolls.length,0);assert.equal(f.win.scrollY,120);
 f.vv.height=800;f.emit(f.vv,'resize');f.flush();assert.equal(f.win.scrollY,0);assert.equal(f.win.qynxTouchStatus().repairs,1);
});
test('pinch zoom remains intact',()=>{for(const scale of [.8,1.5]){const f=fixture();f.vv.scale=scale;f.win.scrollY=50;f.flush();assert.equal(f.scrolls.length,0);}});
test('active touches finish before a correction; no touch event is swallowed or fabricated',()=>{
 const f=fixture();f.win.scrollY=60;f.emit(f.win,'touchstart',{touches:[{}]});f.flush();assert.equal(f.scrolls.length,0);
 f.emit(f.win,'touchend',{touches:[]});f.flush();assert.equal(f.win.scrollY,0);
 for(const b of f.bindings.filter(b=>b.name.startsWith('touch')))assert.equal(b.options.passive,true);
});
test('backgrounded pages do no viewport work and recover after visibility returns',()=>{
 const f=fixture();f.win.scrollY=60;f.doc.visibilityState='hidden';f.flush();assert.equal(f.scrolls.length,0);
 f.doc.visibilityState='visible';f.emit(f.doc,'visibilitychange');f.flush();assert.equal(f.win.scrollY,0);
});
test('works without visualViewport and exposes only local aggregate status',()=>{
 const f=fixture({viewport:false});f.root.scrollLeft=25;f.flush();assert.equal(f.root.scrollLeft,0);
 assert.deepEqual(Object.keys(f.win.qynxTouchStatus()).sort(),['documentOffset','keyboardSkips','repairs','revision','viewportOffset']);
 assert.doesNotMatch(source,/localStorage|sessionStorage|sendBeacon|XMLHttpRequest|\.fetch\(/);
});

test('an uncorrectable WebKit visual offset never causes resize on every tap',()=>{
 const f=fixture();f.flush();f.vv.offsetTop=24;
 f.win.scrollTo=(x,y)=>{f.scrolls.push([x,y]);};
 for(let i=0;i<20;i++){f.emit(f.win,'touchend',{touches:[]});f.flush();}
 assert.equal(f.scrolls.length,1);assert.equal(f.resizes.length,0);
 assert.equal(f.win.qynxTouchStatus().repairs,0);
 f.vv.offsetTop=30;f.emit(f.vv,'scroll');f.flush();
 assert.equal(f.scrolls.length,2);assert.equal(f.resizes.length,0);
 f.vv.offsetTop=0;f.win.scrollY=80;f.emit(f.win,'resize');f.flush();
 assert.equal(f.win.scrollY,80);assert.equal(f.resizes.length,0);
});
test('shell prevents document rubber band scrolling without disabling pinch zoom',()=>{
 const html=fs.readFileSync(require('node:path').join(__dirname,'../../tools/web-shell/index.html'),'utf8');
 assert.match(html,/overflow:hidden/);assert.match(html,/overscroll-behavior:none/);
 assert.doesNotMatch(html,/user-scalable=no|maximum-scale=1/);
});
