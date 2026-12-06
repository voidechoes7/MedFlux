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
