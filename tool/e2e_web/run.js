'use strict';
// Real-browser checks of the built web app: service worker install, offline start, updates and takeover (spec 8.6).
//   cd tool/e2e_web && npm install && node run.js            (uses ../../build/web and /snap/bin/chromium)
// Environment: BUILD_DIR, CHROME, DART (default "fvm dart"), ONLY (substrings of check names, separated by |), HEADFUL=1
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const puppeteer = require('puppeteer-core');
const { startServer } = require('./server');

const REPO = path.resolve(__dirname, '../..');
const BUILD_DIR = path.resolve(process.env.BUILD_DIR || path.join(REPO, 'build/web'));
const CHROME = process.env.CHROME || '/snap/bin/chromium';
const WORK = path.join(__dirname, '.work');
const ONLY = process.env.ONLY;

const results = [];
const notes = [];
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitFor(fn, { timeout = 30000, interval = 150, what = 'condition' } = {}) {
  const end = Date.now() + timeout;
  let last;
  for (;;) {
    try {
      last = await fn();
      if (last) return last;
    } catch (e) {
      last = e;
    }
    if (Date.now() > end) throw new Error(`Timed out waiting for ${what} (last: ${last && last.message ? last.message : JSON.stringify(last)})`);
    await sleep(interval);
  }
}

function assert(cond, message) {
  if (!cond) throw new Error('Assertion failed: ' + message);
}

function buildIdOf(dir) {
  const m = /const BUILD_ID = '([0-9a-f]+)'/.exec(fs.readFileSync(path.join(dir, 'sw.js'), 'utf8'));
  assert(m, `no BUILD_ID in ${dir}/sw.js`);
  return m[1];
}

/** The worker's file list: [{url, hash, group}] (group only for the compiled programs and renderer variants) */
function manifestOf(dir) {
  const m = /const PRECACHE = (\[[\s\S]*?\n\]);/.exec(fs.readFileSync(path.join(dir, 'sw.js'), 'utf8'));
  assert(m, `no PRECACHE in ${dir}/sw.js`);
  return JSON.parse(m[1]);
}

/** The path a manifest entry is stored under (index.html is stored as the scope URL) */
const storedPath = (entry) => (entry.url === 'index.html' ? '/' : '/' + entry.url);

/** The URL path of a file of the build in [dir]: every file except the entry points is in b/<build id>/ */
const inBuild = (file, dir = BUILD_DIR) => `/b/${buildIdOf(dir)}/${file}`;

/** The root files that say which build is current. They are the only files whose URL is the same in every build. */
const ENTRY_FILES = ['index.html', 'manifest.json', 'sw.js'];

/** Root files for search engines, AI agents and link previews (tool/generate_sw.dart crawlerFiles); sitemap.xml is prod only */
const CRAWLER_FILES = ['robots.txt', 'llms.txt', 'social.png'];

/**
 * What a host holds after several deploys: the entry points of [current] and the build directories of all of [dirs] (builds
 * are never deleted, and a deploy uploads the new directory before it replaces the entry points).
 */
function mergedDeploy(name, current, dirs) {
  const out = path.join(WORK, name);
  fs.rmSync(out, { recursive: true, force: true });
  fs.mkdirSync(path.join(out, 'b'), { recursive: true });
  for (const file of fs.readdirSync(current)) if (file !== 'b') fs.cpSync(path.join(current, file), path.join(out, file), { recursive: true });
  for (const dir of dirs) fs.cpSync(path.join(dir, 'b', buildIdOf(dir)), path.join(out, 'b', buildIdOf(dir)), { recursive: true });
  return out;
}

/** A copy of the build that differs only by an extra precached file, regenerated with the real generator. */
function makeVariant(name, files) {
  const dir = path.join(WORK, name);
  fs.rmSync(dir, { recursive: true, force: true });
  fs.cpSync(BUILD_DIR, dir, { recursive: true });
  for (const [rel, content] of Object.entries(files)) fs.writeFileSync(path.join(dir, rel), content);
  const [cmd, ...args] = (process.env.DART || 'fvm dart').split(' ');
  const generate = () => execFileSync(cmd, [...args, 'run', 'tool/generate_sw.dart', dir], { cwd: REPO, stdio: 'pipe' });
  // The generator first restores the plain layout of its own output, but with a template beside the worker it takes the
  // files at the root for a new build and deletes the old build directory (which is all of this copy). So restore first, with
  // no template (the generator then stops, as the template is missing: exit code 66), and generate with the template after.
  try {
    generate();
  } catch (e) {
    if (e.status !== 66) throw e;
  }
  fs.copyFileSync(path.join(REPO, 'web/sw.template.js'), path.join(dir, 'sw.template.js'));
  generate();
  return dir;
}

/** The paths the page itself asked for (not the service worker's own fetches) */
function trackRequests(page) {
  page.requested = new Set();
  page.on('request', (r) => page.requested.add(new URL(r.url()).pathname));
}

let browser;
const openContexts = [];
/**
 * A page in a new browser context. Unless [firstVisit], every page of the context behaves as a returning visitor's
 * (web/landing_mode.js): the app starts straight away, as it did before the first-visit page existed, which is what most
 * checks are about. The flag is set before each document loads because the app removes it while nobody is signed in.
 */
async function newPage(server, { log, firstVisit = false } = {}) {
  const context = await browser.createBrowserContext();
  openContexts.push(context);
  if (!firstVisit) {
    const plainNewPage = context.newPage.bind(context);
    context.newPage = async () => {
      const p = await plainNewPage();
      await p.evaluateOnNewDocument(() => {
        try {
          localStorage.setItem('kv.used', '1');
        } catch (e) {
          // opaque origin (about:blank)
        }
      });
      return p;
    };
  }
  const page = await context.newPage();
  trackRequests(page);
  page.errors = [];
  page.on('pageerror', (e) => page.errors.push(String(e)));
  page.on('console', (m) => {
    if (m.type() === 'error') page.errors.push(m.text());
    if (log) console.log('   [page]', m.type(), m.text());
  });
  page.context_ = context;
  return page;
}

const swInfo = (page) =>
  page.evaluate(async () => {
    const r = await navigator.serviceWorker.getRegistration();
    if (!r) return null;
    return {
      active: r.active ? r.active.state : null,
      waiting: !!r.waiting,
      installing: !!r.installing,
      controlled: !!navigator.serviceWorker.controller,
      script: r.active ? new URL(r.active.scriptURL).pathname : null,
    };
  });

const cacheNames = (page) => page.evaluate(() => caches.keys());

const cachedPaths = (page, id) =>
  page.evaluate(async (id) => (await (await caches.open('kv2-b-' + id)).keys()).map((r) => new URL(r.url).pathname), id);

/**
 * Waits until the build cache holds what this page needs offline: every file without a group, and every file of each group
 * (program, renderer) the page loaded. On a first visit those groups are stored after the page reports them. Returns them.
 */
async function offlineReady(page, id, dir = BUILD_DIR) {
  const manifest = manifestOf(dir);
  const groups = new Set(manifest.filter((e) => e.group && page.requested.has('/' + e.url)).map((e) => e.group));
  const needed = manifest.filter((e) => !e.group || groups.has(e.group)).map(storedPath);
  await waitFor(
    async () => {
      const have = new Set(await cachedPaths(page, id));
      return needed.every((p) => have.has(p));
    },
    { what: `the files for offline use (groups ${[...groups].join(', ')}) in kv2-b-${id}` },
  );
  return groups;
}

const askBuildId = (page, which = 'active') =>
  page.evaluate(
    (which) =>
      new Promise(async (resolve, reject) => {
        const r = await navigator.serviceWorker.getRegistration();
        const worker = r && r[which];
        if (!worker) return resolve(null);
        navigator.serviceWorker.addEventListener('message', (e) => {
          if (e.data && e.data.type === 'buildId') resolve(e.data.buildId);
        });
        worker.postMessage({ type: 'getBuildId' });
        setTimeout(() => reject(new Error('no reply from worker')), 5000);
      }),
    which,
  );

/** Collects the updateReady messages the page's BroadcastChannel listener receives */
const listenForUpdateReady = (page) =>
  page.evaluate(() => {
    window.__updates = [];
    const ch = new BroadcastChannel('kv2-sw');
    ch.onmessage = (e) => window.__updates.push(e.data);
  });

const appStarted = (page, timeout = 90000) =>
  waitFor(() => page.evaluate(() => !!document.querySelector('flt-glass-pane') && !document.getElementById('kv-loading')), {
    timeout,
    what: 'the Flutter app to start (flt-glass-pane present, loading screen removed)',
  });

async function installed(page, server, expectedBuildId, { reload = false } = {}) {
  await page.goto(server.origin + '/', { waitUntil: 'load' });
  if (reload) {
    await waitFor(async () => (await swInfo(page))?.active === 'activated', { timeout: 60000, what: 'activation' });
    await page.reload({ waitUntil: 'load' });
  }
  await waitFor(
    async () => {
      const info = await swInfo(page);
      return info && info.active === 'activated' && info.controlled;
    },
    { timeout: 120000, what: 'the service worker to be active and in control' },
  );
  if (expectedBuildId) {
    await waitFor(async () => (await cacheNames(page)).includes('kv2-b-' + expectedBuildId), { what: 'the build cache' });
  }
}

function describeReports(server) {
  const out = {};
  for (const raw of server.state.cspReports) {
    const r = raw['csp-report'] || raw;
    const key = [r['effective-directive'] || r['violated-directive'], r['blocked-uri'], r['source-file'] && r['source-file'].replace(/^https?:\/\/[^/]+/, ''), r['line-number'], (r['script-sample'] || '').slice(0, 70)].filter((x) => x !== undefined && x !== '').join(' | ');
    out[key] = (out[key] || 0) + 1;
  }
  return out;
}

/** Runs the app's Argon2 worker (argon2/argon2_worker.js) in the page, as lib/kdf/argon2_web.dart does */
const argon2Hash = (page) =>
  page.evaluate(async () => {
    const w = new Worker(window.kvBuildBase + 'argon2/argon2_worker.js');
    const enc = new TextEncoder();
    const result = await new Promise((resolve, reject) => {
      w.onmessage = (e) => (e.data.error ? reject(new Error(e.data.error)) : resolve(Array.from(new Uint8Array(e.data.hash))));
      w.onerror = (e) => reject(new Error('worker error ' + e.message));
      const password = enc.encode('password').buffer;
      const salt = enc.encode('somesaltsomesalt').buffer;
      w.postMessage({ id: 1, password, salt, memKiB: 64, iterations: 2, parallelism: 1, hashLen: 32, type: 2, version: 0x13 }, [password, salt]);
    });
    w.terminate();
    return result.map((b) => b.toString(16).padStart(2, '0')).join('');
  });

const askPredictedGroups = (page) =>
  page.evaluate(
    () =>
      new Promise(async (resolve, reject) => {
        const r = await navigator.serviceWorker.getRegistration();
        const worker = r && r.active;
        if (!worker) return reject(new Error('no active worker'));
        navigator.serviceWorker.addEventListener('message', (e) => {
          if (e.data && e.data.type === 'predictedGroups') resolve(e.data.groups);
        });
        worker.postMessage({ type: 'getPredictedGroups' });
        setTimeout(() => reject(new Error('no reply from worker')), 5000);
      }),
  );

/** The groups of the build whose files the page itself fetched (what the loader really chose) */
const loadedGroups = (page, dir = BUILD_DIR) =>
  [...new Set(manifestOf(dir).filter((e) => e.group && page.requested.has('/' + e.url)).map((e) => e.group))].sort();

/** Makes the page claim to be another browser engine, as Flutter's loader tells them apart (navigator.vendor and the user agent) */
const asBrowser = (page, { vendor, userAgent }) =>
  Promise.all([
    page.setUserAgent(userAgent),
    page.evaluateOnNewDocument((vendor) => Object.defineProperty(Navigator.prototype, 'vendor', { get: () => vendor, configurable: true }), vendor),
  ]);

/** Makes the page look like a browser without WasmGC, which is what makes Flutter's loader choose the JavaScript build */
const withoutWasmGc = (page) =>
  page.evaluateOnNewDocument(() => {
    const original = WebAssembly.validate.bind(WebAssembly);
    const gcProbe = [0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 95, 1, 120, 0].join();
    WebAssembly.validate = (bytes, ...rest) => (Array.from(new Uint8Array(bytes)).join() === gcProbe ? false : original(bytes, ...rest));
  });

const checks = [];
function check(name, fn) {
  checks.push({ name, fn });
}

// ---------------------------------------------------------------------------------------------------------------

check('install: stores the shared files and only the program and renderer this browser uses, verified; the app starts under cross-origin isolation', async ({ server }) => {
  const id = buildIdOf(BUILD_DIR);
  const page = await newPage(server);
  await installed(page, server, id);
  await appStarted(page);
  const groups = await offlineReady(page, id);
  const renderers = [...groups].filter((g) => g.startsWith('canvaskit/'));
  assert(groups.has('dart2wasm') && !groups.has('dart2js') && renderers.length === 1, 'expected the Wasm build and one renderer, the page loaded ' + [...groups]);
  const keys = await cachedPaths(page, id);
  const manifest = manifestOf(BUILD_DIR);
  const expected = manifest.filter((e) => !e.group || groups.has(e.group)).map(storedPath);
  assert(keys.length === expected.length && expected.every((p) => keys.includes(p)), `cache holds ${keys.length} entries, expected ${expected.length}: ${keys}`);
  for (const must of ['/', ...['main.dart.wasm', 'main.dart.mjs', 'flutter_bootstrap.js', 'argon2/argon2_worker.js'].map((f) => inBuild(f))]) {
    assert(keys.includes(must), `${must} is not precached`);
  }
  for (const not of ['main.dart.js', 'canvaskit/canvaskit.wasm', 'canvaskit/chromium/canvaskit.wasm'].map((f) => inBuild(f))) {
    assert(!keys.includes(not), `${not} is stored although this browser does not use it`);
  }
  assert(!keys.includes('/sw.js'), 'sw.js must not list itself');
  assert(await page.evaluate(() => crossOriginIsolated), 'crossOriginIsolated is false online');
  assert((await askBuildId(page)) === id, 'active worker reports a different build id');
  const bytes = (list) => list.reduce((sum, e) => sum + fs.statSync(path.join(BUILD_DIR, e.url)).size, 0);
  const stored = manifest.filter((e) => !e.group || groups.has(e.group));
  notes.push(`install: ${keys.length} of ${manifest.length} files in kv2-b-${id} (${(bytes(stored) / 1048576).toFixed(1)} of ${(bytes(manifest) / 1048576).toFixed(1)} MiB), groups ${[...groups].join(', ')}`);
  await page.context_.close();
});

