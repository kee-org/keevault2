@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/webauthn.dart';

void main() {
  test('support() completes and rpId is a string', () async {
    final platform = WebAuthnPlatform();
    final support = await platform.support();
    expect(support.secureContext, isA<bool>());
    expect(support.apiPresent, isA<bool>());
    expect(support.platformAuthenticator, isA<bool>());
    expect(platform.rpId, isA<String>());
  });
}
