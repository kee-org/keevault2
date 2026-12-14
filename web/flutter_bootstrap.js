{{flutter_js}}
{{flutter_build_config}}

// Starts Kee Vault. Everything here must work without inline scripts or eval (content security policy) and, once the
// service worker has cached the app, without the network.
(function () {
  'use strict';

  var body = document.body;

  // ---- Installing the web app (analytics only) ----
  // The browser's install events can happen before the app runs (on the first-visit page, or while the app downloads), so
  // they wait in window.kvPwaEvents until lib/web/pwa_analytics_web.dart takes them and sets window.kvPwaEventListener for
  // later ones. The app sends them to Matomo (category "PWA"), so nothing here goes anywhere unless the app runs. The
  // events are only listened to: the browser's own install offer is left as it is.
  //  - installable: the browser could install this page as an app (beforeinstallprompt), once a page load
  //  - accepted / dismissed: the answer to an install offer the browser showed itself, where it tells the page
  //  - installed: the app was installed (appinstalled), however that was done
  window.kvPwaEvents = [];
  function pwaEvent(name) {
    var listener = window.kvPwaEventListener;
    if (typeof listener === 'function') {
      try { listener(name); } catch (e) { /* analytics must never get in the way */ }
    } else {
      window.kvPwaEvents.push(name);
    }
  }
  var installableSeen = false;
  window.addEventListener('beforeinstallprompt', function (event) {
    if (installableSeen) return;
    installableSeen = true;
    pwaEvent('installable');
    if (event.userChoice && event.userChoice.then) {
      event.userChoice.then(function (choice) {
        if (choice && (choice.outcome === 'accepted' || choice.outcome === 'dismissed')) pwaEvent(choice.outcome);
      }, function () {});
    }
  });
  window.addEventListener('appinstalled', function () { pwaEvent('installed'); });

  // ---- First-visit page (#kv-landing in index.html) ----
  // On a first visit the page shows what Kee Vault is, as plain HTML that people, search engines and AI agents can read
  // straight away. The app downloads and its engine starts meanwhile, but the app itself (which takes over the whole page)
  // only runs once the visitor chooses one of the page's #dest= links. web/landing_mode.js has already decided, before the
  // first paint, whether this is such a visit (no "kv-app" class) or the app should start straight away.
  //
  // The choice goes to the app as window.kvStartupChoice (lib/config/startup_link_web.dart), not in the address bar:
  // Flutter's history handling copies the address when the app starts and would put the fragment back after the app has
  // taken it, and the app would then not act on it. The links keep their href for visitors without JavaScript.
  var landing = document.getElementById('kv-landing');
  var landingMode = !!landing && !document.documentElement.classList.contains('kv-app');
  var statusBox = document.getElementById('kv-status');
  var statusText = document.getElementById('kv-status-text');
  var appReady = false;
  var choiceMade = false;
  var chooseApp;
  var chosen = new Promise(function (resolve) { chooseApp = resolve; });

  function setStatus(text, state) {
    if (!landingMode || !statusBox) return;
    statusBox.hidden = false;
    statusBox.setAttribute('data-state', state);
    if (statusText) statusText.textContent = text;
  }

  // Shows the loading screen in place of the page while the app starts
  function showLoadingScreen() {
    document.documentElement.classList.add('kv-app');
    window.scrollTo(0, 0);
  }

  function choose(fragment, link) {
    if (choiceMade) return;
    choiceMade = true;
    window.kvStartupChoice = fragment;
    if (appReady) {
      showLoadingScreen();
    } else {
      if (link) {
        link.setAttribute('aria-busy', 'true');
        link.textContent = 'Opening…';
      }
      setStatus('Opening Kee Vault…', 'opening');
    }
    chooseApp();
  }

  // One cookieless page view for first-time visitors, so that those who leave without choosing are counted too (the app's
  // own Matomo tracking only starts once it runs). No cookie, no identifier, no storage and nothing from the address bar:
  // Matomo's tracking API with only the site, the page and the "Do Not Track" preference respected. Failure is irrelevant.
  function trackLandingView() {
    try {
      if (navigator.doNotTrack === '1' || window.doNotTrack === '1') return;
      var query = 'idsite=7&rec=1&apiv=1&send_image=0&action_name=' + encodeURIComponent('Landing page') +
        '&url=' + encodeURIComponent(window.location.origin + window.location.pathname) +
        '&rand=' + Math.random().toString(36).slice(2) + '&dimension1=web&ca=1';
      fetch('https://matomo.kee.pm/js/?' + query, { method: 'GET', mode: 'no-cors', credentials: 'omit', keepalive: true })
        .catch(function () {});
    } catch (e) { /* analytics must never get in the way */ }
  }

  if (landingMode) {
    setStatus('Getting Kee Vault ready…', 'loading');
    trackLandingView();
    landing.addEventListener('click', function (event) {
      var link = event.target && event.target.closest ? event.target.closest('a[href^="#dest="]') : null;
      if (!link) return;
      event.preventDefault();
      choose(link.getAttribute('href'), link);
    });
    // This script is async, so a visitor may have chosen before it ran, in which case the link has only changed the
    // address. Take the choice out of it for the reason above.
    if (/^#dest=/.test(window.location.hash)) {
      var fragment = window.location.hash;
      window.history.replaceState(window.history.state, '', window.location.pathname + window.location.search);
      choose(fragment, null);
    }
  }

  // Every file of a build except the entry points is in its own directory (b/<build id>/, see tool/generate_sw.dart), and this
  // script is one of them: its own location says where the rest of the build is. Flutter's loader and engine are told
  // below, because they look for files next to the page. Served from the site root (the development server) this is the
  // page's own directory and nothing changes.
  var BUILD_BASE = document.baseURI;
  if (document.currentScript && document.currentScript.src) {
    BUILD_BASE = new URL('.', document.currentScript.src).href;
  }
  // For code that loads files of its own (the Argon2 worker, lib/kdf/argon2_web.dart)
  window.kvBuildBase = BUILD_BASE;

  // The content security policy requires Trusted Types for script sinks and allows only the policy names "flutter-js"
  // (Flutter's own loader) and "default" (this one). The engine creates its rendering workers from blob: URLs and the
  // page registers its service worker, neither of which can name a policy, so the default policy passes through only
  // URLs on this origin (including blob: URLs this origin created) and rejects everything else. It deliberately has no
  // createScript or createHTML, so eval and innerHTML stay blocked.
  if (window.trustedTypes && window.trustedTypes.createPolicy) {
    try {
      window.trustedTypes.createPolicy('default', {
        createScriptURL: function (url) {
          var parsed = new URL(url, document.baseURI);
          if (parsed.origin === window.location.origin) return url;
          throw new TypeError('Script URL blocked by the Kee Vault Trusted Types default policy: ' + parsed.origin);
        },
      });
    } catch (e) {
      console.warn('Trusted Types default policy not created:', e);
    }
  }

  function showUnsupported(detail) {
    body.classList.add('kv-unsupported');
    var el = document.getElementById('kv-unsupported-detail');
    if (el && detail) el.textContent = detail;
    setStatus('Kee Vault needs a recent version of Chrome, Edge, Firefox or Safari. Please update your browser, or try a ' +
      'different one.' + (detail ? ' ' + detail : ''), 'error');
  }

  function missingFeature() {
    if (typeof WebAssembly !== 'object') return 'WebAssembly';
    if (!('indexedDB' in window)) return 'IndexedDB';
    if (!window.crypto || !window.crypto.subtle) return 'Web Crypto (use https)';
    if (typeof Worker === 'undefined') return 'Web Workers';
    return null;
  }

  var missing = missingFeature();
  if (missing) {
    showUnsupported('Missing browser feature: ' + missing + '.');
    return;
  }

  // ---- Service worker (offline support and updates; see tool/generate_sw.dart and web/sw.template.js) ----

  // Reload once if a new version was installed and is waiting while this is the only open tab, before loading the app
  // (as Kee Vault 1 did), so that no unsaved work can be lost. Otherwise the app asks the user (AppUpdateController).
  async function applyWaitingWorkerIfAlone(registration) {
    if (!registration || !registration.waiting) return false;
    return new Promise(function (resolve) {
      var done = false;
      function finish(reloaded) {
        if (done) return;
        done = true;
        resolve(reloaded);
      }
      function onChange() {
        window.location.reload();
        finish(true);
      }
      navigator.serviceWorker.addEventListener('controllerchange', onChange, { once: true });
      registration.waiting.postMessage({ type: 'applyIfAlone' });
      // The worker ignores the request when other tabs are open
      setTimeout(function () {
        // Not taken over: a later change of worker is not this request's business (AppUpdateController handles it), so it must not reload the page
        navigator.serviceWorker.removeEventListener('controllerchange', onChange);
        finish(false);
      }, 1500);
    });
  }

  async function startServiceWorker() {
    if (!('serviceWorker' in navigator)) return;
    var registration;
    try {
      // `flutter run` (tool/dev_web.sh) has no generated sw.js and its dev server answers with index.html instead, which the
      // browser rejects with a confusing MIME type error. Recognise that case and skip quietly.
      try {
        var probe = await fetch('sw.js', { method: 'HEAD', cache: 'no-store' });
        var type = probe.headers.get('content-type') || '';
        if (!probe.ok || type.indexOf('html') !== -1) {
          console.info('No service worker script is served here (expected under flutter run); skipping registration.');
          return;
        }
      } catch (e) {
        // Offline: let register() decide, as the worker may already be installed
      }
      registration = await navigator.serviceWorker.register('sw.js', { updateViaCache: 'none' });
    } catch (e) {
      // For example localhost development without a generated sw.js, or private browsing modes that forbid workers
      console.warn('Service worker not registered:', e);
      return;
    }
    // Apply a waiting version first, and only then look for newer ones: Chromium does not activate a waiting worker
    // reliably while an update check for the same registration is running.
    if (await applyWaitingWorkerIfAlone(registration)) return true;
    function check() { registration.update().catch(function () { /* offline */ }); }
    check();
    setInterval(check, 6 * 60 * 60 * 1000);
    document.addEventListener('visibilitychange', function () {
      if (document.visibilityState === 'visible') check();
    });
    return false;
  }

  // Tells the service worker which of the compiled programs and renderer variants Flutter's loader chose, because it stores
  // only those (web/sw.template.js). On a first visit the page loaded them before the worker was in control.
  function reportUsedFiles() {
    if (!('serviceWorker' in navigator) || !window.performance || !performance.getEntriesByType) return;
    var urls = performance
      .getEntriesByType('resource')
      .map(function (entry) { return entry.name; })
      .filter(function (url) { return url.indexOf(window.location.origin + '/') === 0; });
    navigator.serviceWorker.ready
      .then(function (registration) {
        if (registration.active) registration.active.postMessage({ type: 'usedFiles', urls: urls });
      })
      .catch(function () { /* no worker */ });
  }

  // ---- Which build Flutter's loader chooses ----
  // Which browsers may run the Wasm build. Flutter's default is Chromium only. Firefox 147+ runs it. Safari 26.2+ is meant to,
  // but nobody has run Kee Vault in it yet, until that is done, Safari stays on
  // the JavaScript build. web/sw.template.js has the same list and test/web_build_choice_test.dart keeps them equal.
  var WASM_ALLOW_LIST = /*__KV_WASM_ALLOW_LIST__*/{ blink: true, gecko: true, webkit: false, unknown: false };

  // The program and renderer groups (tool/generate_sw.dart groupOf) that the loader will fetch in this browser. This copies
  // Flutter 3.50.0's flutter.js (FlutterLoader.load, browser_environment.js, supports_dart2wasm.js, skwasm_loader.js and
  // canvaskit_loader.js, which the Flutter SDK has in bin/cache/flutter_web_sdk/flutter_js/src) as it applies to our fixed
  // configuration. test/web_build_choice_test.dart fails when the SDK's flutter.js changes, so that the next Flutter upgrade
  // cannot silently invalidate this copy, and tool/e2e_web checks it against what a real browser loads.
  function chosenGroups() {
    var engine = 'unknown';
    if (navigator.vendor === 'Google Inc.' || navigator.userAgent.includes('Edg/')) engine = 'blink';
    else if (navigator.vendor === 'Apple Computer, Inc.') engine = 'webkit';
    else if (navigator.vendor === '' && navigator.userAgent.includes('Firefox')) engine = 'gecko';

    var supportsDart2Wasm = false;
    try {
      var firefox = navigator.userAgent.match(/firefox\/(\d+)/i);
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
    var hasImageCodecs = typeof ImageDecoder !== 'undefined' && engine === 'blink';
    var hasChromiumBreakIterators = typeof Intl.v8BreakIterator !== 'undefined' && typeof Intl.Segmenter !== 'undefined';
    var hasWebGl = false;
    try {
      var canvas = document.createElement('canvas');
      canvas.width = 1;
      canvas.height = 1;
      hasWebGl = !!(canvas.getContext('webgl2') || canvas.getContext('webgl'));
    } catch (e) {
      // no canvas
    }

    // The program Flutter lists first (Wasm with skwasm) when the browser can and may run it, otherwise the JavaScript one
    if (supportsDart2Wasm && WASM_ALLOW_LIST[engine] === true && hasWebGl) {
      return ['dart2wasm', hasImageCodecs && hasChromiumBreakIterators ? 'canvaskit/skwasm' : 'canvaskit/skwasm_heavy'];
    }
    return ['dart2js', hasImageCodecs && hasChromiumBreakIterators ? 'canvaskit/chromium' : 'canvaskit/canvaskit'];
  }
  // For tool/e2e_web, which compares it with what the loader really fetches
  window.kvChosenGroups = chosenGroups;

  // ---- Download progress on the loading page ----
  // Most of what a first visit downloads is the compiled program and the renderer, whose sizes tool/generate_sw.dart writes
  // into BOOT_FILES. The loader gives no progress events, so the page counts the bytes of those files as they arrive (a copy
  // of each fetch response; programs loaded with a script element, as the JavaScript build's is, are counted when finished).
  // Starting the engine afterwards cannot be measured, so the bar gives way to the spinner when the download is complete.
  var BOOT_FILES = /*__KV_BOOT_GROUPS__*/{};

  function trackDownloadProgress() {
    // On the first-visit page, the bar in its status line; otherwise the loading screen's
    var bar = document.getElementById(landingMode ? 'kv-status-progress' : 'kv-progress');
    if (!bar || !window.fetch) return;
    // The files the loader will choose, as web/sw.template.js predicts them
    var groups = chosenGroups();
    var expected = {};
    var total = 0;
    groups.forEach(function (group) {
      var files = BOOT_FILES[group] || {};
      Object.keys(files).forEach(function (path) {
        expected[new URL(path, BUILD_BASE).href] = files[path];
        total += files[path];
      });
    });
    if (total === 0) return;

    var received = {};
    function report() {
      var sum = 0;
      Object.keys(received).forEach(function (url) { sum += Math.min(received[url], expected[url]); });
      body.classList.toggle('kv-downloading', sum < total);
      bar.value = sum / total;
    }
    function finished(url) {
      received[url] = expected[url];
      report();
    }

    var nativeFetch = window.fetch;
    window.fetch = function (input) {
      var promise = nativeFetch.apply(this, arguments);
      var url;
      try {
        url = new URL(typeof input === 'string' ? input : input.url, document.baseURI).href;
      } catch (e) {
        return promise;
      }
      if (!(url in expected)) return promise;
      return promise.then(function (response) {
        if (!response.ok || !response.body) return response;
        var reader = response.clone().body.getReader();
        received[url] = 0;
        (function pump() {
          reader.read().then(function (chunk) {
            if (chunk.done) return finished(url);
            received[url] += chunk.value.length;
            report();
            pump();
          }).catch(function () { /* the loader reports a failed download itself */ });
        })();
        return response;
      });
    };
    if (window.PerformanceObserver) {
      try {
        new PerformanceObserver(function (list) {
          list.getEntries().forEach(function (entry) { if (entry.name in expected) finished(entry.name); });
        }).observe({ type: 'resource', buffered: true });
      } catch (e) {
        // no resource timing
      }
    }
  }

  async function start() {
    var reloading = false;
    try {
      reloading = await startServiceWorker();
    } catch (e) {
      console.warn('Service worker start failed:', e);
    }
    if (reloading) return;

    trackDownloadProgress();
    // Where Flutter looks for the program, the renderer, the assets and the fallback fonts
    var flutterPaths = {
      entrypointBaseUrl: BUILD_BASE,
      assetBase: BUILD_BASE,
      canvasKitBaseUrl: BUILD_BASE + 'canvaskit',
      // Noto fallback fonts are served from this site (web/fonts) rather than from fonts.gstatic.com
      fontFallbackBaseUrl: BUILD_BASE + 'fonts/s/',
      // Which browsers may use the Wasm build (see WASM_ALLOW_LIST)
      wasmAllowList: WASM_ALLOW_LIST,
    };
    _flutter.loader.load({
      config: flutterPaths,
      onEntrypointLoaded: async function (engineInitializer) {
        var appRunner;
        try {
          // Starts the engine's services only. The page is left alone until runApp, which takes over the body.
          appRunner = await engineInitializer.initializeEngine(flutterPaths);
        } catch (e) {
          setStatus('Kee Vault could not start. Please reload the page.', 'error');
          throw e;
        }
        if (landingMode) {
          appReady = true;
          if (!choiceMade) setStatus('Kee Vault is ready.', 'ready');
          await chosen;
          showLoadingScreen();
        }
        await appRunner.runApp();
        ['kv-loading', 'kv-landing'].forEach(function (id) {
          var element = document.getElementById(id);
          if (element) element.remove();
        });
        reportUsedFiles();
      },
    }).catch(function (e) {
      // For example the program could not be downloaded on a first visit without a connection
      console.error('Kee Vault could not be loaded:', e);
      setStatus('Kee Vault could not be downloaded. Please check your internet connection and reload the page.', 'error');
    });
  }

  start();
})();
