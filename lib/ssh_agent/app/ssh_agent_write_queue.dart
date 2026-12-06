/// The queue that runs the agent's writes one at a time, and only when the vault can take them. A copy of
/// `KprpcWriteQueue` (lib/kprpc/service/write_queue.dart): that class throws the KeePassRPC exception type, and the
/// agent needs its own messages. The rules are the same.
///
/// Before each change the queue waits until the vault is not busy (saving, refreshing, merging, uploading or changing
/// its password). If the user has an unsaved edit of the same entry open, the change waits until that edit is committed
/// or cancelled, for at most [editTimeout]. An open edit of the same entry with no unsaved changes does not block the
/// change; the app is asked to reload the editor so that it does not later save stale values over the change.
library;

import 'dart:async';

import 'package:keevault/ssh_agent/service/vault_port.dart';

/// The message when the vault stayed busy for longer than the busy timeout.
const String sshAgentVaultBusyMessage = 'Kee Vault is busy. Please try again.';

/// The message when no vault is open.
const String sshAgentNoVaultOpenMessage = 'No database is open.';

/// The message when the entry stayed in an unsaved edit for longer than the edit timeout.
const String sshAgentEntryBeingEditedMessage = 'Kee Vault is busy: the entry is being edited. Please try again.';

/// The entry open in the editor.
class SshAgentEditedEntry {
  const SshAgentEditedEntry({required this.uuid, required this.dirty});

  /// The entry's uuid, as 32 upper-case hex characters.
  final String uuid;

  /// True when the editor has changes that are not committed yet.
  final bool dirty;
}

/// What the write queue needs to know about the app. The adapter implements it from VaultCubit and EntryCubit.
abstract interface class SshAgentWriteSignals {
  /// True while the vault cannot take a change now.
  bool get isBusy;

  /// True when no vault is open: locked, closed, or still opening.
  bool get isLocked;

  /// The entry open in the editor, or null when the editor is closed or creating a new entry.
  SshAgentEditedEntry? get editedEntry;

  /// Emits after any change to [isBusy], [isLocked] or [editedEntry]. A broadcast stream.
  Stream<void> get changes;
}

/// Runs the writes one at a time, in the order they were asked for.
class SshAgentWriteQueue {
  SshAgentWriteQueue(
    this.signals, {
    this.onEntryChanged,
    this.busyTimeout = const Duration(seconds: 120),
    this.editTimeout = const Duration(seconds: 60),
  });

  final SshAgentWriteSignals signals;

  /// Called after a change to an entry that was open in the editor without unsaved changes, so that the editor reloads.
  final void Function(String entryUuid)? onEntryChanged;

  /// How long a write waits for a busy vault to become idle.
  final Duration busyTimeout;

  /// How long a write waits for an unsaved edit of the same entry to be committed or cancelled.
  final Duration editTimeout;

  /// The end of the queue. Each write starts after the previous one has finished, whatever its result.
  Future<void> _tail = Future<void>.value();

  /// Runs [apply] when the vault is ready for it, after every write asked for earlier. Throws
  /// [SshAgentWriteException] when the vault stays busy, the entry stays in an unsaved edit, or no vault is open.
  /// Whatever [apply] throws is passed on unchanged.
  Future<T> run<T>({required String? entryUuid, required Future<T> Function() apply}) {
    final result = _tail.then((_) => _runWhenReady(entryUuid, apply));
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<T> _runWhenReady<T>(String? entryUuid, Future<T> Function() apply) async {
    while (true) {
      final idle = await _waitUntil(() => signals.isLocked || !signals.isBusy, busyTimeout);
      if (!idle) throw SshAgentWriteException(sshAgentVaultBusyMessage);
      if (signals.isLocked) throw SshAgentWriteException(sshAgentNoVaultOpenMessage);

      if (entryUuid == null || !_isDirtyEdit(entryUuid)) break;

      final ended = await _waitUntil(() => signals.isLocked || !_isDirtyEdit(entryUuid), editTimeout);
      if (!ended) throw SshAgentWriteException(sshAgentEntryBeingEditedMessage);
    }

    final reloadEditor = entryUuid != null && _isCleanEdit(entryUuid);
    final result = await apply();
    if (reloadEditor) onEntryChanged?.call(entryUuid);
    return result;
  }

  bool _isDirtyEdit(String entryUuid) {
    final edited = signals.editedEntry;
    return edited != null && edited.uuid == entryUuid && edited.dirty;
  }

  bool _isCleanEdit(String entryUuid) {
    final edited = signals.editedEntry;
    return edited != null && edited.uuid == entryUuid && !edited.dirty;
  }

  /// Completes with true as soon as [ready] holds, checked now and after each change signal. Completes with false when
  /// [timeout] passes first.
  Future<bool> _waitUntil(bool Function() ready, Duration timeout) {
    if (ready()) return Future<bool>.value(true);
    final completer = Completer<bool>();
    late final StreamSubscription<void> subscription;
    Timer? timer;

    void finish(bool value) {
      if (completer.isCompleted) return;
      completer.complete(value);
      timer?.cancel();
      unawaited(subscription.cancel());
    }

    subscription = signals.changes.listen((_) {
      if (ready()) finish(true);
    });
    timer = Timer(timeout, () => finish(false));
    return completer.future;
  }
}
