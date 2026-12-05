'use strict';
// Runs the release web benchmark (index.html with main.js / main.wasm, built by ../run.sh) in headless Chromium and
// writes each compiler's BENCH lines to <out>/<compiler>.jsonl.
//   node run_web.js <build dir> <js,wasm> <query string> <out dir>
// Environment: CHROME (default /snap/bin/chromium), HEADFUL=1, BENCH_TIMEOUT_MINUTES (default 60).
// Uses tool/e2e_web's puppeteer-core: run `npm ci` there first.
const fs = require('fs');
const http = require('http');
const path = require('path');

const puppeteer = require(require.resolve('puppeteer-core', { paths: [path.join(__dirname, '../../e2e_web')] }));

const [buildDir, compilers, query, outDir] = process.argv.slice(2);
if (!buildDir || !compilers || query === undefined || !outDir) {
  console.error('Usage: node run_web.js <build dir> <js,wasm> <query string> <out dir>');
  process.exit(2);
}
const CHROME = process.env.CHROME || '/snap/bin/chromium';
const TIMEOUT_MS = Number(process.env.BENCH_TIMEOUT_MINUTES || 60) * 60 * 1000;
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm', '.map': 'application/json' };

function serve(dir) {
  const server = http.createServer((req, res) => {
    const name = decodeURIComponent(new URL(req.url, 'http://localhost').pathname).replace(/^\/+/, '') || 'index.html';
    const file = path.join(dir, name);
    if (!file.startsWith(path.resolve(dir)) || !fs.existsSync(file)) {
      res.writeHead(404).end();
      return;
    }
    res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
    fs.createReadStream(file).pipe(res);
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

async function runOne(browser, origin, compiler) {
  const page = await browser.newPage();
  // Written as results arrive, so that a run that fails or times out part way keeps what it measured
  const out = path.join(outDir, `${compiler}.jsonl`);
  fs.writeFileSync(out, '');
  let finish;
  const finished = new Promise((resolve, reject) => {
    finish = { resolve, reject };
    setTimeout(() => reject(new Error(`timed out after ${TIMEOUT_MS / 60000} minutes`)), TIMEOUT_MS);
  });
  page.on('console', (message) => {
    const text = message.text();
    if (text.startsWith('BENCH {')) {
      const line = text.substring('BENCH '.length);
      fs.appendFileSync(out, line + '\n');
      const r = JSON.parse(line);
      console.log(`${compiler.padEnd(4)} ${r.shape.padEnd(8)} ${r.scenario.padEnd(12)} median ${String(r.medianMs).padStart(8)} ms, longest stall ${r.maxStallMs} ms`);
    } else if (text === 'BENCH_DONE') {
      finish.resolve();
    } else if (text.startsWith('BENCH_FAILED')) {
      finish.reject(new Error(text));
    } else if (text.startsWith('# ')) {
      console.log(`${compiler.padEnd(4)} ${text}`);
    }
  });
  page.on('pageerror', (e) => finish.reject(e));
  const separator = query ? '&' : '';
  await page.goto(`${origin}/index.html?compiler=${compiler}${separator}${query}`);
  try {
    await finished;
  } finally {
    await page.close().catch(() => {});
  }
}

(async () => {
  fs.mkdirSync(outDir, { recursive: true });
  const server = await serve(path.resolve(buildDir));
  const origin = `http://127.0.0.1:${server.address().port}`;
  const browser = await puppeteer.launch({
    executablePath: CHROME,
    headless: process.env.HEADFUL !== '1',
    // A hidden or background page would have its timers throttled, which would distort the stall measurement
    args: ['--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows'],
  });
  let failed = false;
  try {
    for (const compiler of compilers.split(',')) {
      try {
        await runOne(browser, origin, compiler);
      } catch (e) {
        failed = true;
        console.error(`${compiler}: ${e.message || e}`);
      }
    }
  } finally {
    // Snap's Chromium can refuse to be killed by puppeteer (EACCES), which must not lose the results
    try {
      await browser.close();
    } catch (e) {
      console.error(`Could not close the browser cleanly: ${e.message || e}`);
      try {
        browser.process()?.kill('SIGKILL');
      } catch (_) {}
    }
    server.close();
  }
  process.exit(failed ? 1 : 0);
})();
