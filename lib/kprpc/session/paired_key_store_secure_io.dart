import 'dart:async';

import 'package:biometric_storage/biometric_storage.dart';
import 'package:keevault/config/environment_config.dart';
import 'package:keevault/kprpc/session/paired_key_store_secure.dart';
import 'package:keevault/logging/logger.dart';

/// The secret store entry for paired keys, through biometric_storage (the kee-org fork). The entry is named by stage,
/// so dev, beta and prod builds keep separate keys in the same Credential Manager or keychain.
///
/// `authenticationRequired: false` means no biometric prompt: the keys are protected by the OS login, as the
/// Windows Credential Manager, the macOS Keychain and libsecret protect other credentials. biometric_storage does not
/// report a missing secret service from `canAuthenticate` on Linux (it always says "hardware unavailable"), so the
/// availability is decided by the first read in `SecurePairedKeyStore.open`.
///
/// Opening can take a long time when there is no secret service (libsecret waits for D-Bus activation), so it is given
/// [kprpcSecureStoreTimeout]. A late answer is dropped: it is never used by a store that has already given up.
Future<KprpcSecretFile?> openPlatformKprpcSecretFile() async {
  try {
    final pending = BiometricStorage().getStorage(
      'kprpc_paired_keys_${EnvironmentConfig.stage}',
      options: StorageFileInitOptions(authenticationRequired: false),
    );
    // Subscribed here, so that an error after the timeout is not reported as unhandled.
    unawaited(pending.then<void>((_) {}, onError: (Object _) {}));
    final storage = await pending.timeout(kprpcSecureStoreTimeout);
    return _BiometricSecretFile(storage);
  } on Object catch (e) {
    l.w('kprpc: OS secret store could not be opened (${e.runtimeType})');
    return null;
  }
}

final class _BiometricSecretFile implements KprpcSecretFile {
  _BiometricSecretFile(this._storage);

  final BiometricStorageFile _storage;

  @override
  Future<String?> read() => _storage.read();

  @override
  Future<void> write(String content) => _storage.write(content);

  @override
  Future<void> delete() => _storage.delete();
}
