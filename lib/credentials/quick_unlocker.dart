import 'dart:convert';

import 'package:biometric_storage/biometric_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:kdbx/kdbx.dart';

import '../config/platform.dart';
import '../config/platform_capabilities.dart';
import '../kdf_cache.dart';
import 'expiring_cached_credential_hash.dart';
import 'expiring_cached_credential_hash_map.dart';
import '../config/environment_config.dart';
import '../logging/logger.dart';

import 'package:keevault/current_strings.dart';

class QuickUnlocker {
  Future<BiometricStorageFile>? _storageFileCached;
  bool? _supported;
  String? _currentUser;

  /// What the platform calls the secret that can be used instead of biometrics, for use in user-facing text.
  static String get deviceCredentialName {
    if (KeeVaultPlatform.isIOS) return 'Passcode';
    if (KeeVaultPlatform.isMacOS) return 'login password';
    return 'PIN';
  }

  final String localUserMagicString = 'localUserMagicString@v1';
  ExpiringCachedCredentials? _currentCreds;
  String? newUserPassKey;
  final kdfCache = KeeVaultKdfCache();

  static const _autoFillMethodChannel = MethodChannel('com.keevault.keevault/autofill');

  // We cache all credentials that the current platform user has entered. In some
  // cases this will result in prolonged internal memory persistence for credentials
  // that actually aren't required for the current user session. Protecting against
  // internal memory platform security bugs isn't part of our threat model so this
  // is a reasonable tradeoff to ensure that the user doesn't have to re-authenticate
  // for every single interactive and non-interactive operation we undertake.
  ExpiringCachedCredentialHashMap? _currentCredsMap;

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

  // In 2023 we changed the user string to be the user ID rather than emailHashed. Since we didn't change
  // any existing user's ID and they used to default to emailHashed anyway, this will keep working.
  // Maybe one day we could/should rename the user parameter to complete the tidy-up.
  Future<QUStatus> initialiseForUser(String user, bool force) async {
    l.t('initialiseForUser $user');
    if (!force && _currentCreds != null && _currentUser != null && _currentUser == user) {
      return QUStatus.credsAvailable;
    }
    _currentCreds = null;
    _currentUser = null;
    if (KeeVaultPlatform.isWeb) return QUStatus.unavailable;
    if (!(Settings.getValue<bool>('biometrics-enabled') ?? true)) {
      l.d('Quick unlock disabled by user');
      return QUStatus.unavailable;
    }
    if (!(await supportsBiometricKeyStore())) {
      l.i('Biometric store not supported. no quickunlock.');
      return QUStatus.unavailable;
    }
    _currentUser = user;
    final storage = await _storageFile();
    final jsonContent = await _read(storage);
    if (jsonContent == null) {
      l.d('No quick unlock available yet. Missing stored data.');
      _currentCredsMap = ExpiringCachedCredentialHashMap({});
      return QUStatus.mapAvailable;
    }
    try {
      final raw = json.decode(jsonContent);
      if (raw is Map<String, dynamic>) {
        _currentCredsMap = ExpiringCachedCredentialHashMap.fromJson(raw);
      } else {
        l.d('No quick unlock available yet. Invalid stored JSON.');
        _currentCredsMap = ExpiringCachedCredentialHashMap({});
        return QUStatus.mapAvailable;
      }
    } on FormatException {
      l.d('No quick unlock available yet. Invalid stored data.');
      _currentCredsMap = ExpiringCachedCredentialHashMap({});
      return QUStatus.mapAvailable;
    }
    _currentCredsMap ??= ExpiringCachedCredentialHashMap({});
    final storedCreds = _currentCredsMap!.forUser(user);
    if (storedCreds == null) {
      l.d('No quick unlock available yet. User not stored.');
      return QUStatus.mapAvailable;
    }

    if (storedCreds.expiry <= DateTime.now().millisecondsSinceEpoch) {
      _currentCredsMap!.update(user, null);
      l.i('Quick unlock credentials expired. User must re-enter password.');
      return QUStatus.mapAvailable;
    }
    _currentCreds = storedCreds;
    return QUStatus.credsAvailable;
  }

  void lock() {
    _currentCredsMap = null;
    _currentCreds = null;
    _currentUser = null;
  }

