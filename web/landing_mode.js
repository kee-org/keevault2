// Decides, before the page is first painted, whether it shows the first-visit page (#kv-landing in index.html) or goes
// straight to the app (the loading screen, then the app). Loaded synchronously in <head> for that reason, so keep it tiny.
// The class it sets is read by the page's CSS and by flutter_bootstrap.js.
//
// Straight to the app when:
//  - the app has recorded that there is an account or a free vault to come back to (lib/web/returning_visitor_flag.dart),
//  - or Kee Vault 1, which used this same address before Kee Vault 2, left its settings (localStorage `appSettings`) or
//    a list of the files it opened (any localStorage key starting `fileInfo`) here: that is a returning user too. This
//    must stay in step with Kv1Data.hasLocalTraces (lib/web/kv1_data.dart), which the app uses to sign them in. These keys
//    are only ever READ, never written: Kee Vault 1 has to find its data unchanged if the site is rolled back to it.
//  - or the address has a link for the app (#dest=..., #pfEmail=..., lib/config/startup_link.dart), for example from an
//    email.
(function () {
  'use strict';
  var returning = false;
  try {
    returning = window.localStorage.getItem('kv.used') === '1';
  } catch (e) {
    // Storage blocked: show the first-visit page, from which every action still works
  }
  if (!returning) {
    try {
      var storage = window.localStorage;
      returning = storage.getItem('appSettings') !== null;
      for (var i = 0; !returning && i < storage.length; i++) {
        var key = storage.key(i);
        returning = !!key && key.indexOf('fileInfo') === 0;
      }
    } catch (e) {
      // Storage blocked: as above
    }
  }
  if (returning || /(^#|,)(dest|pfEmail|resetEmail|resetAuthToken|couponCode)=/.test(window.location.hash)) {
    document.documentElement.classList.add('kv-app');
  }
})();
