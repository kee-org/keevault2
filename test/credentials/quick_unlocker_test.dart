import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter/material.dart' show Locale;
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/current_strings.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_record_auth.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quick_unlock/fake_quick_unlock_backend.dart';

const _user = 'user-1';

/// How a vault opened with 'pw' derives its key. [memory] and [salt] stand for the vault's key derivation settings.
Argon2Arguments _kdf({int memory = 1024, int salt = 1}) => Argon2Arguments(
  Uint8List.fromList(Credentials(ProtectedValue.fromString('pw')).getHash()),
  Uint8List(32)..fillRange(0, 32, salt),
  memory,
  2,
  32,
  4,
  0,
  0x13,
);

Future<void> _cacheResult(QuickUnlocker qu, Argon2Arguments kdf, [int fill = 0]) async =>
    qu.kdfCache.putItemByKey(await qu.kdfCache.argon2ArgumentsKey(kdf), Uint8List(32)..fillRange(0, 32, fill));

int _daysFromNow(int days) => DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch;

/// Stores a user's credentials in [fake] the way the app does, through a first QuickUnlocker instance.
Future<void> _seed(FakeQuickUnlockBackend fake, {required String user, required int expiry}) async {
  final writer = QuickUnlocker(backend: fake);
  await writer.initialiseForUser(user, true);
  await _cacheResult(writer, _kdf());
  await writer.saveBothSecrets('pass', Credentials(ProtectedValue.fromString('pw')), expiry, _kdf());
  fake
    ..readCount = 0
    ..writeCount = 0;
}

