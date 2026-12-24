'use strict';

// Keeps one whole release of the app on this computer, so it opens without
// internet.
//
// COPY describes that release. scripts/build_offline_app.mjs fills it in after
// the build. While it is null (a plain `flutter run`) this worker keeps nothing
// and removes itself, so deploying the file unfilled is also the way to switch
// offline opening off for everyone.
//
// The one rule everything here follows: files of two releases never mix. The
// chunk names of a build mean nothing to the next one, so a page gets all its
// files from one copy, and the next copy only takes over when no page is using
// the present one.
const COPY = null;

const APP = 'smartshelf-app-';
const OUTSIDE = 'smartshelf-outside';

// The drawing engine, the Firebase scripts and the fallback fonts. They come
// from Google with the version in the address, so a copy never goes stale.
const isOutside = (url) =>
  (url.host === 'www.gstatic.com' &&
    /^\/(flutter-canvaskit|firebasejs)\//.test(url.pathname)) ||
  url.host === 'fonts.gstatic.com';

const isHome = (path) => {
  if (COPY.home === '/') return path === '/' || path === '/index.html';
  return path === COPY.home || path.startsWith(COPY.home + '/');
};

const hex = (buffer) =>
  [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, '0')).join('');
const sha256 = async (buffer) => hex(await crypto.subtle.digest('SHA-256', buffer));

const TYPES = {
  js: 'text/javascript; charset=utf-8',
  json: 'application/json',
};

/** Fetches [path] and only accepts the very bytes this release was built with. */
async function fetchExact(path, hash) {
  // An asset can sit in the browser's own cache for a year under the same name,
  // so an old one is asked for again rather than trusted.
  for (const cache of ['default', 'reload']) {
    const response = await fetch(path, { cache, credentials: 'same-origin' });
    if (!response.ok || response.redirected) continue;
    if ((await sha256(await response.clone().arrayBuffer())) === hash) return response;
  }
  throw new Error(`${path} is not the file of release ${COPY.id}`);
}

/** The same outside files the last copy used, in the versions this one needs. */
async function outsideForThisRelease() {
  const cache = await caches.open(OUTSIDE);
  const have = (await cache.keys()).map((r) => r.url);
  const want = new Set();
  for (const url of have) {
    want.add(
      url
        .replace(/(\/flutter-canvaskit\/)[^/]+/, `$1${COPY.engine}`)
        .replace(/(\/firebasejs\/)[^/]+/, `$1${COPY.firebase}`)
    );
  }
  await keepOutside([...want]);
}

async function keepOutside(urls) {
  const cache = await caches.open(OUTSIDE);
  await Promise.all(
    urls.map(async (url) => {
      if (!isOutside(new URL(url)) || (await cache.match(url))) return;
      const response = await fetch(url, { mode: 'cors', credentials: 'omit' });
      if (!response.ok) throw new Error(`${url} answered ${response.status}`);
      await cache.put(url, response);
    })
  );
}

let filling = null;
const fill = () => (filling ??= fillNow().finally(() => (filling = null)));

async function fillNow() {
  const name = APP + COPY.id;
  // Going back to an earlier release installs a worker whose copy may be the one
  // in use. It is whole, and must not be touched, least of all by a failure.
  if (await caches.match(COPY.home, { cacheName: name })) return outsideForThisRelease();
  try {
    const cache = await caches.open(name);
    const home = await fetchExact(COPY.home, COPY.homeHash);
    const pack = await (await fetchExact(COPY.pack, COPY.packHash)).json();
    for (const [path, text] of Object.entries(pack)) {
      await cache.put(
        path,
        new Response(text, {
          headers: { 'Content-Type': TYPES[path.split('.').pop()] ?? 'text/plain; charset=utf-8' },
        })
      );
    }
    await Promise.all(
      Object.entries(COPY.files).map(async ([path, hash]) =>
        cache.put(path, await fetchExact(path, hash))
      )
    );
    await outsideForThisRelease();
    // Last, because a copy counts as whole once its page is in it.
    await cache.put(COPY.home, home);
  } catch (error) {
    await caches.delete(name);
    throw error;
  }
}

