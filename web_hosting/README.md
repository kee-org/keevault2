# Hosting the web build (spec 8.8, 14)

| File | Purpose |
| --- | --- |
| `headers.js` | The one definition of the response headers (COOP/COEP, CSP with Trusted Types, HSTS, cache rules, content types). Used by the e2e server and the Lambda@Edge generator. |
| `build_lambda_edge.js` | Generates the CloudFront Lambda@Edge response function for one stage from `headers.js`. |
| `headers.test.js` | `node --test web_hosting/headers.test.js` (also checks the generated function). |
| `rollback/sw.js` | Emergency replacement for `/sw.js`: unregisters Kee Vault 2's worker and clears its caches (section 14.3 step 7). |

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
host name never lands in a browser. The certificate is the one `tool/dev_cert/dev_cert.sh` maintains. The cut-over runbook (section 14) is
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

## Checks before a cut-over

- Run `tool/e2e_web` against the artifact (see its README), and against the real stage with HTTPS once deployed: the
  worker is only registered on a secure origin or `localhost`. Rehearse the whole runbook on `app2-beta.kee.pm` first
  (section 14.0 of the plan: Kee Vault 1 beta there, v1 worker installed in test browsers, cut-over, rollback).
- `curl -sI https://<host>/sw.js https://<host>/main.dart.wasm https://<host>/argon2/argon2_worker.js` shows COOP, COEP,
  the CSP header, `Cache-Control: no-cache` for `sw.js`, and `Content-Type: application/wasm`.
- Section 14.3 step 3 (takeover from Kee Vault 1) with a browser that has Kee Vault 1 installed, including two tabs.
- Section 14.3 step 7: keep `rollback/sw.js` ready. Publishing it as `/sw.js` removes Kee Vault 2's worker and caches from
  every browser that checks for an update (at most 6 hours for open tabs, or the next visit). IndexedDB free vaults are
  not touched. Redeploy Kee Vault 1's own `sw.js` once the rollback has propagated. `tool/e2e_web` tests this file.

## Free-vault storage and origin moves

A free (no account) vault is stored in IndexedDB for the web origin, which is per origin. Moving users from a beta-only
origin to `app-beta.kee.pm` therefore needs the user to export on the old origin and import on the new one: keep the old
origin serving (read and export) for at least 30 days and show the banner described in section 14.3 step 5. The app asks
the browser for persistent storage and reminds free-vault users to export a backup (section 8.4).
