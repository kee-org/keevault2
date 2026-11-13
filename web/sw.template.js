// Kee Vault 2 service worker. Template: tool/generate_sw.dart fills in BUILD_ID and PRECACHE and writes build/web/sw.js.
//
// Hand written and dependency free on purpose (this is the most privileged script of a password manager).
//
// - Install: fetch the files of this build, verify their SHA-256 and store them in a cache for this build. If anything is
//   missing or does not match, the install fails and the previous version (if any) stays in charge.
// - Only what this browser uses: Flutter's loader picks one compiled program (dart2wasm or dart2js) and one renderer
//   variant (canvaskit/...) per browser, and each of those is a group in PRECACHE. Files without a group are always stored.
//   Of the groups, install stores those this browser used with the previous version (recorded in META_CACHE), or nothing
//   on a first install, because the page has loaded them from the network already and reports them once this worker is
//   active ('usedFiles' from flutter_bootstrap.js). With no record when replacing an older worker (Kee Vault 1, for one),
//   it guesses as the loader would. A group file that is requested but not stored is fetched, verified and stored with the
//   rest of its group, so a wrong guess costs one download (and the offline start until then).
// - Layout: every file of a build except the entry points lives in its own directory, b/<BUILD_ID>/ (tool/generate_sw.dart), whose
//   content never changes. A CDN or browser can therefore never hold a different file at a URL of this build, and files of
//   an older build stay where they are for pages that still use them. The PRECACHE urls include that directory.
// - Fetch: same-origin GETs for files of this build, and navigations to the app itself, come from that cache, so the app
//   starts offline. Everything cross-origin (the APIs, S3, analytics, the account site) is never touched, so vault data
//   and tokens are never cached by the worker.
// - Kee Vault 1 used a worker at this same URL (cache "kee-static-cache"). This worker does not take over from it by force,
//   because Kee Vault 1 reloads its tabs as soon as their worker changes and a tab may hold unsaved changes. It waits like
//   any update until Kee Vault 1 hands over: its "update available" button, and its worker on a navigation when only one
//   tab is open, send the plain string 'skipWaiting'. The v1 cache is deleted when this worker activates.
'use strict';

const BUILD_ID = '__BUILD_ID__';
const PRECACHE = __PRECACHE__;

const BUILD_CACHE_PREFIX = 'kv2-b-';
const BUILD_CACHE = BUILD_CACHE_PREFIX + BUILD_ID;
// Kept across versions: which groups this browser used ({buildId, groups}), so that the next version stores the same ones
const META_CACHE = 'kv2-meta';
// Fonts for glyphs that were not precached are cached when first used and kept across versions (under their path
// within the build, so that the next build finds them)
const RUNTIME_FONT_CACHE = 'kv2-fonts';
const V1_CACHE = 'kee-static-cache';
const CHANNEL = 'kv2-sw';

const scopeUrl = new URL(self.registration.scope);
const scopePath = scopeUrl.pathname;
const BUILD_PATH = scopePath + 'b/' + BUILD_ID + '/';
const precacheUrls = new Map(PRECACHE.map((entry) => [new URL(entry.url, scopeUrl).href, entry]));
// index.html is stored (and served) as the scope URL itself
const INDEX_KEY = scopeUrl.href;
const USED_GROUPS_KEY = new URL('__kv2/used-groups', scopeUrl).href;
const ALL_GROUPS = new Set(PRECACHE.filter((entry) => entry.group).map((entry) => entry.group));

function cacheKey(entry) {
  return entry.url === 'index.html' ? INDEX_KEY : new URL(entry.url, scopeUrl).href;
}

function toKey(url) {
  const u = new URL(url);
  u.hash = '';
  u.search = '';
  return u.href;
}

async function sha256Base64(buffer) {
  const digest = await crypto.subtle.digest('SHA-256', buffer);
  let binary = '';
  for (const byte of new Uint8Array(digest)) binary += String.fromCharCode(byte);
  return btoa(binary);
}

async function fetchVerified(entry, cacheMode) {
  const request = new Request(new URL(entry.url, scopeUrl).href, { cache: cacheMode, credentials: 'same-origin' });
  const response = await fetch(request);
  if (!response.ok) throw new Error('Precache fetch failed (' + response.status + ') for ' + entry.url);
  const actual = await sha256Base64(await response.clone().arrayBuffer());
  if (actual !== entry.hash) throw new Error('Precache hash mismatch for ' + entry.url);
  return response;
}

async function precacheOne(cache, entry) {
  // 'reload' bypasses the HTTP cache so that a stale CDN or browser copy can never be recorded as this build
  await cache.put(cacheKey(entry), await fetchVerified(entry, 'reload'));
}

async function readUsedGroups() {
  try {
    const hit = await (await caches.open(META_CACHE)).match(USED_GROUPS_KEY);
    const used = hit && (await hit.json());
    return used && typeof used.buildId === 'string' && Array.isArray(used.groups) ? used : null;
  } catch (e) {
    return null;
  }
}

