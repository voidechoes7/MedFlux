(() => {
  'use strict';
  const current = document.querySelector('meta[name="qynx-release"]')?.content;
  if (!current) return;
  let ready = false, checking = false, lastCheck = 0, dismissed, banner;
  const showUpdate = revision => {
    if (banner || dismissed === revision) return;
    banner = document.createElement('aside');
    banner.id = 'qynx-update-notice';
    banner.setAttribute('aria-label', 'QYNX update available');
    banner.setAttribute('role', 'region');
    banner.style.cssText = 'position:fixed;left:12px;right:12px;bottom:max(12px,env(safe-area-inset-bottom));z-index:2147483646;box-sizing:border-box;max-width:520px;margin:auto;padding:16px;border:1px solid #92b7cc;border-radius:16px;background:#eff8ff;color:#123447;font:15px system-ui;box-shadow:0 4px 24px #0003;pointer-events:auto';
    const text = document.createElement('p');
    text.textContent = 'A new version of QYNX is ready. Save any changes, then tap Update.';
    text.style.cssText = 'margin:0 0 12px';
    const update = document.createElement('button');
    update.type = 'button'; update.textContent = 'Update QYNX';
    update.style.cssText = 'min-height:44px;padding:8px 18px;border:0;border-radius:10px;background:#006c93;color:white;font:inherit;touch-action:manipulation';
    const later = document.createElement('button');
    later.type = 'button'; later.textContent = 'Later';
    later.style.cssText = 'min-height:44px;padding:8px 18px;border:0;background:transparent;color:#125c7c;font:inherit;touch-action:manipulation';
    update.addEventListener('click', () => {
      // A navigation, rather than restoring the installed app snapshot, loads
      // the network-first HTML and its content-stamped client scripts.
      const target = new URL(location.href);
      target.searchParams.set('qynx-update', revision);
      location.replace(target.href);
    });
    later.addEventListener('click', () => { dismissed = revision; banner.remove(); banner = null; });
    banner.append(text, update, later);
    document.body.append(banner);
  };
  const check = async () => {
    if (!ready || checking || document.visibilityState === 'hidden' || Date.now() - lastCheck < 30000) return;
    lastCheck = Date.now(); checking = true;
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8000);
    try {
      const response = await fetch('/qynx-release.json', {cache:'no-store', credentials:'omit', signal:controller.signal});
      if (!response.ok) return;
      const data = await response.json();
      if (typeof data.revision === 'string' && /^[a-f0-9]{16}$/.test(data.revision) && data.revision !== current) showUpdate(data.revision);
    } catch (_) { /* Offline and update checks never block study or sign out. */ }
    finally { clearTimeout(timer); checking = false; }
  };
  window.addEventListener('flutter-first-frame', () => { ready = true; check(); }, {once:true});
  document.addEventListener('visibilitychange', check);
  window.addEventListener('pageshow', check);
  window.addEventListener('online', check);
  setInterval(check, 5 * 60 * 1000);
})();