check('offline: cold start from the worker, crossOriginIsolated stays true, Argon2 worker runs, no network requests', async ({ server }) => {
  const id = buildIdOf(BUILD_DIR);
  const page = await newPage(server);
  await installed(page, server, id);
  await appStarted(page);
  await offlineReady(page, id);
  const argon = () => argon2Hash(page);
  const online = await argon();
  assert(online.length === 64, 'unexpected Argon2 output online');
  await page.close();

  // Everything the page needs now has to come from the worker's cache
  server.setDown(true);
  const before = server.state.requests.length;
  const page2 = await page.context_.newPage();
  page2.errors = [];
  page2.on('pageerror', (e) => page2.errors.push(String(e)));
  await page2.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(page2);
  assert(await page2.evaluate(() => crossOriginIsolated), 'crossOriginIsolated is false offline');
  assert(await page2.evaluate(() => !navigator.onLine || true), 'unreachable');
  const offline = await argon2Hash(page2);
  assert(offline === online, 'Argon2 output differs offline');
  server.setDown(false);
  assert(server.state.requests.length === before, 'the server saw requests while it was down?');
  notes.push('offline: app booted with the origin unreachable; Argon2id (hash-wasm worker) gives the same hash offline');
  await page.context_.close();
});

check('wasm: a browser with WasmGC runs the Wasm build', async ({ server }) => {
  const page = await newPage(server);
  await installed(page, server);
  await appStarted(page);
  assert(page.requested.has(inBuild('main.dart.wasm')), 'main.dart.wasm was not loaded');
  assert(!page.requested.has(inBuild('main.dart.js')), 'main.dart.js was loaded as well');
  await page.context_.close();
});

check('build choice: what the page and the worker predict is what Flutter\'s loader fetches (Chromium, and without WasmGC)', async ({ server }) => {
  for (const noWasmGc of [false, true]) {
    const page = await newPage(server);
    if (noWasmGc) await withoutWasmGc(page);
    await installed(page, server);
    await appStarted(page);
    const actual = loadedGroups(page);
    const predicted = (await page.evaluate(() => window.kvChosenGroups())).sort();
    assert(JSON.stringify(actual) === JSON.stringify(predicted), `the page predicted ${predicted} but the loader fetched ${actual}`);
    // Without WasmGC the worker's guess is the Wasm build (it cannot be made to see the page's override): only compare it
    // where both see the same browser
    if (!noWasmGc) {
      const guessed = (await askPredictedGroups(page)).sort();
      assert(JSON.stringify(actual) === JSON.stringify(guessed), `the worker guessed ${guessed} but the loader fetched ${actual}`);
    }
    notes.push(`build choice${noWasmGc ? ' (no WasmGC)' : ''}: loader fetched ${actual.join(', ')}; page predicted the same`);
    await page.context_.close();
  }
});

check('build choice: a browser claiming to be Firefox 147+ gets Wasm with the heavy renderer, Safari and old Firefox the JavaScript build, as predicted', async ({ server }) => {
  const cases = [
    ['Firefox 160', { vendor: '', userAgent: 'Mozilla/5.0 (X11; Linux x86_64; rv:160.0) Gecko/20100101 Firefox/160.0' }, ['canvaskit/skwasm_heavy', 'dart2wasm']],
    ['Firefox 146', { vendor: '', userAgent: 'Mozilla/5.0 (X11; Linux x86_64; rv:146.0) Gecko/20100101 Firefox/146.0' }, ['canvaskit/canvaskit', 'dart2js']],
    ['Safari 26.2', { vendor: 'Apple Computer, Inc.', userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.2 Safari/605.1.15' }, ['canvaskit/canvaskit', 'dart2js']],
  ];
  for (const [name, browser, expected] of cases) {
    const page = await newPage(server);
    await asBrowser(page, browser);
    await page.goto(server.origin + '/', { waitUntil: 'load' });
    await appStarted(page);
    const actual = loadedGroups(page);
    const predicted = (await page.evaluate(() => window.kvChosenGroups())).sort();
    assert(JSON.stringify(predicted) === JSON.stringify(actual), `${name}: the page predicted ${predicted} but the loader fetched ${actual}`);
    assert(JSON.stringify(actual) === JSON.stringify(expected), `${name}: expected ${expected}, the loader fetched ${actual}`);
    notes.push(`build choice, ${name}: ${actual.join(', ')}`);
    await page.context_.close();
  }
});

check('fallback: a browser without WasmGC runs the JavaScript build, installed and offline, under isolation', async ({ server }) => {
  const id = buildIdOf(BUILD_DIR);
  const page = await newPage(server);
  await withoutWasmGc(page);
  await installed(page, server, id);
  await appStarted(page);
  assert(page.requested.has(inBuild('main.dart.js')), 'main.dart.js was not loaded');
  assert(!page.requested.has(inBuild('main.dart.wasm')), 'the Wasm build was loaded although WasmGC is unavailable');
  assert(await page.evaluate(() => crossOriginIsolated), 'not isolated');
  assert((await argon2Hash(page)).length === 64, 'Argon2 worker failed');
  // Deferred parts of the JS build (log console, import/export, preset manager, help) are stored too, before they are used
  const groups = await offlineReady(page, id);
  assert(groups.has('dart2js') && !groups.has('dart2wasm'), 'unexpected groups ' + [...groups]);
  const cached = await cachedPaths(page, id);
  const parts = cached.filter((p) => /\/main\.dart\.js_\d+\.part\.js$/.test(p));
  assert(parts.length > 0 || !fs.readdirSync(path.join(BUILD_DIR, 'b', id)).some((f) => f.includes('.part.js')), 'deferred parts are not precached');
  assert(!cached.includes(inBuild('main.dart.wasm')) && !cached.includes(inBuild('canvaskit/skwasm.wasm')), 'the Wasm build is stored although this browser does not use it');
  notes.push(`fallback: JS build with ${parts.length} deferred part files precached, groups ${[...groups].join(', ')}`);

  server.setDown(true);
  const offline = await page.context_.newPage();
  trackRequests(offline);
  await withoutWasmGc(offline);
  const before = server.state.requests.length;
  await offline.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(offline);
  assert(offline.requested.has(inBuild('main.dart.js')) && !offline.requested.has(inBuild('main.dart.wasm')), 'offline start did not use the JS build');
  assert(await offline.evaluate(() => crossOriginIsolated), 'not isolated offline');
  server.setDown(false);
  assert(server.state.requests.length === before, 'requests reached the server while offline');
  await page.context_.close();
});

check('csp: report-only run records violations (style-src unsafe-inline question)', async ({ server }) => {
  const page = await newPage(server);
  await installed(page, server);
  await appStarted(page);
  await sleep(3000);
  notes.push('csp (style-src with unsafe-inline, report-only): ' + JSON.stringify(describeReports(server), null, 1));
  await page.context_.close();
  // Same run with a strict style-src to learn whether 'unsafe-inline' is needed
  server.state.cspReports.length = 0;
  server.state.styleSrc = "'self'";
  const strict = await newPage(server);
  await installed(strict, server);
  await appStarted(strict);
  await sleep(3000);
  notes.push("csp (style-src 'self' only, report-only): " + JSON.stringify(describeReports(server), null, 1));
  server.state.styleSrc = undefined;
  await strict.context_.close();
});

check('csp enforced: the app starts offline and nothing is blocked or reported', async ({ server }) => {
  server.state.cspMode = 'enforce';
  server.state.cspReports.length = 0;
  const id = buildIdOf(BUILD_DIR);
  const page = await newPage(server);
  await installed(page, server, id);
  await appStarted(page);
  await offlineReady(page, id);
  server.setDown(true);
  const second = await page.context_.newPage();
  second.errors = [];
  // The one request that fails with the origin down is the page's probe for sw.js (flutter_bootstrap.js, which treats a failure
  // as "offline"). Chromium logs every failed request as a console error, so those are not counted, but any other failed
  // request is.
  second.failedRequests = [];
  second.on('pageerror', (e) => second.errors.push(String(e)));
  second.on('console', (m) => m.type() === 'error' && !m.text().startsWith('Failed to load resource') && second.errors.push(m.text()));
  second.on('requestfailed', (r) => new URL(r.url()).pathname !== '/sw.js' && second.failedRequests.push(r.url()));
  await second.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(second);
  await sleep(2000);
  assert(second.failedRequests.length === 0, 'requests failed offline: ' + second.failedRequests);
  assert((await argon2Hash(second)).length === 64, 'Argon2 worker failed under the enforced policy');
  server.setDown(false);
  const header = await (await fetch(server.origin + '/')).headers.get('content-security-policy');
  assert(header && header.includes('require-trusted-types-for'), 'enforced policy header missing');
  assert(server.state.cspReports.length === 0, 'violations: ' + JSON.stringify(describeReports(server)));
  assert(second.errors.length === 0 && page.errors.length === 0, 'page errors: ' + JSON.stringify([...page.errors, ...second.errors]));
  assert(await second.evaluate(() => crossOriginIsolated), 'not isolated');
  await page.context_.close();
});

check('update: new version installs in the background, tells the page, and never swaps by itself', async ({ server }) => {
  const idV1 = buildIdOf(BUILD_DIR);
  const v2 = makeVariant('v2', { 'v2-marker.txt': 'version two' });
  const idV2 = buildIdOf(v2);
  assert(idV1 !== idV2, 'variant has the same build id');
  const page = await newPage(server);
  await installed(page, server, idV1);
  await appStarted(page);
  const groups = await offlineReady(page, idV1);
  await listenForUpdateReady(page);
  await page.evaluate(() => (window.__dirty = 'unsaved work'));

  server.setRoot(v2);
  await page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).update());
  await waitFor(() => page.evaluate(() => window.__updates.length > 0), { timeout: 60000, what: 'updateReady' });
  const msg = await page.evaluate(() => window.__updates[0]);
  assert(msg.type === 'updateReady' && msg.buildId === idV2, 'unexpected message ' + JSON.stringify(msg));
  await sleep(1500);
  const info = await swInfo(page);
  assert(info.waiting && info.active === 'activated', 'new worker is not waiting behind the active one: ' + JSON.stringify(info));
  assert((await askBuildId(page, 'active')) === idV1, 'the old worker is no longer in charge');
  assert((await askBuildId(page, 'waiting')) === idV2, 'the waiting worker is not the new build');
  assert((await page.evaluate(() => window.__dirty)) === 'unsaved work', 'the page reloaded without being asked');
  const names = await cacheNames(page);
  assert(names.includes('kv2-b-' + idV1) && names.includes('kv2-b-' + idV2), 'both build caches should exist while waiting: ' + names);
  // The new version stored the groups this browser used with the old one, and only those, before it was applied
  const v2Keys = await cachedPaths(page, idV2);
  const v2Manifest = manifestOf(v2);
  const missing = v2Manifest.filter((e) => !e.group || groups.has(e.group)).map(storedPath).filter((p) => !v2Keys.includes(p));
  assert(missing.length === 0, 'the new version did not store ' + missing);
  assert(v2Manifest.filter((e) => e.group && !groups.has(e.group)).every((e) => !v2Keys.includes(storedPath(e))), 'the new version stored groups this browser does not use');

  // Apply: what AppUpdateController does after the user agrees
  const reloaded = page.evaluate(
    () => new Promise((resolve) => navigator.serviceWorker.addEventListener('controllerchange', () => resolve(true), { once: true })),
  );
  await page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).waiting.postMessage({ type: 'skipWaiting' }));
  assert(await reloaded, 'no controllerchange after skipWaiting');
  await waitFor(async () => !(await cacheNames(page)).includes('kv2-b-' + idV1), { what: 'the old build cache to be deleted' });
  assert((await askBuildId(page, 'active')) === idV2, 'new worker is not active');

  // The new version serves its own files offline, and the app starts from it offline
  server.setDown(true);
  const text = await page.evaluate(async (url) => (await fetch(url)).text(), inBuild('v2-marker.txt', v2));
  assert(text === 'version two', 'new precached file not served offline');
  const fresh = await page.context_.newPage();
  await fresh.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(fresh);
  server.setDown(false);
  server.setRoot(BUILD_DIR);
  await page.context_.close();
});

check('update: a browser that runs the JavaScript build gets the JavaScript build in the new version, and starts it offline', async ({ server }) => {
  const idV1 = buildIdOf(BUILD_DIR);
  const v2 = path.join(WORK, 'v2');
  assert(fs.existsSync(v2), 'run the update check first (needs the v2 variant)');
  const idV2 = buildIdOf(v2);
  const page = await newPage(server);
  await withoutWasmGc(page);
  await installed(page, server, idV1);
  await appStarted(page);
  const groups = await offlineReady(page, idV1);
  assert(groups.has('dart2js'), 'the JavaScript build was not used');
  server.setRoot(v2);
  await page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).update());
  await waitFor(async () => (await cacheNames(page)).includes('kv2-b-' + idV2) && (await swInfo(page)).waiting, { timeout: 60000, what: 'the new version to wait' });
  // A worker cannot see the page's WasmGC check, so its guess would be the Wasm build: this is the recorded choice
  const keys = await cachedPaths(page, idV2);
  assert(keys.includes(inBuild('main.dart.js', v2)) && !keys.includes(inBuild('main.dart.wasm', v2)), 'the new version did not keep to the JavaScript build: ' + keys.filter((k) => k.includes('/main')));
  const switched = page.evaluate(
    () => new Promise((resolve) => navigator.serviceWorker.addEventListener('controllerchange', () => resolve(true), { once: true })),
  );
  await page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).waiting.postMessage({ type: 'skipWaiting' }));
  assert(await switched, 'no controllerchange after skipWaiting');
  assert((await askBuildId(page, 'active')) === idV2, 'new worker is not active');
  server.setDown(true);
  const fresh = await page.context_.newPage();
  await withoutWasmGc(fresh);
  await fresh.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(fresh);
  server.setDown(false);
  server.setRoot(BUILD_DIR);
  await page.context_.close();
});

