// Selah service worker: offline support (+ OneSignal notifications when set up)
try { importScripts("https://cdn.onesignal.com/sdks/web/v16/OneSignalSDK.sw.js"); } catch (e) {}
const V = "selah-v9";
const SHELL = ["./", "index.html", "config.js", "manifest.webmanifest", "icons/icon-192.png", "icons/icon-512.png", "icons/apple-touch-icon.png", "icons/favicon.png"];
self.addEventListener("install", e => { e.waitUntil(caches.open(V).then(c => c.addAll(SHELL)).then(() => self.skipWaiting())); });
self.addEventListener("activate", e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k.startsWith("selah-") && k !== V && k !== "selah-bible" && k !== "selah-fonts").map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener("fetch", e => {
  const r = e.request; if (r.method !== "GET") return;
  const u = new URL(r.url);
  if (u.hostname.endsWith("supabase.co") || u.hostname.includes("onesignal")) return; // always live
  if (u.pathname.includes("/bible/")) { // Bible books: keep once loaded
    e.respondWith(caches.open("selah-bible").then(async c => (await c.match(r)) || fetch(r).then(res => { if (res.ok) c.put(r, res.clone()); return res; })));
    return;
  }
  if (u.hostname.includes("fonts.googleapis.com") || u.hostname.includes("fonts.gstatic.com")) {
    e.respondWith(caches.open("selah-fonts").then(async c => (await c.match(r)) || fetch(r).then(res => { c.put(r, res.clone()); return res; }).catch(() => new Response("", {status: 503}))));
    return;
  }
  if (u.origin === location.origin) { // app files: fresh when online, cached when offline
    e.respondWith(fetch(r).then(res => { if (res.ok) caches.open(V).then(c => c.put(r, res.clone())); return res; }).catch(() => caches.match(r, {ignoreSearch: true}).then(m => m || caches.match("index.html"))));
  }
});
