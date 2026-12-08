import 'dart:typed_data';

import 'webauthn.dart';

WebAuthnPlatform createWebAuthnPlatform() => _StubWebAuthnPlatform();

/// Every platform other than the web: nothing is available.
class _StubWebAuthnPlatform implements WebAuthnPlatform {
  @override
  String get rpId => '';

  @override
  Future<WebAuthnSupport> support() async =>
      const WebAuthnSupport(secureContext: false, apiPresent: false, platformAuthenticator: false);

  @override
  Future<WebAuthnCreateResult> createPrfCredential({
    required Uint8List userId,
    required String userName,
    required String userDisplayName,
    required Uint8List salt,
    required Uint8List challenge,
  }) async => throw const WebAuthnException('Unsupported', 'WebAuthn is not available on this platform');

  @override
  Future<Uint8List?> getPrf({
    required Uint8List credentialId,
    required Uint8List salt,
    required Uint8List challenge,
  }) async => throw const WebAuthnException('Unsupported', 'WebAuthn is not available on this platform');
}
