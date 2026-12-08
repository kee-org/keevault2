// KeyReleaser for Windows: Windows Hello (KeyCredentialManager) signs a fixed per-enrolment challenge, and the secret
// is SHA-256 of that signature. Signatures are PKCS#1 v1.5 over SHA-256, so they are deterministic: the same challenge
// gives the same secret across processes, reboots and PIN changes. The native side is windows/runner/os_biometric.cpp.
//
// Never log or put in a message the challenge, the signature or the secret.

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:keevault/config/environment_config.dart';
import 'package:keevault/logging/logger.dart';

import 'key_releaser.dart';
import 'quick_unlock_backend.dart';

const _channelName = 'com.keevault.keevault/os_biometric';
const _challengeLength = 32;

final Random _random = Random.secure();

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List _unb64(String text) => Uint8List.fromList(base64Url.decode(text + '=' * ((4 - text.length % 4) % 4)));

/// Maps a platform error code to the reason QuickUnlocker understands. Never includes the error message.
QuickUnlockException _fromPlatform(PlatformException e) {
  final reason = switch (e.code) {
    'cancelled' => QuickUnlockReason.cancelled,
    'not-enrolled' => QuickUnlockReason.notEnrolled,
    'unavailable' => QuickUnlockReason.noAuthenticator,
    _ => QuickUnlockReason.error,
  };
  return QuickUnlockException(reason, e.code);
}

class WindowsHelloReleaser implements KeyReleaser {
  WindowsHelloReleaser({MethodChannel? channel, String? credentialName})
    : _channel = channel ?? MethodChannel(_channelName),
      _credentialName = credentialName ?? 'KeeVaultQuickUnlock_${EnvironmentConfig.stage}';

  final MethodChannel _channel;
  final String _credentialName;

  @override
  String get kind => 'windows-hello';

  @override
  Future<QuickUnlockProbe> probe() async {
    try {
      final supported = await _channel.invokeMethod<bool>('isSupported');
      if (supported == true) return const QuickUnlockProbe.available();
      return const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.noAuthenticator);
    } on MissingPluginException {
      return const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.error);
    } on PlatformException catch (e) {
      l.w('Windows Hello probe failed (${e.code})');
      return const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.error);
    }
  }

  @override
  Future<ReleasedEnrolment> enrol() async {
    final created = await _invoke<bool>('createCredential', {'name': _credentialName});
    if (created != true) throw const QuickUnlockException(QuickUnlockReason.error, 'createCredential');

    final challenge = Uint8List.fromList(List<int>.generate(_challengeLength, (_) => _random.nextInt(256)));
    final signature = await _sign(_credentialName, challenge);
    return ReleasedEnrolment(
      slotParams: {'credentialName': _credentialName, 'challenge': _b64(challenge)},
      secret: _secretFrom(signature),
    );
  }

  @override
  Future<Uint8List> release(Map<String, Object?> slotParams) async {
    final name = slotParams['credentialName'];
    final encoded = slotParams['challenge'];
    if (name is! String || name.isEmpty || encoded is! String) {
      throw const QuickUnlockException(QuickUnlockReason.notEnrolled, 'slot parameters');
    }
    final Uint8List challenge;
    try {
      challenge = _unb64(encoded);
    } on FormatException {
      throw const QuickUnlockException(QuickUnlockReason.notEnrolled, 'slot parameters');
    }
    if (challenge.isEmpty) throw const QuickUnlockException(QuickUnlockReason.notEnrolled, 'slot parameters');

    final signature = await _sign(name, challenge);
    return _secretFrom(signature);
  }

  @override
  Future<void> forget(Map<String, Object?> slotParams) async {
    final name = slotParams['credentialName'];
    if (name is! String || name.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('deleteCredential', {'name': name});
    } catch (e) {
      l.w('Windows Hello credential could not be deleted (${e.runtimeType})');
    }
  }

  Future<Uint8List> _sign(String name, Uint8List challenge) async {
    final signature = await _invoke<Uint8List>('signChallenge', {'name': name, 'challenge': challenge});
    if (signature == null || signature.isEmpty) {
      throw const QuickUnlockException(QuickUnlockReason.error, 'signChallenge');
    }
    return signature;
  }

  Uint8List _secretFrom(Uint8List signature) => Uint8List.fromList(sha256.convert(signature).bytes);

  /// Calls the channel, mapping platform errors to [QuickUnlockException]. Never includes arguments in messages.
  Future<T?> _invoke<T>(String method, Map<String, Object?> arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      l.i('Windows Hello $method failed (${e.code})');
      throw _fromPlatform(e);
    } on MissingPluginException {
      throw const QuickUnlockException(QuickUnlockReason.error, 'missing plugin');
    }
  }
}
