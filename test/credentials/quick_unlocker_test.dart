import 'dart:typed_data';

import 'package:flutter/material.dart' show Locale;
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/current_strings.dart';
import 'package:kdbx/kdbx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quick_unlock/fake_quick_unlock_backend.dart';

const _user = 'user-1';
const _kdfKey = 'kdf-key';

int _daysFromNow(int days) => DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch;

/// Stores a user's credentials in [fake] the way the app does, through a first QuickUnlocker instance.
Future<void> _seed(FakeQuickUnlockBackend fake, {required String user, required int expiry}) async {
  final writer = QuickUnlocker(backend: fake);
  await writer.initialiseForUser(user, true);
  writer.kdfCache.putItemByKey(_kdfKey, Uint8List(32));
  await writer.saveBothSecrets('pass', Credentials(ProtectedValue.fromString('pw')), expiry, _kdfKey);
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

      qu.kdfCache.putItemByKey(_kdfKey, Uint8List(32));
      await qu.saveBothSecrets('pass', Credentials(ProtectedValue.fromString('pw')), expiry, _kdfKey);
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
