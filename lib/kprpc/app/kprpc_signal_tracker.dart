/// Turns the vault's state changes into KeePassRPC signals (plan section 7.3). A pure class, so every transition can be
/// tested without a cubit.
library;

import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/kprpc/kprpc_features.dart';

/// Works out which signal, if any, a change of the vault state means.
///
/// * **DATABASE_OPEN (4)**: the state goes from not loaded to loaded (unlock, or the vault opening at start-up).
/// * **DATABASE_CLOSED (6)**: the state goes from loaded to not loaded (lock, sign-out, vault removed).
/// * **DATABASE_SAVED (8)**: a save or a merge from remote or autofill that ends in a plain [VaultLoaded]. The save
///   may pass through several saving states (uploading, reconciling, merging). A flag holds the signal back until the
///   save really ends, so one save sends one signal, however many states it went through. A refresh that finds nothing
///   new goes from refreshing to loaded without a merge state, so it sends nothing. A refresh that has to merge does
///   pass through a merge state and sends a signal even if the merge changed nothing, because the state does not show
///   that cheaply.
///
/// Repeated states (loaded to loaded, for example) send nothing.
final class KprpcSignalTracker {
  KprpcSignalTracker(VaultState initial) : _last = initial;

  VaultState _last;

  /// True from the start of a save or merge until the next plain loaded state, which sends DATABASE_SAVED.
  bool _saveInProgress = false;

  /// The signal for a change of state to [next], or null when none is due. Call it for every state the vault cubit
  /// emits, in order.
  int? onState(VaultState next) {
    final previous = _last;
    _last = next;

    final wasOpen = previous is VaultLoaded;
    final isOpen = next is VaultLoaded;
    if (!isOpen) {
      _saveInProgress = false;
      return wasOpen ? kprpcSignalDatabaseClosed : null;
    }

    final opened = !wasOpen;
    if (_isSaveOrMerge(next)) _saveInProgress = true;
    final saved = _saveInProgress && next.runtimeType == VaultLoaded;
    if (saved) _saveInProgress = false;

    if (opened) return kprpcSignalDatabaseOpen;
    return saved ? kprpcSignalDatabaseSaved : null;
  }

  /// A save, or a merge from remote or from autofill (these extend [VaultRefreshing] or [VaultSaving]).
  static bool _isSaveOrMerge(VaultState state) =>
      state is VaultSaving || state is VaultUpdatingLocalFromRemote || state is VaultUpdatingLocalFromAutofill;
}
