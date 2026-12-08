import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/polkit_releaser.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlock/record_store.dart';
import 'package:keevault/credentials/quick_unlock/wrapped_blob_backend.dart';

class _FakeAuthority implements PolkitAuthority {
  bool registered = true;
  bool authorise = true;
  bool throwOnCheck = false;
  int checks = 0;
  final List<String> actions = [];

  @override
  Future<bool> isActionRegistered(String actionId) async => registered;

  @override
  Future<bool> checkAuthorization(String actionId) async {
    checks++;
    actions.add(actionId);
    if (throwOnCheck) throw StateError('bus gone');
    return authorise;
  }
}

class _FakeSecretStore implements QuickUnlockSecretStore {
  String? value;
  bool available = true;
  bool throwOnDelete = false;
  int reads = 0;
  int writes = 0;
  int deletes = 0;

  @override
  Future<String?> read() async {
    reads++;
    return value;
  }

  @override
  Future<void> write(String value) async {
    writes++;
    this.value = value;
  }

  @override
  Future<void> delete() async {
    deletes++;
    if (throwOnDelete) throw StateError('locked');
    value = null;
  }

  @override
  Future<bool> isAvailable() async => available;
}

PolkitReleaser _releaser({
  required _FakeAuthority authority,
  required _FakeSecretStore secrets,
  bool insideFlatpak = false,
}) => PolkitReleaser(authority: authority, secrets: secrets, insideFlatpak: insideFlatpak);

void main() {
  late _FakeAuthority authority;
  late _FakeSecretStore secrets;

  setUp(() {
    authority = _FakeAuthority();
    secrets = _FakeSecretStore();
  });

  group('probe', () {
    test('no secret service is unavailable', () async {
      secrets.available = false;
      final probe = await _releaser(authority: authority, secrets: secrets).probe();
      expect(probe.availability, QuickUnlockAvailability.unavailable);
      expect(probe.reason, QuickUnlockReason.noSecretService);
    });

    test('action not registered outside Flatpak is no-policy', () async {
      authority.registered = false;
      final probe = await _releaser(authority: authority, secrets: secrets).probe();
      expect(probe.availability, QuickUnlockAvailability.unavailable);
      expect(probe.reason, QuickUnlockReason.noPolicy);
    });

    test('action not registered inside Flatpak is flatpak', () async {
      authority.registered = false;
      final probe = await _releaser(authority: authority, secrets: secrets, insideFlatpak: true).probe();
      expect(probe.availability, QuickUnlockAvailability.unavailable);
      expect(probe.reason, QuickUnlockReason.flatpak);
    });

    test('secret service and policy present is available', () async {
      final probe = await _releaser(authority: authority, secrets: secrets).probe();
      expect(probe.isAvailable, isTrue);
    });

    test('an exception is unavailable with reason error', () async {
      final releaser = PolkitReleaser(authority: _ThrowingAuthority(), secrets: secrets, insideFlatpak: false);
      final probe = await releaser.probe();
      expect(probe.availability, QuickUnlockAvailability.unavailable);
      expect(probe.reason, QuickUnlockReason.error);
    });
  });

  test('kind is polkit', () {
    expect(_releaser(authority: authority, secrets: secrets).kind, 'polkit');
  });

  group('enrol', () {
    test('denied is cancelled and writes nothing', () async {
      authority.authorise = false;
      final releaser = _releaser(authority: authority, secrets: secrets);
      await expectLater(
        releaser.enrol(),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.cancelled)),
      );
      expect(secrets.writes, 0);
      expect(secrets.value, isNull);
    });

    test('approved stores a 32 byte secret and returns the same bytes', () async {
      final releaser = _releaser(authority: authority, secrets: secrets);
      final enrolment = await releaser.enrol();
      expect(enrolment.secret.length, 32);
      expect(authority.actions, [polkitQuickUnlockActionId]);
      expect(secrets.writes, 1);
      expect(base64Decode(secrets.value!), enrolment.secret);
      expect(enrolment.slotParams, {'action': polkitQuickUnlockActionId, 'store': 'secret-service'});
    });
  });

  group('release', () {
    test('denied is cancelled without reading the secret', () async {
      secrets.value = base64Encode(Uint8List(32));
      authority.authorise = false;
      final releaser = _releaser(authority: authority, secrets: secrets);
      await expectLater(
        releaser.release({}),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.cancelled)),
      );
      expect(secrets.reads, 0);
    });

    test('approved returns the enrolled secret', () async {
      final releaser = _releaser(authority: authority, secrets: secrets);
      final enrolment = await releaser.enrol();
      final released = await releaser.release(enrolment.slotParams);
      expect(released, enrolment.secret);
    });

    test('missing secret is notEnrolled', () async {
      final releaser = _releaser(authority: authority, secrets: secrets);
      await expectLater(
        releaser.release({}),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.notEnrolled)),
      );
    });

    test('a secret of the wrong length is notEnrolled', () async {
      secrets.value = base64Encode(Uint8List(31));
      final releaser = _releaser(authority: authority, secrets: secrets);
      await expectLater(
        releaser.release({}),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.notEnrolled)),
      );
    });

    test('a secret that is not base64 is notEnrolled', () async {
      secrets.value = '!!! not base64 !!!';
      final releaser = _releaser(authority: authority, secrets: secrets);
      await expectLater(
        releaser.release({}),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.notEnrolled)),
      );
    });

    test('an exception from polkit is error', () async {
      final releaser = PolkitReleaser(authority: _ThrowingAuthority(), secrets: secrets, insideFlatpak: false);
      await expectLater(
        releaser.release({}),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.error)),
      );
    });
  });

  group('forget', () {
    test('deletes the secret', () async {
      secrets.value = 'something';
      await _releaser(authority: authority, secrets: secrets).forget({});
      expect(secrets.deletes, 1);
      expect(secrets.value, isNull);
    });

    test('swallows errors', () async {
      secrets.throwOnDelete = true;
      await expectLater(_releaser(authority: authority, secrets: secrets).forget({}), completes);
      expect(secrets.deletes, 1);
    });
  });

  test('with WrappedBlobBackend: enrol, write, lock, read asks polkit once after the lock', () async {
    final releaser = _releaser(authority: authority, secrets: secrets);
    final backend = WrappedBlobBackend(releaser: releaser, store: MemoryQuickUnlockRecordStore(), stage: 'test');

    await backend.enrol();
    expect(authority.checks, 1);

    expect(await backend.write('vault credentials', {}), isTrue);
    expect(authority.checks, 1, reason: 'writing never prompts');

    expect(await backend.read(), 'vault credentials');
    expect(authority.checks, 1, reason: 'enrolment keeps the key in memory, so this read does not prompt');

    backend.lock();
    expect(await backend.read(), 'vault credentials');
    expect(authority.checks, 2, reason: 'one authorisation after the lock');

    expect(await backend.read(), 'vault credentials');
    expect(authority.checks, 2, reason: 'the key is kept in memory until the next lock');
  });
}

class _ThrowingAuthority implements PolkitAuthority {
  @override
  Future<bool> isActionRegistered(String actionId) async => throw StateError('no bus');

  @override
  Future<bool> checkAuthorization(String actionId) async => throw StateError('no bus');
}