check('on demand: a group file that is not stored is fetched, verified and stored with the rest of its group', async ({ server }) => {
  const id = buildIdOf(BUILD_DIR);
  const page = await newPage(server);
  await installed(page, server, id);
  await appStarted(page);
  const used = await offlineReady(page, id);
  const manifest = manifestOf(BUILD_DIR);
  const other = manifest.find((e) => e.group && e.group.startsWith('canvaskit/') && !used.has(e.group)).group;
  const files = manifest.filter((e) => e.group === other).map(storedPath);
  const before = await cachedPaths(page, id);
  assert(files.every((p) => !before.includes(p)), `${other} is already stored`);
  const status = await page.evaluate(async (url) => (await fetch(url)).status, files[0]);
  assert(status === 200, 'status ' + status);
  await waitFor(async () => {
    const keys = await cachedPaths(page, id);
    return files.every((p) => keys.includes(p));
  }, { what: `every file of ${other} to be stored` });
  server.setDown(true);
  const offline = await page.evaluate(async (url) => (await fetch(url)).status, files[files.length - 1]);
  assert(offline === 200, 'not served offline: ' + offline);
  server.setDown(false);
  notes.push(`on demand: ${other} (${files.length} files) stored on first use`);
  await page.context_.close();
});

check('update: a waiting version is applied before the app loads when this is the only tab', async ({ server }) => {
  const idV1 = buildIdOf(BUILD_DIR);
  const v2 = path.join(WORK, 'v2');
  assert(fs.existsSync(v2), 'run the update check first (needs the v2 variant)');
  const idV2 = buildIdOf(v2);
  const page = await newPage(server);
  await installed(page, server, idV1);
  server.setRoot(v2);
  await page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).update());
  await waitFor(async () => (await swInfo(page)).waiting, { timeout: 60000, what: 'a waiting worker' });
  // A reload runs flutter_bootstrap.js, which asks the worker to take over before loading the app
  await page.reload({ waitUntil: 'load' });
  // Do not poke the old worker (even a message to ask its build id) while it is being replaced: in Chromium that can leave
  // the waiting worker waiting. Look at the registration only, which does not involve the worker.
  await waitFor(
    async () => {
      const info = await swInfo(page).catch(() => null);
      return info && info.active === 'activated' && !info.waiting;
    },
    { timeout: 30000, what: 'the new version to take over on reload' },
  );
  assert((await askBuildId(page, 'active')) === idV2, 'the active worker is not the new build');
  await appStarted(page);
  server.setRoot(BUILD_DIR);
  await page.context_.close();
});

check('update: with two tabs open the waiting version is not applied', async ({ server }) => {
  const idV1 = buildIdOf(BUILD_DIR);
  const v2 = path.join(WORK, 'v2');
  const idV2 = buildIdOf(v2);
  const page = await newPage(server);
  await installed(page, server, idV1);
  const second = await page.context_.newPage();
  await second.goto(server.origin + '/', { waitUntil: 'load' });
  server.setRoot(v2);
  await page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).update());
  await waitFor(async () => (await swInfo(page)).waiting, { timeout: 60000, what: 'a waiting worker' });
  await page.reload({ waitUntil: 'load' });
  await sleep(4000);
  assert((await askBuildId(page, 'active')) === idV1, 'the new version took over although another tab was open');
  assert((await swInfo(page)).waiting, 'the new version should still be waiting');
  server.setRoot(BUILD_DIR);
  await page.context_.close();
});

check('install failure: a 404 for one file leaves the previous version in charge and no partial cache', async ({ server }) => {
  const idV1 = buildIdOf(BUILD_DIR);
  const v3 = makeVariant('v3', { 'v3-marker.txt': 'version three' });
  const idV3 = buildIdOf(v3);
  const page = await newPage(server);
  await installed(page, server, idV1);
  await appStarted(page);
  await offlineReady(page, idV1);
  await listenForUpdateReady(page);
  server.setRoot(v3);
  server.fail(inBuild('v3-marker.txt', v3));
  const outcome = await page.evaluate(async () => {
    const r = await navigator.serviceWorker.getRegistration();
    await r.update();
    const w = r.installing || r.waiting;
    if (!w) return 'no-new-worker';
    return await new Promise((resolve) => {
      if (w.state === 'redundant') return resolve('redundant');
      w.addEventListener('statechange', () => {
        if (w.state === 'redundant' || w.state === 'installed') resolve(w.state);
      });
    });
  });
  assert(outcome === 'redundant' || outcome === 'no-new-worker', 'new worker ended as ' + outcome);
  const info = await swInfo(page);
  assert(!info.waiting && !info.installing && info.active === 'activated', 'unexpected state ' + JSON.stringify(info));
  assert((await askBuildId(page)) === idV1, 'previous version no longer active');
  const names = await cacheNames(page);
  assert(!names.includes('kv2-b-' + idV3), 'partial cache left behind: ' + names);
  assert((await page.evaluate(() => window.__updates && window.__updates.length)) === 0, 'updateReady was sent for a failed install');
  // It still works offline
  server.setDown(true);
  const p2 = await page.context_.newPage();
  await p2.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(p2);
  server.setDown(false);
  // And the update succeeds once the file is back
  server.heal(inBuild('v3-marker.txt', v3));
  await page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).update());
  await waitFor(() => page.evaluate(() => window.__updates.length > 0), { timeout: 60000, what: 'updateReady after healing' });
  server.setRoot(BUILD_DIR);
  await page.context_.close();
});

check('integrity: a file that differs from its listed hash fails the install', async ({ server }) => {
  const idV1 = buildIdOf(BUILD_DIR);
  const bad = makeVariant('bad', { 'bad-marker.txt': 'expected content' });
  fs.writeFileSync(path.join(bad, 'b', buildIdOf(bad), 'bad-marker.txt'), 'tampered content'); // after the hashes were computed
  const page = await newPage(server);
  await installed(page, server, idV1);
  server.setRoot(bad);
  const state = await page.evaluate(async () => {
    const r = await navigator.serviceWorker.getRegistration();
    await r.update();
    const w = r.installing || r.waiting;
    if (!w) return 'no-new-worker';
    return await new Promise((resolve) => {
      if (w.state === 'redundant') return resolve('redundant');
      w.addEventListener('statechange', () => (w.state === 'redundant' || w.state === 'installed') && resolve(w.state));
    });
  });
  assert(state === 'redundant' || state === 'no-new-worker', 'tampered build was installed: ' + state);
  assert((await askBuildId(page)) === idV1, 'previous version no longer active');
  assert(!(await cacheNames(page)).includes('kv2-b-' + buildIdOf(bad)), 'cache for tampered build exists');
  server.setRoot(BUILD_DIR);
  await page.context_.close();
});

/**
 * "Deploys" a stand-in for Kee Vault 1: its real sw.js (copied to fixtures) and a trivial page that registers it. With
 * [reloadsOnNewWorker] the page also does what the real one (keevault/app/index.html) does when it was controlled at
 * load and its worker changes: reload, once. The plain page does not, so that the checks that predate this option keep
 * their tabs still.
 */
function deployKv1(server, { reloadsOnNewWorker = false } = {}) {
  const kv1 = path.join(WORK, 'kv1');
  fs.rmSync(kv1, { recursive: true, force: true });
  fs.mkdirSync(path.join(kv1, 'icons'), { recursive: true });
  fs.copyFileSync(path.join(__dirname, 'fixtures/kv1-sw.js'), path.join(kv1, 'sw.js'));
  for (const f of ['android-chrome-192x192.png', 'android-chrome-512x512.png', 'apple-touch-icon.png', 'favicon-16x16.png', 'favicon-32x32.png', 'mstile-150x150.png', 'mstile-310x150.png', 'mstile-310x310.png', 'safari-pinned-tab.svg', 'favicon.ico']) {
    fs.writeFileSync(path.join(kv1, 'icons', f), 'x');
  }
  fs.writeFileSync(
    path.join(kv1, 'index.html'),
    '<!doctype html><title>Kee Vault 1</title><script>window.__kv1="loaded";' +
      (reloadsOnNewWorker
        ? 'window.addEventListener("load",function(){navigator.serviceWorker.register("/sw.js").then(function(){' +
          'if(!navigator.serviceWorker.controller)return;var once;' +
          'navigator.serviceWorker.addEventListener("controllerchange",function(){if(once)return;once=true;window.location.reload();});' +
          '});});'
        : 'navigator.serviceWorker.register("/sw.js")') +
      '</script>',
  );
  server.setRoot(kv1, { securityHeaders: false });
}

/**
 * Kee Vault 1 installed and in control of [page] (and of [otherTabs]), then the host switched to Kee Vault 2 and its worker
 * installed (waiting). Other tabs are opened before the cut-over: opening one afterwards while only one tab is open is a
 * navigation on which Kee Vault 1's worker hands over by itself.
 */
async function kv1ThenCutOver(page, server, otherTabs = []) {
  await installed(page, server, undefined, { reload: true });
  assert((await cacheNames(page)).includes('kee-static-cache'), 'Kee Vault 1 stand-in did not create its cache');
  assert((await page.evaluate(() => window.__kv1)) === 'loaded', 'v1 page not loaded');
  for (const tab of otherTabs) await tab.goto(server.origin + '/', { waitUntil: 'load' });
  server.setRoot(BUILD_DIR);
  await page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).update());
  await waitFor(async () => (await swInfo(page)).waiting, { timeout: 60000, what: 'the Kee Vault 2 worker to install and wait' });
}

/** After the handover: the v1 cache is gone, v2's worker and cache are in charge, and the app starts offline, isolated */
async function assertTakenOver(page, server, idKv2) {
  await waitFor(
    async () => {
      const names = await cacheNames(page);
      return names.includes('kv2-b-' + idKv2) && !names.includes('kee-static-cache');
    },
    { timeout: 30000, what: 'kee-static-cache to be deleted and the v2 cache to exist' },
  );
  assert((await askBuildId(page)) === idKv2, 'v2 worker is not active');
  server.setDown(true);
  const fresh = await page.context_.newPage();
  await fresh.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(fresh);
  assert(await fresh.evaluate(() => crossOriginIsolated), 'v2 after takeover is not cross-origin isolated');
  server.setDown(false);
}

check('takeover: open Kee Vault 1 tabs keep their worker until its update button hands over', async ({ server }) => {
  const idKv2 = buildIdOf(BUILD_DIR);
  deployKv1(server);
  const page = await newPage(server);
  const second = await page.context_.newPage();
  await kv1ThenCutOver(page, server, [second]);
  await page.evaluate(() => (window.__dirty = 'unsaved work'));

  // No takeover by itself: v2 waits behind Kee Vault 1, whose cache and page are untouched
  await sleep(4000);
  const info = await swInfo(page);
  assert(info.waiting && info.active === 'activated' && info.controlled, 'v2 did not wait behind v1: ' + JSON.stringify(info));
  assert((await askBuildId(page, 'waiting')) === idKv2, 'the waiting worker is not Kee Vault 2');
  assert((await cacheNames(page)).includes('kee-static-cache'), 'kee-static-cache was deleted before the handover');
  assert((await page.evaluate(() => window.__dirty)) === 'unsaved work', 'the v1 page was disturbed');

  // What Kee Vault 1's "update available" button sends (app/index.html: waiting.postMessage('skipWaiting'))
  const changed = page.evaluate(
    () => new Promise((resolve) => navigator.serviceWorker.addEventListener('controllerchange', () => resolve(true), { once: true })),
  );
  await second.evaluate(async () => (await navigator.serviceWorker.getRegistration()).waiting.postMessage('skipWaiting'));
  assert(await Promise.race([changed, sleep(30000).then(() => false)]), 'no controllerchange after the v1 handover message');
  await assertTakenOver(page, server, idKv2);
  await page.context_.close();
});

check("takeover: loading the only Kee Vault 1 tab hands over through v1's own worker", async ({ server }) => {
  const idKv2 = buildIdOf(BUILD_DIR);
  deployKv1(server);
  const page = await newPage(server);
  await kv1ThenCutOver(page, server);
  // Kee Vault 1's worker sees a waiting worker and a single tab on this navigation: it sends 'skipWaiting' and answers with
  // a page that refreshes after 2 seconds, which then loads Kee Vault 2.
  await page.goto(server.origin + '/', { waitUntil: 'load' });
  await waitFor(
    async () => {
      const info = await swInfo(page).catch(() => null);
      return info && info.active === 'activated' && !info.waiting && info.controlled;
    },
    { timeout: 30000, what: 'Kee Vault 2 to take over on load' },
  );
  await appStarted(page);
  await assertTakenOver(page, server, idKv2);
  await page.context_.close();
});

check("takeover: Kee Vault 2 running under Kee Vault 1's worker is not offered its own build as an update and takes over, without a reload, once it is the only tab", async ({ server }) => {
  const idKv2 = buildIdOf(BUILD_DIR);
  deployKv1(server);
  const page = await newPage(server);
  const second = await page.context_.newPage();
  await kv1ThenCutOver(page, server, [second]);
  // Kee Vault 1's worker serves its cached page and fetches '/' again, which is now Kee Vault 2's page: the next load of
  // the (not alone, so no handover by v1's worker) tab runs Kee Vault 2 under Kee Vault 1's worker, as a user who clicked
  // v1's "update now" button would see before v2's worker has taken over.
  await page.goto(server.origin + '/', { waitUntil: 'load' });
  await waitFor(
    () => page.evaluate(async () => !!(await (await (await caches.open('kee-static-cache')).match('/'))?.text())?.includes('flutter_bootstrap')),
    { what: "Kee Vault 1's cache to hold Kee Vault 2's page" },
  );
  await page.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(page);
  assert(!(await page.evaluate(() => window.__kv1)), 'the Kee Vault 1 page was served, not Kee Vault 2');
  await page.evaluate(() => (window.__dirty = 'unsaved work'));
  await listenForUpdateReady(page);

  // Another tab still relies on v1's worker: nothing is taken over and nothing reloads
  await sleep(8000);
  const info = await swInfo(page);
  assert(info.waiting && info.active === 'activated', 'v2 did not wait while another tab was open: ' + JSON.stringify(info));
  assert((await cacheNames(page)).includes('kee-static-cache'), 'kee-static-cache was deleted while another tab was open');
  assert((await page.evaluate(() => window.__dirty)) === 'unsaved work', 'the page reloaded while another tab was open');

  // The other tab closes: the page itself asks v2 to take over (within the controller's retry interval), with no reload
  await second.close();
  await waitFor(
    async () => {
      const i = await swInfo(page);
      return i && !i.waiting && (await askBuildId(page, 'active').catch(() => null)) === idKv2;
    },
    { timeout: 120000, what: 'v2 to take over once the page was the only tab' },
  );
  assert((await page.evaluate(() => window.__dirty)) === 'unsaved work', 'the page reloaded when v2 took over');
  await assertTakenOver(page, server, idKv2);
  await page.context_.close();
});

