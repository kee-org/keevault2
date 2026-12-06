/// Turns the vault's state changes into agent signals. A pure class, so every transition can be tested without a cubit.
/// The same edge rules as `KprpcSignalTracker`, which copes with the many states one save passes through.
library;

import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/ssh_agent/service/vault_port.dart';

/// Works out which signal, if any, a change of the vault state means.
///
/// * [SshAgentVaultSignal.opened]: the state goes from not loaded to loaded.
/// * [SshAgentVaultSignal.closed]: the state goes from loaded to not loaded. Every lock path ends in a state that is not
///   [VaultLoaded], so this covers manual lock, idle lock, OS lock, quit-lock and sign-out.
/// * [SshAgentVaultSignal.saved]: a save or a merge that ends in a plain [VaultLoaded]. A flag holds the signal back
///   until the save really ends, so one save sends one signal however many states it passes through.
///
/// Repeated states send nothing.
final class SshAgentSignalTracker {
  SshAgentSignalTracker(VaultState initial) : _last = initial;

  VaultState _last;

  /// True from the start of a save or merge until the next plain loaded state, which sends [SshAgentVaultSignal.saved].
  bool _saveInProgress = false;

  /// The signal for a change of state to [next], or null when none is due. Call it for every state the vault cubit
  /// emits, in order.
  SshAgentVaultSignal? onState(VaultState next) {
    final previous = _last;
    _last = next;

    final wasOpen = previous is VaultLoaded;
    final isOpen = next is VaultLoaded;
    if (!isOpen) {
      _saveInProgress = false;
      return wasOpen ? SshAgentVaultSignal.closed : null;
    }

    final opened = !wasOpen;
    if (_isSaveOrMerge(next)) _saveInProgress = true;
    final saved = _saveInProgress && next.runtimeType == VaultLoaded;
    if (saved) _saveInProgress = false;

    if (opened) return SshAgentVaultSignal.opened;
    return saved ? SshAgentVaultSignal.saved : null;
  }

  /// A save, or a merge from remote or from autofill (these extend [VaultRefreshing] or [VaultSaving]).
  static bool _isSaveOrMerge(VaultState state) =>
      state is VaultSaving || state is VaultUpdatingLocalFromRemote || state is VaultUpdatingLocalFromAutofill;
}
