importScripts('/qynx-media-worker.js?v=__QYNX_RELEASE__');
const SHELL_CACHE = 'qynx-shell-__QYNX_RELEASE__';
const RUNTIME_CACHE = 'qynx-runtime-a804b261645ef8c13eb3d5c44a5c2fb0340c5539';
const SHELL = ['/', '/index.html', '/manifest.json', '/icons/qynx-192.png', '/icons/qynx-512.png'];
self.addEventListener('install', event => {
  // An unavailable icon/cache quota must never prevent secure media activation.
  event.waitUntil(caches.open(SHELL_CACHE).then(cache => cache.addAll(SHELL)).catch(() => {}));
  self.skipWaiting();
});
self.addEventListener('activate', event => event.waitUntil((async () => {
  const keys = await caches.keys();
  await Promise.all(keys.filter(key =>
    (key.startsWith('qynx-shell-') && key !== SHELL_CACHE) ||
    (key.startsWith('qynx-runtime-') && key !== RUNTIME_CACHE)
  ).map(key => caches.delete(key)));
  await self.clients.claim();
})()));
self.addEventListener('fetch', event => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== self.location.origin ||
      request.headers.has('Authorization') || request.headers.has('Range')) return;
  const engine = /^\/canvaskit\/[a-zA-Z0-9_./-]+\.(wasm|js)$/.test(url.pathname);
  const app = /^\/(main\.dart|flutter_bootstrap|qynx-startup|qynx-updates|qynx-passkeys|qynx-media-bridge)\.js$/.test(url.pathname) && url.searchParams.has('v');
  const asset = /^\/assets\/(fonts\/MaterialIcons-Regular.otf|shaders\/[a-z_]+.frag|AssetManifest.bin|AssetManifest.bin.json|FontManifest.json|assets\/branding\/qynx_logo.jpg)$/.test(url.pathname);
  if (engine || app || asset) {
    const cacheName = engine ? RUNTIME_CACHE : SHELL_CACHE;
    let fromNetwork = false;
    const response = (async () => {
      try { const hit = await (await caches.open(cacheName)).match(request); if (hit) return hit; } catch (_) {}
      fromNetwork = true;
      return fetch(request);
    })();
    // Return the response stream immediately. Disk writes run independently;
    // quota/storage failures cannot delay startup or break a successful fetch.
    let cacheWrite = Promise.resolve();
    const delivery = response.then(result => {
      if (fromNetwork && result.ok && result.type === 'basic' && !/no-store/i.test(result.headers.get('Cache-Control') || '')) {
        const copy = result.clone();
        cacheWrite = caches.open(cacheName).then(cache => cache.put(request, copy)).catch(() => {});
      }
      return result;
    });
    event.respondWith(delivery);
    event.waitUntil(delivery.then(() => cacheWrite).catch(() => {}));
    return;
  }
  if (!SHELL.includes(url.pathname)) return;
  event.respondWith(fetch(request).catch(async error => {
    const hit = await caches.match(request).catch(() => null);
    if (hit) return hit;
    throw error;
  }));
});
