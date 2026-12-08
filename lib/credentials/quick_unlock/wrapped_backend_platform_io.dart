import '../../config/environment_config.dart';
import '../../config/platform.dart';
import 'polkit_platform_io.dart';
import 'quick_unlock_backend.dart';
import 'record_store_io.dart';
import 'windows_hello_releaser.dart';
import 'wrapped_blob_backend.dart';

QuickUnlockBackend? createWrappedQuickUnlockBackend({
  required String Function() credentialUserName,
  bool Function()? isActiveTab,
}) {
  if (KeeVaultPlatform.isWindows) {
    return WrappedBlobBackend(
      releaser: WindowsHelloReleaser(),
      store: FileQuickUnlockRecordStore(),
      stage: EnvironmentConfig.stage,
    );
  }
  if (KeeVaultPlatform.isLinux) {
    return WrappedBlobBackend(
      releaser: createPolkitReleaser(),
      store: FileQuickUnlockRecordStore(),
      stage: EnvironmentConfig.stage,
    );
  }
  return null;
}
