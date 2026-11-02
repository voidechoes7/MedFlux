const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const {execFileSync}=require('node:child_process');
test('stamping is idempotent and preserves the files of an open older release',()=>{
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'qynx-stamp-'));
 try {
  for(const name of ['index.html','flutter_bootstrap.js','qynx-sw.js','qynx-startup.js','qynx-updates.js','qynx-passkeys.js','qynx-media-bridge.js','qynx-media-worker.js','_headers'])fs.copyFileSync(path.join(__dirname, name.startsWith('qynx-passkeys')||name.startsWith('qynx-media')?'../../tools':'../../tools/web-shell',name),path.join(dir,name));
  fs.mkdirSync(path.join(dir,'assets'));fs.writeFileSync(path.join(dir,'assets/AssetManifest.bin'),'first asset');fs.writeFileSync(path.join(dir,'main.dart.js'),'first code');
  const stamp=()=>execFileSync('python',[path.join(__dirname,'../../tools/stamp_web_release.py'),dir],{encoding:'utf8'}).trim();
  const first=stamp();assert.equal(stamp(),first);
  fs.writeFileSync(path.join(dir,'main.dart.js'),'second code');fs.writeFileSync(path.join(dir,'assets/AssetManifest.bin'),'second asset');
  const second=stamp();assert.notEqual(second,first);assert.equal(stamp(),second);
  assert.equal(fs.readFileSync(path.join(dir,'qynx-builds',first,'main.dart.js'),'utf8'),'first code');
  assert.equal(fs.readFileSync(path.join(dir,'qynx-builds',first,'assets/AssetManifest.bin'),'utf8'),'first asset');
  assert.equal(fs.readFileSync(path.join(dir,'qynx-builds',second,'main.dart.js'),'utf8'),'second code');
  fs.writeFileSync(path.join(dir,'assets/AssetManifest.bin'),'third asset');assert.notEqual(stamp(),second);
 } finally {fs.rmSync(dir,{recursive:true,force:true});}
});
