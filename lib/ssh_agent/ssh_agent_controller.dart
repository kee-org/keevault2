// The SSH agent's lifecycle and request handling (plan "Controller", "The vault's lock state is the agent's lock state",
// "Approvals", D9 and D10). It copies the shape of `KprpcController`: built once the cubits exist, started per settings,
// stopped on exit, disposed with the app.
//
// What the controller does, per request:
// * identities: the offered keys, filtered by destination constraints. While locked, the cached list (or nothing, or a
//   wait for an unlock, per the list-while-locked setting).
// * sign: an unknown key is refused at once. A locked vault asks for an unlock and waits [unlockTimeout]. The policy
//   decides (allow, ask, deny). An ask goes to the UI through a FIFO queue with one dialog at a time, and waits at most
//   [approvalTimeout]. Then the key is decrypted (registry) and signed.
//
// Every request ends with an answer. A timeout, a lock, or a stop answers FAILURE (null) and closes the dialog through
// [SshApprovalRequest.abandoned]. Nothing here logs titles, payloads or key material.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/app/key_registry.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_settings.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/policy/destination_constraints.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';
import 'package:keevault/ssh_agent/service/vault_port.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';
import 'package:keevault/ssh_agent/transport/socket_paths.dart';

/// How long a sign request waits for the vault to unlock (plan D9: 60 s, as Bitwarden).
const Duration sshAgentUnlockTimeout = Duration(seconds: 60);

/// How long a sign request waits for an answer to its approval prompt, counted from when it asks (queue time included).
const Duration sshAgentApprovalTimeout = Duration(seconds: 60);

/// Makes a listener. [createSshAgentListener] is the default; tests pass a fake.
typedef SshAgentListenerFactory = SshAgentListener Function({
  required String path,
  required SshAgentRequestHandler handler,
  int maxConnections,
  void Function(String)? log,
  bool pageantPipe,
  bool pageantWindow,
});

/// The default socket location, or null when this platform has none. Tests pass their own.
typedef SshAgentSocketLocator = SshAgentSocketLocation? Function();

/// The state of the agent, for the settings screen.
sealed class SshAgentStatus {
  const SshAgentStatus();
}

/// Not running: disabled in the settings, or stopped.
final class SshAgentStatusOff extends SshAgentStatus {
  const SshAgentStatusOff();
}

/// Not running: this platform has no agent (or no socket location).
final class SshAgentStatusUnsupported extends SshAgentStatus {
  const SshAgentStatusUnsupported();
}

/// Listening on [path]. [displayPath] is the same path with `~` for the real home, for `ssh_config`.
final class SshAgentStatusRunning extends SshAgentStatus {
  const SshAgentStatusRunning({required this.path, required this.displayPath});

  final String path;
  final String displayPath;
}

/// Another live agent answers on [path]. Nothing was changed.
final class SshAgentStatusConflict extends SshAgentStatus {
  const SshAgentStatusConflict(this.path);

  final String path;
}

/// The listener could not start (see [reason]).
final class SshAgentStatusFailed extends SshAgentStatus {
  const SshAgentStatusFailed(this.reason);

  final SshAgentListenerStartStatus reason;
}

/// One approval prompt, waiting in the queue or shown.
final class _PendingApproval {
  _PendingApproval(this.request, this._abandon);

  final SshApprovalRequest request;
  final Completer<void> _abandon;
  final Completer<SshApprovalDecision> result = Completer<SshApprovalDecision>();
  Timer? timer;

  bool get finished => result.isCompleted;

  /// Gives [decision] to the waiting request and abandons the prompt. Does nothing once finished.
  void finish(SshApprovalDecision decision) {
    if (finished) return;
    timer?.cancel();
    result.complete(decision);
    if (!_abandon.isCompleted) _abandon.complete();
  }
}

