// SafeDox service worker.
// Goal: make the app installable and let the interface open offline.
// It NEVER caches /api responses — those contain private document metadata.
// Strategy for the app shell: network-first (so updates show up immediately),
// falling back to the saved copy when you're offline.

const CACHE = 'safedox-shell-v22';
const SHELL = [
  '/', '/index.html', '/style.css', '/app.js', '/api.js', '/crypto.js', '/storage.js', '/about.js', '/pwa.js', '/icons.js',
  '/fonts/fonts.css', '/manifest.webmanifest', '/icons/icon-192.png', '/icons/icon-512.png',
  '/installsheet.js', '/landing.js', '/polish.css', '/polish.js', '/vendor/pdf.min.js', '/vendor/pdf.worker.min.js', '/vendor/mammoth.browser.min.js',
];

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  const url = new URL(req.url);
  if (req.method !== 'GET' || url.origin !== self.location.origin) return;
  if (url.pathname.startsWith('/api/')) return; // private data: never cached
  if (url.pathname.startsWith('/downloads/') || url.pathname === '/download') return; // big files / always fresh

  event.respondWith(
    fetch(req)
      .then((res) => {
        if (res.ok) {
          const copy = res.clone();
          caches.open(CACHE).then((c) => c.put(req, copy));
          return res;
        }
        // Server answered with an error (e.g. 502 while Render restarts): prefer the saved copy so the
        // app shell and the PDF viewer files keep working.
        return caches.match(req).then((hit) => hit || res);
      })
      .catch(() => caches.match(req).then((hit) => hit || (req.mode === 'navigate' ? caches.match('/index.html') : Response.error()))),
  );
});
