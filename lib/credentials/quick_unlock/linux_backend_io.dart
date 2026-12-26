// Puts the Linux quick unlock backend together, and removes what earlier builds left behind.

import 'dart:async';

import 'package:biometric_storage/biometric_storage.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/config/environment_config.dart';
import 'package:keevault/logging/logger.dart';

import 'polkit_platform_io.dart';
import 'quick_unlock_backend.dart';
import 'record_store.dart';
import 'record_store_io.dart';
import 'session_memory_backend_io.dart';

QuickUnlockBackend createLinuxQuickUnlockBackend() {
  unawaited(removeKeyringQuickUnlock(FileQuickUnlockRecordStore(), _deleteKeyringItem));
  return SessionMemoryBackend(
    authority: DBusPolkitAuthority(),
    enrolment: SettingsSessionEnrolmentStore(),
    insideFlatpak: isInsideFlatpak,
  );
}

class SettingsSessionEnrolmentStore implements SessionEnrolmentStore {
  static const settingKey = 'quickUnlockSessionEnabled';

  @override
  bool get enrolled => Settings.getValue<bool>(settingKey) ?? false;

  @override
  Future<void> setEnrolled(bool value) => Settings.setValue<bool>(settingKey, value);
}

/// Development builds kept the credentials in a file whose key was in the keyring, where any program of the user could
/// read it. Removes both. The keyring is only asked when the file is there, because asking can show an unlock prompt.
//TODO:f: remove before the first public Linux release. No build that did this was given to anyone.
Future<void> removeKeyringQuickUnlock(QuickUnlockRecordStore record, Future<void> Function() deleteKeyringItem) async {
  try {
    if (await record.load() == null) return;
    // The key first: it would still open a copy of the file.
    await deleteKeyringItem();
    await record.delete();
    l.i('Removed the quick unlock data of an earlier build');
  } catch (e) {
    l.w('The quick unlock data of an earlier build could not be removed (${e.runtimeType})');
  }
}

Future<void> _deleteKeyringItem() async {
  final pending = BiometricStorage().getStorage(
    'KeeVaultQuickUnlockKey_${EnvironmentConfig.stage}',
    options: StorageFileInitOptions(authenticationRequired: false),
  );
  // Subscribed here, so that an error after the timeout is not reported as unhandled.
  unawaited(pending.then<void>((_) {}, onError: (Object _) {}));
  // libsecret can wait a long time when there is no secret service.
  await (await pending.timeout(const Duration(seconds: 5))).delete();
}
