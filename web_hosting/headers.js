'use strict';
// The HTTP headers the web app must be served with (spec 8.8), one source of truth for
//  - tool/e2e_web (the local test server), and
//  - web_hosting/build_lambda_edge.js (the CloudFront Lambda@Edge response function, see web_hosting/README.md).
// No dependencies, so it can be embedded in a Lambda@Edge function unchanged.

const STAGES = {
  dev: { suffix: '-dev' },
  beta: { suffix: '-beta' },
  prod: { suffix: '' },
};

// Files whose content is the entry point to a version of the app: they say which build is current, so a stale copy anywhere would
// keep visitors on an old version (or, for sw.js, stop them updating). Everything else a build consists of is in its own
// directory, b/<build id>/ (tool/generate_sw.dart), and can be cached for ever.
const NO_CACHE_PATHS = new Set(['/', '/index.html', '/flutter_bootstrap.js', '/sw.js', '/manifest.json', '/version.json']);

// A build directory: its name is derived from the content of everything in it, so no file under it ever changes
const BUILD_DIR_PATH = /^\/b\/[0-9a-f]{16}\//;

const CONTENT_TYPES = {
  '.wasm': 'application/wasm',
  '.mjs': 'text/javascript',
};

/**
 * Content-Security-Policy for [stage].
 * - `trusted-types flutter-js default`: "flutter-js" is the policy name Flutter 3.47's flutter.js creates; "default" is
 *   created by web/flutter_bootstrap.js (same-origin URLs only) because the engine's rendering workers (blob: URLs) and
 *   the service worker registration cannot name a policy.
 * - `worker-src 'self' blob:`: the engine starts its rendering workers from blob: URLs.
 * - `style-src 'unsafe-inline'` is required: with `style-src 'self'` alone the browser reports inline <style> elements
 *   created by the engine's own main.dart.mjs (and the loading screen in index.html). tool/e2e_web measures this.
 */
function contentSecurityPolicy(stage, { extraConnectSrc = [], reportMode = 'enforce', reportUri, styleSrc } = {}) {
  const s = STAGES[stage].suffix;
  const connect = [
    "'self'",
    `https://id${s}.kee.pm`,
    `https://s${s}.kee.pm`,
    `https://msg${s}.kee.pm`,
    `https://resetacc${s}.kee.pm`,
    `https://mailerapi${s}.kee.pm`,
    `https://subs${s}.kee.pm`,
    'https://s3.eu-west-2.amazonaws.com',
    'https://matomo.kee.pm',
    ...extraConnectSrc,
  ];
  return [
    "default-src 'none'",
    "script-src 'self' 'wasm-unsafe-eval'",
    "worker-src 'self' blob:",
    `connect-src ${connect.join(' ')}`,
    "img-src 'self' data: blob:",
    "font-src 'self'",
    `style-src ${styleSrc || "'self' 'unsafe-inline'"}`,
    "manifest-src 'self'",
    "base-uri 'self'",
    "frame-ancestors 'none'",
    "form-action 'none'",
    "require-trusted-types-for 'script'",
    'trusted-types flutter-js default',
    `report-uri ${reportUri || `https://keevault.report-uri.com/r/d/csp/${reportMode === 'report-only' ? 'reportOnly' : 'enforce'}`}`,
  ].join('; ');
}

/**
 * Headers for every response. [cspMode] is 'enforce' or 'report-only' (the policy is first run in report-only mode on each
 * stage, spec 8.8).
 */
function securityHeaders(stage, { cspMode = 'enforce', extraConnectSrc = [], reportUri, styleSrc } = {}) {
  const headers = {
    'Cross-Origin-Opener-Policy': 'same-origin',
    'Cross-Origin-Embedder-Policy': 'credentialless',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer',
    'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
    'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
    'X-Frame-Options': 'DENY',
  };
  const policyName = cspMode === 'report-only' ? 'Content-Security-Policy-Report-Only' : 'Content-Security-Policy';
  headers[policyName] = contentSecurityPolicy(stage, { extraConnectSrc, reportMode: cspMode, reportUri, styleSrc });
  if (stage !== 'prod') headers['X-Robots-Tag'] = 'none';
  return headers;
}

/** Cache-Control for the request path (without query string) */
function cacheControl(pathname) {
  if (NO_CACHE_PATHS.has(pathname)) return 'no-cache';
  if (BUILD_DIR_PATH.test(pathname)) return 'public, max-age=31536000, immutable';
  return 'public, max-age=3600';
}

/** Content type to force for a path whose type the origin may get wrong, or undefined to leave it alone */
function contentTypeOverride(pathname) {
  const dot = pathname.lastIndexOf('.');
  return dot < 0 ? undefined : CONTENT_TYPES[pathname.substring(dot)];
}

/** All the headers for a response to [pathname], for servers that set them directly */
function headersFor(stage, pathname, options = {}) {
  const headers = { ...securityHeaders(stage, options), 'Cache-Control': cacheControl(pathname) };
  const type = contentTypeOverride(pathname);
  if (type) headers['Content-Type'] = type;
  return headers;
}

module.exports = { STAGES, contentSecurityPolicy, securityHeaders, cacheControl, contentTypeOverride, headersFor };
