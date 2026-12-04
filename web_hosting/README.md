# Hosting the web build and the cut-over runbook

| File | Purpose |
| --- | --- |
| `headers.js` | The one definition of the response headers (COOP/COEP, CSP with Trusted Types, HSTS, cache rules, content types). Used by the e2e server and the Lambda@Edge generator. |
| `build_lambda_edge.js` | Generates the CloudFront Lambda@Edge response function for one stage from `headers.js`. |
| `headers.test.js` | `node --test web_hosting/headers.test.js` (also checks the generated function). |
| `rollback/sw.js` | Emergency replacement for `/sw.js`: unregisters Kee Vault 2's worker and clears its caches ([cut-over step 7](#cut-over-steps)). |

## Dev is local only (Q26)

There is no hosted dev site and no dev Lambda@Edge function. The dev stage runs on the developer's machine at
`https://app-dev.kee.pm:8087` (an `/etc/hosts` entry maps the name to 127.0.0.1; the dev backend and dev S3 bucket allow
exactly that origin, and dev emails link to it):

```bash
# once per machine: a Let's Encrypt certificate for app-dev.kee.pm, renewed from cron (tool/dev_cert/README.md)
tool/dev_cert/dev_cert.sh install && tool/dev_cert/dev_cert.sh issue

# development server (hot reload); uses that certificate unless KEEVAULT_DEV_CERT and KEEVAULT_DEV_KEY name other files
tool/dev_web.sh [--wasm]
tool/dev_web.sh --localhost [--wasm]          # http://localhost:8087 for contributors without the hosts entry

# the release build with the production headers at the same origin, for offline, service worker and update testing
tool/build_web.sh dev
node tool/e2e_web/server.js --dev-local build/web
```

