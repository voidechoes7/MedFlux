// Media credentials live only in memory, never in URLs, caches or storage.
window.qynxOpenMedia = async function(url, token) {
  const registration = await navigator.serviceWorker.register('/qynx-sw.js');
  await registration.update();
  const updating = registration.installing || registration.waiting;
  if (updating && updating.state !== 'activated') {
    await new Promise((resolve,reject)=>{
      const timer=setTimeout(()=>reject(new Error('Reload QYNX to finish updating.')),15000);
      updating.addEventListener('statechange',()=>{
        if(updating.state==='activated'){clearTimeout(timer);resolve();}
        if(updating.state==='redundant'){clearTimeout(timer);reject(new Error('Update interrupted'));}
      });
    });
  }
  await navigator.serviceWorker.ready;
  const started = Date.now();
  while ((!navigator.serviceWorker.controller || navigator.serviceWorker.controller !== registration.active) && Date.now()-started < 10000) {
    await new Promise(resolve => setTimeout(resolve, 100));
  }
  return new Promise((resolve, reject) => {
    const channel = new MessageChannel();
    const timer = setTimeout(()=>reject(new Error('Reopen QYNX to enable secure playback.')),10000);
    channel.port1.onmessage = e => {
      clearTimeout(timer); channel.port1.close();
      e.data?.url ? resolve(location.origin+e.data.url) : reject(new Error('Media unavailable'));
    };
    navigator.serviceWorker.controller?.postMessage({type:'qynx-media-open',url,token},[channel.port2]);
  });
};
window.qynxCloseMedia = function(url) {
  navigator.serviceWorker.controller?.postMessage({type:'qynx-media-close',path:new URL(url).pathname});
};
