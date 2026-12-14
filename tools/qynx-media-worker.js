const mediaHandles = new Map();
const MEDIA_ORIGIN='https://qynx-medical-qbank.voidrunner-812.workers.dev';
const MEDIA_PATH=/^\/v1\/blocks\/[0-9a-f-]{36}\/items\/\d+\/media\/[0-9a-f-]{36}$/i;
self.addEventListener('message', e => {
  const source=e.source, data=e.data;
  if(!source?.id || new URL(source.url).origin!==self.location.origin) return;
  for(const [key,value] of mediaHandles) if(value.expires<Date.now()) mediaHandles.delete(key);
  if(data?.type==='qynx-media-open') {
    let u;try{u=new URL(data.url);}catch{ return; }
    if(u.origin!==MEDIA_ORIGIN || !MEDIA_PATH.test(u.pathname) || u.search || u.hash || typeof data.token!=='string' || data.token.length>8192 || mediaHandles.size>=32) return;
    const path='/__qynx_media/'+crypto.randomUUID();
    mediaHandles.set(path,{url:u.href,token:data.token,client:source.id,expires:Date.now()+15*60*1000});
    e.ports[0]?.postMessage({url:path});
  }
  if(data?.type==='qynx-media-close' && mediaHandles.get(data.path)?.client===source.id) mediaHandles.delete(data.path);
  if(data?.type==='qynx-media-clear-all') {
    for(const [key,value] of mediaHandles) if(value.client===source.id) mediaHandles.delete(key);
  }
});
self.addEventListener('fetch', e => {
  const u=new URL(e.request.url);
  if(u.origin!==self.location.origin || !u.pathname.startsWith('/__qynx_media/')) return;
  e.respondWith((async()=>{
    const h=mediaHandles.get(u.pathname);
    if(e.request.method!=='GET'||!h||h.client!==e.clientId||h.expires<Date.now())return new Response(null,{status:403,headers:{'Cache-Control':'no-store'}});
    const headers={Authorization:'Bearer '+h.token};
    const range=e.request.headers.get('Range');if(range)headers.Range=range;
    try {
      const r=await fetch(h.url,{headers,cache:'no-store',credentials:'omit',redirect:'error',signal:e.request.signal});
      const out=new Headers({'Cache-Control':'no-store','Referrer-Policy':'no-referrer','X-Content-Type-Options':'nosniff'});
      for(const name of ['Content-Type','Content-Length','Content-Range','Accept-Ranges'])if(r.headers.has(name))out.set(name,r.headers.get(name));
      return new Response(r.body,{status:r.status,headers:out});
    }catch{return new Response(null,{status:503,headers:{'Cache-Control':'no-store'}});}
  })());
});
