import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/desktop/window_controller.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/ssh_agent/app/key_registry.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_notifier.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_settings.dart';
import 'package:keevault/ssh_agent/ssh_agent_controller.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/widgets/kee/kee_ui_delegate.dart';
import 'package:keevault/widgets/ssh_agent/approval_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// The user interface of the SSH agent (plan "Approvals", "Prompt content", "While locked"). The controller calls these
/// from whatever screen is showing, so they reach the app through [navigatorKey], as [KeeUiDelegate] does.
class SshAgentUiDelegateImpl implements SshAgentUiDelegate {
  SshAgentUiDelegateImpl({
    required this.navigatorKey,
    this.window,
    SshAgentNotifier? notifier,
    bool Function()? notifyUseEnabled,
    SshAgentUseRateLimiter? rateLimiter,
    bool? alwaysNotifyApprovals,
  }) : _notifier = notifier ?? const SshAgentNoopNotifier(),
       _notifyUseEnabled = notifyUseEnabled ?? _deviceNotifyUse,
       _rateLimiter = rateLimiter ?? SshAgentUseRateLimiter(),
       // Linux: the window may not be allowed to take focus (Wayland), so an approval always also notifies there
       _alwaysNotifyApprovals = alwaysNotifyApprovals ?? KeeVaultPlatform.isLinux,
       // Entries open as they do for Kee (the compact editor, or the wide layout's selection). One delegate serves both.
       _entries = KeeUiDelegate(navigatorKey: navigatorKey, window: window);

  static bool _deviceNotifyUse() => const FlutterSshAgentSettingsSource().notifyUse;

  final GlobalKey<NavigatorState> navigatorKey;

  /// The desktop window, brought to the front when the agent needs the user.
  final DesktopWindow? window;

  /// Shows the use and approval notifications. The owner disposes it.
  final SshAgentNotifier _notifier;
  final bool Function() _notifyUseEnabled;
  final SshAgentUseRateLimiter _rateLimiter;
  final bool _alwaysNotifyApprovals;

  final KeeUiDelegate _entries;

  ScaffoldMessengerState? _bannerMessenger;
  StreamSubscription<VaultState>? _unlockWatch;
  Timer? _unlockTimer;

  /// The context below the app's navigator and scaffold messenger, or null when there is no screen.
  BuildContext? get _context {
    final context = navigatorKey.currentState?.overlay?.context;
    return context != null && context.mounted ? context : null;
  }

  @override
  void requestUnlock() {
    final context = _context;
    if (context == null) return;
    unawaited(window?.focus());
    final vault = BlocProvider.of<VaultCubit>(context);
    if (vault.state is VaultLoaded || _unlockWatch != null) return;
    final str = S.of(context);
    final messenger = _bannerMessenger = ScaffoldMessenger.of(context);
    messenger.showMaterialBanner(
      MaterialBanner(
        content: Text(str.sshAgentUnlockBanner),
        actions: [TextButton(onPressed: _unlockFromBanner, child: Text(str.sshAgentUnlockAction.toUpperCase()))],
      ),
    );
    // The banner goes as soon as the vault is unlocked, however that happens, or when the request has given up.
    _unlockWatch = vault.stream.listen((state) {
      if (state is VaultLoaded) _hideUnlockBanner();
    });
    _unlockTimer = Timer(sshAgentUnlockTimeout, _hideUnlockBanner);
  }

  /// Shows the unlock screen (the first route, which is what the app shows while locked) and removes the banner.
  void _unlockFromBanner() {
    _hideUnlockBanner();
    final navigator = navigatorKey.currentState;
    if (navigator != null) navigator.popUntil((route) => route.isFirst);
    unawaited(window?.focus());
  }

  void _hideUnlockBanner() {
    _unlockTimer?.cancel();
    _unlockTimer = null;
    unawaited(_unlockWatch?.cancel());
    _unlockWatch = null;
    _bannerMessenger?.hideCurrentMaterialBanner();
    _bannerMessenger = null;
  }

  @override
  void focusApp() => unawaited(window?.focus());

  @override
  void openEntry(String entryUuid) {
    final context = _context;
    if (context == null) return;
    final entry = BlocProvider.of<VaultCubit>(context).findEntryByUuid(entryUuid);
    if (entry == null) return;
    _entries.openEntry(entry);
  }

