// Public runtime only. Question/API/media/auth requests never enter this cache.
const CACHE='qynx-shell-083-responsive6';
const SHELL=new Set(['/','/index.html','/manifest.json','/icons/qynx-192.png','/icons/qynx-512.png']);
function publicAsset(url,request) {
  if(request.method!=='GET'||url.origin!==self.location.origin||request.headers.has('Authorization'))return false;
  const version=/^\?v=[a-f0-9]{16}$/.test(url.search);
  if(url.search&&!version)return false;
  if(SHELL.has(url.pathname))return !url.search;
  return version&&['/main.dart.js','/flutter_bootstrap.js','/qynx-passkeys.js','/qynx-media-bridge.js'].includes(url.pathname)
    || /^\/canvaskit\/[a-zA-Z0-9_./-]+\.(wasm|js)$/.test(url.pathname)
    || /^\/assets\/(fonts\/MaterialIcons-Regular\.otf|shaders\/[a-z_]+\.frag|AssetManifest\.bin(?:\.json)?|FontManifest\.json|assets\/branding\/qynx_logo\.jpg)$/.test(url.pathname);
}
async function lookup(request) {
  // CacheStorage can stall under storage pressure. It must not delay networking.
  let timer;
  try {return await Promise.race([
    caches.open(CACHE).then(cache=>cache.match(request)).catch(()=>undefined),
    new Promise(resolve=>{timer=setTimeout(()=>resolve(undefined),600);}),
  ]);} finally {clearTimeout(timer);}
}
function keep(event,request,response) {
  if(!response.ok||response.type!=='basic')return;
  const copy=response.clone();
  // Never await the disk write before returning the streaming response.
  event.waitUntil(caches.open(CACHE).then(cache=>cache.put(request,copy)).catch(()=>{}));
}
self.addEventListener('install',event=>event.waitUntil(self.skipWaiting()));
self.addEventListener('activate',event=>event.waitUntil(Promise.all([
  self.clients.claim(),caches.keys().then(keys=>Promise.all(keys.filter(key=>key.startsWith('qynx-shell-')&&key!==CACHE).map(key=>caches.delete(key)))).catch(()=>{}),
])));
self.addEventListener('fetch',event=>{
  const url=new URL(event.request.url);
  if(!publicAsset(url,event.request))return;
  event.respondWith((async()=>{
    const cached=await lookup(event.request);
    if(cached) {
      if(SHELL.has(url.pathname))event.waitUntil((async()=>{
        const controller=new AbortController();const timer=setTimeout(()=>controller.abort(),4000);
        try {const response=await fetch(event.request,{signal:controller.signal,cache:'no-cache'});keep(event,event.request,response);}catch(_){}
        finally {clearTimeout(timer);}
      })());
      return cached;
    }
    const response=await fetch(event.request);keep(event,event.request,response);return response;
  })());
});
