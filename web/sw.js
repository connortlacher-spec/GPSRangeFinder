// Offline support: app shell cached on install; satellite tiles cached as they are seen.
// App files are fetched network-first, so a new version arrives as soon as there is signal.
const VERSION = 'rf-v2';
const SHELL = ['./', 'index.html', 'core.js', 'manifest.webmanifest',
  'fonts/barlow-sc-500.woff2', 'fonts/barlow-sc-600.woff2', 'fonts/barlow-sc-700.woff2',
  'icons/icon-180.png', 'icons/icon-192.png', 'icons/icon-512.png',
  'courses/coursepack-esplanade-at-azario.json', 'courses/coursepack-calusa-country-club.json'];
const TILES = 'rf-tiles';
const MAX_TILES = 6000;

self.addEventListener('install', e => {
  e.waitUntil(caches.open(VERSION).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== VERSION && k !== TILES).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

async function trim() {
  const c = await caches.open(TILES), keys = await c.keys();
  for (let i = 0; i < keys.length - MAX_TILES; i++) await c.delete(keys[i]);
}

self.addEventListener('fetch', e => {
  const req = e.request, url = new URL(req.url);
  if (req.method !== 'GET') return;
  if (url.hostname === 'server.arcgisonline.com') {
    // Tiles: cache first; fetch with CORS so the cached copy is readable and small.
    e.respondWith(caches.open(TILES).then(async c => {
      const hit = await c.match(req.url);
      if (hit) return hit;
      const res = await fetch(req.url, { mode: 'cors' });
      if (res.ok) { c.put(req.url, res.clone()); if (Math.random() < 0.02) trim(); }
      return res;
    }));
    return;
  }
  if (url.origin !== location.origin) return;
  // App files: network first (so updates arrive), cache when offline.
  e.respondWith(fetch(req).then(res => {
    if (res.ok) { const copy = res.clone(); caches.open(VERSION).then(c => c.put(req, copy)); }
    return res;
  }).catch(() => caches.match(req, { ignoreSearch: true }).then(r => r || (req.mode === 'navigate' ? caches.match('index.html') : Response.error()))));
});
