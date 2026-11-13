import 'dart:async';

import 'package:flutter/foundation.dart';

import '../logging/logger.dart';
import 'app_update_platform.dart';

/// Tells the user when a new version of the web app has been downloaded and applies it when they agree, without ever
/// losing work (spec 8.6.3).
///
/// The service worker installs a new version in the background and posts "updateReady". The new version only takes
/// over when the page asks it to, and the page then reloads. Before asking, [apply] saves and locks the vault.
///
/// An installed version that is the build this page is already running is not an update. That happens on the first visit
/// after Kee Vault 1: its worker still serves Kee Vault 2's page (from its own cache), and Kee Vault 2's worker installs
/// behind it. Such a version is asked to take over only when this is the only tab (no banner, no reload), so that no tab
/// of Kee Vault 1 loses the worker it relies on. A waiting worker that does not answer (Kee Vault 1's, the rollback
/// worker) is not an update either.
class AppUpdateController {
  AppUpdateController(this._platform, {this.retryInterval = const Duration(seconds: 60)});

  final AppUpdatePlatform _platform;

  /// How often to ask again for the running build's worker to take over while other tabs prevent it
  final Duration retryInterval;

  /// True once a new version is installed and waiting
  final ValueNotifier<bool> updateReady = ValueNotifier(false);

  StreamSubscription<String?>? _subscription;
  bool _disposed = false;
  bool _applyingOwnBuild = false;

  Future<void> start() async {
    _subscription = _platform.updateReady.listen((buildId) => unawaited(_consider(buildId)));
    await _consider(null);
  }

  /// [announced] is the build id from the worker's own message, if that is why we are looking
  Future<void> _consider(String? announced) async {
    try {
      final waiting = announced ?? await _platform.waitingBuildId();
      if (_disposed || waiting == null) return;
      final own = _platform.ownBuildId;
      if (own != null && waiting == own) {
        unawaited(_applyOwnBuild(own));
      } else {
        updateReady.value = true;
      }
    } on Object catch (e) {
      l.w('Could not check for an application update: $e');
    }
  }

  /// The waiting version is what is already running: let it take over once nothing else relies on the old worker
  Future<void> _applyOwnBuild(String own) async {
    if (_applyingOwnBuild) return;
    _applyingOwnBuild = true;
    try {
      while (!_disposed) {
        if (await _platform.applyWaitingWorkerIfAlone()) return;
        await Future<void>.delayed(retryInterval);
        // Give up if the waiting worker has gone or is a different build by now (an announced newer version is handled
        // by its own message)
        if (_disposed || await _platform.waitingBuildId() != own) return;
      }
    } on Object catch (e) {
      l.w('Could not hand over to the running version of the app: $e');
    } finally {
      _applyingOwnBuild = false;
    }
  }

  /// Applies the update after running [prepare], which must save the user's work and lock the vault and say whether it
  /// managed to. Nothing is applied (and false returned) if it did not.
  Future<bool> apply(Future<bool> Function() prepare) async {
    if (!updateReady.value) return false;
    if (!await prepare()) {
      l.w('Update not applied because the vault could not be saved and locked');
      return false;
    }
    await _platform.activateWaitingWorkerAndReload();
    return true;
  }

  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    updateReady.dispose();
  }
}