self.addEventListener('install', (event) => {
  if (!COPY) {
    self.skipWaiting();
    return;
  }
  // No skipWaiting: pages of the present release may be open.
  event.waitUntil(fill());
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const keep = COPY ? [APP + COPY.id, OUTSIDE] : [];
      for (const name of await caches.keys()) {
        if (name.startsWith('smartshelf-') && !keep.includes(name)) await caches.delete(name);
      }
      if (!COPY) {
        await self.registration.unregister();
        return;
      }
      const cache = await caches.open(OUTSIDE);
      for (const request of await cache.keys()) {
        const version = request.url.match(/\/(flutter-canvaskit|firebasejs)\/([^/]+)\//);
        if (version && ![COPY.engine, COPY.firebase].includes(version[2])) {
          await cache.delete(request);
        }
      }
    })()
  );
});

/** Whether only one page shows the app, counting every tab. */
async function onlyOnePage() {
  for (let look = 0; look < 5; look++) {
    const all = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    if (all.filter((c) => isHome(new URL(c.url).pathname)).length <= 1) return true;
    // A page that was just loaded again counts twice for a moment.
    await new Promise((r) => setTimeout(r, 80));
  }
  return false;
}

self.addEventListener('message', (event) => {
  if (!COPY) return;
  const { type, urls, release } = event.data ?? {};
  if (type === 'outside') {
    event.waitUntil(keepOutside(urls ?? []).catch(() => {}));
  } else if (type === 'claim' && release === COPY.id) {
    event.waitUntil(onlyOnePage().then((alone) => alone && self.clients.claim()));
  } else if (type === 'take-over') {
    // Another tab still runs the present release and will ask for its files.
    event.waitUntil(
      onlyOnePage().then((alone) => {
        event.ports[0]?.postMessage({ alone });
        if (alone) return self.skipWaiting();
      })
    );
  }
});

async function fromCopy(event, path) {
  const cache = await caches.open(APP + COPY.id);
  const kept = await cache.match(path, { ignoreSearch: true });
  if (kept) return kept;
  // The browser threw the copy away. This visit works as it would without one,
  // and the copy is made again behind it.
  if (path === COPY.home) event.waitUntil(fill().catch(() => {}));
  return fetch(event.request);
}

async function fromOutside(event) {
  const cache = await caches.open(OUTSIDE);
  const kept = await cache.match(event.request.url);
  if (kept) return kept;
  const response = await fetch(event.request);
  if (response.ok && response.type === 'cors') {
    event.waitUntil(cache.put(event.request.url, response.clone()));
  }
  return response;
}

// At start Firebase asks Google about the signed-in person and holds everything
// up for the answer. Without one it goes on with what it knows, but on a phone
// with signal and no internet the answer neither comes nor fails, for a minute.
// Only the first question of a page is cut short: a slow line must still be able
// to renew a sign-in later.
const ACCOUNT = /(identitytoolkit\.googleapis\.com\/v1\/accounts:lookup|securetoken\.googleapis\.com\/v1\/token)\b/;
const ACCOUNT_LIMIT = 4000;
const askedBefore = new Set();

function askAccount(event) {
  const key = `${event.clientId} ${new URL(event.request.url).pathname}`;
  if (askedBefore.has(key)) return;
  askedBefore.add(key);
  const limit = new Promise((r) => setTimeout(() => r(Response.error()), ACCOUNT_LIMIT));
  event.respondWith(Promise.race([fetch(event.request), limit]));
}

self.addEventListener('fetch', (event) => {
  const { request } = event;
  if (!COPY) return;
  if (request.method === 'POST' && ACCOUNT.test(request.url)) askAccount(event);
  if (request.method !== 'GET' || request.headers.has('range')) return;
  const url = new URL(request.url);
  if (isOutside(url)) {
    event.respondWith(fromOutside(event));
  } else if (url.origin === self.location.origin) {
    if (request.mode === 'navigate') {
      if (isHome(url.pathname)) event.respondWith(fromCopy(event, COPY.home));
    } else if (COPY.packed.test(url.pathname) || url.pathname in COPY.files) {
      event.respondWith(fromCopy(event, url.pathname));
    }
  }
});