/** Counts the document loads of [page]'s main frame from now on (a reload is one; changes of the address within the page are not) */
function countNavigations(page) {
  const counter = { count: 0 };
  page.on('request', (request) => {
    if (request.isNavigationRequest() && request.frame() === page.mainFrame()) counter.count++;
  });
  return counter;
}

/** The tab shows Kee Vault 2's page, not the Kee Vault 1 stand-in */
async function assertNoKv1Page(page) {
  assert(!(await page.evaluate(() => window.__kv1)) && (await page.evaluate(() => document.title)) !== 'Kee Vault 1', 'the Kee Vault 1 page was served, not Kee Vault 2');
}

const requestsForRoot = (server) => server.state.requests.filter((p) => p === '/').length;

/** The tab runs Kee Vault 2 (not Kee Vault 1's page), isolated, and Kee Vault 2's worker controls it */
async function assertRunsKv2(page, idKv2, what) {
  await appStarted(page, 120000);
  assert(!(await page.evaluate(() => window.__kv1)), `${what}: the Kee Vault 1 page is showing`);
  assert(await page.evaluate(() => crossOriginIsolated), `${what}: not cross-origin isolated`);
  await waitFor(
    async () => {
      const info = await swInfo(page).catch(() => null);
      return info && info.controlled && !info.waiting && (await askBuildId(page, 'active').catch(() => null)) === idKv2;
    },
    { timeout: 60000, what: `${what}: Kee Vault 2's worker to be active and in control` },
  );
}

/**
 * Nothing keeps reloading: for [ms] neither the tabs navigate nor does anyone ask the server for the page. Returns what was
 * seen, for the notes.
 */
async function assertNoReloadLoop(server, tabs, counters, ms = 8000) {
  const navigations = counters.map((c) => c.count);
  const rootRequests = requestsForRoot(server);
  await sleep(ms);
  assert(counters.every((c, i) => c.count === navigations[i]), `a tab navigated again: ${navigations} -> ${counters.map((c) => c.count)}`);
  assert(requestsForRoot(server) === rootRequests, `the page was requested again: ${requestsForRoot(server) - rootRequests} times`);
  assert(tabs.every((t) => !t.isClosed()), 'a tab was lost');
}

/**
 * What Kee Vault 1's "update available" banner does before Kee Vault 2's worker has installed: Kee Vault 1's worker had fetched '/'
 * (now Kee Vault 2's page, kept with its response headers) and the browser had started installing Kee Vault 2's worker, which
 * is slow here (a file it stores is held back until the returned [release]). The tab reloads, so v1's worker serves Kee Vault 2's
 * page from its cache. Returns with that page loaded and the install still running.
 */
async function reloadBeforeKv2Installed(server, page, { releaseTo }) {
  deployKv1(server, { reloadsOnNewWorker: true });
  await installed(page, server, undefined, { reload: true });
  assert((await cacheNames(page)).includes('kee-static-cache'), 'Kee Vault 1 stand-in did not create its cache');
  assert((await page.evaluate(() => window.__kv1)) === 'loaded', 'v1 page not loaded');
  let other;
  if (releaseTo.withOtherTab) {
    other = await page.context_.newPage();
    await other.goto(server.origin + '/', { waitUntil: 'load' });
    assert(await other.evaluate(() => window.__kv1), 'the other tab is not Kee Vault 1');
    await other.evaluate(() => (window.__dirty = 'unsaved v1 work'));
  }
  // Deploy Kee Vault 2. The next navigation makes v1's worker fetch '/' again and the browser start the install.
  const release = server.hold(inBuild('fonts/README.md'));
  server.setRoot(BUILD_DIR);
  await page.goto(server.origin + '/', { waitUntil: 'load' });
  await waitFor(
    () => page.evaluate(async () => !!(await (await (await caches.open('kee-static-cache')).match('/'))?.text())?.includes('flutter_bootstrap')),
    { what: "Kee Vault 1's cache to hold Kee Vault 2's page" },
  );
  await waitFor(async () => (await swInfo(page)).installing, { what: "Kee Vault 2's worker to start installing" });
  assert(!(await swInfo(page)).waiting, 'Kee Vault 2 finished installing too early');
  // The banner's action when no new worker is waiting yet (app/index.html showReloadPageUI)
  const navigations = countNavigations(page);
  page.errors.length = 0; // the stand-in for Kee Vault 1 has no favicon, which the console reports as a 404
  await page.reload({ waitUntil: 'load' });
  await assertNoKv1Page(page);
  assert(await page.evaluate(() => crossOriginIsolated), "Kee Vault 2's page from v1's cache is not cross-origin isolated");
  // Observed: the page's call to register() does not return until the install that is already running has finished, so the app
  // does not start (the loading screen stays) until then. That is the same install the page would have waited for anyway.
  await sleep(3000);
  const state = await landingState(page);
  assert(state.appMode && state.loadingShown && !state.flutterView, 'while the worker installs: ' + JSON.stringify(state));
  const info = await swInfo(page);
  assert(info.installing && !info.waiting && info.script === '/sw.js', 'the install should still be running: ' + JSON.stringify(info));
  await page.evaluate(() => (window.__dirty = 'before the app'));
  return { other, release, navigations };
}

check("takeover: the Kee Vault 1 banner clicked before Kee Vault 2's worker installed (only tab): v2's page is isolated, waits for the install, takes over before the app starts with one reload, no prompt", async ({ server }) => {
  const idKv2 = buildIdOf(BUILD_DIR);
  const page = await newPage(server);
  const { release, navigations } = await reloadBeforeKv2Installed(server, page, { releaseTo: {} });
  release();
  // The install completes while the page is still starting: the only tab, so v2 takes over and the page reloads (before the
  // app exists, so there is nothing to lose), as for any waiting worker (flutter_bootstrap.js applyWaitingWorkerIfAlone)
  await waitFor(async () => (await page.evaluate(() => window.__dirty).catch(() => 'busy')) === undefined, { timeout: 90000, what: 'the reload when v2 takes over' });
  await assertRunsKv2(page, idKv2, 'the page');
  assert(!(await swInfo(page)).waiting, 'v2 still waits: no prompt should be left');
  await assertNoReloadLoop(server, [page], [navigations]);
  assert(navigations.count === 2, 'expected the reload for the banner and one reload at takeover, got ' + navigations.count);
  assert(!(await cacheNames(page)).includes('kee-static-cache'), 'kee-static-cache is still there');
  assert(page.errors.length === 0, 'page errors: ' + JSON.stringify(page.errors));
  await assertTakenOver(page, server, idKv2);
  await page.context_.close();
});

check("takeover: the Kee Vault 1 banner clicked before Kee Vault 2's worker installed (another Kee Vault 1 tab open): the app starts when the install is done, nothing reloads, v2 takes over once alone, with no prompt", async ({ server }) => {
  const idKv2 = buildIdOf(BUILD_DIR);
  const page = await newPage(server);
  const { other, release, navigations } = await reloadBeforeKv2Installed(server, page, { releaseTo: { withOtherTab: true } });
  release();
  await appStarted(page, 120000);
  assert(await page.evaluate(() => crossOriginIsolated), 'not cross-origin isolated');
  assert((await page.evaluate(() => window.__dirty)) === 'before the app', 'the page reloaded although another tab was open');
  await page.evaluate(() => (window.__dirty = 'unsaved work'));
  await listenForUpdateReady(page);
  const info = await swInfo(page);
  assert(info.waiting && info.active === 'activated', 'v2 should wait behind v1 while the other tab is open: ' + JSON.stringify(info));
  assert((await other.evaluate(() => window.__dirty)) === 'unsaved v1 work', 'the Kee Vault 1 tab was disturbed');

  await other.close();
  await waitFor(
    async () => {
      const i = await swInfo(page);
      return i && !i.waiting && (await askBuildId(page, 'active').catch(() => null)) === idKv2;
    },
    { timeout: 120000, what: 'v2 to take over once the page was the only tab' },
  );
  assert((await page.evaluate(() => window.__dirty)) === 'unsaved work', 'the page reloaded when v2 took over');
  assert(navigations.count === 1, 'navigations after the banner: ' + navigations.count);
  assert(page.errors.length === 0, 'page errors: ' + JSON.stringify(page.errors));
  await assertTakenOver(page, server, idKv2);
  await page.context_.close();
});

check('second tab: a Kee Vault 1 tab is open and v2 waits, then a new tab is opened: v1\'s worker hands over, the blank page refreshes into Kee Vault 2, the v1 tab reloads into it, nothing loops', async ({ server }) => {
  const idKv2 = buildIdOf(BUILD_DIR);
  deployKv1(server, { reloadsOnNewWorker: true });
  const kv1Tab = await newPage(server);
  await kv1ThenCutOver(kv1Tab, server);
  const kv1Navigations = countNavigations(kv1Tab);
  await kv1Tab.evaluate(() => (window.__dirty = 'unsaved work'));

  const newTab = await kv1Tab.context_.newPage();
  trackRequests(newTab);
  newTab.errors = [];
  newTab.on('pageerror', (e) => newTab.errors.push(String(e)));
  const newNavigations = countNavigations(newTab);
  await newTab.goto(server.origin + '/', { waitUntil: 'load' }).catch((e) => notes.push('second tab: goto: ' + e.message));
  // Observed: v1's worker (one tab, waiting worker) answers with an empty page that refreshes after 2 s, and sends 'skipWaiting'
  await assertRunsKv2(newTab, idKv2, 'the new tab');
  await assertRunsKv2(kv1Tab, idKv2, 'the Kee Vault 1 tab');
  assert(!(await kv1Tab.evaluate(() => window.__dirty)), 'expected the v1 tab to have reloaded (its own controllerchange handler)');
  await assertNoReloadLoop(server, [kv1Tab, newTab], [kv1Navigations, newNavigations]);
  assert(!(await cacheNames(kv1Tab)).includes('kee-static-cache'), 'kee-static-cache is still there');
  notes.push(`second tab, v1 tab open and v2 waiting: the v1 tab reloaded into Kee Vault 2 (${kv1Navigations.count} navigation(s) after the cut-over, so its unsaved state was lost), the new tab navigated ${newNavigations.count} time(s): the blank page, then Kee Vault 2; then nothing more`);
  assert(kv1Tab.errors.length === 0 && newTab.errors.length === 0, 'page errors: ' + JSON.stringify([...kv1Tab.errors, ...newTab.errors]));
  await kv1Tab.context_.close();
});

check('second tab: Kee Vault 2 running under v1\'s worker (v2 waiting), another tab is opened: v1\'s worker hands over, the running tab is not reloaded, the new tab starts Kee Vault 2', async ({ server }) => {
  const idKv2 = buildIdOf(BUILD_DIR);
  deployKv1(server, { reloadsOnNewWorker: true });
  const page = await newPage(server);
  const other = await page.context_.newPage();
  await kv1ThenCutOver(page, server, [other]);
  // As in the check of the update prompt: v2's page under v1's worker, with another tab open, so v2 waits
  await page.goto(server.origin + '/', { waitUntil: 'load' });
  await waitFor(
    () => page.evaluate(async () => !!(await (await (await caches.open('kee-static-cache')).match('/'))?.text())?.includes('flutter_bootstrap')),
    { what: "Kee Vault 1's cache to hold Kee Vault 2's page" },
  );
  await page.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(page);
  await assertNoKv1Page(page);
  await page.evaluate(() => (window.__dirty = 'unsaved work'));
  const navigations = countNavigations(page);
  // The other tab closes and a new one opens at once (before the page's own retry, every 60 s, hands over)
  await other.close();
  const newTab = await page.context_.newPage();
  trackRequests(newTab);
  newTab.errors = [];
  newTab.on('pageerror', (e) => newTab.errors.push(String(e)));
  const newNavigations = countNavigations(newTab);
  await newTab.goto(server.origin + '/', { waitUntil: 'load' }).catch((e) => notes.push('second tab: goto: ' + e.message));
  await assertRunsKv2(newTab, idKv2, 'the new tab');
  await assertRunsKv2(page, idKv2, 'the running tab');
  assert((await page.evaluate(() => window.__dirty)) === 'unsaved work', 'the running tab reloaded');
  await assertNoReloadLoop(server, [page, newTab], [navigations, newNavigations]);
  assert(!(await cacheNames(page)).includes('kee-static-cache'), 'kee-static-cache is still there');
  notes.push(`second tab, Kee Vault 2 running under v1 and v2 waiting: the running tab was not reloaded (${navigations.count} navigation(s)), the new tab navigated ${newNavigations.count} time(s)`);
  assert(page.errors.length === 0 && newTab.errors.length === 0, 'page errors: ' + JSON.stringify([...page.errors, ...newTab.errors]));
  await page.context_.close();
});

check('second tab: after Kee Vault 2 took over, a new tab starts Kee Vault 2 at once and the first tab is left alone', async ({ server }) => {
  const idKv2 = buildIdOf(BUILD_DIR);
  deployKv1(server, { reloadsOnNewWorker: true });
  const first = await newPage(server);
  await kv1ThenCutOver(first, server);
  // The only tab navigates: v1's worker hands over and the page it answers with refreshes after 2 s into Kee Vault 2
  await first.goto(server.origin + '/', { waitUntil: 'load' });
  await assertRunsKv2(first, idKv2, 'the first tab');
  await first.evaluate(() => (window.__dirty = 'unsaved work'));
  const navigations = countNavigations(first);

  const second = await first.context_.newPage();
  trackRequests(second);
  second.errors = [];
  second.on('pageerror', (e) => second.errors.push(String(e)));
  const secondNavigations = countNavigations(second);
  await second.goto(server.origin + '/', { waitUntil: 'load' });
  await assertRunsKv2(second, idKv2, 'the second tab');
  assert((await first.evaluate(() => window.__dirty)) === 'unsaved work', 'the first tab reloaded');
  await assertNoReloadLoop(server, [first, second], [navigations, secondNavigations]);
  assert(secondNavigations.count === 1, 'the second tab navigated ' + secondNavigations.count + ' times');
  assert(first.errors.length === 0 && second.errors.length === 0, 'page errors: ' + JSON.stringify([...first.errors, ...second.errors]));
  await first.context_.close();
});

