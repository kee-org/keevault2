/// The boundary between the SSH agent and the app (plan "Vault boundary"). The agent reads the open vault and learns
/// when it opens, saves and closes through [SshAgentVaultPort]; it never touches cubits or widgets.
///
/// The app side is `VaultCubitSshAgentPort` (lib/ssh_agent/app/vault_port_adapter.dart). Tests use a fake port with a
/// plain [KdbxFile] and a stream controller.
library;

import 'package:kdbx/kdbx.dart';

/// The vault edges the agent reacts to (see `SshAgentSignalTracker`).
enum SshAgentVaultSignal {
  /// The vault went from not loaded to loaded: unlock, or a vault that opened at start-up. Keys are scanned.
  opened,

  /// The vault went from loaded to not loaded: lock, idle lock, OS lock, sign-out, or the vault was removed. Keys
  /// are released.
  closed,

  /// A save or a merge from remote ended in a loaded vault. Keys are rescanned, so keys edited on another device are
  /// picked up.
  saved,
}

/// What the agent needs from the app. [openFile] and [isOpen] answer from the current state and are cheap.
abstract interface class SshAgentVaultPort {
  /// The open vault, or null when the vault is locked or closed. Read it again for each use: it changes on save.
  KdbxFile? get openFile;

  /// The edges of the vault state, in order. A broadcast stream that is never closed by the port.
  Stream<SshAgentVaultSignal> get signals;

  /// True when a vault is loaded (the same as [openFile] being non-null).
  bool get isOpen;

  /// Brings the app forward and shows the "SSH agent wants to sign, unlock" banner. Called when a request arrives while
  /// the vault is locked.
  void requestUnlock();

  /// Brings the app forward.
  void focusApp();

  /// Opens the entry with the uuid (32 upper-case hex characters) in the editor.
  void openEntry(String uuid);

  /// Runs [change] on the open vault and saves it as a user edit does. The app side waits until the vault is idle and
  /// until an unsaved edit of [entryUuid] is over (see `SshAgentWriteQueue`).
  ///
  /// [entryUuid] is the entry the change is about (32 upper-case hex), or null for a change to no entry in particular.
  /// If [change] throws, nothing is saved and the exception is passed on. Throws `SshAgentWriteException` when no vault
  /// is open or the vault stays busy.
  Future<T> applyChange<T>(T Function(KdbxFile file) change, {String? entryUuid});
}

/// A write could not be made: no vault is open, the vault stayed busy, or an edit of the entry stayed unsaved. The
/// message is for the user and never contains key material.
class SshAgentWriteException implements Exception {
  const SshAgentWriteException(this.message);

  final String message;

  @override
  String toString() => 'SshAgentWriteException: $message';
}
