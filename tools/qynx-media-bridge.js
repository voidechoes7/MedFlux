// Media credentials live only in memory, never in URLs, caches or storage.
window.qynxOpenMedia = async function(url, token) {
  const registration = await navigator.serviceWorker.register('/qynx-sw.js');
  await registration.update();
  await navigator.serviceWorker.ready;
  const started = Date.now();
  while (!navigator.serviceWorker.controller && Date.now()-started < 10000) {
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
