importScripts('/qynx-media-worker.js?v=__QYNX_RELEASE__');
const SHELL_CACHE = 'qynx-shell-__QYNX_RELEASE__';
const RUNTIME_CACHE = 'qynx-runtime-a804b261645ef8c13eb3d5c44a5c2fb0340c5539';
const SHELL = ['/', '/index.html', '/manifest.json', '/icons/medflux-192.png', '/icons/medflux-512.png'];
const BUILD_PATH = '/qynx-builds/__QYNX_RELEASE__/';
const OFFLINE_BUILD = [
  ...['main.dart', 'flutter_bootstrap', 'qynx-startup', 'qynx-updates',
    'qynx-passkeys', 'qynx-media-bridge'].map(name => `${BUILD_PATH}${name}.js?v=__QYNX_RELEASE__`),
  ...['AssetManifest.bin', 'AssetManifest.bin.json', 'FontManifest.json',
    'fonts/MaterialIcons-Regular.otf', 'fonts/fallback/Roboto-Regular.ttf',
    'assets/branding/medflux_icon.jpg', 'assets/study/guide.json'].map(name => `${BUILD_PATH}assets/${name}`),
];
const OFFLINE_ENGINE = ['/canvaskit/', '/canvaskit/chromium/'].flatMap(path =>
  [`${path}canvaskit.js`, `${path}canvaskit.wasm`]);
const OFFLINE_REFERENCE = ['index', ...Array.from({length: 16}, (_, part) =>
  `part-${String(part).padStart(2, '0')}`)].map(name => `${BUILD_PATH}assets/assets/study/reference/${name}.bin`);
self.addEventListener('install', event => {
  // Cache only public shell/guide assets. Cache failure cannot block online access.
  event.waitUntil(Promise.allSettled([
    caches.open(SHELL_CACHE).then(cache => cache.addAll([...SHELL, ...OFFLINE_BUILD])),
    caches.open(SHELL_CACHE).then(cache => cache.addAll(OFFLINE_REFERENCE)),
    caches.open(RUNTIME_CACHE).then(cache => cache.addAll(OFFLINE_ENGINE)),
  ]));
  // First install can activate immediately; upgrades wait for explicit consent.
  if (!self.registration.active) self.skipWaiting();
});
self.addEventListener('activate', event => event.waitUntil((async () => {
  // Never delete files underneath another open copy of the installed app.
  const clients = await self.clients.matchAll({type:'window', includeUncontrolled:true});
  if (clients.length === 0) {
    const keys = await caches.keys();
    await Promise.all(keys.filter(key =>
      (key.startsWith('qynx-shell-') && key !== SHELL_CACHE) ||
      (key.startsWith('qynx-runtime-') && key !== RUNTIME_CACHE)
    ).map(key => caches.delete(key)));
  }
  await self.clients.claim();
})()));
self.addEventListener('message', event => {
  const source = event.source, data = event.data;
  if (!source?.url || new URL(source.url).origin !== self.location.origin) return;
  if (data?.type === 'qynx-activate-update' && data.revision === SHELL_CACHE.slice('qynx-shell-'.length)) {
    event.waitUntil(self.skipWaiting());
  }
});
self.addEventListener('fetch', event => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== self.location.origin ||
      request.headers.has('Authorization') || request.headers.has('Range')) return;
  const engine = /^\/canvaskit\/[a-zA-Z0-9_./-]+\.(wasm|js)$/.test(url.pathname);
  const app = /^\/(main\.dart|flutter_bootstrap|qynx-startup|qynx-updates|qynx-passkeys|qynx-media-bridge)\.js$/.test(url.pathname) && url.searchParams.has('v');
  const pinned = /^\/qynx-builds\/([a-f0-9]{16})\/(?:[a-zA-Z0-9_.-]+\.js|assets\/[a-zA-Z0-9_./-]+)$/.exec(url.pathname);
  if (engine || app || pinned) {
    // The request chooses its release, even when an older worker controls it.
    const rawRevision = pinned?.[1] || url.searchParams.get('v') || '';
    if (!engine && !/^[a-zA-Z0-9_-]{1,32}$/.test(rawRevision)) return;
    const cacheName = engine ? RUNTIME_CACHE : 'qynx-shell-' + rawRevision;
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
  event.respondWith(fetch(request, {cache:'no-store'}).catch(async error => {
    const cache = await caches.open(SHELL_CACHE).catch(() => null);
    const hit = await cache?.match(request, {ignoreSearch:true}).catch(() => null);
    if (hit) return hit;
    throw error;
  }));
});
