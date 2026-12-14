(() => {
  'use strict';
  // Flutter #115829: iOS standalone WebKit can leave its document viewport
  // scrolled after keyboard/OS transitions while the canvas stays stationary.
  // Repair the browser viewport, never Flutter's own scroll position.
  const ios = /iPad|iPhone|iPod/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  const standalone = navigator.standalone === true ||
    window.matchMedia?.('(display-mode: standalone)').matches === true;
  if (ios && standalone) {
    document.documentElement.style.touchAction = 'manipulation';
    const passive = {capture:true, passive:true};
    const noop = () => {};
    for (const target of [window, document, document.body]) {
      target?.addEventListener('touchstart', noop, passive);
    }
    let queued = false, repairing = false, repairs = 0, keyboardSkips = 0, touching = false;
    let uncorrectableOffset = null;
    const resetViewport = event => {
      if (!repairing && ['pageshow', 'resize', 'orientationchange', 'focusout', 'visibilitychange'].includes(event?.type)) uncorrectableOffset = null;
      if (queued || repairing || document.visibilityState === 'hidden') return;
      queued = true;
      requestAnimationFrame(() => {
        queued = false;
        if (document.visibilityState === 'hidden' || touching) return;
        const viewport = window.visualViewport;
        // Preserve keyboard panning and pinch zoom. A focused input alone is
        // insufficient: iOS can keep it focused after Done hides the keyboard.
        if (viewport && (Math.abs(viewport.scale - 1) > .01 ||
            window.innerHeight - viewport.height > Math.max(100, window.innerHeight * .18))) {
          keyboardSkips++; return;
        }
        const root = document.documentElement, body = document.body;
        const offsets = () => [window.scrollX || 0, window.scrollY || 0,
          root.scrollTop || 0, root.scrollLeft || 0, body?.scrollTop || 0,
          body?.scrollLeft || 0, viewport?.offsetTop || 0, viewport?.offsetLeft || 0];
        const before = offsets().join(',');
        if (!(window.scrollX || window.scrollY || root.scrollTop || root.scrollLeft ||
            body?.scrollTop || body?.scrollLeft || viewport?.offsetTop || viewport?.offsetLeft)) return;
        // WebKit can report a visual offset that scrollTo cannot change. Do
        // not turn every subsequent tap into a synthetic Flutter resize.
        if (before === uncorrectableOffset) return;
        repairing = true;
        try {
          window.scrollTo(0, 0);
          root.scrollTop = root.scrollLeft = 0;
          if (body) body.scrollTop = body.scrollLeft = 0;
          const after = offsets().join(',');
          if (after === before) { uncorrectableOffset = after; return; }
          uncorrectableOffset = null;
          repairs++;
          // Let Flutter remeasure its host after a real correction. Ignore our
          // own resize notification so it cannot cause a repair loop.
          window.dispatchEvent(new Event('resize'));
        } finally { repairing = false; }
      });
    };
    for (const name of ['pageshow', 'resize', 'orientationchange', 'focusout', 'flutter-first-frame']) {
      window.addEventListener(name, resetViewport, {passive:true});
    }
    window.addEventListener('touchstart', event => { touching = event.touches.length > 0; }, passive);
    for (const name of ['touchend', 'touchcancel']) {
      window.addEventListener(name, event => {
        touching = event.touches.length > 0;
        if (!touching) resetViewport();
      }, passive);
    }
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState === 'hidden') touching = false;
      resetViewport();
    }, {passive:true});
    window.visualViewport?.addEventListener('resize', resetViewport, {passive:true});
    window.visualViewport?.addEventListener('scroll', resetViewport, {passive:true});
    // Local, aggregate debugging only. No touches, content, credentials,
    // identifiers, network telemetry or persistent logs are collected.
    window.qynxTouchStatus = () => ({
      revision:document.querySelector('meta[name="qynx-release"]')?.content,
      repairs, keyboardSkips,
      viewportOffset:window.visualViewport?.offsetTop || 0,
      documentOffset:window.scrollY || 0,
    });
    resetViewport();
  }

  const boot = document.getElementById('boot');
  const retry = document.getElementById('boot-retry');
  let started = false;
  const showRetry = () => { if (!started && boot?.isConnected) retry.hidden = false; };
  const timer = setTimeout(showRetry, 20000);
  window.qynxBootError = () => {
    if (started) return;
    const message = document.getElementById('boot-status');
    if (message) message.textContent = 'MedFlux could not finish loading. Check your connection and retry.';
    showRetry();
  };
  retry?.addEventListener('click', () => location.reload());
  window.addEventListener('flutter-first-frame', () => {
    started = true;
    clearTimeout(timer);
    boot?.remove();
    if ('serviceWorker' in navigator) {
      // First paint has priority over background installation/cache writes.
      setTimeout(() => navigator.serviceWorker.register('/qynx-sw.js', {updateViaCache:'none'}).catch(() => {}), 0);
    }
  }, {once:true});
  // Use the same-origin renderer, with the same variant selected by Flutter.
  const chromium = typeof ImageDecoder !== 'undefined' &&
    typeof Intl.v8BreakIterator !== 'undefined' && typeof Intl.Segmenter !== 'undefined';
  const variant = chromium ? 'chromium/' : '';
  const preload = document.createElement('link');
  preload.rel = 'preload'; preload.as = 'fetch'; preload.type = 'application/wasm';
  preload.crossOrigin = 'anonymous'; preload.href = 'canvaskit/' + variant + 'canvaskit.wasm';
  document.head.append(preload);
})();


