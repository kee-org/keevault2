'use strict';
// The heartbeat for the Kee browser extension (KEEPASSRPC_INTEGRATION_PLAN.md K2 step 2). A dedicated worker keeps its
// timer running in a hidden tab, where the page's own timers are throttled. It only posts a tick; lib/kprpc/transport
// decides what a tick does (the ping to the extension).
//
// Protocol (page -> worker): {type: 'start', intervalMs?: number} starts ticking (a second start is ignored, a start after
// stop uses the new interval); {type: 'stop'} stops. Worker -> page: {type: 'tick'} every interval.
// The file is precached by the service worker (tool/generate_sw.dart precaches every build file that is not excluded).

(function () {
  var DEFAULT_INTERVAL_MS = 5000;
  var MIN_INTERVAL_MS = 1000;
  var MAX_INTERVAL_MS = 60000;
  var timer = null;
  var intervalMs = DEFAULT_INTERVAL_MS;

  self.onmessage = function (event) {
    var message = event.data;
    if (!message || typeof message !== 'object') return;
    if (message.type === 'start') {
      if (typeof message.intervalMs === 'number' && message.intervalMs >= MIN_INTERVAL_MS && message.intervalMs <= MAX_INTERVAL_MS) {
        intervalMs = message.intervalMs;
      }
      if (timer === null) {
        timer = setInterval(function () { self.postMessage({ type: 'tick' }); }, intervalMs);
      }
    } else if (message.type === 'stop') {
      if (timer !== null) {
        clearInterval(timer);
        timer = null;
      }
    }
  };
})();
