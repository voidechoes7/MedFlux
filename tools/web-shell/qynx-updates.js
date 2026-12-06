(() => {
  'use strict';
  const current = document.querySelector('meta[name="qynx-release"]')?.content;
  if (!current) return;
  let ready = false, checking = false, lastCheck = 0, dismissed, banner;
  const prepareWorker = async (revision, cancelled) => {
    if (!('serviceWorker' in navigator)) return;
    const sw = navigator.serviceWorker;
    const registration = await sw.getRegistration('/') || await sw.register('/qynx-sw.js', {updateViaCache:'none'});
    await registration.update();
    if (registration.installing) {
      await new Promise((resolve, reject) => {
        const worker = registration.installing;
        const timer = setTimeout(() => { cleanup(); reject(Error('Install timed out')); }, 15000);
        const cleanup = () => { clearTimeout(timer); worker.removeEventListener('statechange', changed); };
        const changed = () => {
          if (worker.state === 'installed' || worker.state === 'activated') { cleanup(); resolve(); }
          else if (worker.state === 'redundant') { cleanup(); reject(Error('Install failed')); }
        };
        worker.addEventListener('statechange', changed); changed();
      });
    }
    if (cancelled()) throw Error('Update cancelled');
    if (!registration.waiting) return;
    await new Promise((resolve, reject) => {
      const timer = setTimeout(() => { cleanup(); reject(Error('Activation timed out')); }, 10000);
      const cleanup = () => { clearTimeout(timer); sw.removeEventListener('controllerchange', changed); };
      const changed = () => { cleanup(); resolve(); };
      sw.addEventListener('controllerchange', changed);
      registration.waiting.postMessage({type:'qynx-activate-update', revision});
    });
  };
  const showUpdate = revision => {
    if (banner || dismissed === revision) return;
    banner = document.createElement('aside');
    banner.id = 'qynx-update-notice';
    banner.setAttribute('aria-label', 'MedFlux update available');
    banner.setAttribute('role', 'region');
    banner.style.cssText = 'position:fixed;left:12px;right:12px;bottom:max(12px,env(safe-area-inset-bottom));z-index:2147483646;box-sizing:border-box;max-width:520px;margin:auto;padding:16px;border:1px solid #92b7cc;border-radius:16px;background:#eff8ff;color:#123447;font:15px system-ui;box-shadow:0 4px 24px #0003;pointer-events:auto';
    const text = document.createElement('p');
    text.textContent = 'A new version of MedFlux is ready. Save any changes, then tap Update.';
    text.style.cssText = 'margin:0 0 12px';
    const update = document.createElement('button');
    update.type = 'button'; update.textContent = 'Update MedFlux';
    update.style.cssText = 'min-height:44px;padding:8px 18px;border:0;border-radius:10px;background:#006c93;color:white;font:inherit;touch-action:manipulation';
    const later = document.createElement('button');
    later.type = 'button'; later.textContent = 'Later';
    later.style.cssText = 'min-height:44px;padding:8px 18px;border:0;background:transparent;color:#125c7c;font:inherit;touch-action:manipulation';
    update.addEventListener('click', async () => {
      if (update.disabled) return;
      update.disabled = true; later.disabled = true; update.textContent = 'Updating…';
      let timer, cancelled = false;
      try {
        await Promise.race([prepareWorker(revision, () => cancelled), new Promise((_, reject) => {
          timer = setTimeout(() => { cancelled = true; reject(Error('Update timed out')); }, 25000);
        })]);
        const target = new URL(location.href);
        target.searchParams.set('qynx-update', revision);
        location.replace(target.href);
      } catch (_) {
        text.textContent = 'MedFlux could not finish updating. Check your connection and tap Update to retry.';
        update.disabled = false; later.disabled = false; update.textContent = 'Update MedFlux';
      } finally { clearTimeout(timer); }
    });
    later.addEventListener('click', () => { dismissed = revision; banner.remove(); banner = null; });
    banner.append(text, update, later);
    document.body.append(banner);
  };
  const check = async () => {
    if (!ready || checking || document.visibilityState === 'hidden' || Date.now() - lastCheck < 30000) return;
    lastCheck = Date.now(); checking = true;
    // A resumed Home Screen app may have been open for days. Download an
    // update in the background, but leave it waiting until Update is tapped.
    if ('serviceWorker' in navigator) navigator.serviceWorker.getRegistration('/')
      .then(registration => registration?.update()).catch(() => {});
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8000);
    try {
      const response = await fetch('/qynx-release.json', {cache:'no-store', credentials:'omit', signal:controller.signal});
      if (!response.ok) return;
      const data = await response.json();
      if (typeof data.revision !== 'string' || !/^[a-f0-9]{16}$/.test(data.revision)) return;
      if (data.revision !== current) showUpdate(data.revision);
      else if ('serviceWorker' in navigator) {
        const registration = await navigator.serviceWorker.getRegistration('/');
        // Complete migration when an older updater navigated without activating.
        if (registration?.waiting) showUpdate(current);
      }
    } catch (_) { /* Offline and update checks never block study or sign out. */ }
    finally { clearTimeout(timer); checking = false; }
  };
  window.addEventListener('flutter-first-frame', () => { ready = true; check(); }, {once:true});
  document.addEventListener('visibilitychange', check);
  window.addEventListener('pageshow', check);
  window.addEventListener('online', check);
  setInterval(check, 5 * 60 * 1000);
})();