check('rollback: web_hosting/rollback/sw.js removes the v2 worker and every kv2-* cache, and leaves other data alone', async ({ server }) => {
  const idV1 = buildIdOf(BUILD_DIR);
  const page = await newPage(server);
  await installed(page, server, idV1);
  await appStarted(page);
  // Data that must survive: an unrelated cache and an IndexedDB database
  await page.evaluate(async () => {
    await (await caches.open('other-site-cache')).put('/x', new Response('x'));
    await new Promise((resolve, reject) => {
      const open = indexedDB.open('keevault-dev-test');
      open.onupgradeneeded = () => open.result.createObjectStore('s');
      open.onsuccess = () => {
        const tx = open.result.transaction('s', 'readwrite');
        tx.objectStore('s').put('vault bytes', 'k');
        tx.oncomplete = () => (open.result.close(), resolve());
        tx.onerror = reject;
      };
    });
  });
  assert((await cacheNames(page)).some((n) => n.startsWith('kv2-b-')), 'no v2 cache before rollback');

  const rollback = path.join(WORK, 'rollback');
  fs.rmSync(rollback, { recursive: true, force: true });
  fs.mkdirSync(rollback, { recursive: true });
  fs.copyFileSync(path.join(REPO, 'web_hosting/rollback/sw.js'), path.join(rollback, 'sw.js'));
  fs.writeFileSync(path.join(rollback, 'index.html'), '<!doctype html><title>Kee Vault 1</title><p id="origin">network page</p>');
  server.setRoot(rollback, { securityHeaders: false });
  await page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).update());
  await waitFor(async () => !(await swInfo(page)), { timeout: 30000, what: 'the registration to be removed' });
  await waitFor(async () => !(await cacheNames(page)).some((n) => n.startsWith('kv2-')), { what: 'kv2-* caches to be cleared' });
  const names = await cacheNames(page);
  assert(names.includes('other-site-cache'), 'rollback deleted an unrelated cache: ' + names);
  const kept = await page.evaluate(
    () =>
      new Promise((resolve, reject) => {
        const open = indexedDB.open('keevault-dev-test');
        open.onsuccess = () => {
          const r = open.result.transaction('s').objectStore('s').get('k');
          r.onsuccess = () => resolve(r.result);
          r.onerror = reject;
        };
      }),
  );
  assert(kept === 'vault bytes', 'IndexedDB data lost');
  // A fresh navigation now hits the network
  const p2 = await page.context_.newPage();
  await p2.goto(server.origin + '/', { waitUntil: 'load' });
  assert((await p2.evaluate(() => document.getElementById('origin') && document.getElementById('origin').textContent)) === 'network page', 'did not load from the network after rollback');
  assert(!(await swInfo(p2)), 'a worker is registered after rollback');
  server.setRoot(BUILD_DIR);
  await page.context_.close();
});

check('layout: only the entry points are at the root; the page and manifest point into one build directory that is cached for ever', async ({ server }) => {
  const id = buildIdOf(BUILD_DIR);
  const root = fs.readdirSync(BUILD_DIR).sort();
  const expectedRoot = ['b', ...ENTRY_FILES, ...CRAWLER_FILES];
  assert(expectedRoot.every((f) => root.includes(f)) && root.every((f) => expectedRoot.includes(f) || f === 'sitemap.xml'), 'unexpected files at the root: ' + root);
  assert(fs.readdirSync(path.join(BUILD_DIR, 'b')).join() === id, 'b/ holds more than the one build directory');

  const html = fs.readFileSync(path.join(BUILD_DIR, 'index.html'), 'utf8');
  const links = [...html.matchAll(/\b(?:src|href|srcset)="([^"]*)"/g)].map((m) => m[1]).filter((u) => !/^(\/|#|[a-z][a-z0-9+.-]*:)/i.test(u) && u !== 'manifest.json');
  assert(links.length >= 3 && links.every((u) => u.startsWith(`b/${id}/`)), 'links in index.html that do not point into the build directory: ' + links);
  const manifest = JSON.parse(fs.readFileSync(path.join(BUILD_DIR, 'manifest.json'), 'utf8'));
  assert(manifest.icons.length > 0 && manifest.icons.every((i) => i.src.startsWith(`b/${id}/`)), 'manifest icons: ' + JSON.stringify(manifest.icons));

  // What a visitor's browser and the CDN may keep: the build directory for ever, the entry points never
  const head = async (p) => fetch(server.origin + p, { method: 'HEAD' });
  for (const p of ['/' + links[0], inBuild('main.dart.wasm'), inBuild('flutter_bootstrap.js'), inBuild('argon2/argon2_worker.js')]) {
    const response = await head(p);
    assert(response.status === 200, `${p} is ${response.status}`);
    assert(response.headers.get('cache-control') === 'public, max-age=31536000, immutable', `${p}: ${response.headers.get('cache-control')}`);
    assert(response.headers.get('cross-origin-embedder-policy') === 'credentialless', `${p} lacks COEP`);
  }
  for (const p of ['/', '/index.html', '/sw.js', '/manifest.json']) {
    assert((await head(p)).headers.get('cache-control') === 'no-cache', `${p} must not be cached`);
  }
  // Flutter's version.json is not shipped: the app knows its version at build time
  assert(!fs.existsSync(path.join(BUILD_DIR, 'version.json')) && !fs.existsSync(path.join(BUILD_DIR, 'b', id, 'version.json')), 'version.json must not be shipped');
  // Nothing of the build is reachable under its old plain name
  for (const p of ['/main.dart.wasm', '/flutter_bootstrap.js', '/argon2/argon2_worker.js']) {
    assert((await head(p)).status === 404, `${p} should not exist at the root`);
  }
  // The page registers the worker at the root, so it controls the whole app
  const page = await newPage(server);
  await installed(page, server, id);
  const info = await swInfo(page);
  assert(info.script === '/sw.js', 'the worker is at ' + info.script);
  assert(await page.evaluate(() => (navigator.serviceWorker.controller ? new URL(navigator.serviceWorker.controller.scriptURL).pathname : null)) === '/sw.js', 'the page is not controlled by /sw.js');
  await page.context_.close();
});

check('deploy: builds sit side by side, so before, during and after the entry points are replaced every visitor gets one whole build', async ({ server }) => {
  const idA = buildIdOf(BUILD_DIR);
  const next = makeVariant('v4', { 'v4-marker.txt': 'version four' });
  const idB = buildIdOf(next);
  assert(idA !== idB, 'variant has the same build id');
  const buildPaths = (page) => [...page.requested].filter((p) => p.startsWith('/b/'));
  const only = (page, id) => buildPaths(page).length > 0 && buildPaths(page).every((p) => p.startsWith(`/b/${id}/`));

  // The new build's directory is uploaded first, the entry points still name the old build
  server.setRoot(mergedDeploy('deploy-during', BUILD_DIR, [BUILD_DIR, next]));
  const old = await newPage(server);
  await installed(old, server, idA);
  await appStarted(old);
  assert(only(old, idA), 'a visitor during the upload loaded files of another build: ' + buildPaths(old).filter((p) => !p.startsWith(`/b/${idA}/`)));
  await offlineReady(old, idA);
  await listenForUpdateReady(old);

  // The entry points are replaced
  server.setRoot(mergedDeploy('deploy-after', next, [BUILD_DIR, next]));
  const fresh = await newPage(server);
  await installed(fresh, server, idB);
  await appStarted(fresh);
  assert(only(fresh, idB), 'a new visitor after the deploy loaded files of another build: ' + buildPaths(fresh).filter((p) => !p.startsWith(`/b/${idB}/`)));
  await offlineReady(fresh, idB, next);

  // The tab that was open keeps working on its own build, and updates normally
  const stillOld = await old.evaluate(async (urls) => (await Promise.all(urls.map(async (u) => (await fetch(u)).status))).join(), [inBuild('main.dart.wasm'), inBuild('flutter_bootstrap.js')]);
  assert(stillOld === '200,200', 'the open tab cannot load its own build any more: ' + stillOld);
  await old.evaluate(async () => (await navigator.serviceWorker.getRegistration()).update());
  await waitFor(() => old.evaluate(() => window.__updates.length > 0), { timeout: 60000, what: 'updateReady in the tab that was open' });
  assert((await old.evaluate(() => window.__updates[0])).buildId === idB, 'the update is not the new build');
  // As in the update check above: Chromium does not reliably activate a worker that is still finishing its update check
  await waitFor(async () => (await swInfo(old)).waiting, { what: 'the new worker to be waiting' });
  await sleep(1500);
  // As in the update check above: apply it and wait for the page to see the change of controller
  const changed = old.evaluate(() => new Promise((resolve) => navigator.serviceWorker.addEventListener('controllerchange', () => resolve(true), { once: true })));
  await old.evaluate(async () => (await navigator.serviceWorker.getRegistration()).waiting.postMessage({ type: 'skipWaiting' }));
  const result = await Promise.race([changed, sleep(20000).then(() => false)]);
  assert(result, 'no controllerchange after skipWaiting: ' + JSON.stringify({ info: await swInfo(old), caches: await cacheNames(old) }));
  assert((await askBuildId(old, 'active')) === idB, 'the new worker is not the active one');
  // The old build's files are not the new worker's, so they go to the network, where they still are
  const afterSwap = await old.evaluate(async (url) => (await fetch(url)).status, inBuild('main.dart.wasm'));
  assert(afterSwap === 200, 'a page of the old build cannot load its files once the new worker is active: ' + afterSwap);
  notes.push(`deploy: builds ${idA} and ${idB} were served together; each visitor loaded only the files of one`);
  await old.context_.close();
  await fresh.context_.close();
});

// ---------------------------------------------------------------------------------------------------------------
// The Kee browser extension bridge (plan 7.1, K2). The stand-in is browser-addon's link script
// (lib/linkContentScriptToKeeVaultWebsite.js) plus the features the extension will offer after K3. It covers the page side
// from the moment the link script exists. It does NOT cover V-P1/V-P2: whether the real extension's injected
// <script src="chrome-extension://..."> is allowed by our CSP, Trusted Types and COEP. Only the real extension can show that.

const KEE_FEATURES = [
  'KPRPC_FEATURE_BROWSER_HOSTED', 'KPRPC_FEATURE_VERSION_1_6', 'KPRPC_FEATURE_WARN_USER_WHEN_FEATURE_MISSING',
  'BROWSER_SETTINGS_SYNC', 'KPRPC_FEATURE_DTO_V2', 'KPRPC_FEATURE_ICON_REFERENCES',
];

/** Boots the release build under the enforced policy and waits until the app has inserted the magic span (the page's Kee bridge) */
async function bootAppPage(server) {
  server.state.cspMode = 'enforce';
  server.state.cspReports.length = 0;
  const id = buildIdOf(BUILD_DIR);
  const page = await newPage(server);
  page.workers = [];
  page.on('workercreated', (worker) => page.workers.push(new URL(worker.url()).pathname));
  await installed(page, server, id);
  await appStarted(page);
  await waitFor(() => page.evaluate(() => !!document.getElementById('keeVaultMagic_existsHere')), { what: 'the magic span' });
  const header = await (await fetch(server.origin + '/')).headers.get('content-security-policy');
  assert(header && header.includes('require-trusted-types-for'), 'the enforced policy is not served');
  return page;
}

/** As bootAppPage, then the stand-in link script: it answers the span with KeeAddonEnabled and waits for the features */
async function keeLinkPage(server) {
  const page = await bootAppPage(server);
  await page.evaluate((features) => {
    window.__toPage = 'kv-to-page-' + Math.random().toString(36).slice(2);
    window.__fromPage = 'kv-from-page-' + Math.random().toString(36).slice(2);
    window.__received = [];
    const tag = document.createElement('div');
    tag.id = 'keeVaultMagic_existsExactlyHere';
    tag.dataset.kvCustomEventNameFromPage = window.__fromPage;
    tag.dataset.kvCustomEventNameToPage = window.__toPage;
    document.body.appendChild(tag);
    document.addEventListener(window.__fromPage, (e) => window.__received.push(JSON.parse(JSON.stringify(e.detail))));
    window.KeeAddonSupportedFeatures = features;
    window.messageToKeeAddon = function (detail) {
      const t = document.getElementById('keeVaultMagic_existsExactlyHere');
      document.dispatchEvent(new CustomEvent(t.dataset.kvCustomEventNameFromPage, { detail }));
    };
    document.dispatchEvent(new CustomEvent('KeeAddonEnabled', { detail: window.__toPage }));
  }, KEE_FEATURES);
  await waitFor(async () => (await keeReceived(page)).some((m) => m.features), { timeout: 10000, what: 'the features message' });
  return page;
}

/** Every message the page sent to the extension so far (the stand-in's view) */
const keeReceived = (page) => page.evaluate(() => window.__received);

/** Sends a string from the extension side to the page, as the link script does */
const keeFromPage = (page, text) =>
  page.evaluate((s) => document.dispatchEvent(new CustomEvent(window.__toPage, { detail: s })), text);

/** Waits for the page's reply to a JSON-RPC request with this id and returns it parsed */
const keeReply = (page, id) =>
  waitFor(
    async () => {
      const m = (await keeReceived(page)).find((x) => x.message && JSON.parse(x.message).id === id);
      return m ? JSON.parse(m.message) : null;
    },
    { timeout: 10000, what: `the reply to request ${id}` },
  );