`server.js --dev-local` listens on 127.0.0.1:8087 (`PORT`, `LISTEN_HOST` override), uses the dev CSP in enforcing mode
(`CSP_MODE=report-only` to relax) and leaves out `Strict-Transport-Security` so that a year-long pin of the development
host name never lands in a browser. The certificate is the one `tool/dev_cert/dev_cert.sh` maintains. The [cut-over runbook](#cut-over-runbook) is
rehearsed on `app2-beta.kee.pm`, not on dev.

## Build and publish an artifact

```bash
tool/build_web.sh <dev|beta|prod>     # flutter build web --wasm, then tool/generate_sw.dart (fails over the size budget)
```

The output in `build/web` is origin-independent (same artifact for any host of that stage). Flutter gives its files the same
names in every build, so a CDN or browser still holding the previous build's `main.dart.wasm` could not be told apart from
the new one. `tool/generate_sw.dart` therefore moves every file except four entry points into `b/<build id>/` (the id is
derived from the content, so it has never existed before), and `build/web` is:

| Path | Cache-Control | Why |
| --- | --- | --- |
| `index.html`, `sw.js`, `manifest.json` | `no-cache` | The only files at fixed URLs (Flutter's `version.json` is not shipped). They say which build is current: the page's links and the manifest's icons point into `b/<id>/`, and `sw.js` lists the build's files with their hashes. |
| `b/<id>/**` (everything else, `flutter_bootstrap.js` included) | `public, max-age=31536000, immutable` | Never changes, so it can be cached for ever by browsers, Cloudflare and CloudFront, and **never needs to be purged**. |
| `robots.txt`, `sitemap.xml` (prod only), `llms.txt`, `social.png` | `public, max-age=3600` | For search engines, AI agents and link previews (`crawlerFiles` in `tool/generate_sw.dart`, which writes `robots.txt` and `sitemap.xml` for the stage). The app never uses them, so they are not precached or purged. They are part of the V4 path inventory: `keevault.pm` returns 403 for them today. |

Deploy in this order (the workflow does): upload `b/<id>/` (never `--delete`: old builds stay for tabs that still use them
and for rollback), then the four entry points with `sw.js` last, then invalidate and purge **only those four files and `/`**.
Whatever a visitor gets at any point is one whole build, because the entry points name the build directory and the directory
is complete before they are replaced. Do not put an age-based S3 lifecycle rule on `b/` (it would delete the current build
too); prune old builds by hand, keeping the current one and the previous few. Rolling back is redeploying the previous
build's entry points (`aws s3 cp` them from a copy kept with its release) while its directory is still in the bucket.
The Lambda@Edge function sets these headers for every response anyway. `PRECACHE_BUDGET_BYTES` (default 22000000) is the CI size
limit for what one browser stores (the service worker stores only the compiled program and renderer that browser uses); the
most for the dev build is 20.6 MB (19.65 MiB), and Chromium stores 15.1 MiB.

## Lambda@Edge response functions

Lambda@Edge has no environment variables, so each stage has its own generated file, an ES module (handler `<file name>.handler`). They live in the `kee-backend`
repository next to the Kee Vault 1 functions, on branch `feature/platforms`:
`lambdaEdgeV2BetaResponse.mjs`, `lambdaEdgeV2ProductionResponse.mjs` (both generated in CSP **report-only** mode, which is how
each stage is first run; spec 8.8). There is deliberately no dev function: dev is not hosted (Q26). `build_lambda_edge.js dev` still works,
but its output is unused.

```bash
node web_hosting/build_lambda_edge.js beta --csp-mode=report-only --out=../../kee-backend/lambdaEdgeV2BetaResponse.mjs
node web_hosting/build_lambda_edge.js beta --csp-mode=enforce     --out=../../kee-backend/lambdaEdgeV2BetaResponse.mjs
```

Deploy in `us-east-1` and associate as the **origin response** (or viewer response) event of the default behaviour of the
stage's distribution. Publish a new function version, then update the association (CloudFront needs a numbered version).
Do not enable enforcement until the report-uri reports from the stage have been clean for a release cycle.

CSP report endpoint: `https://keevault.report-uri.com/r/d/csp/reportOnly` (report-only) or `/enforce`.

## Cut-over runbook

The same procedure moves each stage's Kee Vault 1 host to Kee Vault 2:

| Stage | Host | When |
| --- | --- | --- |
| beta | `app-beta.kee.pm` | Milestone M2c: after internal and early-tester use of the beta-only origin `app2-beta.kee.pm` |
| prod | `keevault.pm` | F1: after the beta on `app-beta.kee.pm` is stable |

### Rehearsal on `app2-beta.kee.pm`

There is no hosted dev site (Q26), so the runbook is rehearsed on the beta-only origin first, before it is used for the real
beta host:
1. Deploy a **Kee Vault 1 beta build** to `app2-beta.kee.pm` (the same files and `sw.js` that `app-beta.kee.pm` serves).
2. Open it in the test browsers (latest Chrome, Edge, Firefox, Safari, and a second tab), so that Kee Vault 1's worker
   installs and `kee-static-cache` exists.
3. Run the [cut-over steps](#cut-over-steps) to Kee Vault 2 on that origin, including the takeover checks (step 3) and the
   **rollback** with `rollback/sw.js` (step 7). Then cut over again.
4. Continue internal testing (M2a) on the Kee Vault 2 deployment there.

### Why this stays simple

1. The web build is **origin-independent**: the same artifact deploys to any host for its stage.
2. `EnvironmentConfig.webUrl` means "this stage's web app host". Its values (dev `https://app-dev.kee.pm:8087`, which is
   local only; `app-beta.kee.pm`; `keevault.pm`) **don't change**, because Kee Vault 2 takes over the hosted ones. The
   backend's `KEE_APP_HOST` doesn't change either.
3. Hosting (Lambda@Edge headers and CSP) and backend CORS are **per-stage configuration values**.
4. Incoming `#dest=` links are handled by one parser (`lib/config/startup_link.dart`).
5. The Kee Vault 2 service worker lives at **`/sw.js`** and removes `kee-static-cache`.

### Prerequisites per stage

- [ ] The `#dest=` link handling (Kee Vault 1's account flows) has been tested on that stage.
- [ ] `account.kee.pm` accepts `ret=` and allows the Kee Vault 2 origin.
- [ ] Backend CORS for the stage includes the host (usually already true for Kee Vault 1 hosts) and the `resetacc`
      endpoint.
- [ ] Beta and prod: gate G1 (the Kee browser extension integration) is complete.
- [ ] **Inventory every path served at the host today (V4).** Check the CloudFront behaviours (for example
      `keevault.pm/upgrade-to-a-supporter/`, linked from `mailer/src/Templates.ts`) so that non-app paths keep working, and
      check that nothing is already served under `/b/` (the build directory; if something is, change `buildDirFor` in
      `tool/generate_sw.dart`, `BUILD_DIR_PATH` in `headers.js` and `BUILD_PATH` in `web/sw.template.js`).
- [x] No Kee Vault 1 release is needed (decision 2026-11-02): the handover uses Kee Vault 1's existing update button, so
      there is no "being upgraded" banner. Kee Vault 1 has no local-only data mode, so there is no export prompt.

### Cut-over steps

1. Deploy the Kee Vault 2 artifact for the stage to the host's origin bucket, alongside (not over) Kee Vault 1's, using a
   new CloudFront origin or prefix.
2. Switch the CloudFront default behaviour to Kee Vault 2 and attach the Kee Vault 2 Lambda@Edge response function
   (headers and CSP). Invalidate the cache.
3. **Verify the service-worker takeover** with a browser that has Kee Vault 1 installed:
   1. The browser loads cached Kee Vault 1.
   2. It detects the new `/sw.js`.
   3. Kee Vault 2's worker installs and **waits**. The Kee Vault 1 page keeps working and shows its "Kee Vault update
      available" button.
   4. Clicking it (or, with only one tab open, the next page load) hands over: `controllerchange` fires and the page
      reloads into Kee Vault 2.
   5. `kee-static-cache` is deleted.

   Also test with Kee Vault 1 open in two tabs: neither reloads until the button is clicked in one of them.
4. Run the smoke checklist, including offline use after the takeover.
5. remove 'app2-beta' from AWS, the CORS and `account.kee.pm` allow-lists, and remove its DNS entry.
7. **Rollback:** switch the CloudFront default behaviour back to the Kee Vault 1 origin.
   - Kee Vault 1's page doesn't remove Kee Vault 2's worker, so **also publish `rollback/sw.js` as `/sw.js`**. It
     unregisters itself and clears the `kv2-*` caches. Prepare and test it before the cut-over.
   - Account data is safe, because the server is authoritative. Kee Vault 2 free vaults on that origin stay in IndexedDB
     and come back when Kee Vault 2 is restored.

## Checks before a cut-over

- Run `tool/e2e_web` against the artifact (see its README), and against the real stage with HTTPS once deployed: the
  worker is only registered on a secure origin or `localhost`. Rehearse the whole runbook on `app2-beta.kee.pm` first
  ([rehearsal](#rehearsal-on-app2-betakeepm)).
- `curl -sI https://<host>/sw.js https://<host>/main.dart.wasm https://<host>/argon2/argon2_worker.js` shows COOP, COEP,
  the CSP header, `Cache-Control: no-cache` for `sw.js`, and `Content-Type: application/wasm`.
- [Step 3](#cut-over-steps) (takeover from Kee Vault 1) with a browser that has Kee Vault 1 installed, including two tabs.
- [Step 7](#cut-over-steps): keep `rollback/sw.js` ready. Publishing it as `/sw.js` removes Kee Vault 2's worker and caches from
  every browser that checks for an update (at most 6 hours for open tabs, or the next visit). IndexedDB free vaults are
  not touched. Redeploy Kee Vault 1's own `sw.js` once the rollback has propagated. `tool/e2e_web` tests this file.

## Free-vault storage and origin moves

A free (no account) vault is stored in IndexedDB for the web origin, which is per origin. Moving users from a beta-only
origin to `app-beta.kee.pm` therefore needs the user to export on the old origin and import on the new one: keep the old
origin serving (read and export) for at least 30 days and show the banner described in [cut-over step 5](#cut-over-steps). The app asks
the browser for persistent storage and reminds free-vault users to export a backup.
