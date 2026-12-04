// Rollback service worker (cut-over step 7 in web_hosting/README.md).
//
// Publish this as /sw.js (same URL, same origin) when Kee Vault 2 has to be withdrawn and the CloudFront default
// behaviour has been switched back to Kee Vault 1. Browsers that installed the Kee Vault 2 worker keep running it
// (and its cached app) until they see a changed /sw.js, because Kee Vault 1's page never touches it. This worker
// replaces it at the next update check, deletes everything Kee Vault 2 cached and unregisters itself. The next page load
// then comes from the network, so it gets whatever the origin now serves.
//
// It deletes only caches named 'kv2-*' (Kee Vault 2: build caches and fonts), so Kee Vault 1's own
// 'kee-static-cache' and any other site data is left alone. IndexedDB (free vaults) is untouched.
//
// Kee Vault 1's page registers /sw.js too, so while this file is live each of its page loads installs this worker, which
// then removes itself again: harmless, but redeploy Kee Vault 1's own sw.js once the rollback has propagated.
//
// Keep this file free of build-specific values so that it can be deployed unchanged for any stage.

'use strict';

self.addEventListener('install', () => {
  // Take over from Kee Vault 2's worker without waiting for its pages to close
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const names = await caches.keys();
      await Promise.all(names.filter((name) => name.startsWith('kv2-')).map((name) => caches.delete(name)));
      // Pages that are already open keep running (a forced reload could lose unsaved edits); their next navigation
      // goes to the network because nothing is left to answer it
      await self.registration.unregister();
    })(),
  );
});

// No fetch handler: until this worker is gone every request goes straight to the network