void main() {
  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
  });

  group('OS-gated backend (readNeedsUserAction false)', () {
    test('reads once at startup and returns credsAvailable for an unexpired user', () async {
      final fake = FakeQuickUnlockBackend();
      await _seed(fake, user: _user, expiry: _daysFromNow(1));
      final qu = QuickUnlocker(backend: fake);

      expect(await qu.initialiseForUser(_user, false), QUStatus.credsAvailable);
      expect(fake.readCount, 1);
      expect(await qu.loadQuickUnlockUserPassKey(), 'pass');
    });

    test('returns mapAvailable when the user is absent', () async {
      final fake = FakeQuickUnlockBackend();
      await _seed(fake, user: 'someone-else', expiry: _daysFromNow(1));
      final qu = QuickUnlocker(backend: fake);

      expect(await qu.initialiseForUser(_user, false), QUStatus.mapAvailable);
      expect(fake.readCount, 1);
      expect(await qu.loadQuickUnlockUserPassKey(), isNull);
    });

    test('returns mapAvailable and drops the user when the credentials have expired', () async {
      final fake = FakeQuickUnlockBackend();
      await _seed(fake, user: _user, expiry: _daysFromNow(-1));
      final qu = QuickUnlocker(backend: fake);

      expect(await qu.initialiseForUser(_user, false), QUStatus.mapAvailable);
      expect(fake.readCount, 1);
      expect(await qu.loadQuickUnlockFileCredentials(), isNull);
    });
  });

  group('user-action backend (readNeedsUserAction true)', () {
    test('not enrolled gives unavailable without reading', () async {
      final fake = FakeQuickUnlockBackend(readNeedsUserAction: true, enrolled: false);
      final qu = QuickUnlocker(backend: fake);

      expect(await qu.initialiseForUser(_user, false), QUStatus.unavailable);
      expect(fake.readCount, 0);
    });

    test('stored unexpired credentials give credsLocked without reading; the button reads them', () async {
      final fake = FakeQuickUnlockBackend(readNeedsUserAction: true);
      await _seed(fake, user: _user, expiry: _daysFromNow(1));
      final qu = QuickUnlocker(backend: fake);

      expect(await qu.initialiseForUser(_user, false), QUStatus.credsLocked);
      expect(fake.readCount, 0);

      expect(await qu.unlockWithUserAction(_user), QUStatus.credsAvailable);
      expect(fake.readCount, 1);
      expect(await qu.loadQuickUnlockUserPassKey(), 'pass');
    });

    test('no expiry for this user gives mapAvailable without reading; saving writes the expiry hint', () async {
      final fake = FakeQuickUnlockBackend(readNeedsUserAction: true);
      final qu = QuickUnlocker(backend: fake);
      final expiry = _daysFromNow(30);

      expect(await qu.initialiseForUser(_user, false), QUStatus.mapAvailable);
      expect(fake.readCount, 0);

      await _cacheResult(qu, _kdf());
      await qu.saveBothSecrets('pass', Credentials(ProtectedValue.fromString('pw')), expiry, _kdf());
      expect(fake.writeCount, 1);
      expect(fake.lastWrittenExpiries, containsPair(_user, expiry));
    });

    test('a cancelled read gives credsLocked with no credentials', () async {
      final fake = FakeQuickUnlockBackend(readNeedsUserAction: true);
      await _seed(fake, user: _user, expiry: _daysFromNow(1));
      final qu = QuickUnlocker(backend: fake);
      expect(await qu.initialiseForUser(_user, false), QUStatus.credsLocked);

      fake.failNextReadWith = QuickUnlockReason.cancelled;
      expect(await qu.unlockWithUserAction(_user), QUStatus.credsLocked);
      expect(await qu.loadQuickUnlockUserPassKey(), isNull);
      expect(await qu.loadQuickUnlockFileCredentials(), isNull);
    });
  });

  group('proof for the backend', () {
    late FakeQuickUnlockBackend fake;
    late QuickUnlocker qu;
    final creds = Credentials(ProtectedValue.fromString('pw'));

    setUp(() async {
      fake = FakeQuickUnlockBackend(readNeedsUserAction: true);
      qu = QuickUnlocker(backend: fake);
      await qu.initialiseForUser(_user, true);
      await _cacheResult(qu, _kdf(), 5);
    });

    test('a save from an open vault carries its key derivation and result', () async {
      await qu.saveBothSecrets('pass', creds, _daysFromNow(1), _kdf());
      final auth = fake.lastWrittenAuth!;
      expect(auth.userId, _user);
      expect(auth.kdf, QuickUnlockKdfParams.of(_kdf()));
      expect(auth.kdfResult, Uint8List(32)..fillRange(0, 32, 5));

      await qu.saveQuickUnlockUserPassKey('another');
      expect(fake.lastWrittenAuth!.kdf, auth.kdf, reason: 'still known for a later save');
    });

    test('deriving with other parameters uses the same credentials', () async {
      final argon2 = _RecordingArgon2();
      argon2ForTesting = argon2;
      addTearDown(() => argon2ForTesting = null);
      await qu.saveBothSecrets('pass', creds, _daysFromNow(1), _kdf());

      await fake.lastWrittenAuth!.deriveWith(QuickUnlockKdfParams.of(_kdf(memory: 4096, salt: 9)));
      final used = argon2.calls.single;
      expect(used.key, creds.getHash());
      expect(
        [used.memory, used.iterations, used.parallelism, used.length, used.type, used.version],
        [4096, 2, 4, 32, 0, 0x13],
      );
      expect(used.salt, Uint8List(32)..fillRange(0, 32, 9));
    });

    test('changed key derivation settings give a new proof', () async {
      await qu.saveBothSecrets('pass', creds, _daysFromNow(1), _kdf());
      final changed = _kdf(salt: 2);
      await _cacheResult(qu, changed, 6);
      expect(await qu.refreshKdfResult(creds, changed), isTrue);
      expect(fake.lastWrittenAuth!.kdf, QuickUnlockKdfParams.of(changed));
      expect(fake.lastWrittenAuth!.kdfResult, Uint8List(32)..fillRange(0, 32, 6));
    });

    test('credentials read back from the backend are no proof: nothing says which parameters they belong to', () async {
      await qu.saveBothSecrets('pass', creds, _daysFromNow(1), _kdf());
      qu.lock();
      expect(await qu.unlockWithUserAction(_user), QUStatus.credsAvailable);
      await qu.saveQuickUnlockUserPassKey('another');
      expect(fake.lastWrittenAuth, isNull);
    });
  });

  test('enrolling makes quick unlock usable even if it was unavailable at startup', () async {
    final fake = FakeQuickUnlockBackend(
      readNeedsUserAction: true,
      needsEnrolment: true,
      enrolled: false,
      probeResult: const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.noPolicy),
    );
    final qu = QuickUnlocker(backend: fake);
    expect(await qu.initialiseForUser(_user, true), QUStatus.unavailable);

    fake.probeResult = const QuickUnlockProbe.available(); // the policy was installed from the settings
    await qu.enrol();
    expect(await qu.initialiseForUser(_user, true), QUStatus.mapAvailable);
  });

  test('lock() locks the backend', () async {
    final fake = FakeQuickUnlockBackend();
    final qu = QuickUnlocker(backend: fake);

    qu.lock();
    expect(fake.lockCount, 1);
  });

  test('biometrics disabled by the user gives unavailable without reading', () async {
    await Settings.setValue<bool>('biometrics-enabled', false);
    final fake = FakeQuickUnlockBackend();
    await _seed(fake, user: _user, expiry: _daysFromNow(1));
    final qu = QuickUnlocker(backend: fake);

    expect(await qu.initialiseForUser(_user, false), QUStatus.unavailable);
    expect(fake.readCount, 0);
  });
}

class _RecordingArgon2 extends Argon2 {
  final List<Argon2Arguments> calls = [];

  @override
  bool get isFfi => false;
  @override
  bool get isImplemented => true;

  @override
  Uint8List argon2(Argon2Arguments args) {
    calls.add(args);
    return Uint8List(args.length);
  }

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async => argon2(args);
}
