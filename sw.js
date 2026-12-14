const CACHE = 'integrame-9003403fde';
const FILES = ["./", "index.html", "pen.js", "model.json", "puzzles.json", "manifest.webmanifest", "apple-touch-icon.png", "img/001.jpg", "img/002.jpg", "img/003.jpg", "img/004.jpg", "img/005.jpg", "img/007.jpg", "img/008.jpg", "img/009.jpg", "img/010.jpg", "img/011.jpg", "img/012.jpg", "img/013.jpg", "img/014.jpg", "img/015.jpg", "img/016.jpg", "img/017.jpg", "img/018.jpg", "img/019.jpg", "img/020.jpg", "img/021.jpg", "img/023.jpg", "img/024.jpg", "img/025.jpg", "img/026.jpg", "img/027.jpg", "img/028.jpg", "img/029.jpg", "img/030.jpg", "img/031.jpg", "img/033.jpg", "img/034.jpg", "img/035.jpg", "img/037.jpg", "img/038.jpg", "img/039.jpg", "img/040.jpg", "img/041.jpg", "img/042.jpg", "img/043.jpg", "img/044.jpg", "img/045.jpg", "img/048.jpg", "img/049.jpg", "img/050.jpg", "img/051.jpg", "img/052.jpg", "img/053.jpg", "img/054.jpg", "img/055.jpg", "img/056.jpg", "img/057.jpg", "img/058.jpg", "img/059.jpg", "img/061.jpg"];
self.addEventListener('install', e => { self.skipWaiting(); e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES)).catch(() => {})); });
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET') return;
  const same = new URL(e.request.url).origin === location.origin;
  e.respondWith((same ? fetch(e.request.url, {cache: 'no-cache'}) : fetch(e.request)).then(r => {
    if (r.ok || r.type === 'opaque') { const cp = r.clone(); caches.open(CACHE).then(c => c.put(e.request, cp)); }
    return r;
  }).catch(() => caches.match(e.request, {ignoreSearch: true}).then(r => r || caches.match('index.html'))));
});
