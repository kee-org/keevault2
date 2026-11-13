@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/vault_backend/remote_service.dart';

// Kee Vault 1 avoided CORS preflight (OPTIONS) requests for cost and speed by POSTing text/plain. Dio's web adapter
// adds listeners to `xhr.upload` for a request with a body when connectTimeout (or sendTimeout) is set, and any upload
// listener makes the browser preflight. So RemoteService requests must never listen to an XHR upload.
void main() {
  test('RemoteService POST and PUT never listen to an XHR upload (which forces a CORS preflight)', () async {
    final proto = (globalContext['EventTarget'] as JSObject)['prototype'] as JSObject;
    final original = proto['addEventListener'] as JSFunction;
    var uploadListeners = 0;
    final count = (() => uploadListeners++).toJS;
    final install = globalContext.callMethod<JSFunction>(
      'Function'.toJS,
      'count'.toJS,
      'original'.toJS,
      'return function() {'
              ' if (this instanceof XMLHttpRequestUpload) count();'
              ' return original.apply(this, arguments); };'
          .toJS,
    );
    proto['addEventListener'] = install.callAsFunction(null, count, original)!;

    try {
      final service = RemoteService(Stage.dev, 'identity');
      // The requests will fail (the dev server is not reachable or does not allow this origin); only how the adapter
      // sets them up matters, and it does that synchronously before sending.
      unawaited(service.postRequest<String>('register', {'a': 'b'}).then<void>((_) {}, onError: (_) {}));
      unawaited(service.putRequest<String>('register', {'a': 'b'}).then<void>((_) {}, onError: (_) {}));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(uploadListeners, 0, reason: 'an XHR upload listener was added, so the browser will send a CORS preflight');
    } finally {
      proto['addEventListener'] = original;
    }
  });
}
