// Credentials remain in memory; never cache protected media or include tokens in URLs.
(() => {
  let workerReady;
  const ensureWorker = () => {
    if (workerReady) return workerReady;
    workerReady = (async () => {
      if (!('serviceWorker' in navigator)) throw new Error('Secure playback requires service workers.');
      // Do not force a network update and replace the worker on every play.
      const registration = await navigator.serviceWorker.getRegistration('/') ||
        await navigator.serviceWorker.register('/qynx-sw.js', {updateViaCache:'none'});
      await new Promise((resolve, reject) => {
        const timer = setTimeout(() => reject(new Error('Reopen QYNX to finish enabling secure playback.')), 10000);
        navigator.serviceWorker.ready.then(value => {clearTimeout(timer); resolve(value);}, error => {clearTimeout(timer); reject(error);});
      });
      if (navigator.serviceWorker.controller) return;
      await new Promise((resolve, reject) => {
        const done = () => { if (navigator.serviceWorker.controller) { cleanup(); resolve(); } };
        const cleanup = () => { clearTimeout(timer); navigator.serviceWorker.removeEventListener('controllerchange', done); };
        const timer = setTimeout(() => { cleanup(); reject(new Error('Reopen QYNX to enable secure playback.')); }, 10000);
        navigator.serviceWorker.addEventListener('controllerchange', done);
        done();
      });
    })().catch(error => { workerReady = null; throw error; });
    return workerReady;
  };
  window.qynxOpenMedia = async (url, token) => {
    await ensureWorker();
    return new Promise((resolve, reject) => {
      const channel = new MessageChannel();
      const timer = setTimeout(() => { channel.port1.close(); reject(new Error('Reopen QYNX to enable secure playback.')); }, 10000);
      channel.port1.onmessage = event => {
        clearTimeout(timer); channel.port1.close();
        event.data?.url ? resolve(location.origin + event.data.url) : reject(new Error('Media unavailable'));
      };
      navigator.serviceWorker.controller?.postMessage({type:'qynx-media-open', url, token}, [channel.port2]);
    });
  };
  window.qynxCloseMedia = url => {
    navigator.serviceWorker.controller?.postMessage({type:'qynx-media-close', path:new URL(url).pathname});
  };
  window.qynxClearAllMedia = () => {
    navigator.serviceWorker.controller?.postMessage({type:'qynx-media-clear-all'});
  };
})();
