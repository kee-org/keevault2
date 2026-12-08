'use strict';
// Drives the Flutter web app through its accessibility tree. The app is drawn on a canvas, so the semantics nodes
// (flt-semantics, and real inputs for text fields) are the only way to find what is on the screen. Taps are real mouse
// clicks at a node's centre, as a user's would be.
//
// While the app's main thread is busy (a save, say) the page cannot run page.evaluate either, so these calls wait.
// Time an operation inside the page (performance.now()), never with Node's clock across a call.

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** Turns the accessibility tree on (it is built on demand, once something asks for it) */
async function enableSemantics(page) {
  await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
}

/** Every labelled node, one per line: for error messages */
async function dump(page) {
  await enableSemantics(page);
  return page.evaluate(() =>
    [...document.querySelectorAll('flt-semantics, input, textarea')]
      .map((e) => {
        const own = e.childElementCount ? '' : e.textContent.trim();
        const label = e.getAttribute('aria-label') || '';
        return own || label ? `${e.getAttribute('role') || e.tagName.toLowerCase()}: ${(label || own).replace(/\s+/g, ' ').slice(0, 100)}` : '';
      })
      .filter(Boolean)
      .join('\n'),
  );
}

/** The centre of the first visible node whose own text or label matches [match] (and has [role]), or null */
async function find(page, match, { role } = {}) {
  await enableSemantics(page);
  return page.evaluate(
    (source, flags, role) => {
      const re = new RegExp(source, flags);
      for (const e of document.querySelectorAll('flt-semantics, input, textarea')) {
        if (role && e.getAttribute('role') !== role) continue;
        const own = e.childElementCount ? '' : e.textContent.trim();
        if (!re.test(own) && !re.test(e.getAttribute('aria-label') || '')) continue;
        const r = e.getBoundingClientRect();
        if (r.width === 0 || r.height === 0) continue;
        return { x: r.x + r.width / 2, y: r.y + r.height / 2, disabled: e.getAttribute('aria-disabled') === 'true' };
      }
      return null;
    },
    match.source,
    match.flags,
    role,
  );
}

/** Waits until a node matches; one that is disabled counts only with [allowDisabled] */
async function waitFind(page, match, { timeout = 60000, interval = 200, role, allowDisabled = false } = {}) {
  const end = Date.now() + timeout;
  for (;;) {
    const found = await find(page, match, { role });
    if (found && (allowDisabled || !found.disabled)) return found;
    if (Date.now() > end) throw new Error(`Timed out waiting for ${match} on the screen. It shows:\n${await dump(page)}`);
    await sleep(interval);
  }
}

async function waitGone(page, match, { timeout = 60000, interval = 200 } = {}) {
  const end = Date.now() + timeout;
  while (await find(page, match)) {
    if (Date.now() > end) throw new Error(`Timed out waiting for ${match} to go. The screen shows:\n${await dump(page)}`);
    await sleep(interval);
  }
}

async function tap(page, match, options) {
  const found = await waitFind(page, match, options);
  await page.mouse.click(found.x, found.y);
}

/** Taps [match] until [expected] is on the screen: a tap that lands while the screen is still settling can be lost */
async function tapUntil(page, match, expected, { attempts = 5, wait = 3000 } = {}) {
  for (let i = 0; i < attempts; i++) {
    await tap(page, match);
    try {
      const found = await waitFind(page, expected, { timeout: wait, allowDisabled: true });
      // Let the new screen finish arriving, so that the next tap is not lost in its transition
      await sleep(600);
      return found;
    } catch (e) {
      if (i === attempts - 1) throw e;
    }
  }
}

/** Taps a checkbox until it reports being checked: a tap that lands before the screen reacts to input is lost */
async function check(page, match) {
  for (let i = 0; i < 10; i++) {
    await tap(page, match, { role: 'checkbox' });
    await sleep(300);
    const checked = await page.evaluate((source) => {
      const re = new RegExp(source);
      return [...document.querySelectorAll('flt-semantics[role=checkbox]')].find((e) => re.test(e.getAttribute('aria-label') || ''))?.getAttribute('aria-checked');
    }, match.source);
    if (checked === 'true') return;
  }
  throw new Error(`Could not check ${match}`);
}

/** Types [text] into the field labelled [match] and confirms that the field holds it */
async function fill(page, match, text) {
  let last;
  for (let i = 0; i < 5; i++) {
    await tap(page, match);
    await sleep(200);
    await page.keyboard.down('Control');
    await page.keyboard.press('KeyA');
    await page.keyboard.up('Control');
    await page.keyboard.type(text);
    await sleep(200);
    // Flutter types into its own editing input (focused, inside flt-text-editing-host) or into the labelled one
    const value = await page.evaluate((source, text) => {
      const focused = document.activeElement;
      if (focused && (focused.tagName === 'INPUT' || focused.tagName === 'TEXTAREA') && focused.value === text) return text;
      const re = new RegExp(source);
      return [...document.querySelectorAll('input, textarea')].find((e) => re.test(e.getAttribute('aria-label') || ''))?.value;
    }, match.source, text);
    if (value === text) return;
    last = value;
  }
  const inputs = await page.evaluate(() => [...document.querySelectorAll('input, textarea')].map((e) => `${e.tagName} type=${e.type} label=${JSON.stringify(e.getAttribute('aria-label'))} length=${e.value.length} focused=${e === document.activeElement} parent=${e.parentElement?.tagName}`).join('\n'));
  throw new Error(`Could not type into ${match}: it holds ${last === undefined ? 'nothing (no such field)' : `${last.length} characters`}. Inputs:\n${inputs}`);
}

