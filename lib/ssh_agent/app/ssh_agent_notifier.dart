// Desktop notifications for the SSH agent (plan "Prompt content" and "Approvals": every use is notified, and an approval
// request is also a notification with actions when the window cannot take focus).
//
// This file is web-safe: it holds the interface, the rate limit and the Linux logic over [SshNotificationsBus], an
// interface that the platform file implements with package:dbus. The platform split is in ssh_agent_notifier_io.dart
// (Linux, macOS, Windows) and ssh_agent_notifier_stub.dart (everything else, which does nothing).
//
// Nothing here logs notification text: it holds key titles and program names, and never secrets.
library;

import 'dart:async';

import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_notifier_text.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';

/// Shows the agent's notifications. Never throws: a platform without notifications answers nothing.
abstract interface class SshAgentNotifier {
  /// Shows that [notice]'s key was used. Nothing is answered.
  Future<void> notifyUse(SshAgentUseNotice notice);

  /// Shows an approval request with Approve and Deny actions. Completes with [SshApprovalDecision.allowOnce] or
  /// [SshApprovalDecision.deny] when the user picks one. Completes with null when the platform cannot show actions, when
  /// the notification is dismissed, or when [SshApprovalRequest.abandoned] completes (the notification is then closed).
  /// "Allow until the vault locks" is never offered here: a notification has no room to explain its scope.
  Future<SshApprovalDecision?> requestApprovalByNotification(SshApprovalRequest request);

  /// Closes what is shown and releases the platform connection. Safe to call more than once.
  void dispose();
}

/// Notifies nothing. Used where the platform has no notifications, and as the fallback when one cannot be created.
final class SshAgentNoopNotifier implements SshAgentNotifier {
  const SshAgentNoopNotifier();

  @override
  Future<void> notifyUse(SshAgentUseNotice notice) async {}

  @override
  Future<SshApprovalDecision?> requestApprovalByNotification(SshApprovalRequest request) async => null;

  @override
  void dispose() {}
}

