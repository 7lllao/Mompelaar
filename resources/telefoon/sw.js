// --- Module Summary ---
// What: Service worker that lets the microphone page open without a connection, so recording never depends on the Mac.
// Connects to: index.html, teksten.js, app.js, opname.js, manifest and icons; /api/ requests always go to the network.
// Phase: 15 — texts file added 2026-12-22 (phase 10 base 2026-12-16).
// Decisions: B23; network first, cached copy only as fallback; only responses of our receiver (X-Dicteren) are cached.
const CACHE = 'dicteren-7';
const SHELL = ['/', '/teksten.js', '/app.js', '/opname.js', '/manifest.webmanifest', '/icoon-192.png', '/icoon-512.png'];
self.addEventListener('install', event => {
  event.waitUntil(caches.open(CACHE).then(cache => Promise.all(SHELL.map(path => fetch(path, {cache: 'no-store'})
    .then(response => { if (response.ok && response.headers.get('X-Dicteren') === '1') return cache.put(path, response); })
    .catch(() => {})))).then(() => self.skipWaiting()));
});
self.addEventListener('activate', event => {
  event.waitUntil(caches.keys()
    .then(names => Promise.all(names.filter(name => name !== CACHE).map(name => caches.delete(name))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'GET' || url.origin !== location.origin || url.pathname.startsWith('/api/')) return;
  event.respondWith(fetch(event.request).then(response => {
    if (response.ok && response.headers.get('X-Dicteren') === '1') {   // never cache a gateway's own page
      const copy = response.clone();
      caches.open(CACHE).then(cache => cache.put(event.request, copy));
    }
    return response;
  }).catch(() => caches.match(event.request, {ignoreSearch: true})));
});