  /// Shows the approval dialog and, when the window is not focused (or always on Linux), an approval notification with
  /// Approve and Deny. Whichever answers first wins: the dialog is closed with a notification's answer, and the
  /// notification is closed (by the notifier, through [SshApprovalRequest.abandoned]) when the dialog answers.
  @override
  Future<SshApprovalDecision> requestApproval(SshApprovalRequest request) {
    final context = _context;
    if (context == null) {
      // No screen to show a dialog on: only a notification can answer, and without one the request is denied.
      return _notifier.requestApprovalByNotification(request).then((d) => _usableNotificationAnswer(d));
    }
    final answer = Completer<SshApprovalDecision>();
    // Completes the dialog's own answer when a notification answers first
    final notificationAnswer = Completer<SshApprovalDecision>();
    void settle(SshApprovalDecision decision) {
      if (!answer.isCompleted) answer.complete(decision);
    }

    // Asked before the window is brought forward, so the check says whether the user had it
    final focused = window?.isFocused() ?? Future<bool>.value(false);
    // The prompt needs the user, so the window comes forward first
    unawaited(window?.focus());
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ApprovalDialog(request: request, externalAnswer: notificationAnswer.future, onAnswer: settle),
      ),
    );
    unawaited(_raiseApprovalNotification(request, focused, answer, notificationAnswer, settle));
    return answer.future;
  }

  Future<void> _raiseApprovalNotification(
    SshApprovalRequest request,
    Future<bool> focused,
    Completer<SshApprovalDecision> answer,
    Completer<SshApprovalDecision> notificationAnswer,
    void Function(SshApprovalDecision) settle,
  ) async {
    try {
      final isFocused = await focused;
      if (answer.isCompleted || (isFocused && !_alwaysNotifyApprovals)) return;
      // Null means the notification gave no answer (unsupported, dismissed, or the request ended): the dialog stays the
      // only way to answer, so nothing is settled here.
      final given = await _notifier.requestApprovalByNotification(request);
      if (given == null || answer.isCompleted) return;
      final decision = _usableNotificationAnswer(given);
      settle(decision);
      // Closes the dialog with the notification's answer
      if (!notificationAnswer.isCompleted) notificationAnswer.complete(decision);
    } on Object {
      // A notification that fails leaves the dialog to answer
    }
  }

  /// A notification offers Approve once and Deny only. A remember answer cannot come from it, so it is an approval once.
  static SshApprovalDecision _usableNotificationAnswer(SshApprovalDecision? decision) => switch (decision) {
    SshApprovalDecision.allowOnce || SshApprovalDecision.allowAndRemember => SshApprovalDecision.allowOnce,
    _ => SshApprovalDecision.deny,
  };

  @override
  void reportConflict(String path) {
    final context = _context;
    if (context == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.of(context).sshAgentConflictBody(path)), duration: const Duration(seconds: 12)),
    );
  }

  @override
  void reportFailure(SshAgentListenerStartStatus status) {
    final context = _context;
    if (context == null) return;
    final str = S.of(context);
    final message = switch (status) {
      // A conflict is reported by reportConflict; a started listener has nothing to report
      SshAgentListenerStartStatus.started || SshAgentListenerStartStatus.conflict => null,
      SshAgentListenerStartStatus.notASocket => str.sshAgentStatusNotASocket,
      SshAgentListenerStartStatus.pathTooLong => str.sshAgentStatusPathTooLong,
      SshAgentListenerStartStatus.unsupported => str.sshAgentStatusUnsupported,
      SshAgentListenerStartStatus.failed => str.sshAgentStatusFailed,
    };
    if (message == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 8)));
  }

  @override
  void reportKeyProblem(String entryUuid, SshKeyRegistryReason reason) {
    final context = _context;
    if (context == null) return;
    final entry = BlocProvider.of<VaultCubit>(context).findEntryByUuid(entryUuid);
    if (entry == null) return;
    final str = S.of(context);
    final message = switch (reason) {
      SshKeyRegistryReason.needsPassphrase => str.sshAgentKeyNeedsPassphrase(entry.label),
      SshKeyRegistryReason.wrongPassphrase => str.sshAgentKeyWrongPassphrase(entry.label),
      _ => null,
    };
    if (message == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 8)));
  }

  /// Shows a use notification unless the device setting is off or the same key was used by the same program within the
  /// rate limit window (see [SshAgentUseRateLimiter]). Notifications never block the signature.
  @override
  void notifyUse(SshAgentUseNotice notice) {
    if (!_notifyUseEnabled()) return;
    final program = notice.peer?.programIdentity ?? kUnknownPeerIdentity;
    if (!_rateLimiter.allow(notice.entryUuid, program)) return;
    unawaited(_notifier.notifyUse(notice));
  }
}
