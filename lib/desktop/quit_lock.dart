import 'dart:async';

/// What the app can tell about the vault when the window is being closed
enum QuitVaultState {
  /// There is no user interface to ask or to lock through (the app is not built yet, or is being torn down)
  noUi,

  /// A save or sync is under way, or credentials are being asked for: worth waiting a little
  busy,

  /// Nothing is under way
  idle,
}

/// Saves any changes locally and locks the vault before the process ends (spec 9.1). Returns true only when that really
/// happened: [autoLock] reported success. A save or sync that is under way is given [attempts] x [retryDelay] to finish.
/// If there is no user interface the result is false, because nothing could be saved and "the changes were kept" must not
/// be claimed; the caller then takes its "quit anyway?" path.
Future<bool> lockForQuit({
  required Future<bool> Function() autoLock,
  required QuitVaultState Function() state,
  int attempts = 20,
  Duration retryDelay = const Duration(milliseconds: 300),
}) async {
  for (var attempt = 0; attempt < attempts; attempt++) {
    final before = state();
    if (before == QuitVaultState.noUi) return false;
    if (await autoLock()) return true;
    final after = state();
    if (after != QuitVaultState.busy) return false;
    await Future<void>.delayed(retryDelay);
  }
  return false;
}
