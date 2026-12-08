import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlock/record_store.dart';
import 'package:keevault/credentials/quick_unlock/wrapped_blob_backend.dart';
import 'package:keevault/credentials/quick_unlock/webauthn_prf_releaser.dart';
import 'package:keevault/web/webauthn.dart';

Uint8List _bytes(int length, int fill) => Uint8List.fromList(List<int>.filled(length, fill));

class _FakeWebAuthnPlatform implements WebAuthnPlatform {
  @override
  String rpId = 'app.example';

  WebAuthnSupport supportResult = const WebAuthnSupport(
    secureContext: true,
    apiPresent: true,
    platformAuthenticator: true,
    prfCapability: true,
  );

  WebAuthnCreateResult? createResult;
  WebAuthnException? createError;
  Uint8List? getResult;
  WebAuthnException? getError;

  int createCount = 0;
  int getCount = 0;
  Uint8List? lastCreateSalt;
  Uint8List? lastGetSalt;
  Uint8List? lastGetCredentialId;

  @override
  Future<WebAuthnSupport> support() async => supportResult;

  @override
  Future<WebAuthnCreateResult> createPrfCredential({
    required Uint8List userId,
    required String userName,
    required String userDisplayName,
    required Uint8List salt,
    required Uint8List challenge,
  }) async {
    createCount++;
    lastCreateSalt = salt;
    final error = createError;
    if (error != null) throw error;
    return createResult ?? WebAuthnCreateResult(rawId: _bytes(20, 9), prfEnabled: true);
  }

  @override
  Future<Uint8List?> getPrf({
    required Uint8List credentialId,
    required Uint8List salt,
    required Uint8List challenge,
  }) async {
    getCount++;
    lastGetCredentialId = credentialId;
    lastGetSalt = salt;
    final error = getError;
    if (error != null) throw error;
    return getResult;
  }
}

WebAuthnPrfReleaser _releaser(_FakeWebAuthnPlatform platform, {bool Function()? isActiveTab}) => WebAuthnPrfReleaser(
  platform: platform,
  userName: () => 'Kee Vault quick unlock (this device)',
  isActiveTab: isActiveTab,
);