let recording = Promise.resolve();
function recordUsedGroups(groups) {
  // One at a time, since each reads the record the previous one wrote. Groups add up within a build (a browser can choose
  // differently another time, for example without WebGL) and start again with the next one.
  recording = recording
    .then(async () => {
      const used = await readUsedGroups();
      const sameBuild = used && used.buildId === BUILD_ID;
      if (sameBuild && groups.every((group) => used.groups.includes(group))) return;
      const merged = new Set(sameBuild ? used.groups : []);
      for (const group of groups) merged.add(group);
      const body = JSON.stringify({ buildId: BUILD_ID, groups: [...merged] });
      await (await caches.open(META_CACHE)).put(USED_GROUPS_KEY, new Response(body, { headers: { 'Content-Type': 'application/json' } }));
    })
    .catch((e) => console.warn('Could not record the groups in use:', e));
  return recording;
}

// Which browsers may run the Wasm build: the same list as WASM_ALLOW_LIST in web/flutter_bootstrap.js, which passes it to
// Flutter's loader (test/web_build_choice_test.dart keeps them equal).
const WASM_ALLOW_LIST = /*__KV_WASM_ALLOW_LIST__*/{ blink: true, gecko: true, webkit: false, unknown: false };

// What Flutter's loader (flutter.js) chooses: the same as chosenGroups() in web/flutter_bootstrap.js, which says what it
// copies, but made from what a worker can see. A worker has no `navigator.vendor`, no `document` to ask about WebGL and no
// ImageDecoder, so the browser engine comes from the user agent and the rest is assumed from it: Chromium has ImageDecoder
// and WebGL is assumed to work (OffscreenCanvas says so where it exists). A wrong guess is safe: the file the page then
// asks for is fetched, verified and stored with the rest of its group.
function predictedGroups() {
  const ua = self.navigator.userAgent;
  let engine = 'unknown';
  if (/(Chrome|Chromium|Edg|CriOS)\//.test(ua)) engine = 'blink';
  else if (ua.includes('Firefox')) engine = 'gecko';
  else if (/AppleWebKit/.test(ua) && /Safari\//.test(ua)) engine = 'webkit';

  let supportsDart2Wasm = false;
  try {
    const firefox = ua.match(/firefox\/(\d+)/i);
    // Firefox before 147 has a WasmGC compiler bug that breaks dart2wasm builds
    if (engine === 'gecko' && (firefox ? parseInt(firefox[1], 10) : -1) < 147) {
      supportsDart2Wasm = false;
    } else {
      supportsDart2Wasm =
        WebAssembly.validate(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 95, 1, 120, 0])) &&
        WebAssembly.validate(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10, 10, 1, 8, 0, 65, 0, 253, 15, 253, 98, 11])) &&
        !WebAssembly.validate(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 4, 1, 96, 0, 0, 2, 23, 1, 14, 119, 97, 115, 109, 58, 106, 115, 45, 115, 116, 114, 105, 110, 103, 4, 99, 97, 115, 116, 0, 0]), { builtins: ['js-string'] }) &&
        WebAssembly.validate(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 4, 1, 96, 0, 0, 3, 2, 1, 0, 10, 13, 1, 11, 0, 2, 64, 31, 64, 1, 2, 0, 11, 11, 11]));
    }
  } catch (e) {
    // no WebAssembly
  }
  const hasImageCodecs = engine === 'blink';
  const hasChromiumBreakIterators = typeof Intl.v8BreakIterator !== 'undefined' && typeof Intl.Segmenter !== 'undefined';
  let hasWebGl = true;
  try {
    if (typeof OffscreenCanvas !== 'undefined') {
      const canvas = new OffscreenCanvas(1, 1);
      hasWebGl = !!(canvas.getContext('webgl2') || canvas.getContext('webgl'));
    }
  } catch (e) {
    // keep the assumption
  }

  const chromiumRenderer = hasImageCodecs && hasChromiumBreakIterators;
  const groups =
    supportsDart2Wasm && WASM_ALLOW_LIST[engine] === true && hasWebGl
      ? ['dart2wasm', chromiumRenderer ? 'canvaskit/skwasm' : 'canvaskit/skwasm_heavy']
      : ['dart2js', chromiumRenderer ? 'canvaskit/chromium' : 'canvaskit/canvaskit'];
  return new Set(groups.filter((group) => ALL_GROUPS.has(group)));
}

async function groupsToPrecache() {
  const used = await readUsedGroups();
  if (used && used.groups.length > 0 && used.groups.every((group) => ALL_GROUPS.has(group))) return new Set(used.groups);
  // A first install: the page reports what it loaded once this worker is active
  if (!self.registration.active) return new Set();
  return predictedGroups();
}

async function install() {
  const cache = await caches.open(BUILD_CACHE);
  try {
    const groups = await groupsToPrecache();
    const queue = PRECACHE.filter((entry) => !entry.group || groups.has(entry.group));
    const workers = [];
    for (let i = 0; i < 6; i++) {
      workers.push(
        (async () => {
          for (let entry = queue.shift(); entry; entry = queue.shift()) await precacheOne(cache, entry);
        })(),
      );
    }
    await Promise.all(workers);
  } catch (e) {
    // A partial cache must never become active
    await caches.delete(BUILD_CACHE);
    throw e;
  }
  if (self.registration.active) {
    // An older version of this app is running: tell its pages that an update is ready to be applied
    new BroadcastChannel(CHANNEL).postMessage({ type: 'updateReady', buildId: BUILD_ID });
  }
}

