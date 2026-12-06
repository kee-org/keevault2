/// The app side of the SSH agent's vault port: [VaultCubitSshAgentPort] answers the agent's reads from the cubits, turns
/// the vault's state changes into [SshAgentVaultSignal]s, sends its writes through one [SshAgentWriteQueue], and passes
/// its UI calls to [SshAgentUiActions]. Modelled on `VaultCubitKprpcPort` (lib/kprpc/app/vault_port_adapter.dart).
library;

import 'dart:async';

import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_signal_tracker.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_write_queue.dart';
import 'package:keevault/ssh_agent/service/vault_port.dart';

/// The UI actions the agent asks for. Stage 2C implements them (the banner, the focus, the entry editor); until then
/// [SshAgentNoUiActions] does nothing.
abstract interface class SshAgentUiActions {
  /// Brings the app forward and shows the "the SSH agent wants a key, unlock" banner.
  void requestUnlock();

  /// Brings the app forward.
  void focusApp();

  /// Opens the entry with the uuid (32 upper-case hex characters) in the editor.
  void openEntry(String uuid);
}

/// The UI actions before the UI exists: they do nothing.
final class SshAgentNoUiActions implements SshAgentUiActions {
  const SshAgentNoUiActions();

  @override
  void requestUnlock() {}

  @override
  void focusApp() {}

  @override
  void openEntry(String uuid) {}
}

/// The uuid of [uuid] as 32 upper-case hex characters, the form the agent and the UI use.
String sshAgentUuidHex(KdbxUuid uuid) {
  final out = StringBuffer();
  for (final b in uuid.toBytes()) {
    out.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return out.toString().toUpperCase();
}

/// The [SshAgentVaultPort] over the app's cubits.
class VaultCubitSshAgentPort implements SshAgentVaultPort {
  VaultCubitSshAgentPort({
    required this.vaultCubit,
    required this.entryCubit,
    this.ui = const SshAgentNoUiActions(),
    Duration busyTimeout = const Duration(seconds: 120),
    Duration editTimeout = const Duration(seconds: 60),
  }) : _tracker = SshAgentSignalTracker(vaultCubit.state) {
    _queue = SshAgentWriteQueue(
      _QueueSignals(this),
      onEntryChanged: _reloadEditor,
      busyTimeout: busyTimeout,
      editTimeout: editTimeout,
    );
    _subscriptions = [
      vaultCubit.stream.listen(_onVaultState),
      // An edit that is committed or cancelled is a change the write queue may be waiting for.
      entryCubit.stream.listen((_) => _changes.add(null)),
    ];
  }

  final VaultCubit vaultCubit;
  final EntryCubit entryCubit;
  final SshAgentUiActions ui;

  late final SshAgentWriteQueue _queue;
  final SshAgentSignalTracker _tracker;
  final StreamController<SshAgentVaultSignal> _signals = StreamController<SshAgentVaultSignal>.broadcast();
  final StreamController<void> _changes = StreamController<void>.broadcast();
  late final List<StreamSubscription<dynamic>> _subscriptions;

  @override
  KdbxFile? get openFile {
    final state = vaultCubit.state;
    return state is VaultLoaded ? state.vault.files.current : null;
  }

  @override
  bool get isOpen => vaultCubit.state is VaultLoaded;

  @override
  Stream<SshAgentVaultSignal> get signals => _signals.stream;

  @override
  void requestUnlock() => ui.requestUnlock();

  @override
  void focusApp() => ui.focusApp();

  @override
  void openEntry(String uuid) => ui.openEntry(uuid);

  @override
  Future<T> applyChange<T>(T Function(KdbxFile file) change, {String? entryUuid}) {
    return _queue.run<T>(
      entryUuid: entryUuid,
      apply: () async {
        try {
          return await vaultCubit.applyExternalChange<T>(change);
        } on VaultExternalChangeRefused catch (e) {
          throw SshAgentWriteException(e.busy ? sshAgentVaultBusyMessage : sshAgentNoVaultOpenMessage);
        }
      },
    );
  }

  /// Reloads the editor after a clean edit of [entryUuid] was changed underneath it, so that it does not later save
  /// stale values over the change.
  void _reloadEditor(String entryUuid) {
    final state = entryCubit.state;
    if (state is! EntryLoaded || state.entry.isDirty) return;
    final uuid = state.entry.uuid;
    if (uuid == null || sshAgentUuidHex(uuid) != entryUuid) return;
    final file = openFile;
    if (file == null) return;
    final entry = _findEntry(file, entryUuid);
    if (entry != null) entryCubit.startEditing(entry);
  }

  void _onVaultState(VaultState state) {
    final signal = _tracker.onState(state);
    if (signal != null) _signals.add(signal);
    _changes.add(null);
  }

  KdbxEntry? _findEntry(KdbxFile file, String uuid) {
    return file.body.rootGroup
        .getAllEntries(enterRecycleBin: true)
        .values
        .where((e) => sshAgentUuidHex(e.uuid) == uuid)
        .firstOrNull;
  }

  /// Stops listening. The signal stream is closed.
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_signals.close());
    unawaited(_changes.close());
  }
}

/// The write queue's view of the app: the vault's busy state, the locked state and the entry open in the editor.
class _QueueSignals implements SshAgentWriteSignals {
  _QueueSignals(this._port);

  final VaultCubitSshAgentPort _port;

  @override
  bool get isBusy => VaultCubit.isBusyState(_port.vaultCubit.state);

  @override
  bool get isLocked => _port.vaultCubit.state is! VaultLoaded;

  @override
  SshAgentEditedEntry? get editedEntry {
    final state = _port.entryCubit.state;
    if (state is! EntryLoaded) return null;
    final uuid = state.entry.uuid;
    if (uuid == null) return null;
    return SshAgentEditedEntry(uuid: sshAgentUuidHex(uuid), dirty: state.entry.isDirty);
  }

  @override
  Stream<void> get changes => _port._changes.stream;
}
