from pathlib import Path
import json
from PIL import Image
root=Path(__file__).resolve().parents[1];web=root/'web';web.mkdir(exist_ok=True)
icons=web/'icons';icons.mkdir(exist_ok=True)
im=Image.open(root/'assets/branding/qynx_logo.jpg').convert('RGB')
for size in [192,512]: im.resize((size,size)).save(icons/f'qynx-{size}.png')
(web/'manifest.json').write_text(json.dumps({'id':'/','name':'QYNX QBank','short_name':'QYNX','start_url':'/','scope':'/','display':'standalone','background_color':'#071322','theme_color':'#071322','icons':[{'src':f'icons/qynx-{n}.png','sizes':f'{n}x{n}','type':'image/png'} for n in [192,512]]}))
(web/'index.html').write_text('''<!doctype html><html lang="en"><head><base href="$FLUTTER_BASE_HREF"><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="apple-mobile-web-app-capable" content="yes"><meta name="apple-mobile-web-app-status-bar-style" content="black-translucent"><meta name="theme-color" content="#071322"><link rel="apple-touch-icon" href="icons/qynx-192.png"><link rel="manifest" href="manifest.json"><title>QYNX QBank</title><style>html,body{margin:0;background:#071322;color:#eaf5ff;font-family:system-ui}#boot{padding:20vh 24px;text-align:center}</style></head><body><div id="boot">QYNX · Loading your study space…<noscript>JavaScript is required.</noscript></div><script src="qynx-passkeys.js"></script><script src="qynx-media-bridge.js"></script><script src="flutter_bootstrap.js" async></script><script>window.addEventListener('flutter-first-frame',()=>document.getElementById('boot')?.remove());if('serviceWorker' in navigator)navigator.serviceWorker.register('/qynx-sw.js');</script></body></html>''')
# Never intercept API/media/token requests. Cache only same-origin public shell files.
(web/'qynx-sw.js').write_text(r'''const CACHE='qynx-shell-083-passkey5';const SHELL=['/','/index.html','/manifest.json','/icons/qynx-192.png','/icons/qynx-512.png'];self.addEventListener('install',e=>e.waitUntil(caches.open(CACHE).then(c=>c.addAll(SHELL))));self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('qynx-shell-')&&k!==CACHE).map(k=>caches.delete(k))))));self.addEventListener('fetch',e=>{let u=new URL(e.request.url);if(e.request.method!=='GET'||u.origin!==self.location.origin||e.request.headers.has('Authorization'))return;const compiled=u.pathname==='/main.dart.js'&&u.searchParams.has('v')||/^\/canvaskit\/[a-zA-Z0-9_./-]+\.(wasm|js)$/.test(u.pathname)||/^\/assets\/(fonts\/MaterialIcons-Regular.otf|shaders\/[a-z_]+.frag|AssetManifest.bin|AssetManifest.bin.json|FontManifest.json|assets\/branding\/qynx_logo.jpg)$/.test(u.pathname);if(compiled){e.respondWith(caches.open(CACHE).then(async c=>{const hit=await c.match(e.request);if(hit)return hit;const r=await fetch(e.request);if(r.ok&&r.type==='basic')await c.put(e.request,r.clone());return r;}));return;}if(!SHELL.includes(u.pathname))return;e.respondWith(fetch(e.request).catch(()=>caches.match(e.request)));});''')
(web/'_headers').write_text('''/*\n  Referrer-Policy: no-referrer\n  X-Content-Type-Options: nosniff\n  X-Frame-Options: DENY\n  Cache-Control: no-store\n''')

(web/'flutter_bootstrap.js').write_text('''{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load({onEntrypointLoaded: async initializer => {
 const boot=document.getElementById('boot');
 if(boot)boot.textContent='QYNX · Starting the secure app…';
 const engine=await initializer.initializeEngine();
 if(boot)boot.textContent='QYNX · Restoring your session…';
 await engine.runApp();
}});
''')


import shutil
for name in ['qynx-media-bridge.js','qynx-media-worker.js','qynx-passkeys.js']:
 shutil.copyfile(root/'tools'/name,web/name)
sw=web/'qynx-sw.js'
sw.write_text("importScripts('/qynx-media-worker.js');\n"+sw.read_text()+"\nself.addEventListener('install',()=>self.skipWaiting());self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));\n")