/// Owns the agent's listener, the approval queue and the status. Implements the handler the sessions call.
class SshAgentController implements SshAgentRequestHandler {
  SshAgentController({
    required this.port,
    required this.registry,
    required this.delegate,
    required this.settings,
    SshAgentListenerFactory? listenerFactory,
    SshAgentSocketLocator? locateSocket,
    this.unlockTimeout = sshAgentUnlockTimeout,
    this.approvalTimeout = sshAgentApprovalTimeout,
    void Function(String)? log,
  }) : _listenerFactory = listenerFactory ?? _defaultListenerFactory,
       _locateSocket = locateSocket ?? defaultSshAgentSocketLocation,
       _log = log ?? _defaultLog {
    _signalSubscription = port.signals.listen(_onSignal);
  }

  final SshAgentVaultPort port;

  /// The keys. The controller reads them and signs through them; the caller owns it and disposes it after this.
  final SshKeyRegistry registry;
  final SshAgentUiDelegate delegate;
  final SshAgentSettingsSource settings;
  final Duration unlockTimeout;
  final Duration approvalTimeout;

  final SshAgentListenerFactory _listenerFactory;
  final SshAgentSocketLocator _locateSocket;
  final void Function(String) _log;

  /// The state of the listener, for the settings screen. Never emits after [dispose].
  final ValueNotifier<SshAgentStatus> status = ValueNotifier<SshAgentStatus>(const SshAgentStatusOff());

  late final StreamSubscription<SshAgentVaultSignal> _signalSubscription;
  SshAgentListener? _listener;

  /// Start, stop and restart run one after another.
  Future<void> _operations = Future<void>.value();

  /// Cancels every wait for the unlock (keyed by a token, so each wait removes its own cancel).
  final Map<Object, void Function()> _cancels = {};

  /// Approval prompts: the front one is on screen (when [_dialogOpen]), the rest wait their turn.
  final Queue<_PendingApproval> _approvals = Queue<_PendingApproval>();
  bool _dialogOpen = false;

  /// Entries whose passphrase problem was already reported this session.
  final Set<String> _problemsReported = {};

  bool _exiting = false;
  bool _disposed = false;

  // ---- Lifecycle ---------------------------------------------------------------------------------------------------

  /// Starts the listener when the agent is supported and enabled. Never throws; the outcome is in [status].
  Future<void> start() => _enqueue(_startNow);

  /// Stops the listener, ends its sessions (pending requests are refused) and removes the socket file.
  Future<void> stop() => _enqueue(_stopNow);

  /// Stops, then starts again with the current settings.
  Future<void> restart() => _enqueue(() async {
    await _stopNow();
    await _startNow();
  });

  /// The app is quitting: stops the listener and removes the socket. Safe to call more than once. No later [start] runs.
  Future<void> notifyExiting() {
    _exiting = true;
    return stop();
  }

