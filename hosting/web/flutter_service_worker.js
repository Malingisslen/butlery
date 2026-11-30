// butlery.se served the Flutter web app until the app moved to app.butlery.se,
// and that app registered a service worker under this name. A browser that
// still holds it would keep showing the cached app instead of this site. The
// browser checks this URL for an update on its next visit; this version empties
// the old caches, removes itself and reloads the open pages from the network.
self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.map((key) => caches.delete(key)));
    await self.registration.unregister();
    const pages = await self.clients.matchAll({ type: 'window' });
    await Promise.all(pages.map((page) => page.navigate(page.url)));
  })());
});