  Future<bool> delete() async {
    // Nothing is ever stored where quick unlock is unsupported, and on web the plugin would touch localStorage.
    if (!PlatformCapabilities.current.supportsQuickUnlock) return true;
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

  Future<String?> _read(BiometricStorageFile storage) async {
    l.t('QU _read');
    try {
      final contents = await storage.read(
        promptInfo: PromptInfo(
          iosPromptInfo: IosPromptInfo(accessTitle: CurrentStrings.current.unlock, saveTitle: CurrentStrings.current.rememberVaultPassword),
          androidPromptInfo: AndroidPromptInfo(title: CurrentStrings.current.unlock, description: CurrentStrings.current.confirmItsYou),
        ),
      );
      return contents;
    } on AuthException catch (e, stackTrace) {
      if (e.code == AuthExceptionCode.timeout) {
        l.w('Authentication timeout. Try again. More quickly this time please.');
      } else if (e.code == AuthExceptionCode.userCanceled) {
        l.d('User cancelled authentication.');
      } else {
        l.e('''Authentication system error (read).
Biometrics are unlikely to work until the user resolves the cause of the following message: ${e.message}
(CODE: ${e.code})
Stack trace:
$stackTrace''');
      }
      return null;
    }
  }

  // This is the only place we enable autofill for ios
  // maybe do it in more places? one day?
  Future<void> _write(BiometricStorageFile storage, String contents) async {
    l.t('QU _write');
    try {
      await storage.write(
        contents,
        promptInfo: PromptInfo(
          iosPromptInfo: IosPromptInfo(accessTitle: CurrentStrings.current.unlock, saveTitle: CurrentStrings.current.rememberVaultPassword),
          androidPromptInfo: AndroidPromptInfo(
            title: CurrentStrings.current.rememberVaultPassword,
            description: CurrentStrings.current.biometricsStoreDescription(QuickUnlocker.deviceCredentialName),
          ),
        ),
      );
      if (KeeVaultPlatform.isIOS) {
        l.t('setUserId = $_currentUser');
        await _autoFillMethodChannel.invokeMethod('setUserId', <String, dynamic>{'userId': _currentUser});
      }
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
    } catch (e) {
      l.e('Unexpected error while writing quick unlock credentials.');
    }
  }

  Future<Credentials?> loadQuickUnlockFileCredentials() async {
    if (!(Settings.getValue<bool>('biometrics-enabled') ?? true)) {
      l.d('Quick unlock disabled by user');
      return null;
    }
    if (_currentCreds == null || _currentUser == null) {
      l.d('Quick unlock unavailable');
      return null;
    }
    kdfCache.putItemByKey(_currentCreds!.kdbxKdfCacheKey, base64.decode(_currentCreds!.kdbxKdfResultBase64));

    // It's actually unlikely we will need the credentials anymore since we have the KDF result instead but we
    // at least need a sensible target for any future password change operations the user undertakes.
    return HashCredentials(base64.decode(_currentCreds!.kdbxBase64Hash));
  }

  Future<String?> loadQuickUnlockUserPassKey() async {
    if (!(Settings.getValue<bool>('biometrics-enabled') ?? true)) {
      l.d('Quick unlock disabled by user');
      return null;
    }
    if (_currentCreds == null || _currentUser == null) {
      l.d('Quick unlock unavailable');
      return null;
    }
    return _currentCreds!.userPassKey;
  }

  Future<void> saveQuickUnlockUserPassKey(String? userPassKey) async {
    l.t('saveQuickUnlockUserPassKey start');
    if (!(Settings.getValue<bool>('biometrics-enabled') ?? true)) {
      l.d('Quick unlock disabled by user');
      return;
    }
    if (_currentUser == null) {
      l.d('Quick unlock unavailable');
      return;
    }

    if (_currentCreds == null) {
      newUserPassKey = userPassKey;
      return;
    }

    ExpiringCachedCredentials updatedCreds = _currentCreds!;
    if (userPassKey == _currentCreds!.userPassKey) {
      l.d('UserPassKey has not changed');
    } else {
      final storage = await _storageFile();
      updatedCreds = ExpiringCachedCredentials(
        updatedCreds.kdbxBase64Hash,
        updatedCreds.kdbxKdfCacheKey,
        updatedCreds.kdbxKdfResultBase64,
        userPassKey!,
        updatedCreds.expiry,
      );
      _currentCreds = updatedCreds;
      _currentCredsMap!.update(_currentUser!, updatedCreds);
      await _write(storage, json.encode(_currentCredsMap));
    }
  }

  Future<void> saveQuickUnlockFileCredentials(Credentials? creds, int expiryTime, String kdfCacheKey) async {
    l.t('saveQuickUnlockFileCredentials start');
    if (!(Settings.getValue<bool>('biometrics-enabled') ?? true)) {
      l.d('Quick unlock disabled by user');
      return;
    }
    if (_currentUser == null) {
      l.d('Quick unlock unavailable');
      return;
    }

    ExpiringCachedCredentials? updatedCreds = _currentCreds;
    final encodedCreds = base64.encode(creds!.getHash());
    final kdfResult = base64.encode(kdfCache.getItemByKey(kdfCacheKey)!);
    if (updatedCreds == null) {
      if (newUserPassKey?.isEmpty ?? true) {
        if (_currentUser != localUserMagicString) {
          l.i(
            "Kdbx credentials can't be saved before setting newUserPassKey. This is expected if the user has yet to sign-in following the enablement of a platform biometric.",
          );
          return;
        }
        newUserPassKey = 'notARealPassword';
      }
      updatedCreds = ExpiringCachedCredentials(encodedCreds, kdfCacheKey, kdfResult, newUserPassKey!, expiryTime);
    } else {
      // Important to check more than just the encodedCreds because keychain items in iOS persist after
      // reinstallation of the app and if the user picks the same password again for their new empty
      // vault, autofill won't work (and the app will be slower in general because the kdf cache won't
      // be correctly repopulated at startup).
      if (encodedCreds == _currentCreds!.kdbxBase64Hash &&
          kdfCacheKey == _currentCreds!.kdbxKdfCacheKey &&
          kdfResult == _currentCreds!.kdbxKdfResultBase64) {
        l.d('FileCredentials has not changed');
        return;
      }
      updatedCreds.kdbxBase64Hash = encodedCreds;
      updatedCreds.kdbxKdfCacheKey = kdfCacheKey;
      updatedCreds.kdbxKdfResultBase64 = kdfResult;
      updatedCreds.expiry = expiryTime;
    }

    final storage = await _storageFile();
    _currentCreds = updatedCreds;
    _currentCredsMap!.update(_currentUser!, updatedCreds);
    await _write(storage, json.encode(_currentCredsMap));
  }

  /// Replaces only the stored key derivation result (and its cache key) after the vault's key derivation parameters
  /// changed, for example the password security boost on the vault settings screen or a change made on another device.
  /// The credentials, the user's pass key and the expiry are left exactly as they are, so unlike
  /// [saveQuickUnlockFileCredentials] this does not extend the time until the full password is required again.
  ///
  /// Does nothing (returns false) if there is no stored data for the current user, if quick unlock is disabled, if
  /// [creds] are not the stored credentials (their derivation result would not belong with them) or if the derivation
  /// result for [kdfCacheKey] is not in the KDF cache. Returns true if the stored data is up to date afterwards.
  Future<bool> refreshKdfResult(Credentials creds, String kdfCacheKey) async {
    if (!(Settings.getValue<bool>('biometrics-enabled') ?? true)) return false;
    final current = _currentCreds;
    final user = _currentUser;
    final credsMap = _currentCredsMap;
    if (current == null || user == null || credsMap == null) return false;
    if (base64.encode(creds.getHash()) != current.kdbxBase64Hash) {
      l.d('Not refreshing the quick unlock KDF result because the credentials differ from the stored ones');
      return false;
    }
    final result = kdfCache.getItemByKey(kdfCacheKey);
    if (result == null) {
      l.w('Not refreshing the quick unlock KDF result because it is not in the cache');
      return false;
    }
    final encodedResult = base64.encode(result);
    if (current.kdbxKdfCacheKey == kdfCacheKey && current.kdbxKdfResultBase64 == encodedResult) return true;

    final updated = ExpiringCachedCredentials(
      current.kdbxBase64Hash,
      kdfCacheKey,
      encodedResult,
      current.userPassKey,
      current.expiry,
    );
    final storage = await _storageFile();
    _currentCreds = updated;
    credsMap.update(user, updated);
    await _write(storage, json.encode(credsMap));
    return true;
  }

  Future<void> saveBothSecrets(String userPassKey, Credentials creds, int expiryTime, String kdfCacheKey) async {
    l.t('saveBothSecrets start');
    if (!(Settings.getValue<bool>('biometrics-enabled') ?? true)) {
      l.d('Quick unlock disabled by user');
      return;
    }
    if (_currentUser == null) {
      l.d('Quick unlock unavailable');
      return;
    }

    final encodedCreds = base64.encode(creds.getHash());
    final kdfResult = base64.encode(kdfCache.getItemByKey(kdfCacheKey)!);
    final newCreds = ExpiringCachedCredentials(encodedCreds, kdfCacheKey, kdfResult, userPassKey, expiryTime);

    final storage = await _storageFile();
    _currentCreds = newCreds;
    _currentCredsMap!.update(_currentUser!, newCreds);
    await _write(storage, json.encode(_currentCredsMap));
  }

  Future<bool> supportsBiometricKeyStore() async {
    if (_supported != null) {
      return _supported!;
    }
    // The biometric_storage web implementation stores plaintext in localStorage so must never be called there. The
    // plugin is also not used where we have chosen not to offer quick unlock (Windows and Linux).
    if (KeeVaultPlatform.isWeb || !PlatformCapabilities.current.supportsQuickUnlock) {
      return _supported = false;
    }
    final canAuthenticate = await BiometricStorage().canAuthenticate();
    l.d('supportBiometricKeyStore: $canAuthenticate');
    return _supported = (canAuthenticate == CanAuthenticateResponse.success);
  }
}

enum QUStatus { unknown, unavailable, mapAvailable, credsAvailable }
