import '../../config/platform.dart';
import '../../config/platform_capabilities.dart';
import 'biometric_storage_backend.dart';
import 'quick_unlock_backend.dart';
import 'unsupported_backend.dart';
import 'wrapped_backend_platform.dart';
import '../../current_strings.dart';

/// The one backend for this process. One instance, because WrappedBlobBackend keeps the unwrapped key in memory
/// between reads. Tests may replace it (and must restore it).
abstract final class QuickUnlockBackends {
  static QuickUnlockBackend? _instance;

  static QuickUnlockBackend get instance => _instance ??= _create();

  static set instance(QuickUnlockBackend? value) => _instance = value;

  /// Web only: whether this tab holds the active-tab lock (set by the app once its TabCoordinator exists). Only the
  /// active tab may enrol or unlock, so that two WebAuthn ceremonies never race.
  static bool Function()? isActiveTab;

  static QuickUnlockBackend _create() {
    final capabilities = PlatformCapabilities.current;
    if (!capabilities.supportsQuickUnlock) return UnsupportedQuickUnlockBackend();
    if (capabilities.usesOsQuickUnlockStore && !KeeVaultPlatform.isWeb) return BiometricStorageBackend();
    // Web (WebAuthn PRF), Windows (Windows Hello) and Linux (polkit): the credentials are wrapped under a key that the
    // platform's ceremony releases.
    return createWrappedQuickUnlockBackend(
          credentialUserName: () => CurrentStrings.current.quickUnlockCredentialName,
          isActiveTab: () => isActiveTab?.call() ?? true,
        ) ??
        UnsupportedQuickUnlockBackend();
  }
}