/**
 * Records the page's long tasks (main thread work over 50 ms, during which it cannot draw or react) so that [measure] can
 * say how long the UI was frozen. Call once per page, before the work to be measured.
 */
async function observeLongTasks(page) {
  await page.evaluate(() => {
    window.__kvLongTasks = [];
    new PerformanceObserver((list) => {
      for (const e of list.getEntries()) window.__kvLongTasks.push([e.startTime, e.duration]);
    }).observe({ type: 'longtask', buffered: true });
    // Every frame the browser draws, and the progress labels the app shows ("Saving: 45%", "Opening", "Merging", "Importing"), with when they were seen:
    // both only happen when the page's main thread is free, which is what they measure
    window.__kvFrames = [];
    const frame = (t) => {
      window.__kvFrames.push(t);
      requestAnimationFrame(frame);
    };
    requestAnimationFrame(frame);
    window.__kvProgressLabels = [];
    setInterval(() => {
      for (const e of document.querySelectorAll('flt-semantics')) {
        for (const text of [e.getAttribute('aria-label'), e.childElementCount ? null : e.textContent]) {
          const match = text && /^(Saving|Opening|Merging|Importing): \d+%/.exec(text.trim());
          const last = window.__kvProgressLabels[window.__kvProgressLabels.length - 1];
          if (match && (!last || last[1] !== match[0])) window.__kvProgressLabels.push([performance.now(), match[0]]);
        }
      }
    }, 20);
  });
}

/**
 * Runs [action] (which starts the work, such as a tap) and waits until [done] (evaluated in the page) is true. Returns the
 * time between them and the long tasks in between, as measured by the page itself.
 */
async function measure(page, action, done, { timeout = 300000, interval = 100 } = {}) {
  const start = await page.evaluate(() => performance.now());
  await action();
  const end = Date.now() + timeout;
  let finished = null;
  while (finished === null) {
    if (Date.now() > end) throw new Error(`Timed out after ${timeout / 1000} s. The screen shows:\n${await dump(page)}`);
    // Awaited: [done] may be async (a pending promise would count as done)
    finished = await page.evaluate(`(async () => (await (${done})()) ? performance.now() : null)()`);
    if (finished === null) await sleep(interval);
  }
  const { tasks, frames, labels } = await page.evaluate(
    (s, e) => ({
      tasks: window.__kvLongTasks.filter(([t, d]) => t + d > s && t < e),
      frames: (window.__kvFrames || []).filter((t) => t >= s && t <= e),
      labels: (window.__kvProgressLabels || []).filter(([t]) => t >= s && t <= e),
    }),
    start,
    finished,
  );
  // The longest the screen went without a new frame, from the start to the end
  const times = [start, ...frames, finished];
  let longestFrameGapMs = 0;
  for (let i = 1; i < times.length; i++) longestFrameGapMs = Math.max(longestFrameGapMs, times[i] - times[i - 1]);
  return {
    ms: Math.round(finished - start),
    longestTaskMs: Math.round(Math.max(0, ...tasks.map(([, d]) => d))),
    blockedMs: Math.round(tasks.reduce((sum, [, d]) => sum + d, 0)),
    frames: frames.length,
    longestFrameGapMs: Math.round(longestFrameGapMs),
    // When a progress label first showed, and the labels shown
    firstProgressMs: labels.length ? Math.round(labels[0][0] - start) : null,
    progressLabels: labels.map(([, text]) => text),
  };
}

/**
 * Scrolls the page with the mouse wheel until [match] is inside the window, and returns it. A node that is laid out below
 * the window is scrolled to with the wheel down, one above with the wheel up. Taps need the node on screen.
 */
async function scrollTo(page, match, { role, attempts = 60 } = {}) {
  for (let i = 0; i < attempts; i++) {
    const found = await find(page, match, { role });
    const height = await page.evaluate(() => window.innerHeight);
    if (found && found.y > 0 && found.y < height) return found;
    await page.mouse.move(640, height / 2);
    await page.mouse.wheel({ deltaY: found && found.y <= 0 ? -300 : 300 });
    await sleep(400);
  }
  throw new Error(`Could not scroll to ${match}. It shows:\n${await dump(page)}`);
}

/** Taps [match] after scrolling it into view (see scrollTo) */
async function tapScrolled(page, match, options) {
  const found = await scrollTo(page, match, options);
  await page.mouse.click(found.x, found.y);
}

module.exports = { sleep, enableSemantics, dump, find, waitFind, waitGone, tap, tapUntil, tapScrolled, scrollTo, check, fill, observeLongTasks, measure };
