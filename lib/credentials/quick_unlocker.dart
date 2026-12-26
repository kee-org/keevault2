import 'dart:convert';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter/services.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:kdbx/kdbx.dart';

import '../config/platform.dart';
import '../kdf/argon2_factory.dart';
import '../kdf_cache.dart';
import 'expiring_cached_credential_hash.dart';
import 'expiring_cached_credential_hash_map.dart';
import '../logging/logger.dart';
import 'quick_unlock/quick_unlock_backend.dart';
import 'quick_unlock/quick_unlock_backends.dart';
import 'quick_unlock/quick_unlock_record_auth.dart';

/// Keeps the vault credentials that quick unlock may use. The blob itself is kept by a [QuickUnlockBackend]: the OS
/// gated store on mobile and macOS, nothing where quick unlock is not offered yet.
class QuickUnlocker {
  final QuickUnlockBackend? _backendOverride;
  QuickUnlocker({QuickUnlockBackend? backend}) : _backendOverride = backend;

  /// Read lazily so that tests can replace [QuickUnlockBackends.instance].
  QuickUnlockBackend get backend => _backendOverride ?? QuickUnlockBackends.instance;

  bool? _supported;
  String? _currentUser;

  /// What the platform calls the secret that can be used instead of biometrics, for use in user-facing text.
  static String get deviceCredentialName {
    if (KeeVaultPlatform.isIOS) return 'Passcode';
    if (KeeVaultPlatform.isMacOS) return 'login password';
    if (KeeVaultPlatform.isWeb) return 'screen lock';
    if (KeeVaultPlatform.isLinux) return 'password';
    return 'PIN';
  }

  final String localUserMagicString = 'localUserMagicString@v1';
  ExpiringCachedCredentials? _currentCreds;

  /// How [_currentCreds]' key derivation result was derived. Known only when they came from an open vault, not when they
  /// were read from the backend. The backend uses it to check who made its record.
  Argon2Arguments? _currentKdfArguments;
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

  /// Whether reading the stored credentials needs the user to act (see [QuickUnlockBackend.readNeedsUserAction]).
  bool get readNeedsUserAction => backend.readNeedsUserAction;

  bool get needsEnrolment => backend.needsEnrolment;

  /// The backend's kind (see [QuickUnlockBackend.kind]), for choosing wording.
  String get kind => backend.kind;

  Future<bool> isEnrolled() => backend.isEnrolled();

  Future<QuickUnlockProbe> probe() => backend.probe();

  Future<void> enrol() async {
    await backend.enrol();
    // It may have been unavailable when the app started (no polkit policy, no Windows Hello) and set up since.
    _supported = true;
  }

  String? get lastReadFailure => backend.lastReadFailure;

  String? get lastWriteFailure => backend.lastWriteFailure;

  // In 2023 we changed the user string to be the user ID rather than emailHashed. Since we didn't change
  // any existing user's ID and they used to default to emailHashed anyway, this will keep working.
  // Maybe one day we could/should rename the user parameter to complete the tidy-up.
  Future<QUStatus> initialiseForUser(String user, bool force) async {
    l.t('initialiseForUser $user');
    if (!force && _currentCreds != null && _currentUser != null && _currentUser == user) {
      return QUStatus.credsAvailable;
    }
    _currentCreds = null;
    _currentKdfArguments = null;
    _currentUser = null;
    if (!(Settings.getValue<bool>('biometrics-enabled') ?? true)) {
      l.d('Quick unlock disabled by user');
      return QUStatus.unavailable;
    }
    if (!(await supportsBiometricKeyStore())) {
      l.i('Biometric store not supported. no quickunlock.');
      return QUStatus.unavailable;
    }
    if (backend.readNeedsUserAction) {
      if (!(await backend.isEnrolled())) {
        l.d('Quick unlock is not enrolled on this device.');
        return QUStatus.unavailable;
      }
      _currentUser = user;
      // Writing replaces the whole stored map with what this session knows, so other accounts on the same browser or
      // desktop type their password once more. That is accepted: the blob is only read on a user action.
      _currentCredsMap = ExpiringCachedCredentialHashMap({});
      final expiry = await backend.storedExpiryFor(user);
      if (expiry != null && expiry > DateTime.now().millisecondsSinceEpoch) {
        l.d('Quick unlock credentials are stored but need a user action to read.');
        return QUStatus.credsLocked;
      }
      return QUStatus.mapAvailable;
    }
    _currentUser = user;
    final jsonContent = await backend.read();
    return _adopt(user, jsonContent);
  }

  /// The "Unlock with ..." button, for backends whose [QuickUnlockBackend.readNeedsUserAction] is true. Reads the blob
  /// (this is where the user is prompted) and returns the same statuses as [initialiseForUser].
  Future<QUStatus> unlockWithUserAction(String user) async {
    if (!(Settings.getValue<bool>('biometrics-enabled') ?? true)) {
      l.d('Quick unlock disabled by user');
      return QUStatus.unavailable;
    }
    _currentUser = user;
    _currentKdfArguments = null;
    final content = await backend.read();
    if (content == null && backend.lastReadFailure != null) {
      _currentCreds = null;
      _currentCredsMap ??= ExpiringCachedCredentialHashMap({});
      return backend.lastReadFailure == QuickUnlockReason.cancelled ? QUStatus.credsLocked : QUStatus.mapAvailable;
    }
    return _adopt(user, content);
  }

  /// Turns the blob read from the backend (null when nothing is stored) into the credentials for [user].
  QUStatus _adopt(String user, String? jsonContent) {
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
    _currentKdfArguments = null;
    _currentUser = null;
    backend.lock();
  }