// Opt-in, per-account library. No network requests except the local blob URL.
// The non-exportable key protects stored bytes, not an unlocked browser session.
(() => {
  const step = 2 ** 21, total = 258352594;
  let db;
  function connect() {
    return db ??= new Promise((resolve,reject) => {
      const req = indexedDB.open('medflux-reading',1);
      req.onupgradeneeded = () => req.result.createObjectStore('library');
      req.onerror = () => { db = null; reject(req.error); };
      req.onsuccess = () => {
        req.result.onversionchange = () => { req.result.close(); db = null; };
        resolve(req.result);
      };
    });
  }
  async function transact(run,mode='readwrite') {
    const connection = await connect();
    return new Promise((resolve,reject) => {
      const tx = connection.transaction('library',mode);
      const request = run(tx.objectStore('library'));
      tx.oncomplete = () => resolve(request?.result);
      tx.onabort = () => reject(tx.error || Error('Local data unavailable'));
    });
  }
  const get = key => transact(s=>s.get(key),'readonly');
  const range = prefix => IDBKeyRange.bound([...prefix,0],[...prefix,Number.MAX_SAFE_INTEGER]);
  const alg = (iv,i) => ({name:'AES-GCM',iv,additionalData:new TextEncoder().encode('mfl-v1:'+i)});
  window.mfSave = async (account,url) => {
    if (!account || !url.startsWith('blob:'+location.origin+'/')) throw Error('Local file required');
    const file = await (await fetch(url)).blob();
    if (file.size !== total) throw Error('Size');
    const key = await crypto.subtle.generateKey({name:'AES-GCM',length:256},false,['encrypt','decrypt']);
    const id = crypto.randomUUID();
    try {
      for (let pos=0; pos<total; pos+=step) {
        const iv = crypto.getRandomValues(new Uint8Array(12));
        const input = await file.slice(pos,pos+step).arrayBuffer();
        const data = await crypto.subtle.encrypt(alg(iv,pos),key,input);
        await transact(s=>s.put({iv,data},[account,id,pos]));
      }
      await transact(s=>{
        const read=s.get(account);
        read.onsuccess=()=>{
          if(read.result) s.delete(range([account,read.result.id]));
          s.put({id,key},account);
        };
      });
    } catch(e) {
      await transact(s=>s.delete(range([account,id])));
      throw e;
    }
  };
  window.mfForget = account => transact(s=>{
    s.delete(account);
    s.delete(IDBKeyRange.bound([account],[account,[]]));
  });
  window.mfRead = async (account,start,length) => {
    const meta = await get(account);
    if (!meta || start<0 || start+length>total) throw Error('Open library file');
    const out = new Uint8Array(length);
    for(let pos=start-start%step;pos<start+length;pos+=step){
      const {iv,data} = await get([account,meta.id,pos]);
      const chunk = new Uint8Array(await crypto.subtle.decrypt(alg(iv,pos),meta.key,data));
      out.set(chunk.subarray(Math.max(0,start-pos),start+length-pos),Math.max(0,pos-start));
    }
    return out;
  };
})();
