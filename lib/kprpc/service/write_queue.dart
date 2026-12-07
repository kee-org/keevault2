/// The queue that runs the extension's writes one at a time, and only when the vault can take them (plan §9 K1.5).
///
/// Before each change the queue waits until the vault is not busy (saving, refreshing, merging, uploading or changing
/// its password), as Kee Vault 1's `delayUntilIntegrationReady` does. If the user has an unsaved edit of the same entry
/// open, the change waits until that edit is committed or cancelled, for at most [editTimeout]. An open edit of the
/// same entry that has no unsaved changes does not block the change. Instead the app is asked to reload the editor,
/// so that the editor does not later save stale values over the change.
///
/// The queue does not look inside the change. The app supplies [KprpcWriteSignals] (from VaultCubit and EntryCubit) and
/// the change itself.
library;

import 'dart:async';

import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';

/// The message when no vault is open. C# says the same thing in its `EnsureDBisOpen` path.
const String kprpcNoDatabaseOpenMessage = 'No database is open.';

/// The message when the vault stayed busy for longer than the busy timeout.
const String kprpcVaultBusyMessage = 'Kee Vault is busy. Please try again.';

/// The message when the entry stayed in an unsaved edit for longer than the edit timeout.
const String kprpcEntryBeingEditedMessage = 'Kee Vault is busy: the entry is being edited. Please try again.';

/// The entry open in the editor.
class KprpcEditedEntry {
  const KprpcEditedEntry({required this.uuid, required this.dirty});

  /// The entry's uuid, as 32 upper-case hex characters (the port's form).
  final String uuid;

  /// True when the editor has changes that are not committed yet.
  final bool dirty;
}

/// What the write queue needs to know about the app. The app adapter implements it from VaultCubit and EntryCubit.
abstract interface class KprpcWriteSignals {
  /// True while the vault cannot take a change now (`VaultCubit.isBusyForExternalChange`).
  bool get isBusy;

  /// True when no vault is open: locked, closed, or still opening.
  bool get isLocked;

  /// The entry open in the editor, or null when the editor is closed or creating a new entry.
  KprpcEditedEntry? get editedEntry;

  /// Emits after any change to [isBusy], [isLocked] or [editedEntry]. A broadcast stream.
  Stream<void> get changes;
}

/// Runs the writes one at a time, in the order they were asked for.
class KprpcWriteQueue {
  KprpcWriteQueue(
    this.signals, {
    this.onEntryChanged,
    this.busyTimeout = const Duration(seconds: 120),
    this.editTimeout = const Duration(seconds: 60),
  });

  final KprpcWriteSignals signals;

  /// Called after a change to an entry that was open in the editor without unsaved changes, so that the editor reloads
  /// it. Not called when the editor was not open on that entry, or when the change failed.
  final void Function(String entryUuid)? onEntryChanged;

  /// How long a write waits for a busy vault to become idle.
  final Duration busyTimeout;

  /// How long a write waits for an unsaved edit of the same entry to be committed or cancelled.
  final Duration editTimeout;

  /// The end of the queue. Each write starts after the previous one has finished, whatever its result.
  Future<void> _tail = Future<void>.value();

  /// Runs [apply] when the vault is ready for it, after every write asked for earlier.
  ///
  /// [entryUuid] is the entry the change is about (32 upper-case hex), or null for a change to no entry in particular.
  /// Throws [KprpcMethodException] when the vault stays busy, the entry stays in an unsaved edit, or no vault is open.
  /// Whatever [apply] throws is passed on unchanged.
  ///
  /// [busyWait], when given, replaces [busyTimeout] for this write only (the durable passkey write waits 20 s).
  Future<T> run<T>({required String? entryUuid, required Future<T> Function() apply, Duration? busyWait}) {
    final result = _tail.then((_) => _runWhenReady(entryUuid, apply, busyWait ?? busyTimeout));
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<T> _runWhenReady<T>(String? entryUuid, Future<T> Function() apply, Duration busyTimeout) async {
    while (true) {
      final idle = await _waitUntil(() => signals.isLocked || !signals.isBusy, busyTimeout);
      if (!idle) throw const KprpcMethodException(kprpcVaultBusyMessage);
      if (signals.isLocked) throw const KprpcMethodException(kprpcNoDatabaseOpenMessage);

      if (entryUuid == null || !_isDirtyEdit(entryUuid)) break;

      // An unsaved edit of this entry: wait for it to be committed or cancelled, then look at the vault again
      final ended = await _waitUntil(() => signals.isLocked || !_isDirtyEdit(entryUuid), editTimeout);
      if (!ended) throw const KprpcMethodException(kprpcEntryBeingEditedMessage);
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