  /// Stops everything and releases the status notifier. The registry and the port belong to the caller. Safe to call
  /// more than once.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _exiting = true;
    unawaited(_signalSubscription.cancel());
    _failPending();
    final listener = _listener;
    _listener = null;
    // A start still in progress stops the listener it made when it sees the disposed flag.
    if (listener != null) unawaited(listener.stop());
    status.dispose();
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    final next = _operations.then((_) => operation()).catchError((Object error) {
      _log('ssh agent: operation failed (${error.runtimeType})');
    });
    _operations = next;
    return next;
  }

  Future<void> _startNow() async {
    if (_disposed || _exiting || _listener != null) return;
    if (!PlatformCapabilities.current.supportsSshAgent) {
      _setStatus(const SshAgentStatusUnsupported());
      return;
    }
    if (!settings.enabled) {
      _setStatus(const SshAgentStatusOff());
      return;
    }

    String path;
    String displayPath;
    final override = settings.socketPath;
    if (override.isNotEmpty) {
      path = override;
      displayPath = override;
    } else {
      final location = _locateSocket();
      if (location == null) {
        _setStatus(const SshAgentStatusUnsupported());
        return;
      }
      path = location.path;
      displayPath = location.displayPath;
    }

    // The Pageant pipe and window are Windows only (the other platforms ignore both) and off unless the settings ask.
    final SshAgentListener listener;
    final SshAgentListenerStartResult result;
    try {
      listener = _listenerFactory(
        path: path,
        handler: this,
        log: _log,
        pageantPipe: settings.pageantPipe,
        pageantWindow: settings.pageantWindow,
      );
      result = await listener.start();
    } on Object catch (error) {
      // A start that throws must not leave the status at "off" with nothing shown: report it as a failure.
      _log('ssh agent: the listener could not start (${error.runtimeType})');
      if (_disposed) return;
      _setStatus(const SshAgentStatusFailed(SshAgentListenerStartStatus.failed));
      delegate.reportFailure(SshAgentListenerStartStatus.failed);
      return;
    }
    if (_disposed) {
      // Disposed while starting: do not leave a listener behind.
      if (result.isStarted) await listener.stop();
      return;
    }
    switch (result.status) {
      case SshAgentListenerStartStatus.started:
        _listener = listener;
        _log('ssh agent: listening');
        // Windows names its pipe in the runner (it knows the user), so the listener's path is the one to show.
        if (listener.path.isNotEmpty && listener.path != path) {
          path = listener.path;
          displayPath = sshAgentPipeDisplayPath(path);
        }
        _setStatus(SshAgentStatusRunning(path: path, displayPath: displayPath));
      case SshAgentListenerStartStatus.conflict:
        _log('ssh agent: the socket path is used by another agent');
        _setStatus(SshAgentStatusConflict(path));
        delegate.reportConflict(path);
      case SshAgentListenerStartStatus.unsupported:
        _setStatus(const SshAgentStatusUnsupported());
      case SshAgentListenerStartStatus.pathTooLong:
      case SshAgentListenerStartStatus.notASocket:
      case SshAgentListenerStartStatus.failed:
        _log('ssh agent: could not start (${result.status.name})');
        _setStatus(SshAgentStatusFailed(result.status));
        delegate.reportFailure(result.status);
    }
  }

  Future<void> _stopNow() async {
    _failPending();
    final listener = _listener;
    _listener = null;
    if (listener != null) {
      await listener.stop();
      _log('ssh agent: stopped');
    }
    _setStatus(const SshAgentStatusOff());
  }

  void _setStatus(SshAgentStatus next) {
    if (_disposed) return;
    status.value = next;
  }

  /// The port's edges. A lock ends the approvals (a request waiting for a key fails), and the passphrase reports are
  /// given again after the next unlock.
  void _onSignal(SshAgentVaultSignal signal) {
    if (_disposed) return;
    if (signal == SshAgentVaultSignal.closed) {
      _problemsReported.clear();
      for (final approval in _approvals.toList()) {
        approval.finish(SshApprovalDecision.deny);
      }
      _pumpApprovals();
    }
  }

  // ---- Identities --------------------------------------------------------------------------------------------------

  @override
  Future<List<SshAgentIdentity>> identities(SshAgentConnectionContext ctx) async {
    if (_disposed) return const [];
    try {
      if (!registry.isUnlocked && !registry.hasCachedList) {
        if (settings.listWhileLocked != SshAgentListWhileLocked.promptUnlock) {
          _log('ssh agent: identities answered while locked: none');
          return const [];
        }
        delegate.requestUnlock();
        if (!await _waitForUnlock()) {
          _log('ssh agent: identities: the vault did not unlock in time');
          return const [];
        }
      }
      final identities = <SshAgentIdentity>[
        for (final key in registry.offeredKeys)
          if (constraintsPermitListing(constraints: key.destinationConstraints, bindings: ctx.bindings))
            SshAgentIdentity(keyBlob: key.publicKey!.blob, comment: key.comment),
      ];
      _log('ssh agent: identities answered: ${identities.length}');
      return identities;
    } on Object catch (error) {
      _log('ssh agent: identities failed (${error.runtimeType})');
      return const [];
    }
  }

  // ---- Sign --------------------------------------------------------------------------------------------------------

  @override
  Future<Uint8List?> sign(SshAgentConnectionContext ctx, SshAgentSignRequest request, SshSignPayload payload) async {
    if (_disposed || _exiting) return null;
    try {
      return await _sign(ctx, request, payload);
    } on Object catch (error) {
      _log('ssh agent: sign failed (${error.runtimeType})');
      return null;
    }
  }

  Future<Uint8List?> _sign(SshAgentConnectionContext ctx, SshAgentSignRequest request, SshSignPayload payload) async {
    var key = registry.findByBlob(request.keyBlob);
    if (key == null) {
      _log('ssh agent: sign refused: the key is not offered');
      return null;
    }

    if (!registry.isUnlocked) {
      delegate.requestUnlock();
      if (!await _waitForUnlock()) {
        _log('ssh agent: sign refused: the vault did not unlock in time');
        return null;
      }
      // The key may have changed or gone while the vault was locked.
      key = registry.findByBlob(request.keyBlob);
      if (key == null) {
        _log('ssh agent: sign refused: the key is no longer offered');
        return null;
      }
    }

    final file = port.openFile;
    if (file == null) return null;
    final policy = SshApprovalPolicy(
      settings: SshAgentVaultSettings.approvalSettings(file, deviceDefault: settings.approvalMode),
    );
    final decision = policy.decide(
      key: SshKeyApprovalInput(
        entryUuid: key.entryUuid,
        keyFingerprint: key.fingerprint!,
        policy: key.policy,
        keeAgentConfirm: key.keeAgentConfirm,
        destinationConstraints: key.destinationConstraints,
      ),
      payload: payload,
      bindings: ctx.bindings,
      peerIdentity: ctx.peer.programIdentity,
      cache: registry.approvals,
    );

    final SshAgentUseAuthorisation authorisation;
    switch (decision) {
      case ApprovalDeny(:final reason):
        _log('ssh agent: sign refused by policy: $reason');
        return null;
      case ApprovalAllow(:final reason):
        authorisation = reason == ApprovalAllowReason.remembered
            ? SshAgentUseAuthorisation.remembered
            : SshAgentUseAuthorisation.unprompted;
      case ApprovalAsk():
        final answer = await _askApproval(ctx, key, payload, decision);
        if (answer == SshApprovalDecision.deny) {
          _log('ssh agent: sign refused: not approved');
          return null;
        }
        if (answer == SshApprovalDecision.allowAndRemember && decision.rememberKey != null) {
          registry.approvals.remember(decision.rememberKey!);
        }
        authorisation = SshAgentUseAuthorisation.prompted;
    }

    final SshKeyHandle handle;
    try {
      handle = await registry.handleFor(key);
    } on SshKeyRegistryException catch (error) {
      _reportKeyProblem(key, error.reason);
      return null;
    }
    final signature = await registry.signer.sign(handle, request.data, flags: request.flags);

    try {
      delegate.notifyUse(
        SshAgentUseNotice(
          entryUuid: key.entryUuid,
          title: key.title,
          fingerprint: key.fingerprint!,
          payloadKind: _payloadKindOf(payload),
          authorisation: authorisation,
          forwarded: ctx.bindings.isForwarded,
          peer: ctx.peer,
          hostFingerprint: ctx.bindings.lastBinding?.hostKeyFingerprint,
        ),
      );
    } on Object catch (error) {
      _log('ssh agent: use notice failed (${error.runtimeType})');
    }
    _log('ssh agent: signed (${_payloadKindOf(payload).name}, ${authorisation.name})');
    return signature;
  }

  void _reportKeyProblem(SshRegisteredKey key, SshKeyRegistryReason reason) {
    final passphraseProblem =
        reason == SshKeyRegistryReason.needsPassphrase || reason == SshKeyRegistryReason.wrongPassphrase;
    if (!passphraseProblem) return;
    if (!_problemsReported.add(key.entryUuid)) return;
    delegate.reportKeyProblem(key.entryUuid, reason);
  }

  // ---- Unlock wait -------------------------------------------------------------------------------------------------

  /// Completes true when the registry is unlocked, false after [unlockTimeout], or when the agent stops or is disposed.
  Future<bool> _waitForUnlock() {
    if (registry.isUnlocked) return Future<bool>.value(true);
    final completer = Completer<bool>();
    final token = Object();
    StreamSubscription<void>? subscription;
    Timer? timer;

    void finish(bool unlocked) {
      if (completer.isCompleted) return;
      timer?.cancel();
      unawaited(subscription?.cancel());
      _cancels.remove(token);
      completer.complete(unlocked);
    }

    _cancels[token] = () => finish(false);
    subscription = registry.changes.listen((_) {
      if (registry.isUnlocked) finish(true);
    }, onDone: () => finish(false));
    timer = Timer(unlockTimeout, () => finish(false));
    return completer.future;
  }

  /// Cancels every wait for an unlock and every approval prompt. Used on stop and dispose.
  void _failPending() {
    for (final cancel in _cancels.values.toList()) {
      cancel();
    }
    _cancels.clear();
    for (final approval in _approvals.toList()) {
      approval.finish(SshApprovalDecision.deny);
    }
    _pumpApprovals();
  }

  // ---- Approvals ---------------------------------------------------------------------------------------------------

  /// Queues a prompt for [key] and waits for the answer. Completes with [SshApprovalDecision.deny] on timeout, lock,
  /// stop, or when the dialog fails.
  Future<SshApprovalDecision> _askApproval(
    SshAgentConnectionContext ctx,
    SshRegisteredKey key,
    SshSignPayload payload,
    ApprovalAsk ask,
  ) {
    final abandon = Completer<void>();
    final request = SshApprovalRequest(
      entryUuid: key.entryUuid,
      title: key.title,
      groupPath: key.groupPath,
      fingerprint: key.fingerprint!,
      keyType: key.publicKey!.type,
      payloadKind: _payloadKindOf(payload),
      user: payload is UserAuthPayload ? payload.user : null,
      namespace: payload is SshSigPayload ? payload.namespace : null,
      forwarded: ctx.bindings.isForwarded,
      hostFingerprint: ctx.bindings.lastBinding?.hostKeyFingerprint,
      peer: ctx.peer,
      reasons: List.unmodifiable(ask.reasons),
      canRemember: ask.rememberKey != null,
      abandoned: abandon.future,
    );
    final approval = _PendingApproval(request, abandon);
    approval.timer = Timer(approvalTimeout, () {
      _log('ssh agent: approval timed out');
      approval.finish(SshApprovalDecision.deny);
      _pumpApprovals();
    });
    _approvals.add(approval);
    _pumpApprovals();
    return approval.result.future;
  }

  /// Shows the prompt at the front of the queue, unless one is already on screen. Finished prompts are dropped.
  void _pumpApprovals() {
    while (_approvals.isNotEmpty && _approvals.first.finished) {
      _approvals.removeFirst();
    }
    if (_dialogOpen || _approvals.isEmpty || _disposed) return;

    final approval = _approvals.first;
    _dialogOpen = true;
    final Future<SshApprovalDecision> answer;
    try {
      answer = delegate.requestApproval(approval.request);
    } on Object catch (error) {
      _log('ssh agent: approval dialog failed (${error.runtimeType})');
      _dialogOpen = false;
      approval.finish(SshApprovalDecision.deny);
      _pumpApprovals();
      return;
    }
    unawaited(
      answer.then<void>(
        (decision) => _dialogClosed(approval, decision),
        onError: (Object error) {
          _log('ssh agent: approval dialog failed (${error.runtimeType})');
          _dialogClosed(approval, SshApprovalDecision.deny);
        },
      ),
    );
  }

  void _dialogClosed(_PendingApproval approval, SshApprovalDecision decision) {
    _dialogOpen = false;
    approval.finish(decision);
    _pumpApprovals();
  }

  static SshApprovalPayloadKind _payloadKindOf(SshSignPayload payload) => switch (payload) {
    UserAuthPayload() => SshApprovalPayloadKind.userAuth,
    SshSigPayload() => SshApprovalPayloadKind.sshSig,
    OtherPayload() => SshApprovalPayloadKind.other,
  };

  static SshAgentListener _defaultListenerFactory({
    required String path,
    required SshAgentRequestHandler handler,
    int maxConnections = 32,
    void Function(String)? log,
    bool pageantPipe = false,
    bool pageantWindow = false,
  }) => createSshAgentListener(
    path: path,
    handler: handler,
    maxConnections: maxConnections,
    log: log,
    pageantPipe: pageantPipe,
    pageantWindow: pageantWindow,
  );

  static void _defaultLog(String message) => l.i(message);
}
