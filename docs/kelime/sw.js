const CACHE = 'kelime-5b9a3d792e';
const FILES = ['./', 'index.html', 'words.js', 'manifest.webmanifest', 'icon-180.png', 'icon-192.png', 'icon-512.png'];
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES.map(f => new Request(f, {cache: 'reload'})))).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil((async () => {
  const old = (await caches.keys()).filter(k => k.startsWith('kelime-') && k !== CACHE);
  await Promise.all(old.map(k => caches.delete(k)));
  await self.clients.claim();
  /* Eski sürümle açılmış sayfayı yenile. Beklenmez: sayfa, bu olay bitince yüklenir. Yarım oyun kayıtlıdır. */
  if (old.length) for (const c of await self.clients.matchAll({type: 'window'})) c.navigate(c.url).catch(() => {});
})()));
self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET') return;
  e.respondWith(caches.match(e.request, {ignoreSearch: true}).then(r => r || fetch(e.request)));
});