/// Limits use notifications to one per (entry, program) per [window]. Later uses inside the window are dropped, not
/// queued: the first one already says which key and program.
final class SshAgentUseRateLimiter {
  SshAgentUseRateLimiter({this.window = const Duration(seconds: 10), DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// The minimum time between two notifications for the same (entry, program).
  final Duration window;
  final DateTime Function() _now;
  final Map<String, DateTime> _last = {};

  static const _pruneAt = 256;

  /// True when a notification for [entryUuid] and [programIdentity] may be shown now. Records it when true.
  bool allow(String entryUuid, String programIdentity) {
    final now = _now();
    final key = '$entryUuid\n$programIdentity';
    final last = _last[key];
    if (last != null && now.difference(last) < window) return false;
    _last[key] = now;
    if (_last.length > _pruneAt) {
      _last.removeWhere((_, time) => now.difference(time) >= window);
    }
    return true;
  }
}

// ---- Linux: org.freedesktop.Notifications -------------------------------------------------------------------------------

/// A signal from the notification server that the Linux notifier listens for.
sealed class SshNotificationEvent {
  const SshNotificationEvent(this.id);

  /// The notification the signal is about.
  final int id;
}

/// The user pressed an action button (`ActionInvoked`).
final class SshNotificationActionInvoked extends SshNotificationEvent {
  const SshNotificationActionInvoked(super.id, this.actionKey);

  final String actionKey;
}

/// The notification went away (`NotificationClosed`), whatever the reason.
final class SshNotificationClosed extends SshNotificationEvent {
  const SshNotificationClosed(super.id);
}

/// The calls the Linux notifier makes, and the signals it hears. [FreedesktopSshAgentNotifier] is tested with a fake of
/// this; the real one wraps package:dbus.
abstract interface class SshNotificationsBus {
  /// Shows a notification and completes with its id. Throws when there is no notification server.
  Future<int> notify({
    required String summary,
    required String body,
    required List<String> actions,
    required bool critical,
    required int expireMs,
  });

  /// Closes notification [id]. Closing one that is already gone is not an error.
  Future<void> close(int id);

  /// The action and close signals of the server.
  Stream<SshNotificationEvent> get events;

  /// Releases the connection.
  Future<void> dispose();
}

/// Notifications through the freedesktop notification service. Approval requests use the `approve` and `deny` actions;
/// the default action (a click on the body) is ignored, so a click only brings the window forward on its own.
/// The action keys the approval notification uses.
const String approveActionKey = 'approve';
const String denyActionKey = 'deny';

final class FreedesktopSshAgentNotifier implements SshAgentNotifier {
  FreedesktopSshAgentNotifier(this._bus) {
    _subscription = _bus.events.listen(_onEvent, onError: (Object _) => _logOnce('signal stream failed'));
  }

  final SshNotificationsBus _bus;
  late final StreamSubscription<SshNotificationEvent> _subscription;
  final Map<int, Completer<SshApprovalDecision?>> _approvals = {};
  bool _loggedFailure = false;
  bool _disposed = false;

  static const _expireNever = 0;
  static const _expireServerDefault = -1;

  @override
  Future<void> notifyUse(SshAgentUseNotice notice) async {
    if (_disposed) return;
    try {
      await _bus.notify(
        summary: useNotificationSummary(),
        body: useNotificationBody(notice),
        actions: const [],
        critical: false,
        expireMs: _expireServerDefault,
      );
    } on Object catch (error) {
      _logOnce(error.runtimeType.toString());
    }
  }

  @override
  Future<SshApprovalDecision?> requestApprovalByNotification(SshApprovalRequest request) async {
    if (_disposed) return null;
    final int id;
    try {
      id = await _bus.notify(
        summary: approvalNotificationSummary(),
        body: approvalNotificationBody(request),
        actions: [approveActionKey, approveNotificationLabel(), denyActionKey, denyNotificationLabel()],
        critical: true,
        expireMs: _expireNever,
      );
    } on Object catch (error) {
      _logOnce(error.runtimeType.toString());
      return null;
    }
    final completer = _approvals[id] = Completer<SshApprovalDecision?>();
    // Closed when the request is no longer waiting, however it ended. A notification already answered is not closed
    // again: its entry is gone by then.
    unawaited(
      request.abandoned.then((_) {
        if (_approvals.remove(id) != null) {
          completer.complete(null);
          unawaited(_closeQuietly(id));
        }
      }),
    );
    return completer.future;
  }

  void _onEvent(SshNotificationEvent event) {
    final completer = _approvals[event.id];
    if (completer == null) return;
    switch (event) {
      case SshNotificationActionInvoked(:final actionKey):
        final decision = switch (actionKey) {
          approveActionKey => SshApprovalDecision.allowOnce,
          denyActionKey => SshApprovalDecision.deny,
          _ => null,
        };
        if (decision == null) return;
        _approvals.remove(event.id);
        completer.complete(decision);
        unawaited(_closeQuietly(event.id));
      case SshNotificationClosed():
        _approvals.remove(event.id);
        if (!completer.isCompleted) completer.complete(null);
    }
  }

  Future<void> _closeQuietly(int id) async {
    try {
      await _bus.close(id);
    } on Object catch (error) {
      _logOnce(error.runtimeType.toString());
    }
  }

  void _logOnce(String reason) {
    if (_loggedFailure) return;
    _loggedFailure = true;
    l.i('ssh agent: desktop notifications unavailable ($reason)');
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final entry in _approvals.entries.toList()) {
      _approvals.remove(entry.key);
      if (!entry.value.isCompleted) entry.value.complete(null);
      unawaited(_closeQuietly(entry.key));
    }
    unawaited(_subscription.cancel());
    unawaited(_bus.dispose());
  }
}
