import 'dart:async';

import 'app_update_platform_stub.dart' if (dart.library.js_interop) 'app_update_platform_web.dart' as impl;

/// The browser side of [AppUpdateController]; a fake in tests
abstract class AppUpdatePlatform {
  /// The service worker has installed a new version, whose build id it announces (null if it did not say)
  Stream<String?> get updateReady;

  /// The build this page is running, taken from where its files were loaded from (null where that is not known, for
  /// example under `flutter run`)
  String? get ownBuildId;

  /// The build id of the installed version that is waiting to take over, or null if there is none, if this is the first
  /// install (nothing to update), or if the waiting worker does not answer within a short time. Only Kee Vault 2's own
  /// worker answers, so null also covers a waiting worker that is not one (Kee Vault 1's, the rollback worker).
  Future<String?> waitingBuildId();

  /// Asks the waiting version to take over, which it only does when this is the only open tab (so that no other tab loses
  /// the worker it relies on), and does not reload the page. True if it took over.
  Future<bool> applyWaitingWorkerIfAlone();

  /// Lets the waiting version take over, then reloads the page
  Future<void> activateWaitingWorkerAndReload();

  factory AppUpdatePlatform() => impl.createAppUpdatePlatform();
}