check('kee bridge: the page detects the extension, sends its features and tokens, and pings only after ackinit', async ({ server }) => {
  const page = await keeLinkPage(server);
  const msgs = await keeReceived(page);
  const features = msgs.find((m) => m.features).features;
  assert(features.includes('KPRPC_FEATURE_DTO_V2_R2') && features.includes('KPRPC_FEATURE_BROWSER_HOSTED'), 'features: ' + features.join(','));
  assert(msgs.some((m) => m.tokens && Object.keys(m.tokens).length === 0), 'no tokens {} message (not signed in)');
  await sleep(1500);
  assert(!(await keeReceived(page)).some((m) => m.ping), 'a ping was sent before ackinit');
  await keeFromPage(page, JSON.stringify({ protocol: 'ackinit' }));
  await waitFor(async () => (await keeReceived(page)).some((m) => m.ping === true), { timeout: 12000, what: 'a ping after ackinit' });
  await sleep(1000);
  assert(server.state.cspReports.length === 0, 'CSP reports: ' + JSON.stringify(describeReports(server)));
  assert(page.errors.length === 0, 'page errors: ' + JSON.stringify(page.errors));
  notes.push(`kee bridge: ${features.length} features offered to the stand-in, pings after ackinit (enforced CSP)`);
  await page.context_.close();
});

check('kee bridge: with no vault open, AllDatabases answers {dbs: [], config}, FindEntries answers null and asks for focus, and DTO v1 methods are refused', async ({ server }) => {
  const page = await keeLinkPage(server);
  await keeFromPage(page, JSON.stringify({ protocol: 'ackinit' }));
  await waitFor(async () => (await keeReceived(page)).some((m) => m.ping === true), { timeout: 12000, what: 'a ping after ackinit' });

  await keeFromPage(page, JSON.stringify({ jsonrpc: '2.0', id: 101, method: 'AllDatabases', params: [false] }));
  const all = await keeReply(page, 101);
  assert(all.jsonrpc === '2.0' && Array.isArray(all.result.dbs) && all.result.dbs.length === 0 && all.result.config, 'AllDatabases: ' + JSON.stringify(all));

  await keeFromPage(page, JSON.stringify({ jsonrpc: '2.0', id: 102, method: 'FindEntries', params: [['https://example.com/'], false, '', '', '', ''] }));
  const find = await keeReply(page, 102);
  assert(find.result === null, 'FindEntries while no vault is open: ' + JSON.stringify(find));
  assert((await keeReceived(page)).some((m) => m.focusRequired === true), 'FindEntries did not ask the extension to focus the tab');

  await keeFromPage(page, JSON.stringify({ jsonrpc: '2.0', id: 103, method: 'FindLogins', params: [] }));
  const v1 = await keeReply(page, 103);
  assert(!!v1.error && /KPRPC_FEATURE_DTO_V2/.test(v1.error.message), 'DTO v1 method not refused: ' + JSON.stringify(v1));
  await sleep(1000);
  assert(server.state.cspReports.length === 0, 'CSP reports: ' + JSON.stringify(describeReports(server)));
  assert(page.errors.length === 0, 'page errors: ' + JSON.stringify(page.errors));
  await page.context_.close();
});

check('kee bridge: the heartbeat is the worker kprpc/heartbeat_worker.js, fetched or cached, and it is created once connected', async ({ server }) => {
  const page = await keeLinkPage(server);
  const id = buildIdOf(BUILD_DIR);
  const worker = inBuild('kprpc/heartbeat_worker.js');
  await keeFromPage(page, JSON.stringify({ protocol: 'ackinit' }));
  await waitFor(() => page.workers.includes(worker), { timeout: 12000, what: `the worker ${worker} to be created` });
  const fetched = page.requested.has(worker);
  const cached = (await cachedPaths(page, id)).includes(worker);
  assert(fetched || cached, `${worker} was neither fetched nor cached`);
  assert(server.state.cspReports.length === 0, 'CSP reports: ' + JSON.stringify(describeReports(server)));
  assert(page.errors.length === 0, 'page errors: ' + JSON.stringify(page.errors));
  notes.push(`kee bridge: heartbeat worker ${fetched ? 'fetched' : 'served from the cache'} and created after ackinit`);
  await page.context_.close();
});

check('web tabs: a second tab does not insert the magic span while the first holds the active-tab lock', async ({ server }) => {
  const first = await bootAppPage(server);
  const second = await first.context_.newPage();
  trackRequests(second);
  second.errors = [];
  second.on('pageerror', (e) => second.errors.push(String(e)));
  second.on('console', (m) => m.type() === 'error' && second.errors.push(m.text()));
  await second.goto(server.origin + '/', { waitUntil: 'load' });
  await appStarted(second);
  // Positive control: the first tab holds the lock in this browser context
  const held = await second.evaluate(async () => (await navigator.locks.query()).held.map((l) => l.name));
  assert(held.length > 0, 'no Web Lock is held, so the first tab does not hold the active-tab lock');
  // Timing based: the second tab decides its role once the app has started. Give its startup time to finish, then look.
  await sleep(5000);
  assert(!(await second.evaluate(() => document.getElementById('keeVaultMagic_existsHere'))), 'the second tab inserted the magic span');
  assert(await first.evaluate(() => !!document.getElementById('keeVaultMagic_existsHere')), 'the first tab lost its magic span');
  assert(server.state.cspReports.length === 0, 'CSP reports: ' + JSON.stringify(describeReports(server)));
  assert(second.errors.length === 0 && first.errors.length === 0, 'page errors: ' + JSON.stringify([...first.errors, ...second.errors]));
  notes.push(`web tabs: second tab kept out of the bridge (held locks: ${held.join(', ')}); the negative is timing based (5 s)`);
  await first.context_.close();
});

// ---- First-visit page (web/index.html #kv-landing, web/landing_mode.js, flutter_bootstrap.js) ----

/** What the first-visit page looks like right now */
const landingState = (page) =>
  page.evaluate(() => {
    const landing = document.getElementById('kv-landing');
    const status = document.getElementById('kv-status');
    return {
      landingShown: !!landing && getComputedStyle(landing).display !== 'none',
      loadingShown: !!document.getElementById('kv-loading') && getComputedStyle(document.getElementById('kv-loading')).display !== 'none',
      appMode: document.documentElement.classList.contains('kv-app'),
      status: status && !status.hidden ? status.getAttribute('data-state') : null,
      statusText: status ? status.textContent.trim().replace(/\s+/g, ' ') : null,
      flutterView: !!document.querySelector('flutter-view, flt-glass-pane'),
      bodyPosition: getComputedStyle(document.body).position,
      hash: location.hash,
      flag: (() => { try { return localStorage.getItem('kv.used'); } catch (e) { return 'error'; } })(),
    };
  });

/**
 * Waits for the app to act on the choice (lib/config/startup_link_web.dart takes it from window.kvStartupChoice). Flutter's
 * hash URL strategy then shows the route it led to: registration is #/create_account; the sign-in form is the home route.
 */
const tookLink = (page, route) =>
  waitFor(async () => (await landingState(page)).hash === route, { what: `the app to take the link and show ${route || 'the home route'}` });

check('first visit: everything is readable without JavaScript, as a crawler or AI agent reads it', async ({ server }) => {
  const raw = await (await fetch(server.origin + '/')).text();
  for (const text of ['<h1>Secure passwords, simply</h1>', '£20 per year', 'Try it free for 30 days', 'Independent opinions', 'KeePass (KDBX)']) {
    assert(raw.includes(text), `the HTML lacks ${text}`);
  }
  const ld = JSON.parse(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/.exec(raw)[1]);
  assert(ld['@type'] === 'WebApplication' && ld.offers[0].price === '20.00', 'JSON-LD: ' + JSON.stringify(ld));
  assert(raw.includes('<meta name="robots" content="noindex, nofollow">') && !raw.includes('rel="canonical"'), 'this dev build must ask not to be indexed');

  const page = await newPage(server, { firstVisit: true });
  await page.setJavaScriptEnabled(false);
  await page.goto(server.origin + '/', { waitUntil: 'load' });
  const state = await landingState(page);
  assert(state.landingShown && !state.loadingShown, 'without JavaScript: ' + JSON.stringify(state));
  const visible = await page.evaluate(() => document.body.innerText);
  assert(visible.includes('Start free trial') && visible.includes('needs JavaScript'), 'visible text: ' + visible.slice(0, 300));
  const hrefs = await page.evaluate(() => [...document.querySelectorAll('#kv-landing a')].map((a) => a.getAttribute('href')));
  assert(['#dest=register', '#dest=signin', '#dest=free'].every((h) => hrefs.includes(h)), 'action links: ' + hrefs);

  // The files for crawlers are served, and the worker leaves them alone
  for (const [file, text] of [['robots.txt', 'Disallow: /'], ['llms.txt', '£20 per year']]) {
    const response = await fetch(server.origin + '/' + file);
    assert(response.status === 200 && (await response.text()).includes(text), `/${file}`);
  }
  assert(!manifestOf(BUILD_DIR).some((e) => [...CRAWLER_FILES, 'sitemap.xml'].includes(e.url)), 'crawler files must not be precached');
  await page.context_.close();
});

check('first visit: the page appears at once, the app downloads but does not start until a choice, then "Start free trial" opens it', async ({ server }) => {
  const page = await newPage(server, { firstVisit: true });
  await page.goto(server.origin + '/', { waitUntil: 'domcontentloaded' });
  let state = await landingState(page);
  assert(state.landingShown && !state.loadingShown && !state.appMode, 'at first paint: ' + JSON.stringify(state));
  await waitFor(async () => (await landingState(page)).status === 'ready', { timeout: 120000, what: 'the status line to say the app is ready' });
  // Ready, but the page is still the page: nothing of Flutter's over it, and the body still scrolls
  await sleep(1000);
  state = await landingState(page);
  assert(state.landingShown && !state.flutterView && state.bodyPosition !== 'fixed', 'after the download: ' + JSON.stringify(state));
  assert(page.requested.has(inBuild('main.dart.wasm')) || page.requested.has(inBuild('main.dart.js')), 'the program was not downloaded in the background');

  await page.click('.kv-btn-primary');
  await appStarted(page);
  await tookLink(page, '#/create_account');
  state = await landingState(page);
  assert(!state.landingShown, 'after the choice: ' + JSON.stringify(state));
  // The app read the link: nobody is signed in yet, so the next visit shows the page again
  assert(state.flag === null, 'kv.used should not be set for a visitor who has not signed in: ' + state.flag);
  assert(server.state.cspReports.length === 0, 'CSP reports: ' + JSON.stringify(describeReports(server)));
  assert(page.errors.length === 0, 'page errors: ' + JSON.stringify(page.errors));
  await page.context_.close();
});

check('first visit: a choice made before the app is ready says so, and the app starts when it is', async ({ server }) => {
  const page = await newPage(server, { firstVisit: true });
  const cdp = await page.createCDPSession();
  await cdp.send('Network.enable');
  // About 2 MB/s, so that the download takes long enough to click during it
  await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: 40, downloadThroughput: 2000000, uploadThroughput: 2000000 });
  await page.goto(server.origin + '/', { waitUntil: 'domcontentloaded' });
  await waitFor(async () => (await landingState(page)).status === 'loading', { what: 'flutter_bootstrap.js to run' });
  await page.click('.kv-btn-outline');
  const state = await landingState(page);
  assert(state.status === 'opening' && /Opening/.test(state.statusText), 'after an early click: ' + JSON.stringify(state));
  assert(await page.evaluate(() => document.querySelector('.kv-btn-outline').getAttribute('aria-busy') === 'true'), 'the link is not marked busy');
  // The choice is kept out of the address bar (see flutter_bootstrap.js), and a second one must not replace the first
  await page.click('.kv-btn-text');
  const choice = await page.evaluate(() => [window.kvStartupChoice, location.hash]);
  assert(choice[0] === '#dest=signin' && choice[1] === '', 'after a second click: ' + JSON.stringify(choice));
  await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
  await appStarted(page, 120000);
  await tookLink(page, '');
  await page.context_.close();
});

check('first visit: a choice made before the page script has run still starts the app', async ({ server }) => {
  const page = await newPage(server, { firstVisit: true });
  // Holds back flutter_bootstrap.js until the visitor has clicked
  await page.setRequestInterception(true);
  let release;
  const held = new Promise((resolve) => (release = resolve));
  page.on('request', async (request) => {
    if (request.url().endsWith('/flutter_bootstrap.js')) await held;
    await request.continue();
  });
  await page.goto(server.origin + '/', { waitUntil: 'domcontentloaded' });
  await page.click('.kv-btn-primary');
  assert((await landingState(page)).status === null, 'the page script ran too early for this check');
  release();
  await appStarted(page, 120000);
  await tookLink(page, '#/create_account');
  await page.context_.close();
});

check('returning visitor: the first-visit page is never shown and the app starts by itself', async ({ server }) => {
  const page = await newPage(server);
  await page.evaluateOnNewDocument(() => {
    window.__landingPainted = false;
    requestAnimationFrame(() => {
      const landing = document.getElementById('kv-landing');
      window.__landingPainted = !!landing && getComputedStyle(landing).display !== 'none';
    });
  });
  await page.goto(server.origin + '/', { waitUntil: 'domcontentloaded' });
  const state = await landingState(page);
  assert(state.appMode && !state.landingShown && state.loadingShown, 'returning visitor: ' + JSON.stringify(state));
  await appStarted(page);
  assert(!(await page.evaluate(() => window.__landingPainted)), 'the first-visit page was painted');
  await page.context_.close();
});

check('first visit through an email link: straight to the app', async ({ server }) => {
  const page = await newPage(server, { firstVisit: true });
  await page.goto(server.origin + '/#dest=verificationSuccess', { waitUntil: 'domcontentloaded' });
  const state = await landingState(page);
  assert(state.appMode && !state.landingShown, 'link visit: ' + JSON.stringify(state));
  await appStarted(page);
  await page.context_.close();
});

// ---- Kee Vault 1 data in this browser (web/landing_mode.js, lib/web/kv1_data.dart) ----

/** localStorage as one object (values as stored) */
const localStorageOf = (page) =>
  page.evaluate(() => {
    const out = {};
    for (let i = 0; i < localStorage.length; i++) out[localStorage.key(i)] = localStorage.getItem(localStorage.key(i));
    return out;
  });