void main() {
  group('probe', () {
    test('not the active tab', () async {
      final releaser = _releaser(_FakeWebAuthnPlatform(), isActiveTab: () => false);
      final probe = await releaser.probe();
      expect(probe.availability, QuickUnlockAvailability.unavailable);
      expect(probe.reason, QuickUnlockReason.notActiveTab);
    });

    test('unsupported without a secure context or the API', () async {
      final platform = _FakeWebAuthnPlatform()
        ..supportResult = const WebAuthnSupport(
          secureContext: false,
          apiPresent: true,
          platformAuthenticator: true,
          prfCapability: true,
        );
      final probe = await _releaser(platform).probe();
      expect(probe.availability, QuickUnlockAvailability.unsupported);
      expect(probe.reason, QuickUnlockReason.platform);

      platform.supportResult = const WebAuthnSupport(
        secureContext: true,
        apiPresent: false,
        platformAuthenticator: true,
      );
      expect((await _releaser(platform).probe()).availability, QuickUnlockAvailability.unsupported);
    });

    test('no platform authenticator', () async {
      final platform = _FakeWebAuthnPlatform()
        ..supportResult = const WebAuthnSupport(
          secureContext: true,
          apiPresent: true,
          platformAuthenticator: false,
          prfCapability: true,
        );
      final probe = await _releaser(platform).probe();
      expect(probe.availability, QuickUnlockAvailability.unavailable);
      expect(probe.reason, QuickUnlockReason.noAuthenticator);
    });

    test('browser reports no PRF', () async {
      final platform = _FakeWebAuthnPlatform()
        ..supportResult = const WebAuthnSupport(
          secureContext: true,
          apiPresent: true,
          platformAuthenticator: true,
          prfCapability: false,
        );
      final probe = await _releaser(platform).probe();
      expect(probe.availability, QuickUnlockAvailability.unavailable);
      expect(probe.reason, QuickUnlockReason.noPrf);
    });

    test('unknown PRF capability is available', () async {
      final platform = _FakeWebAuthnPlatform()
        ..supportResult = const WebAuthnSupport(secureContext: true, apiPresent: true, platformAuthenticator: true);
      expect((await _releaser(platform).probe()).isAvailable, isTrue);
    });

    test('a support check that throws is unavailable', () async {
      final platform = _ThrowingSupportPlatform();
      final probe = await WebAuthnPrfReleaser(platform: platform, userName: () => 'x').probe();
      expect(probe.availability, QuickUnlockAvailability.unavailable);
      expect(probe.reason, QuickUnlockReason.error);
    });
  });

  group('enrol', () {
    test('returns get output as the secret and params for release', () async {
      final platform = _FakeWebAuthnPlatform()
        ..createResult = WebAuthnCreateResult(rawId: _bytes(20, 9), prfEnabled: true)
        ..getResult = _bytes(32, 5);
      final enrolment = await _releaser(platform).enrol();

      expect(enrolment.secret, _bytes(32, 5));
      expect(enrolment.slotParams.keys, unorderedEquals(['credentialId', 'salt', 'rpId']));
      expect(enrolment.slotParams['rpId'], 'app.example');
      expect(enrolment.slotParams['credentialId'], isA<String>());
      expect(enrolment.slotParams['salt'], isA<String>());
      expect(platform.createCount, 1);
      expect(platform.getCount, 1);
      expect(platform.lastGetCredentialId, _bytes(20, 9));
      expect(platform.lastGetSalt, platform.lastCreateSalt);
      expect(platform.lastGetSalt!.length, 32);
    });

    test('cancelled create is cancelled', () async {
      final platform = _FakeWebAuthnPlatform()..createError = const WebAuthnException('NotAllowedError', '');
      await expectLater(
        _releaser(platform).enrol(),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.cancelled)),
      );
    });

    test('get returning no PRF output is prfFailed', () async {
      final platform = _FakeWebAuthnPlatform()
        ..createResult = WebAuthnCreateResult(rawId: _bytes(20, 9), prfEnabled: false)
        ..getResult = null;
      await expectLater(
        _releaser(platform).enrol(),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.prfFailed)),
      );
    });

    test('a create PRF output that differs from get is prfFailed', () async {
      final platform = _FakeWebAuthnPlatform()
        ..createResult = WebAuthnCreateResult(rawId: _bytes(20, 9), prfEnabled: true, prfFirst: _bytes(32, 1))
        ..getResult = _bytes(32, 2);
      await expectLater(
        _releaser(platform).enrol(),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.prfFailed)),
      );
    });

    test('a create PRF output that matches get is accepted', () async {
      final platform = _FakeWebAuthnPlatform()
        ..createResult = WebAuthnCreateResult(rawId: _bytes(20, 9), prfEnabled: true, prfFirst: _bytes(32, 2))
        ..getResult = _bytes(32, 2);
      expect((await _releaser(platform).enrol()).secret, _bytes(32, 2));
    });

    test('not the active tab throws notActiveTab', () async {
      final platform = _FakeWebAuthnPlatform();
      await expectLater(
        _releaser(platform, isActiveTab: () => false).enrol(),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.notActiveTab)),
      );
      expect(platform.createCount, 0);
    });
  });

  group('release', () {
    Future<Map<String, Object?>> enrolParams(_FakeWebAuthnPlatform platform) async =>
        (await _releaser(platform).enrol()).slotParams;

    test('uses the stored credential id and salt and returns the output', () async {
      final platform = _FakeWebAuthnPlatform()..getResult = _bytes(32, 5);
      final params = await enrolParams(platform);
      final enrolSalt = platform.lastGetSalt;

      final secret = await _releaser(platform).release(params);
      expect(secret, _bytes(32, 5));
      expect(platform.lastGetCredentialId, _bytes(20, 9));
      expect(platform.lastGetSalt, enrolSalt);
      expect(platform.getCount, 2);
    });

    test('a record from another host is notEnrolled', () async {
      final platform = _FakeWebAuthnPlatform()..getResult = _bytes(32, 5);
      final params = await enrolParams(platform);
      platform.rpId = 'other.example';
      await expectLater(
        _releaser(platform).release(params),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.notEnrolled)),
      );
      expect(platform.getCount, 1, reason: 'no ceremony for a record from another host');
    });

    test('NotAllowedError is cancelled', () async {
      final platform = _FakeWebAuthnPlatform()..getResult = _bytes(32, 5);
      final params = await enrolParams(platform);
      platform.getError = const WebAuthnException('NotAllowedError', '');
      await expectLater(
        _releaser(platform).release(params),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.cancelled)),
      );
    });

    test('no PRF output is prfFailed', () async {
      final platform = _FakeWebAuthnPlatform()..getResult = _bytes(32, 5);
      final params = await enrolParams(platform);
      platform.getResult = null;
      await expectLater(
        _releaser(platform).release(params),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.prfFailed)),
      );
    });
  });

  test('forget does nothing and does not throw', () async {
    final platform = _FakeWebAuthnPlatform();
    final releaser = _releaser(platform);
    await releaser.forget({'credentialId': 'x', 'salt': 'y', 'rpId': 'app.example'});
    expect(platform.createCount, 0);
    expect(platform.getCount, 0);
  });

  test('WrappedBlobBackend enrols, writes, locks and reads with one more PRF ceremony', () async {
    final platform = _FakeWebAuthnPlatform()
      ..createResult = WebAuthnCreateResult(rawId: _bytes(20, 9), prfEnabled: true)
      ..getResult = _bytes(32, 7);
    final store = MemoryQuickUnlockRecordStore();
    final backend = WrappedBlobBackend(releaser: _releaser(platform), store: store, stage: 'dev');

    await backend.enrol();
    expect(await backend.write('secret contents', {}), isTrue);
    expect(platform.getCount, 1, reason: 'the enrolment proof only');

    backend.lock();
    expect(await backend.read(), 'secret contents');
    expect(platform.getCount, 2, reason: 'exactly one ceremony after the lock');
  });
}

class _ThrowingSupportPlatform extends _FakeWebAuthnPlatform {
  @override
  Future<WebAuthnSupport> support() async => throw StateError('boom');
}
