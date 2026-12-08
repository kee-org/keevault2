import 'quick_unlock_backend.dart';
import 'wrapped_backend_platform_stub.dart'
    if (dart.library.js_interop) 'wrapped_backend_platform_web.dart'
    if (dart.library.io) 'wrapped_backend_platform_io.dart'
    as impl;

/// The WrappedBlobBackend for this platform (WebAuthn PRF on the web, Windows Hello on Windows, polkit on Linux), or
/// null where quick unlock uses the OS-gated store or is not offered. [isActiveTab] is only used on the web: only the
/// tab holding the active-tab lock may enrol or unlock, so two ceremonies never race.
QuickUnlockBackend? createWrappedQuickUnlockBackend({
  required String Function() credentialUserName,
  bool Function()? isActiveTab,
}) => impl.createWrappedQuickUnlockBackend(credentialUserName: credentialUserName, isActiveTab: isActiveTab);