/** Every IndexedDB database of the origin: {name: version} */
const databasesOf = (page) =>
  page.evaluate(async () => Object.fromEntries((await indexedDB.databases()).map((d) => [d.name, d.version])));

/** Kee Vault 1's file cache as KV1 creates it (no version argument, so version 1; object store `files`, out-of-line keys) */
const createFilesCache = (page) =>
  page.evaluate(
    () =>
      new Promise((resolve, reject) => {
        const open = indexedDB.open('FilesCache');
        open.onupgradeneeded = () => open.result.createObjectStore('files');
        open.onerror = () => reject(open.error);
        open.onsuccess = () => {
          const tx = open.result.transaction('files', 'readwrite');
          tx.objectStore('files').put(new Uint8Array([1, 2, 3, 4, 5]).buffer, 'file-id-1');
          tx.oncomplete = () => (open.result.close(), resolve());
          tx.onerror = () => reject(tx.error);
        };
      }),
  );

/** What is in KV1's file cache, without creating it: [version, store names, keys and the bytes] */
const readFilesCache = (page) =>
  page.evaluate(
    () =>
      new Promise((resolve, reject) => {
        const open = indexedDB.open('FilesCache');
        open.onupgradeneeded = () => {
          open.transaction.abort();
          resolve(null);
        };
        open.onerror = () => resolve(null);
        open.onsuccess = () => {
          const db = open.result;
          const result = { version: db.version, stores: [...db.objectStoreNames] };
          const request = db.transaction('files').objectStore('files').getAll();
          const keys = db.transaction('files').objectStore('files').getAllKeys();
          request.onsuccess = () => {
            keys.onsuccess = () => {
              result.keys = keys.result;
              result.bytes = request.result.map((b) => Array.from(new Uint8Array(b)));
              db.close();
              resolve(result);
            };
          };
          request.onerror = () => reject(request.error);
        };
      }),
  );

/**
 * A first visit to the origin by someone who used Kee Vault 1 on it: [local] is put into localStorage (and, with [filesCache],
 * KV1's file cache is created) before the first load of '/'. Returns the page, the state before and after the app started.
 */
async function firstLoadWithKv1Data(server, { local, filesCache = false }) {
  const page = await newPage(server, { firstVisit: true });
  // Any file of the origin, not the app, so that nothing of Kee Vault 2 has run yet
  await page.goto(server.origin + '/robots.txt', { waitUntil: 'load' });
  await page.evaluate((local) => Object.entries(local).forEach(([k, v]) => localStorage.setItem(k, v)), local);
  if (filesCache) await createFilesCache(page);
  const before = { local: await localStorageOf(page), databases: await databasesOf(page), filesCache: filesCache ? await readFilesCache(page) : null };
  assert(JSON.stringify(Object.keys(before.local).sort()) === JSON.stringify(Object.keys(local).sort()), 'seeded: ' + JSON.stringify(before.local));

  const requestsBefore = server.state.requests.length;
  page.errors.length = 0; // robots.txt has no favicon, which the console reports as a 404
  await page.goto(server.origin + '/', { waitUntil: 'domcontentloaded' });
  const first = await landingState(page);
  assert(first.appMode && !first.landingShown && first.loadingShown, 'Kee Vault 1 data present, at first paint: ' + JSON.stringify(first));
  assert(!(await page.evaluate(() => !!document.querySelector('#kv-landing') && getComputedStyle(document.querySelector('#kv-landing')).display !== 'none')), 'the first-visit page is visible');
  await appStarted(page);
  await sleep(4000); // what the app does about Kee Vault 1's data (the welcome, recovery) happens after it starts
  const after = { local: await localStorageOf(page), databases: await databasesOf(page), filesCache: filesCache ? await readFilesCache(page) : null };
  return { page, before, after, requestsBefore };
}

/** Everything Kee Vault 1 left is exactly as it was; the only things added to localStorage are Kee Vault 2's own keys (`kv.`, and `flutter.` of its preferences plugin) */
function assertKv1DataUntouched({ before, after }, { filesCache }) {
  for (const [key, value] of Object.entries(before.local)) {
    assert(after.local[key] === value, `localStorage ${key} changed:\n  ${value}\n  ${after.local[key]}`);
  }
  const added = Object.keys(after.local).filter((k) => !(k in before.local));
  assert(added.every((k) => k.startsWith('kv.') || k.startsWith('flutter.')), 'keys that are not Kee Vault 2\'s own were added to localStorage: ' + added);
  if (filesCache) {
    assert(after.databases.FilesCache === before.databases.FilesCache, 'FilesCache version changed: ' + JSON.stringify([before.databases, after.databases]));
    assert(JSON.stringify(after.filesCache) === JSON.stringify(before.filesCache), 'FilesCache content changed: ' + JSON.stringify([before.filesCache, after.filesCache]));
  } else {
    assert(!('FilesCache' in after.databases), 'a FilesCache database was created: ' + JSON.stringify(after.databases));
  }
  return added;
}

check('kee vault 1 data: a clean profile shows the first-visit page and creates no Kee Vault 1 storage', async ({ server }) => {
  const page = await newPage(server, { firstVisit: true });
  await page.goto(server.origin + '/', { waitUntil: 'domcontentloaded' });
  const state = await landingState(page);
  assert(state.landingShown && !state.appMode && !state.loadingShown, 'clean profile: ' + JSON.stringify(state));
  await waitFor(async () => (await landingState(page)).status === 'ready', { timeout: 120000, what: 'the app to be ready behind the first-visit page' });
  assert(Object.keys(await localStorageOf(page)).length === 0, 'localStorage: ' + JSON.stringify(await localStorageOf(page)));
  assert(!('FilesCache' in (await databasesOf(page))), 'a FilesCache database was created');
  await page.context_.close();
});

check('kee vault 1 data: settings alone (appSettings) skip the first-visit page, the app starts, Kee Vault 1\'s storage is untouched and no FilesCache is created', async ({ server }) => {
  const result = await firstLoadWithKv1Data(server, { local: { appSettings: JSON.stringify({ rememberedAccountEmail: 'x@example.com', theme: 'dark' }) } });
  const added = assertKv1DataUntouched(result, { filesCache: false });
  // The email address reaches the sign-in (as lib/web/kv1_welcome.dart's startup link): the unlock screen greets it by name, and
  // the one-time notice for Kee Vault 1 users is on it. Read from the accessibility tree, as the app is drawn on a canvas.
  const screenText = () =>
    result.page.evaluate(() => {
      const placeholder = document.querySelector('flt-semantics-placeholder');
      if (placeholder) placeholder.click();
      return [...document.querySelectorAll('flt-semantics')].map((e) => e.textContent + ' ' + (e.getAttribute('aria-label') || '')).join(' ');
    });
  await waitFor(async () => (await screenText()).includes('x@example.com'), { what: 'the remembered email address on the screen' });
  assert(/same account, the same password/.test(await screenText()), 'the notice for Kee Vault 1 users is missing: ' + (await screenText()).slice(0, 300));
  notes.push('kee vault 1 data (appSettings only): keys added by Kee Vault 2: ' + (added.join(', ') || 'none') + '; databases: ' + Object.keys(result.after.databases).join(', '));
  assert(server.state.cspReports.length === 0, 'CSP reports: ' + JSON.stringify(describeReports(server)));
  assert(result.page.errors.length === 0, 'page errors: ' + JSON.stringify(result.page.errors));
  await result.page.context_.close();
});

check('kee vault 1 data: a file list alone (fileInfo<id>) skips the first-visit page, and an existing FilesCache is unchanged', async ({ server }) => {
  const fileInfo = JSON.stringify([{ id: 'file-id-1', name: 'Kee Vault', storage: 'vault', path: 'x', modified: false, syncDate: '2025-01-01T00:00:00.000Z', openDate: '2025-01-02T00:00:00.000Z' }]);
  const result = await firstLoadWithKv1Data(server, { local: { fileInfoUser1: fileInfo }, filesCache: true });
  const added = assertKv1DataUntouched(result, { filesCache: true });
  notes.push('kee vault 1 data (fileInfo and FilesCache): keys added by Kee Vault 2: ' + (added.join(', ') || 'none') + '; databases: ' + JSON.stringify(result.after.databases));
  assert(result.page.errors.length === 0, 'page errors: ' + JSON.stringify(result.page.errors));
  await result.page.context_.close();
});

// ---------------------------------------------------------------------------------------------------------------

// ---------------------------------------------------------------------------------------------------------------
// Saving a large vault in the real app, through its UI (tool/e2e_web/flutter_ui.js), without an account: the import, a save
// that fails in the browser's storage and is retried, a save, and opening the vault again. Times are noted (measured by the
// page) together with how long the UI was frozen (long tasks): compare them with tool/benchmark's numbers.

const VAULT_SHAPE = process.env.E2E_VAULT_SHAPE || 'large';
const VAULT_PASSWORD = 'Benchmark vault: correct horse battery staple 2026!';

/** A generated vault (tool/benchmark/bin/make_vault.dart), made once. Kept below the repository: Chromium installed as a
 * snap cannot read /tmp. */
function largeVaultFile() {
  const file = path.join(WORK, `vault-${VAULT_SHAPE.replace(/[^a-z0-9]/gi, '_')}.kdbx`);
  if (!fs.existsSync(file)) {
    const [cmd, ...args] = (process.env.DART || 'fvm dart').split(' ');
    execFileSync(cmd, [...args, 'run', 'tool/benchmark/bin/make_vault.dart', `out=${file}`, `shape=${VAULT_SHAPE}`, `password=${VAULT_PASSWORD}`], { cwd: REPO, stdio: 'pipe' });
  }
  return file;
}

/** In the page: whether something on the screen has this exact text */
const onScreen = (text) => `() => [...document.querySelectorAll('flt-semantics')].some((e) => !e.childElementCount && e.textContent.trim() === ${JSON.stringify(text)})`;

/** In the page: the size and time of the free vault in IndexedDB (lib/storage/vault_storage_web.dart), or null */
const storedVault = `() => new Promise((resolve) => {
  const open = indexedDB.open('keevault-dev');
  open.onerror = () => resolve(null);
  open.onsuccess = () => {
    const db = open.result;
    if (!db.objectStoreNames.contains('files')) { db.close(); resolve(null); return; }
    const get = db.transaction('files', 'readonly').objectStore('files').get('local_user/current.kdbx');
    get.onsuccess = () => { db.close(); resolve(get.result ? { bytes: get.result.bytes.length, at: get.result.lastModified } : null); };
    get.onerror = () => { db.close(); resolve(null); };
  };
})`;

const describe = (m) =>
  `${(m.ms / 1000).toFixed(1)} s (long tasks ${(m.blockedMs / 1000).toFixed(1)} s, longest ${(m.longestTaskMs / 1000).toFixed(2)} s; ` +
  `${m.frames} frames, longest without one ${(m.longestFrameGapMs / 1000).toFixed(2)} s` +
  (m.firstProgressMs === null ? '' : `; progress shown after ${(m.firstProgressMs / 1000).toFixed(2)} s, ${m.progressLabels.length} steps`) +
  ')';

check('large vault: import through the UI, a failed save that Try again recovers, save and reopen (times noted)', async ({ server }) => {
  const ui = require('./flutter_ui');
  const vaultFile = largeVaultFile();
  const page = await newPage(server, { log: !!process.env.E2E_LOG });
  // Wide enough for the two-pane layout, as on a desktop browser
  await page.setViewport({ width: 1280, height: 900 });
  await page.goto(server.origin + '/#dest=free');

  // A new vault without an account
  await ui.waitFind(page, /^Create my Vault$/, { timeout: 120000, allowDisabled: true });
  await ui.check(page, /I understand that this vault could be lost/);
  await ui.fill(page, /^New password$/, VAULT_PASSWORD);
  await ui.fill(page, /^New password \(please repeat\)$/, VAULT_PASSWORD);
  await ui.check(page, /I understand and agree/);
  await ui.tapUntil(page, /^Create my Vault$/, /^Lock$/, { wait: 20000 });
  await ui.observeLongTasks(page);

  // Import the large vault (same password, so no prompt)
  await ui.tapUntil(page, /^Main menu$/, /^Import \/ Export$/);
  await ui.tapUntil(page, /^Import \/ Export$/, /^Export$/);
  // The tap can be lost while the screen is still sliding in, so tap until the browser's file chooser opens
  let chooser;
  for (let attempt = 0; !chooser; attempt++) {
    const opened = page.waitForFileChooser({ timeout: 5000 });
    await ui.tap(page, /^Import$/, { role: 'button' });
    chooser = await opened.catch((e) => {
      if (attempt >= 4) throw e;
      return null;
    });
  }
  const imported = await ui.measure(
    page,
    () => chooser.accept([vaultFile]),
    `() => (${onScreen('Continue to your Vault')})() || (${onScreen('OK')})()`,
  );
  assert(!(await ui.find(page, /^OK$/)), 'the import failed with an error:\n' + (await ui.dump(page)));
  assert(imported.progressLabels.some((l) => l.startsWith('Importing: ')), 'no import progress was shown: ' + JSON.stringify(imported));
  await ui.tapUntil(page, /^Continue to your Vault$/, /^SAVE$/);

  // The next write to IndexedDB is aborted, as a full or failing browser store would. Before the fix, this left the vault in
  // the saving state for good: Save stayed disabled and nothing could be saved again until the page was reloaded.
  await page.evaluate(() => {
    const put = IDBObjectStore.prototype.put;
    window.__kvFailNextVaultWrite = true;
    IDBObjectStore.prototype.put = function (...args) {
      const request = put.apply(this, args);
      if (window.__kvFailNextVaultWrite && this.name === 'files') {
        window.__kvFailNextVaultWrite = false;
        this.transaction.abort();
      }
      return request;
    };
  });
  await ui.tap(page, /^SAVE$/);
  await ui.waitFind(page, /could not save your changes on this device|^OK$/, { timeout: 120000 });
  // Only the error that offers to try again: not also the dialog for unexpected errors, which says to restart the app
  assert(!(await ui.find(page, /^OK$/)), 'the failed save also showed the unexpected error dialog:\n' + (await ui.dump(page)));
  assert(await page.evaluate(() => window.__kvFailNextVaultWrite === false), 'the save did not reach IndexedDB');
  // Only the new, empty vault that creating it stored
  const beforeRetry = await page.evaluate(`(${storedVault})()`);
  assert(beforeRetry && beforeRetry.bytes < 100000, 'the imported vault was stored although the write was aborted: ' + JSON.stringify(beforeRetry));
  const saveAfterFailure = await ui.find(page, /^SAVE$/);
  assert(saveAfterFailure && !saveAfterFailure.disabled, 'Save is not offered after the failed save:\n' + (await ui.dump(page)));

  // Try again (the error's action) saves it
  const saved = await ui.measure(
    page,
    () => ui.tap(page, /^Try again$/),
    `async () => !(${onScreen('SAVE')})() && ((await (${storedVault})())?.bytes ?? 0) > 1000000`,
  );
  const stored = await page.evaluate(`(${storedVault})()`);
  // The save's progress was shown as it went, and the work was done in the vault worker
  assert(saved.progressLabels.some((l) => l.startsWith('Saving: ')), 'no saving progress was shown: ' + JSON.stringify(saved));
  assert(saved.progressLabels.length >= 3, 'the saving progress did not move: ' + JSON.stringify(saved.progressLabels));
  assert(
    page.workers().some((w) => w.url().includes('kdbx_body/kdbx_body_worker.js')),
    'the vault worker did not run: ' + page.workers().map((w) => w.url()).join(', '),
  );

  // Reopen: the saved vault, unlocked with its password, still has the imported entries
  await page.reload();
  await ui.fill(page, /^Password\b/, VAULT_PASSWORD);
  await ui.observeLongTasks(page);
  const opened = await ui.measure(
    page,
    () => ui.tap(page, /^Unlock$/),
    `() => [...document.querySelectorAll('flt-semantics')].some((e) => /user\\d+\\.\\w+@example\\.com/.test(e.getAttribute('aria-label') || ''))`,
  );

  assert(opened.progressLabels.some((l) => l.startsWith('Opening: ')), 'no opening progress was shown: ' + JSON.stringify(opened));
  notes.push(
    `large vault (${VAULT_SHAPE}, ${(fs.statSync(vaultFile).size / 1048576).toFixed(1)} MB file, stored ${(stored.bytes / 1048576).toFixed(1)} MB): ` +
      `import ${describe(imported)}; save via Try again after an aborted write ${describe(saved)}; unlock ${describe(opened)}`,
  );
  assert(server.state.cspReports.length === 0, 'CSP reports: ' + JSON.stringify(describeReports(server)));
  assert(page.errors.length === 0, 'page errors: ' + JSON.stringify(page.errors));
  await page.context_.close();
});

