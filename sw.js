const CACHE = 'mubase-tickets-v3';
const ASSETS = [
  './', './index.html', './print.html', './scan.html', './entree.html', './rapports.html',
  './config.js', './manifest.webmanifest',
  './assets/logo.png', './assets/icon-192.png', './assets/icon-512.png', './assets/apple-touch-icon.png',
  './assets/fighters-bg.jpg',
  './assets/combatant1-gauche.jpg', './assets/combatant1-droit.jpg',
  './assets/combatant2-gauche.jpg', './assets/combatant2-droit.jpg',
  './assets/combatant3-gauche.jpg', './assets/combatant3-droit.jpg',
  './assets/qrcode.min.js', './assets/jsQR.js'
];
self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(ASSETS)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET') return;
  // Le scan et les données doivent toujours être frais → réseau d'abord, cache en secours
  e.respondWith(
    fetch(e.request).then(res => {
      const copy = res.clone();
      caches.open(CACHE).then(c => c.put(e.request, copy));
      return res;
    }).catch(() => caches.match(e.request).then(hit => hit || caches.match('./index.html')))
  );
});
