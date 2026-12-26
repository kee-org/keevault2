// The OS-gated store for quick unlock (Android, iOS, macOS): the blob lives in the biometric_storage plugin's secure
// storage, and the OS shows its own prompt when it is read. The iOS AutoFill extension reads the same keychain item,
// so the storage file name, its options and the stored string must not change.

import 'package:biometric_storage/biometric_storage.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';

import '../../config/environment_config.dart';
import '../../config/platform.dart';
import '../../config/platform_capabilities.dart';
import '../../logging/logger.dart';
import '../quick_unlocker.dart' show QuickUnlocker;
import 'quick_unlock_backend.dart';
import 'quick_unlock_record_auth.dart';

import 'package:keevault/current_strings.dart';

class BiometricStorageBackend implements QuickUnlockBackend {
  @override
  String get kind => 'os';

  Future<BiometricStorageFile>? _storageFileCached;
  QuickUnlockProbe? _probe;
  String? _lastReadFailure;

  final storageFileName =
      'KeeVaultQuickUnlock_v2_${EnvironmentConfig.stage}${KeeVaultPlatform.isAndroid ? '_${EnvironmentConfig.channel}' : ''}';

  // iOS limits possible app version configurations, essentially forcing development builds to share a keychain
  // regardless of which remote server platform channel is in use. In practice, therefore, we will map dev
  // builds to the dev environment, beta to beta and release to release. And hope no bugs ever need a more complex
  // environment to investigate.
  final iosAccessGroupPlistKey = 'KeeVaultSharedDefaultAccessGroup';

  // changes to authenticationValidityDurationSeconds only take effect when creating
  // a new storage file, not for every read or write to it.
  int get authGracePeriod {
    final val = int.tryParse(Settings.getValue<String>('authGracePeriod') ?? '60') ?? 60;
    l.d('Will require reauthentication every $val seconds');
    return val;
  }

  Future<BiometricStorageFile> _storageFile() => _storageFileCached ??= BiometricStorage().getStorage(
    storageFileName,
    forceInit: true,
    options: StorageFileInitOptions(
      authenticationValidityDurationSeconds: authGracePeriod,
      androidBiometricOnly: false,
      iosAccessGroupPlistKey: iosAccessGroupPlistKey,
    ),
  );

  @override
  bool get needsEnrolment => false;

  @override
  bool get readNeedsUserAction => false;

  @override
  Future<QuickUnlockProbe> probe() async {
    final cached = _probe;
    if (cached != null) return cached;
    // The biometric_storage web implementation stores plaintext in localStorage so must never be called there. The
    // plugin is also not used for quick unlock on Windows and Linux (WrappedBlobBackend is).
    if (KeeVaultPlatform.isWeb || !PlatformCapabilities.current.usesOsQuickUnlockStore) {
      return _probe = const QuickUnlockProbe.unsupported();
    }
    final canAuthenticate = await BiometricStorage().canAuthenticate();
    l.d('supportBiometricKeyStore: $canAuthenticate');
    return _probe = canAuthenticate == CanAuthenticateResponse.success
        ? const QuickUnlockProbe.available()
        : const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.noAuthenticator);
  }

  @override
  Future<bool> isEnrolled() async => (await probe()).isAvailable;

  @override
  Future<void> enrol() async {
    throw const QuickUnlockException(QuickUnlockReason.platform, 'not needed');
  }

  @override
  Future<String?> read() async {
    _lastReadFailure = null;
    if (!(await probe()).isAvailable) return null;
    l.t('QU _read');
    try {
      final storage = await _storageFile();
      final contents = await storage.read(
        promptInfo: PromptInfo(
          iosPromptInfo: IosPromptInfo(
            accessTitle: CurrentStrings.current.unlock,
            saveTitle: CurrentStrings.current.rememberVaultPassword,
          ),
          androidPromptInfo: AndroidPromptInfo(
            title: CurrentStrings.current.unlock,
            description: CurrentStrings.current.confirmItsYou,
          ),
        ),
      );
      return contents;
    } on AuthException catch (e, stackTrace) {
      if (e.code == AuthExceptionCode.timeout) {
        l.w('Authentication timeout. Try again. More quickly this time please.');
        _lastReadFailure = QuickUnlockReason.error;
      } else if (e.code == AuthExceptionCode.userCanceled) {
        l.d('User cancelled authentication.');
        _lastReadFailure = QuickUnlockReason.cancelled;
      } else {
        l.e('''Authentication system error (read).
Biometrics are unlikely to work until the user resolves the cause of the following message: ${e.message}
(CODE: ${e.code})
Stack trace:
$stackTrace''');
        _lastReadFailure = QuickUnlockReason.error;
      }
      return null;
    }
  }

  @override
  String? get lastReadFailure => _lastReadFailure;

  @override
  String? get lastWriteFailure => null;

  @override
  Future<bool> write(String contents, QuickUnlockUserExpiries userExpiries, {QuickUnlockRecordAuth? auth}) async {
    l.t('QU _write');
    try {
      final storage = await _storageFile();
      await storage.write(
        contents,
        promptInfo: PromptInfo(
          iosPromptInfo: IosPromptInfo(
            accessTitle: CurrentStrings.current.unlock,
            saveTitle: CurrentStrings.current.rememberVaultPassword,
          ),
          androidPromptInfo: AndroidPromptInfo(
            title: CurrentStrings.current.rememberVaultPassword,
            description: CurrentStrings.current.biometricsStoreDescription(QuickUnlocker.deviceCredentialName),
          ),
        ),
      );
      return true;
    } on AuthException catch (e, stackTrace) {
      if (e.code == AuthExceptionCode.timeout) {
        l.w('Authentication timeout. Try again. More quickly this time please.');
      } else if (e.code == AuthExceptionCode.userCanceled) {
        l.d('User cancelled authentication.');
      } else {
        l.e('''Authentication system error (write).
Biometrics are unlikely to work until the user resolves the cause of the following message: ${e.message}
(CODE: ${e.code})
Stack trace:
$stackTrace''');
      }
      return false;
    } catch (e) {
      l.e('Unexpected error while writing quick unlock credentials.');
      return false;
    }
  }

  // The plugin keeps no expiry hints in plain text: the expiry is only in the blob.
  @override
  Future<int?> storedExpiryFor(String userId) async => null;

  @override
  void lock() {}

  @override
  Future<bool> delete() async {
    // Nothing is ever stored where quick unlock is unsupported, and on web the plugin would touch localStorage.
    if (KeeVaultPlatform.isWeb || !PlatformCapabilities.current.usesOsQuickUnlockStore) return true;
    try {
      final storage = await _storageFile();
      await storage.delete();
      _storageFileCached = null;
      return true;
    } on Exception catch (e, stackTrace) {
      l.e('Failed to delete QU storage. $e : ${stackTrace.toString()}');
    }
    return false;
  }
}
