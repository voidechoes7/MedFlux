(() => {
  'use strict';
  const boot = document.getElementById('boot');
  const retry = document.getElementById('boot-retry');
  let started = false;
  const showRetry = () => { if (!started && boot?.isConnected) retry.hidden = false; };
  const timer = setTimeout(showRetry, 20000);
  window.qynxBootError = () => {
    if (started) return;
    const message = document.getElementById('boot-status');
    if (message) message.textContent = 'QYNX could not finish loading. Check your connection and retry.';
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
