/* Lingolex service worker
   Two jobs on a static host (GitHub Pages can't set response headers):
   1. Add COOP/COEP to every response so SharedArrayBuffer + WASM threads work.
   2. Keep the app shell available offline and cache speech models once downloaded.
   Model requests are cache-first (they never change); pages are network-first so deploys show up immediately. */

const SHELL = "lingolex-shell-v2";
const MODELS = "lingolex-models-v1";
const MODEL_RE = /\.tzf\.gz$/i;

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil((async () => {
  const keep = new Set([SHELL, MODELS]);
  const keys = await caches.keys();
  await Promise.all(keys.filter((k) => !keep.has(k)).map((k) => caches.delete(k).catch(() => {})));
  await self.clients.claim();
})()));

function isolate(res) {
  if (!res || res.status === 0) return res; // opaque cross-origin response: leave untouched
  const headers = new Headers(res.headers);
  headers.set("Cross-Origin-Opener-Policy", "same-origin");
  headers.set("Cross-Origin-Embedder-Policy", "require-corp");
  headers.set("Cross-Origin-Resource-Policy", "cross-origin");
  return new Response(res.body, { status: res.status, statusText: res.statusText, headers });
}

async function handle(event) {
  const req = event.request;
  if (req.method !== "GET") return fetch(req);
  const url = new URL(req.url);
  if (url.protocol !== "http:" && url.protocol !== "https:") return fetch(req);
  // Range requests (media seeking) are passed straight through, untouched.
  if (req.headers.has("range")) return isolate(await fetch(req));

  const sameOrigin = url.origin === self.location.origin;

  if (MODEL_RE.test(url.pathname)) {
    const cache = await caches.open(MODELS);
    const hit = await cache.match(req.url, { ignoreVary: true });
    if (hit) return isolate(hit);
    const res = await fetch(req);
    if (res.ok && res.status === 200) {
      const copy = res.clone();
      event.waitUntil(cache.put(req.url, copy).catch(() => {}));
    }
    return isolate(res);
  }

  if (!sameOrigin) {
    try { return isolate(await fetch(req)); }
    catch { return new Response("Offline", { status: 503, statusText: "Offline", headers: { "Content-Type": "text/plain" } }); }
  }

  const cache = await caches.open(SHELL);
  try {
    // "no-store" avoids conditional 304 responses inside the worker: always a fresh, complete 200.
    const res = await fetch(req.url, { cache: "no-store", credentials: "same-origin", redirect: "follow" });
    if (res.ok && res.status === 200 && !res.redirected) {
      const copy = res.clone();
      event.waitUntil(cache.put(req.url, copy).catch(() => {}));
    }
    return isolate(res);
  } catch {
    const hit = await cache.match(req.url, { ignoreVary: true });
    if (hit) return isolate(hit);
    if (req.mode === "navigate") {
      const scope = self.registration.scope;
      const shell = (await cache.match(new URL("index.html", scope).href, { ignoreVary: true })) ||
        (await cache.match(scope, { ignoreVary: true }));
      if (shell) return isolate(shell);
    }
    return new Response("Offline", { status: 503, statusText: "Offline", headers: { "Content-Type": "text/plain" } });
  }
}

self.addEventListener("fetch", (event) => {
  const req = event.request;
  if (req.cache === "only-if-cached" && req.mode !== "same-origin") return;
  event.respondWith(handle(event));
});