// ---------------------------------------------------------------------------------------------------------------
// Web quick unlock (lib/widgets/quick_unlock_settings.dart, lib/credentials/quick_unlock/webauthn_prf_releaser.dart) with a
// virtual platform authenticator (Chrome DevTools Protocol). Turning it on creates a WebAuthn credential with the PRF
// extension and stores the vault's credentials in the IndexedDB database keevault-<stage>-quickunlock (record_store_web.dart).

const QU_PASSWORD = 'Quick unlock vault: correct horse battery staple 2026!';
const QU_DATABASE = 'keevault-dev-quickunlock';

/** A platform authenticator with the PRF extension (or without it), held by the browser for this page's context */
async function addVirtualAuthenticator(page, { hasPrf = true } = {}) {
  const cdp = await page.createCDPSession();
  await cdp.send('WebAuthn.enable', { enableUI: false });
  const { authenticatorId } = await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: {
      protocol: 'ctap2', ctap2Version: 'ctap2_1', transport: 'internal', hasResidentKey: true, hasUserVerification: true,
      isUserVerified: true, automaticPresenceSimulation: true, hasPrf,
    },
  });
  return { cdp, authenticatorId };
}

/** Creates a free vault through the UI (as the large vault check does) and leaves it open */
async function createFreeVault(page, ui, origin, password) {
  await page.setViewport({ width: 1280, height: 900 });
  await page.goto(origin + '/#dest=free');
  await ui.waitFind(page, /^Create my Vault$/, { timeout: 120000, allowDisabled: true });
  await ui.check(page, /I understand that this vault could be lost/);
  await ui.fill(page, /^New password$/, password);
  await ui.fill(page, /^New password \(please repeat\)$/, password);
  await ui.check(page, /I understand and agree/);
  await ui.tapUntil(page, /^Create my Vault$/, /^Lock$/, { wait: 20000 });
}

/** From the open vault, to Settings: the main menu, then Settings. Quick sign-in is further down that page. */
async function openQuickSignInSettings(page, ui) {
  await ui.tapUntil(page, /^Main menu$/, /^Settings$/);
  // The settings page shows the Back button; Quick sign-in is further down, and Flutter only exposes what is on screen
  await ui.tapUntil(page, /^Settings$/, /^Back$/);
  await ui.scrollTo(page, /^Quick sign-in\b/);
}

/** The unlock screen's device button, after a locked vault: Lock is the app bar's button, Back leaves Settings first */
async function lockVault(page, ui) {
  await ui.tapUntil(page, /^Back$/, /^Lock$/, { wait: 10000 });
  await ui.tapUntil(page, /^Lock$/, /^Unlock with your device$/, { wait: 20000 });
}

/** The IndexedDB quick unlock database: whether it exists and the stored record (a string), or null */
async function quickUnlockRecord(page, name) {
  return page.evaluate(async (name) => {
    const names = (await indexedDB.databases()).map((d) => d.name);
    if (!names.includes(name)) return { exists: false, record: null };
    return new Promise((resolve) => {
      const open = indexedDB.open(name);
      open.onerror = () => resolve({ exists: true, record: null });
      open.onsuccess = () => {
        const db = open.result;
        if (!db.objectStoreNames.contains('records')) {
          db.close();
          resolve({ exists: true, record: null });
          return;
        }
        const get = db.transaction('records', 'readonly').objectStore('records').get('record');
        get.onsuccess = () => {
          db.close();
          resolve({ exists: true, record: typeof get.result === 'string' ? get.result : null });
        };
        get.onerror = () => {
          db.close();
          resolve({ exists: true, record: null });
        };
      };
    });
  }, name);
}

/** Records every navigator.credentials.create and get call the page makes, from before its first script runs */
async function recordCeremonies(page) {
  await page.evaluateOnNewDocument(() => {
    window.__ceremonies = [];
    for (const name of ['create', 'get']) {
      const original = navigator.credentials[name].bind(navigator.credentials);
      navigator.credentials[name] = (options) => {
        window.__ceremonies.push(name);
        return original(options);
      };
    }
  });
}

/** Waits until one of [patterns] (an object of name to match) is on the screen; returns its name */
async function waitForOneOf(page, ui, patterns, timeout = 120000) {
  const end = Date.now() + timeout;
  for (;;) {
    for (const [name, match] of Object.entries(patterns)) if (await ui.find(page, match)) return name;
    if (Date.now() > end) throw new Error(`None of ${Object.keys(patterns).join(', ')} appeared. It shows:\n${await ui.dump(page)}`);
    await ui.sleep(300);
  }
}

check('quick unlock: turn on with a PRF authenticator, lock, and unlock with the device', async ({ server }) => {
  const ui = require('./flutter_ui');
  const origin = server.origin;
  const page = await newPage(server, { log: !!process.env.E2E_LOG });
  const { cdp, authenticatorId } = await addVirtualAuthenticator(page, { hasPrf: true });
  await createFreeVault(page, ui, origin, QU_PASSWORD);

  await openQuickSignInSettings(page, ui);
  await ui.tapScrolled(page, /^Turn on$/);
  // The status line is part of the group's label, so the Turn off button is what shows that it is on
  await ui.waitFind(page, /^Turn off$/, { timeout: 120000 });

  // Exactly one credential, for this page's host (the relying party is the host, as the app's rpId)
  const { credentials } = await cdp.send('WebAuthn.getCredentials', { authenticatorId });
  const host = new URL(origin).hostname;
  assert(credentials.length === 1, `expected one WebAuthn credential, found ${credentials.length}`);
  assert(credentials[0].rpId === host, `credential rpId is ${credentials[0].rpId}, expected ${host}`);

  // The stored record: present, and without the vault password in it
  const record = await quickUnlockRecord(page, QU_DATABASE);
  assert(record.exists, `IndexedDB database ${QU_DATABASE} does not exist`);
  assert(typeof record.record === 'string' && record.record.length > 0, 'no quick unlock record is stored');
  assert(!record.record.includes(QU_PASSWORD), 'the quick unlock record contains the vault password');

  await lockVault(page, ui);
  await ui.tapUntil(page, /^Unlock with your device$/, /^Lock$/, { wait: 20000 });
  await ui.waitGone(page, /^Unlock with your device$/, { timeout: 60000 });
  const after = await cdp.send('WebAuthn.getCredentials', { authenticatorId });
  assert(after.credentials.length === 1, `unlocking changed the credentials: ${after.credentials.length}`);
  assert(server.state.cspReports.length === 0, 'CSP reports: ' + JSON.stringify(describeReports(server)));
  assert(page.errors.length === 0, 'page errors: ' + JSON.stringify(page.errors));
});

check('quick unlock: an authenticator without PRF is offered no quick sign-in', async ({ server }) => {
  const ui = require('./flutter_ui');
  const page = await newPage(server, { log: !!process.env.E2E_LOG });
  await addVirtualAuthenticator(page, { hasPrf: false });
  await createFreeVault(page, ui, server.origin, QU_PASSWORD);

  await openQuickSignInSettings(page, ui);
  // The browser may say so up front (getClientCapabilities gives extension:prf false), which shows the reason and no button
  const shown = await waitForOneOf(page, ui, {
    reason: /This browser can't protect Kee Vault's key with your screen lock\. Try another browser\./,
    turnOn: /^Turn on$/,
  });
  if (shown === 'turnOn') {
    await ui.tapScrolled(page, /^Turn on$/);
    // Otherwise the ceremonies give no PRF output, and the group says why (the text may be part of the group's label)
    await ui.waitFind(page, /Your device created a credential but it can't protect Kee Vault's key\./, { timeout: 120000 });
    await ui.waitFind(page, /^Turn on$/, { timeout: 20000 });
  }
  notes.push(`quick unlock without PRF: ${shown === 'reason' ? 'the no-PRF reason was shown up front' : 'Turn on was offered'}`);
  assert(!(await ui.find(page, /^Turn off$/)), 'quick sign-in is on without PRF');
  const record = await quickUnlockRecord(page, QU_DATABASE);
  assert(!record.record, 'a quick unlock record was stored without PRF');
  // The console errors the browser logs for a refused credential are noted, not asserted
  notes.push(`quick unlock without PRF: console errors ${JSON.stringify(page.errors)}`);
});

check('quick unlock: no prompt at startup', async ({ server }) => {
  const ui = require('./flutter_ui');
  const origin = server.origin;
  const page = await newPage(server, { log: !!process.env.E2E_LOG });
  await addVirtualAuthenticator(page, { hasPrf: true });
  await createFreeVault(page, ui, origin, QU_PASSWORD);
  await openQuickSignInSettings(page, ui);
  await ui.tapScrolled(page, /^Turn on$/);
  // The status line is part of the group's label, so the Turn off button is what shows that it is on
  await ui.waitFind(page, /^Turn off$/, { timeout: 120000 });

  // Reload and count: the unlock screen must show the button, with no WebAuthn ceremony before it is pressed
  await recordCeremonies(page);
  await page.reload();
  await ui.waitFind(page, /^Unlock with your device$/, { timeout: 120000 });
  await ui.sleep(1500);
  const atStartup = await page.evaluate(() => window.__ceremonies.slice());
  assert(atStartup.length === 0, `WebAuthn ceremonies ran before the button was pressed: ${atStartup.join(', ')}`);

  await ui.tapUntil(page, /^Unlock with your device$/, /^Lock$/, { wait: 20000 });
  const pressed = await page.evaluate(() => window.__ceremonies.slice());
  assert(pressed.length === 1 && pressed[0] === 'get', `pressing the button ran: ${pressed.join(', ') || 'nothing'}`);
  notes.push('quick unlock startup: no WebAuthn ceremony before the button was pressed; pressing it ran one get');
  assert(server.state.cspReports.length === 0, 'CSP reports: ' + JSON.stringify(describeReports(server)));
  assert(page.errors.length === 0, 'page errors: ' + JSON.stringify(page.errors));
});


(async () => {
  assert(fs.existsSync(path.join(BUILD_DIR, 'sw.js')), `${BUILD_DIR}/sw.js missing: run tool/build_web.sh first`);
  fs.mkdirSync(WORK, { recursive: true });
  browser = await puppeteer.launch({
    executablePath: CHROME,
    headless: !process.env.HEADFUL,
    args: ['--no-sandbox', '--disable-gpu', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'],
    userDataDir: path.join(WORK, 'profile'),
  });
  notes.push('browser: ' + (await browser.version()));
  const server = await startServer({ root: BUILD_DIR, stage: 'dev', cspMode: 'report-only' });
  for (const { name, fn } of checks) {
    if (ONLY && !ONLY.split('|').some((part) => name.includes(part))) continue;
    const started = Date.now();
    server.setDown(false);
    server.state.failing.clear();
    server.releaseAll();
    server.state.cspMode = 'report-only';
    server.state.styleSrc = undefined;
    server.setRoot(BUILD_DIR);
    process.stdout.write(`... ${name}\n`);
    try {
      await fn({ server });
      results.push({ name, ok: true, ms: Date.now() - started });
      console.log(`PASS ${name} (${Date.now() - started} ms)`);
    } catch (e) {
      results.push({ name, ok: false, ms: Date.now() - started, error: String(e && e.stack ? e.stack : e) });
      console.log(`FAIL ${name}\n     ${e && e.message}`);
    }
    while (openContexts.length) await openContexts.pop().close().catch(() => {});
  }
  await server.close();
  await browser.close();
  console.log('\nNotes:\n' + notes.map((n) => ' - ' + n).join('\n'));
  fs.writeFileSync(path.join(WORK, 'results.json'), JSON.stringify({ results, notes }, null, 2));
  const failed = results.filter((r) => !r.ok);
  console.log(`\n${results.length - failed.length}/${results.length} passed`);
  process.exit(failed.length ? 1 : 0);
})().catch((e) => {
  console.error(e);
  process.exit(2);
});