// Stores a file of this build if it is not stored yet, verified. Used only by the active worker, for group files.
const storing = new Map();
function storeIfMissing(entry) {
  let pending = storing.get(entry.url);
  if (!pending) {
    pending = (async () => {
      const cache = await caches.open(BUILD_CACHE);
      if (await cache.match(cacheKey(entry))) return;
      let response;
      try {
        // Usually still in the HTTP cache from the page's own request; the hash shows whether that copy is this build's
        response = await fetchVerified(entry, 'default');
      } catch (e) {
        response = await fetchVerified(entry, 'reload');
      }
      await cache.put(cacheKey(entry), response);
    })().finally(() => storing.delete(entry.url));
    storing.set(entry.url, pending);
  }
  return pending;
}

/** Records [groups] as used by this browser and stores all of their files (the JS build loads its deferred parts later) */
async function useGroups(groups) {
  if (groups.length === 0) return;
  await recordUsedGroups(groups);
  await Promise.all(PRECACHE.filter((entry) => groups.includes(entry.group)).map(storeIfMissing));
}

async function activate() {
  const names = await caches.keys();
  await Promise.all(
    names
      .filter((name) => name === V1_CACHE || (name.startsWith(BUILD_CACHE_PREFIX) && name !== BUILD_CACHE))
      .map((name) => caches.delete(name)),
  );
  await self.clients.claim();
}

self.addEventListener('install', (event) => event.waitUntil(install()));
self.addEventListener('activate', (event) => event.waitUntil(activate()));

self.addEventListener('message', (event) => {
  const data = event.data || {};
  // The string form is what Kee Vault 1's page and worker send to a waiting worker
  if (data.type === 'skipWaiting' || data === 'skipWaiting') {
    self.skipWaiting();
  } else if (data.type === 'applyIfAlone') {
    event.waitUntil(
      self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clients) => {
        if (clients.length <= 1) return self.skipWaiting();
      }),
    );
  } else if (data.type === 'getBuildId' && event.source) {
    event.source.postMessage({ type: 'buildId', buildId: BUILD_ID });
  } else if (data.type === 'getPredictedGroups' && event.source) {
    // For tool/e2e_web, which compares the guess with what the loader really fetches
    event.source.postMessage({ type: 'predictedGroups', groups: [...predictedGroups()] });
  } else if (data.type === 'usedFiles' && Array.isArray(data.urls)) {
    // From flutter_bootstrap.js once the app runs: the files the page loaded (Resource Timing), which on a first visit it
    // fetched before this worker was in control
    const groups = new Set();
    for (const url of data.urls) {
      try {
        const entry = precacheUrls.get(toKey(url));
        if (entry && entry.group) groups.add(entry.group);
      } catch (e) {
        // not a URL
      }
    }
    event.waitUntil(useGroups([...groups]).catch((e) => console.warn('Could not store the files in use:', e)));
  }
});

async function cachedOrNetwork(request, key) {
  const cache = await caches.open(BUILD_CACHE);
  const hit = await cache.match(key);
  return hit || fetch(request);
}

async function buildFile(event, entry) {
  const cache = await caches.open(BUILD_CACHE);
  const hit = await cache.match(cacheKey(entry));
  if (hit || !entry.group) return hit || fetch(event.request);
  // A program or renderer this browser had not used (or a wrong guess): store it, with the rest of its group, and serve it
  event.waitUntil(useGroups([entry.group]).catch((e) => console.warn('Could not store the files in use:', e)));
  try {
    await storeIfMissing(entry);
    const stored = await cache.match(cacheKey(entry));
    if (stored) return stored;
  } catch (e) {
    // the network copy below is what the page gets anyway
  }
  return fetch(event.request);
}

async function fontResponse(request, key) {
  const cache = await caches.open(RUNTIME_FONT_CACHE);
  const hit = await cache.match(key);
  if (hit) return hit;
  const response = await fetch(request);
  if (response.ok) await cache.put(key, response.clone());
  return response;
}

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  // APIs, S3, analytics and the account site are never intercepted
  if (url.origin !== self.location.origin) return;

  if (request.mode === 'navigate') {
    // Only the app itself; other paths on the host (for example static pages) go to the network
    if (url.pathname === scopePath || url.pathname === scopePath + 'index.html') {
      event.respondWith(cachedOrNetwork(request, INDEX_KEY));
    }
    return;
  }

  const entry = precacheUrls.get(toKey(request.url));
  if (entry) {
    event.respondWith(buildFile(event, entry));
  } else if (url.pathname.startsWith(BUILD_PATH + 'fonts/')) {
    event.respondWith(fontResponse(request, new URL(url.pathname.substring(BUILD_PATH.length), scopeUrl).href));
  }
});
