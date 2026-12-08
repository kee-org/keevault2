// Browser WebAuthn for the web quick unlock: a platform authenticator that releases the PRF output for a fixed salt.
// This file is the facade and has no browser imports. webauthn_web.dart talks to navigator.credentials, and
// webauthn_stub.dart (every other platform) reports nothing available.
//
// Never log credential ids, salts, challenges or PRF outputs.

import 'dart:typed_data';

import 'webauthn_stub.dart' if (dart.library.js_interop) 'webauthn_web.dart' as impl;

class WebAuthnSupport {
  const WebAuthnSupport({
    required this.secureContext,
    required this.apiPresent,
    required this.platformAuthenticator,
    this.prfCapability,
  });

  final bool secureContext;
  final bool apiPresent;

  /// A user-verifying platform authenticator (Windows Hello, Touch ID...) is available.
  final bool platformAuthenticator;

  /// Whether the browser reports the PRF extension. Null when it cannot say (no getClientCapabilities): enrolment
  /// decides.
  final bool? prfCapability;
}

/// A failed ceremony. [name] is the DOMException name (NotAllowedError, InvalidStateError, SecurityError,
/// AbortError...), or 'NoPrf' or 'Unsupported' for ones raised here. [message] must not contain secrets.
class WebAuthnException implements Exception {
  const WebAuthnException(this.name, this.message);

  final String name;
  final String message;

  @override
  String toString() => 'WebAuthnException($name${message.isEmpty ? '' : ': $message'})';
}

class WebAuthnCreateResult {
  const WebAuthnCreateResult({required this.rawId, required this.prfEnabled, this.prfFirst});

  final Uint8List rawId;

  /// The PRF output the browser returned from create() itself, when it does so (some Windows browsers do).
  final Uint8List? prfFirst;

  final bool prfEnabled;
}

abstract class WebAuthnPlatform {
  factory WebAuthnPlatform() => impl.createWebAuthnPlatform();

  /// window.location.hostname, or '' off the web.
  String get rpId;

  /// No prompt.
  Future<WebAuthnSupport> support();

  /// Creates a discoverable-off platform credential with the PRF extension evaluated for [salt]. Prompts.
  Future<WebAuthnCreateResult> createPrfCredential({
    required Uint8List userId,
    required String userName,
    required String userDisplayName,
    required Uint8List salt,
    required Uint8List challenge,
  });

  /// Runs an assertion for [credentialId] and returns the PRF first output, or null when the ceremony succeeded but
  /// gave no PRF output. Prompts. Must run from a user gesture.
  Future<Uint8List?> getPrf({required Uint8List credentialId, required Uint8List salt, required Uint8List challenge});
}
