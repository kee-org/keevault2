'use strict';
// node --test web_hosting
const test = require('node:test');
const assert = require('node:assert');
const { generate } = require('./build_lambda_edge');
const { headersFor, contentSecurityPolicy, STAGES } = require('./headers');

// The generated handler is async (it returns the response), as the Node.js Lambda runtimes expect
async function runHandler(code, uri, originHeaders = {}) {
  // Loaded as an ES module, as Lambda loads a .mjs file: CommonJS syntax left in the output fails here
  const { handler } = await import(`data:text/javascript,${encodeURIComponent(code)}`);
  return handler({ Records: [{ cf: { request: { uri }, response: { status: '200', headers: originHeaders } } }] });
}

test('every stage points the CSP at its own backend hosts only', () => {
  for (const [stage, { suffix }] of Object.entries(STAGES)) {
    const csp = contentSecurityPolicy(stage);
    assert.ok(csp.includes(`https://id${suffix}.kee.pm`), stage);
    for (const other of Object.values(STAGES)) {
      if (other.suffix !== suffix) assert.ok(!csp.includes(`https://id${other.suffix}.kee.pm`), `${stage} leaks ${other.suffix}`);
    }
    assert.ok(!csp.includes("'unsafe-eval'"));
    assert.ok(csp.includes('trusted-types flutter-js default'));
  }
});

test('cross-origin isolation headers are always present', () => {
  const h = headersFor('prod', '/b/0123456789abcdef/main.dart.wasm');
  assert.strictEqual(h['Cross-Origin-Opener-Policy'], 'same-origin');
  assert.strictEqual(h['Cross-Origin-Embedder-Policy'], 'credentialless');
  assert.strictEqual(h['Content-Type'], 'application/wasm');
});

test('entry points are never cached by the CDN', () => {
  for (const p of ['/', '/index.html', '/flutter_bootstrap.js', '/sw.js', '/manifest.json']) {
    assert.strictEqual(headersFor('prod', p)['Cache-Control'], 'no-cache', p);
  }
  assert.notStrictEqual(headersFor('prod', '/main.dart.wasm')['Cache-Control'], 'no-cache');
});

test('files of a build directory are cached for ever, anything else is not', () => {
  const id = '0123456789abcdef';
  for (const p of [`/b/${id}/main.dart.wasm`, `/b/${id}/assets/AssetManifest.bin.json`, `/b/${id}/flutter_bootstrap.js`]) {
    assert.strictEqual(headersFor('prod', p)['Cache-Control'], 'public, max-age=31536000, immutable', p);
  }
  // not a build id, or not inside the directory: no immutability promise
  for (const p of ['/b/', '/b/short/x.js', `/b/${id}`, `/x/b/${id}/x.js`, `/${id}/x.js`]) {
    assert.ok(!headersFor('prod', p)['Cache-Control'].includes('immutable'), p);
  }
  assert.strictEqual(headersFor('prod', '/sw.js')['Cache-Control'], 'no-cache');
});

test('only non-production stages are hidden from search engines', () => {
  assert.strictEqual(headersFor('prod', '/')['X-Robots-Tag'], undefined);
  assert.strictEqual(headersFor('beta', '/')['X-Robots-Tag'], 'none');
});

test('generated Lambda@Edge function sets the same headers, lower-cased, and replaces the origin copies', async () => {
  const response = await runHandler(generate('beta', 'enforce'), '/main.dart.wasm?v=1', {
    'content-type': [{ key: 'Content-Type', value: 'application/octet-stream' }],
    'content-security-policy-report-only': [{ key: 'Content-Security-Policy-Report-Only', value: "default-src 'none'" }],
  });
  const expected = headersFor('beta', '/main.dart.wasm', { cspMode: 'enforce' });
  for (const [name, value] of Object.entries(expected)) {
    assert.strictEqual(JSON.stringify(response.headers[name.toLowerCase()]), JSON.stringify([{ key: name, value }]), name);
  }
  assert.strictEqual(response.headers['content-security-policy-report-only'], undefined);
});

test('report-only mode sends the report-only header and drops an enforcing one from the origin', async () => {
  const response = await runHandler(generate('dev', 'report-only'), '/', {
    'content-security-policy': [{ key: 'Content-Security-Policy', value: "default-src 'none'" }],
  });
  assert.ok(response.headers['content-security-policy-report-only']);
  assert.strictEqual(response.headers['content-security-policy'], undefined);
});

test('rejects unknown stages and modes', () => {
  assert.throws(() => generate('staging'));
  assert.throws(() => generate('dev', 'maybe'));
});
