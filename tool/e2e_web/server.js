'use strict';
// A small static server for testing the built web app with the production headers (web_hosting/headers.js). It can swap
// the directory it serves (to "deploy" a new version), make chosen paths fail, and records Content-Security-Policy
// reports. No dependencies.
const http = require('http');
const https = require('https');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { headersFor } = require('../../web_hosting/headers');

const TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript',
  '.mjs': 'text/javascript',
  '.wasm': 'application/wasm',
  '.json': 'application/json',
  '.png': 'image/png',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain; charset=utf-8',
  '.xml': 'application/xml',
  '.dat': 'application/octet-stream',
};

/**
 * [tls] ({cert, key} as strings or buffers) serves HTTPS. [dropHsts] leaves out Strict-Transport-Security, for local use
 * where a year-long pin of a development host name in someone's browser would only cause trouble. [host] is the address to
 * listen on.
 */
async function startServer({
  root,
  stage = 'dev',
  cspMode = 'report-only',
  securityHeaders = true,
  styleSrc,
  port = 0,
  tls,
  dropHsts = false,
  host = '127.0.0.1',
  origin,
}) {
  const state = { root, securityHeaders, cspMode, styleSrc, failing: new Set(), holds: new Map(), down: false, requests: [], cspReports: [] };
  const handler = async (req, res) => {
    if (state.down) { req.socket.destroy(); return; }
    const url = new URL(req.url, 'http://localhost');
    let pathname = decodeURIComponent(url.pathname);
    state.requests.push(pathname);
    if (state.requests.length > 20000) state.requests.splice(0, 10000);
    if (pathname === '/__csp-report' && req.method === 'POST') {
      let body = '';
      req.on('data', (chunk) => (body += chunk));
      req.on('end', () => {
        try { state.cspReports.push(JSON.parse(body)); } catch (e) { state.cspReports.push({ raw: body }); }
        res.writeHead(204).end();
      });
      return;
    }
    // A held path answers only once released (see hold): a slow download, for example of a file the worker installs
    const gate = state.holds.get(pathname);
    if (gate) {
      await gate.promise;
      if (state.down) { req.socket.destroy(); return; }
    }
    if (state.failing.has(pathname)) {
      res.writeHead(404, { 'Content-Type': 'text/plain' }).end('simulated failure');
      return;
    }
    let file = path.join(state.root, pathname === '/' ? 'index.html' : pathname);
    if (!file.startsWith(path.resolve(state.root)) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
      res.writeHead(404, { 'Content-Type': 'text/plain' }).end('not found');
      return;
    }
    const headers = {
      'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream',
      ...(state.securityHeaders
        ? headersFor(stage, pathname, { cspMode: state.cspMode, reportUri: '/__csp-report', styleSrc: state.styleSrc })
        : { 'Cache-Control': 'no-cache' }),
    };
    if (dropHsts) delete headers['Strict-Transport-Security'];
    res.writeHead(200, headers);
    fs.createReadStream(file).pipe(res);
  };
  const server = tls ? https.createServer({ cert: tls.cert, key: tls.key }, handler) : http.createServer(handler);
  await new Promise((resolve) => server.listen(port, host, resolve));
  const actualPort = server.address().port;
  return {
    origin: origin || `${tls ? 'https' : 'http'}://localhost:${actualPort}`,
    port: actualPort,
    state,
    setRoot(newRoot, { securityHeaders: sec = true } = {}) { state.root = newRoot; state.securityHeaders = sec; },
    /** Simulates having no network at all: connections are dropped */
    setDown(down) { state.down = down; },
    /** Makes requests for [pathname] wait until the returned function is called (requests already waiting are then answered) */
    hold(pathname) {
      let release;
      const promise = new Promise((resolve) => (release = resolve));
      state.holds.set(pathname, { promise, release });
      return () => { state.holds.delete(pathname); release(); };
    },
    releaseAll() { for (const { release } of state.holds.values()) release(); state.holds.clear(); },
    fail(pathname) { state.failing.add(pathname); },
    heal(pathname) { state.failing.delete(pathname); },
    close: () => new Promise((resolve) => { server.closeAllConnections(); server.close(resolve); }),
  };
}

module.exports = { startServer };

if (require.main === module) {
  const args = process.argv.slice(2);
  const devLocal = args.includes('--dev-local');
  const positional = args.filter((x) => !x.startsWith('--'));
  const root = path.resolve(positional[0] || 'build/web');
  if (devLocal) {
    // The release build at the origin the dev backend and dev emails know: https://app-dev.kee.pm:8087.
    // The host name must resolve to this machine (an /etc/hosts entry), and the certificate and key are this machine's own:
    // by default the files tool/dev_cert/dev_cert.sh maintains, or the paths in KEEVAULT_DEV_CERT and KEEVAULT_DEV_KEY. They
    // are never read from, or written to, the repository. Listens on 127.0.0.1 unless LISTEN_HOST says otherwise (this
    // machine's LAN address, for other devices).
    const tlsDir = path.join(
      process.env.KEEVAULT_DEV_DIR ||
        path.join(process.env.XDG_DATA_HOME || path.join(os.homedir(), '.local', 'share'), 'keevault-dev'),
      'tls',
    );
    const certPath = process.env.KEEVAULT_DEV_CERT || path.join(tlsDir, 'fullchain.pem');
    const keyPath = process.env.KEEVAULT_DEV_KEY || path.join(tlsDir, 'key.pem');
    if (!fs.existsSync(certPath) || !fs.existsSync(keyPath)) {
      console.error(`No certificate and key for app-dev.kee.pm at ${certPath} and ${keyPath}: run tool/dev_cert/dev_cert.sh ` +
        'or set KEEVAULT_DEV_CERT and KEEVAULT_DEV_KEY.');
      process.exit(64);
    }
    const daysLeft = (Date.parse(new crypto.X509Certificate(fs.readFileSync(certPath)).validTo) - Date.now()) / 86400000;
    if (daysLeft < 10) {
      console.error(`WARNING: the certificate ${daysLeft < 0 ? 'has expired' : 'expires within 10 days'}: check tool/dev_cert/dev_cert.sh status.`);
    }
    startServer({
      root,
      stage: 'dev',
      cspMode: process.env.CSP_MODE || 'enforce',
      port: Number(process.env.PORT || 8087),
      host: process.env.LISTEN_HOST || '127.0.0.1',
      tls: { cert: fs.readFileSync(certPath), key: fs.readFileSync(keyPath) },
      dropHsts: true,
      origin: 'https://app-dev.kee.pm:' + Number(process.env.PORT || 8087),
    }).then((s) => console.log(`Serving ${root} at ${s.origin} (listening on ${process.env.LISTEN_HOST || '127.0.0.1'}:${s.port})`));
  } else {
    startServer({ root, stage: positional[1] || 'dev', port: Number(process.env.PORT || 8080) }).then((s) =>
      console.log(`Serving ${root} at ${s.origin}`),
    );
  }
}
