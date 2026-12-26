@TestOn('linux')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart' show Locale;
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/credentials/quick_unlock/linux_backend_io.dart';
import 'package:keevault/credentials/quick_unlock/polkit_authority.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlock/record_store.dart';
import 'package:keevault/credentials/quick_unlock/session_memory_backend_io.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/current_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthority implements PolkitAuthority {
  bool registered = true;
  bool permissive = false;
  bool authorise = true;
  bool broken = false;
  int prompts = 0;

  /// Runs while the prompt is open.
  Future<void> Function()? duringPrompt;

  void _check() {
    if (broken) throw StateError('no bus');
  }

  @override
  Future<bool> isActionRegistered(String actionId) async {
    _check();
    return registered;
  }

  @override
  Future<bool> isAuthorizedWithoutPrompt(String actionId) async {
    _check();
    return permissive;
  }

  @override
  Future<bool> checkAuthorization(String actionId) async {
    expect(actionId, 'com.keevault.keevault.quickunlock');
    prompts++;
    await duringPrompt?.call();
    return authorise;
  }
}

class _Enrolment implements SessionEnrolmentStore {
  @override
  bool enrolled = false;

  @override
  Future<void> setEnrolled(bool value) async => enrolled = value;
}

void main() {
  late _FakeAuthority authority;
  late _Enrolment enrolment;
  late bool protected;
  late DateTime now;

  SessionMemoryBackend start({bool insideFlatpak = false}) => SessionMemoryBackend(
    authority: authority,
    enrolment: enrolment,
    insideFlatpak: insideFlatpak,
    isMemoryProtected: () => protected,
    now: () => now,
  );

  int inDays(int days) => now.add(Duration(days: days)).millisecondsSinceEpoch;

  Matcher refusedWith(String reason) => throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', reason));

  setUp(() {
    authority = _FakeAuthority();
    enrolment = _Enrolment();
    protected = true;
    now = DateTime(2026, 12, 26);
  });

  group('probe', () {
    Future<void> expectUnavailable(String reason, {bool insideFlatpak = false}) async {
      final probe = await start(insideFlatpak: insideFlatpak).probe();
      expect(probe.availability, QuickUnlockAvailability.unavailable);
      expect(probe.reason, reason);
    }

    test('available with protected memory and the policy', () async {
      expect((await start().probe()).isAvailable, isTrue);
    });

    test('unavailable, never weaker, without protected memory', () async {
      protected = false;
      await expectUnavailable(QuickUnlockReason.unprotectedMemory);
      await expectLater(start().enrol(), refusedWith(QuickUnlockReason.unprotectedMemory));
      expect(authority.prompts, 0);
      expect(enrolment.enrolled, isFalse);
    });

    test('says how the policy is missing', () async {
      authority.registered = false;
      await expectUnavailable(QuickUnlockReason.noPolicy);
      await expectUnavailable(QuickUnlockReason.flatpak, insideFlatpak: true);
    });

    test('unavailable when polkit would not ask, or cannot be reached', () async {
      authority.permissive = true;
      await expectUnavailable(QuickUnlockReason.policyPermissive);
      await expectLater(start().enrol(), refusedWith(QuickUnlockReason.policyPermissive));
      expect(authority.prompts, 0);
      authority.broken = true;
      await expectUnavailable(QuickUnlockReason.error);
      await expectLater(start().enrol(), refusedWith(QuickUnlockReason.error));
    });
  });

  test('nothing is kept before it is turned on', () async {
    final backend = start();
    expect(await backend.write('secret', {'u1': inDays(1)}), isFalse);
    expect(backend.lastWriteFailure, QuickUnlockReason.notEnrolled);
    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, isNull);
  });

  test('a cancelled prompt leaves it off', () async {
    authority.authorise = false;
    await expectLater(start().enrol(), refusedWith(QuickUnlockReason.cancelled));
    expect(enrolment.enrolled, isFalse);
  });

  group('turned on', () {
    late SessionMemoryBackend backend;

    setUp(() async {
      backend = start();
      await backend.enrol();
      expect(await backend.write('secret é', {'u1': inDays(2), 'u2': inDays(1)}), isTrue);
      authority.prompts = 0;
    });

    tearDown(() => backend.delete());

    test('writing does not prompt, and every read does', () async {
      expect(await backend.read(), 'secret é');
      expect(await backend.read(), 'secret é');
      expect(authority.prompts, 2);
      expect(await backend.write('newer', {'u1': inDays(1)}), isTrue);
      expect(authority.prompts, 2);
      expect(await backend.read(), 'newer');
    });

    test('it survives a lock, but not a restart', () async {
      backend.lock();
      expect(await backend.read(), 'secret é');

      final restarted = start();
      expect(await restarted.isEnrolled(), isTrue);
      expect(await restarted.storedExpiryFor('u1'), isNull);
      expect(await restarted.read(), isNull);
      expect(authority.prompts, 1, reason: 'there is nothing to ask for after a restart');
      expect(await restarted.write('again', {'u1': inDays(1)}), isTrue, reason: 'the password was typed');
      expect(await restarted.read(), 'again');
      await restarted.delete();
    });

    test('a refused prompt gives nothing and keeps the credentials for another try', () async {
      authority.authorise = false;
      expect(await backend.read(), isNull);
      expect(backend.lastReadFailure, QuickUnlockReason.cancelled);
      authority
        ..authorise = true
        ..permissive = true;
      expect(await backend.read(), isNull);
      expect(backend.lastReadFailure, QuickUnlockReason.policyPermissive);
      authority.permissive = false;
      expect(await backend.read(), 'secret é');
      expect(backend.lastReadFailure, isNull);
    });

    test('turning it off forgets them, also while a prompt is open', () async {
      authority.duringPrompt = backend.delete;
      expect(await backend.read(), isNull);
      expect(await backend.isEnrolled(), isFalse);
      expect(await backend.storedExpiryFor('u1'), isNull);
    });

    test('losing the memory protection forgets them at the next write', () async {
      protected = false;
      expect(await backend.write('secret', {'u1': inDays(1)}), isFalse);
      expect(backend.lastWriteFailure, QuickUnlockReason.unprotectedMemory);
      expect(await backend.storedExpiryFor('u1'), isNull);
    });

    test('expiries are kept per user, and the last one ends it', () async {
      expect(await backend.storedExpiryFor('u1'), inDays(2));
      expect(await backend.storedExpiryFor('other'), isNull);
      now = now.add(const Duration(days: 1, hours: 1));
      expect(await backend.read(), 'secret é', reason: "one user's are still valid");
      now = now.add(const Duration(days: 1));
      expect(await backend.storedExpiryFor('u1'), isNull);
      expect(await backend.read(), isNull);
      expect(authority.prompts, 1);
    });
  });

  test('credentials that expire are wiped without anyone looking', () {
    fakeAsync((async) {
      final backend = SessionMemoryBackend(
        authority: authority,
        enrolment: enrolment..enrolled = true,
        insideFlatpak: false,
        isMemoryProtected: () => protected,
        now: () => now.add(async.elapsed),
      );
      unawaited(backend.write('secret', {'u1': inDays(1)}));
      async.elapse(const Duration(hours: 23));
      expect(async.pendingTimers, hasLength(1));
      async.elapse(const Duration(hours: 2));
      expect(async.pendingTimers, isEmpty);
      now = now.subtract(const Duration(days: 3)); // so only a wipe that has happened can explain what follows
      int? expiry = 0;
      unawaited(backend.storedExpiryFor('u1').then((value) => expiry = value));
      async.flushMicrotasks();
      expect(expiry, isNull);
    });
  });

  test('with QuickUnlocker: password at start, then quick unlock until the app quits, and nothing is stored', () async {
    now = DateTime.now();
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    SessionMemoryBackend startApp() => SessionMemoryBackend(
      authority: authority,
      enrolment: SettingsSessionEnrolmentStore(),
      insideFlatpak: false,
      isMemoryProtected: () => true,
    );
    final creds = Credentials(ProtectedValue.fromString('pw'));
    final kdf = Argon2Arguments(Uint8List.fromList(creds.getHash()), Uint8List(32), 1024, 1, 32, 4, 0, 0x13);

    var qu = QuickUnlocker(backend: startApp());
    expect(await qu.initialiseForUser('u1', false), QUStatus.unavailable);
    await qu.enrol();

    for (var run = 0; run < 2; run++) {
      qu = QuickUnlocker(backend: startApp());
      expect(await qu.initialiseForUser('u1', false), QUStatus.mapAvailable, reason: 'the password is needed');
      qu.kdfCache.putItemByKey(await qu.kdfCache.argon2ArgumentsKey(kdf), Uint8List(32));
      await qu.saveBothSecrets('the pass key', creds, inDays(1), kdf);
      qu.lock();
      expect(await qu.initialiseForUser('u1', false), QUStatus.credsLocked);
      expect(await qu.unlockWithUserAction('u1'), QUStatus.credsAvailable);
      expect(await qu.loadQuickUnlockUserPassKey(), 'the pass key');

      final prefs = await SharedPreferences.getInstance();
      final saved = {for (final key in prefs.getKeys()) key: prefs.get(key)};
      expect(saved, {'quickUnlockSessionEnabled': true});
      if (run == 1) await qu.delete();
    }
  });

  group('data of an earlier build', () {
    test('is removed, the keyring item first', () async {
      final record = MemoryQuickUnlockRecordStore('{"v":1}');
      var deletedWhileRecordExists = false;
      await removeKeyringQuickUnlock(record, () async => deletedWhileRecordExists = record.record != null);
      expect(deletedWhileRecordExists, isTrue);
      expect(record.record, isNull);
    });

    test('is tried again at the next start when the keyring does not answer', () async {
      final record = MemoryQuickUnlockRecordStore('{"v":1}');
      await removeKeyringQuickUnlock(record, () async => throw StateError('locked'));
      expect(record.record, isNotNull);
    });

    test('the keyring is not asked when there is none', () async {
      await removeKeyringQuickUnlock(MemoryQuickUnlockRecordStore(), () async => fail('asked the keyring'));
    });
  });
}
