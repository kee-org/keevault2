// KeyReleaser for the web: a WebAuthn platform credential whose PRF extension output, for a fixed per-enrolment salt, is
// the 32-byte secret. WrappedBlobBackend derives its key from that secret.
//
// A page cannot delete a WebAuthn credential, so forget() does nothing. Never log the secret, salts, challenges or
// credential ids.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:keevault/logging/logger.dart';
import 'package:keevault/web/webauthn.dart';

import 'key_releaser.dart';
import 'quick_unlock_backend.dart';

final Random _random = Random.secure();

Uint8List _randomBytes(int length) => Uint8List.fromList(List<int>.generate(length, (_) => _random.nextInt(256)));

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List _unb64(String text) => Uint8List.fromList(base64Url.decode(text + '=' * ((4 - text.length % 4) % 4)));

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

class WebAuthnPrfReleaser implements KeyReleaser {
  WebAuthnPrfReleaser({WebAuthnPlatform? platform, required String Function() userName, bool Function()? isActiveTab})
    : _platform = platform ?? WebAuthnPlatform(),
      // The named parameters cannot be initializing formals for private fields.
      // ignore: prefer_initializing_formals
      _userName = userName,
      // ignore: prefer_initializing_formals
      _isActiveTab = isActiveTab;

  final WebAuthnPlatform _platform;

  /// Used for both user.name and user.displayName (Windows shows it in its "Save your passkey" dialog).
  final String Function() _userName;
  final bool Function()? _isActiveTab;

  @override
  String get kind => 'webauthn-prf';

  bool get _activeTabOk => _isActiveTab?.call() != false;

  @override
  Future<QuickUnlockProbe> probe() async {
    if (!_activeTabOk) {
      return const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.notActiveTab);
    }
    try {
      final support = await _platform.support();
      if (!support.secureContext || !support.apiPresent) return const QuickUnlockProbe.unsupported();
      if (!support.platformAuthenticator) {
        return const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.noAuthenticator);
      }
      if (support.prfCapability == false) {
        return const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.noPrf);
      }
      return const QuickUnlockProbe.available();
    } catch (e) {
      l.w('WebAuthn support check failed (${e.runtimeType})');
      return const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.error);
    }
  }

  @override
  Future<ReleasedEnrolment> enrol() async {
    _requireActiveTab();
    final salt = _randomBytes(32);
    final userId = _randomBytes(16);
    final name = _userName();

    final WebAuthnCreateResult created;
    try {
      created = await _platform.createPrfCredential(
        userId: userId,
        userName: name,
        userDisplayName: name,
        salt: salt,
        challenge: _randomBytes(32),
      );
    } on WebAuthnException catch (e) {
      throw _map(e);
    }
    if (created.rawId.isEmpty) {
      throw const QuickUnlockException(QuickUnlockReason.error, 'No credential id from create');
    }

    final Uint8List? output;
    try {
      output = await _platform.getPrf(credentialId: created.rawId, salt: salt, challenge: _randomBytes(32));
    } on WebAuthnException catch (e) {
      throw _map(e);
    }
    if (output == null || output.length != 32) {
      throw const QuickUnlockException(QuickUnlockReason.prfFailed);
    }
    // Browsers that return the PRF output from create() must agree with a later get(), or the secret is not stable.
    final fromCreate = created.prfFirst;
    if (fromCreate != null && !_bytesEqual(fromCreate, output)) {
      throw const QuickUnlockException(QuickUnlockReason.prfFailed, 'PRF output differs between create and get');
    }

    return ReleasedEnrolment(
      slotParams: {'credentialId': _b64(created.rawId), 'salt': _b64(salt), 'rpId': _platform.rpId},
      secret: output,
    );
  }

  @override
  Future<Uint8List> release(Map<String, Object?> slotParams) async {
    _requireActiveTab();
    final Uint8List credentialId;
    final Uint8List salt;
    try {
      credentialId = _unb64(slotParams['credentialId'] as String);
      salt = _unb64(slotParams['salt'] as String);
    } catch (_) {
      throw const QuickUnlockException(QuickUnlockReason.corrupt, 'Malformed WebAuthn slot');
    }
    if (slotParams['rpId'] != _platform.rpId) {
      // The record was written on another host, so this credential cannot be ours here.
      throw const QuickUnlockException(QuickUnlockReason.notEnrolled, 'Enrolled on another host');
    }

    final Uint8List? output;
    try {
      output = await _platform.getPrf(credentialId: credentialId, salt: salt, challenge: _randomBytes(32));
    } on WebAuthnException catch (e) {
      throw _map(e);
    }
    if (output == null || output.length != 32) {
      throw const QuickUnlockException(QuickUnlockReason.prfFailed);
    }
    return output;
  }

  /// A page cannot delete a WebAuthn credential, so there is nothing to do.
  @override
  Future<void> forget(Map<String, Object?> slotParams) async {}

  void _requireActiveTab() {
    if (!_activeTabOk) throw const QuickUnlockException(QuickUnlockReason.notActiveTab);
  }

  /// Maps a ceremony failure to a reason. The exception's name is logged; its message is not.
  QuickUnlockException _map(WebAuthnException e) {
    l.i('WebAuthn ceremony failed (${e.name})');
    switch (e.name) {
      case 'NotAllowedError':
      case 'AbortError':
        return const QuickUnlockException(QuickUnlockReason.cancelled);
      case 'NoPrf':
        return const QuickUnlockException(QuickUnlockReason.prfFailed);
      default:
        return QuickUnlockException(QuickUnlockReason.error, e.name);
    }
  }
}