  Future<bool> delete() async {
    try {
      return await backend.delete();
    } on Exception catch (e, stackTrace) {
      l.e('Failed to delete QU storage. $e : ${stackTrace.toString()}');
    }
    return false;
  }

  /// Writes the whole map to the backend, with the expiry of each user as the backend's plain text hint.
  Future<void> _store() async {
    final credsMap = _currentCredsMap!;
    final userExpiries = <String, int>{};
    for (final entry in credsMap.toJson().entries) {
      final expiry = (entry.value as Map)['expiry'];
      if (expiry is int) userExpiries[entry.key] = expiry;
    }
    final stored = await backend.write(json.encode(credsMap), userExpiries, auth: _recordAuth());
    // This is the only place we enable autofill for ios
    // maybe do it in more places? one day?
    if (stored && KeeVaultPlatform.isIOS) {
      try {
        l.t('setUserId = $_currentUser');
        await _autoFillMethodChannel.invokeMethod('setUserId', <String, dynamic>{'userId': _currentUser});
      } catch (e) {
        l.e('Unexpected error while setting the autofill user id.');
      }
    }
  }

  QuickUnlockRecordAuth? _recordAuth() {
    final arguments = _currentKdfArguments;
    final creds = _currentCreds;
    final user = _currentUser;
    if (arguments == null || creds == null || user == null) return null;
    return QuickUnlockRecordAuth(
      userId: user,
      kdf: QuickUnlockKdfParams.of(arguments),
      kdfResult: base64.decode(creds.kdbxKdfResultBase64),
      deriveWith: (kdf) => createArgon2().argon2Async(
        Argon2Arguments(
          arguments.key,
          Uint8List.fromList(kdf.salt),
          kdf.memoryKiB,
          kdf.iterations,
          arguments.length,
          kdf.parallelism,
          kdf.type,
          kdf.version,
        ),
      ),
    );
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
      updatedCreds = ExpiringCachedCredentials(
        updatedCreds.kdbxBase64Hash,
        updatedCreds.kdbxKdfCacheKey,
        updatedCreds.kdbxKdfResultBase64,
        userPassKey!,
        updatedCreds.expiry,
      );
      _currentCreds = updatedCreds;
      _currentCredsMap!.update(_currentUser!, updatedCreds);
      await _store();
    }
  }

  Future<void> saveQuickUnlockFileCredentials(Credentials? creds, int expiryTime, Argon2Arguments kdfArguments) async {
    l.t('saveQuickUnlockFileCredentials start');
    // First, so that nothing (a lock) can change the state between the checks below and the store.
    final kdfCacheKey = await kdfCache.argon2ArgumentsKey(kdfArguments);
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
        _currentKdfArguments = kdfArguments;
        l.d('FileCredentials has not changed');
        return;
      }
      updatedCreds.kdbxBase64Hash = encodedCreds;
      updatedCreds.kdbxKdfCacheKey = kdfCacheKey;
      updatedCreds.kdbxKdfResultBase64 = kdfResult;
      updatedCreds.expiry = expiryTime;
    }

    _currentCreds = updatedCreds;
    _currentKdfArguments = kdfArguments;
    _currentCredsMap!.update(_currentUser!, updatedCreds);
    await _store();
  }

  /// Replaces only the stored key derivation result (and its cache key) after the vault's key derivation parameters
  /// changed, for example the password security boost on the vault settings screen or a change made on another device.
  /// The credentials, the user's pass key and the expiry are left exactly as they are, so unlike
  /// [saveQuickUnlockFileCredentials] this does not extend the time until the full password is required again.
  ///
  /// Does nothing (returns false) if there is no stored data for the current user, if quick unlock is disabled, if
  /// [creds] are not the stored credentials (their derivation result would not belong with them) or if the derivation
  /// result for [kdfArguments] is not in the KDF cache. Returns true if the stored data is up to date afterwards.
  Future<bool> refreshKdfResult(Credentials creds, Argon2Arguments kdfArguments) async {
    // First, so that nothing (a lock) can change the state between the checks below and the store.
    final kdfCacheKey = await kdfCache.argon2ArgumentsKey(kdfArguments);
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
    if (current.kdbxKdfCacheKey == kdfCacheKey && current.kdbxKdfResultBase64 == encodedResult) {
      _currentKdfArguments = kdfArguments;
      return true;
    }

    final updated = ExpiringCachedCredentials(
      current.kdbxBase64Hash,
      kdfCacheKey,
      encodedResult,
      current.userPassKey,
      current.expiry,
    );
    _currentCreds = updated;
    _currentKdfArguments = kdfArguments;
    credsMap.update(user, updated);
    await _store();
    return true;
  }

  Future<void> saveBothSecrets(
    String userPassKey,
    Credentials creds,
    int expiryTime,
    Argon2Arguments kdfArguments,
  ) async {
    l.t('saveBothSecrets start');
    // First, so that nothing (a lock) can change the state between the checks below and the store.
    final kdfCacheKey = await kdfCache.argon2ArgumentsKey(kdfArguments);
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

    _currentCreds = newCreds;
    _currentKdfArguments = kdfArguments;
    _currentCredsMap!.update(_currentUser!, newCreds);
    await _store();
  }

  Future<bool> supportsBiometricKeyStore() async {
    if (_supported != null) {
      return _supported!;
    }
    return _supported = (await backend.probe()).isAvailable;
  }
}

enum QUStatus {
  unknown,
  unavailable,
  mapAvailable,
  credsAvailable,

  /// Stored credentials exist for this user but reading them needs the user to act (the 'Unlock with ...' button):
  /// backends whose readNeedsUserAction is true never read at startup.
  credsLocked,
}
