import 'dart:async';

import 'package:flutter/services.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';
import 'package:material_ui/material_ui.dart';

/// Asks the user about one SSH key use (plan "Prompt content"). Deny is the default: it has the focus, and Escape, the
/// back button and a dismissal all deny. The dialog reports its answer through [onAnswer] exactly once, however it
/// closes, so the agent's request never waits on a dialog that has gone. It also closes by itself, with deny, when
/// [SshApprovalRequest.abandoned] completes (the request timed out, the vault locked, or the agent stopped).
class ApprovalDialog extends StatefulWidget {
  const ApprovalDialog({super.key, required this.request, required this.onAnswer, this.externalAnswer});

  final SshApprovalRequest request;

  /// Receives the decision. Called once.
  final void Function(SshApprovalDecision decision) onAnswer;

  /// Completes when the request was answered elsewhere (an approval notification). The dialog then closes with that
  /// decision, as if the user had chosen it.
  final Future<SshApprovalDecision>? externalAnswer;

  @override
  State<ApprovalDialog> createState() => _ApprovalDialogState();
}

class _ApprovalDialogState extends State<ApprovalDialog> {
  ModalRoute<Object?>? _route;
  bool _answered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  @override
  void initState() {
    super.initState();
    unawaited(widget.request.abandoned.then((_) => _answer(SshApprovalDecision.deny)));
    final external = widget.externalAnswer;
    if (external != null) {
      unawaited(external.then((decision) => _answer(decision)));
    }
  }

  @override
  void dispose() {
    // Closed without an answer (the route was removed some other way): the request is denied.
    if (!_answered) {
      _answered = true;
      widget.onAnswer(SshApprovalDecision.deny);
    }
    super.dispose();
  }

  void _answer(SshApprovalDecision decision) {
    if (_answered) return;
    _answered = true;
    widget.onAnswer(decision);
    final route = _route;
    if (!mounted || route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    // A pop completes the future that showed the dialog. A route that is not on top is removed instead.
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final request = widget.request;
    final warning = TextStyle(color: theme.colorScheme.error);
    final peer = request.peer;
    final program = peer.exePath;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _answer(SshApprovalDecision.deny);
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => _answer(SshApprovalDecision.deny)},
        child: AlertDialog(
          title: Text(str.sshAgentApprovalDialogTitle),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(str.sshAgentApprovalEntry(request.title), style: theme.textTheme.titleMedium),
                if (request.groupPath.isNotEmpty) Text(str.sshAgentApprovalGroup(request.groupPath)),
                const SizedBox(height: 8),
                Text(str.sshAgentApprovalKey(request.keyType.wireName, request.fingerprint)),
                const SizedBox(height: 8),
                if (program == null)
                  Text(str.sshAgentApprovalUnknownProgram)
                else if (peer.pid != null)
                  Text(str.sshAgentApprovalProgramWithPid(program, peer.pid!))
                else
                  Text(str.sshAgentApprovalProgram(program)),
                if (peer.parentChain.isNotEmpty) Text(str.sshAgentApprovalParents(peer.parentChain.join(', '))),
                if (!peer.verified) Text(str.sshAgentApprovalUnverified, style: warning),
                const SizedBox(height: 8),
                ..._payloadLines(str, request, warning),
              ],
            ),
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => _answer(SshApprovalDecision.deny),
              child: Text(str.sshAgentApprovalDeny),
            ),
            OutlinedButton(
              onPressed: () => _answer(SshApprovalDecision.allowOnce),
              child: Text(str.sshAgentApprovalAllowOnce),
            ),
            if (request.canRemember)
              FilledButton(
                onPressed: () => _answer(SshApprovalDecision.allowAndRemember),
                child: Text(str.sshAgentApprovalAllowRemember),
              ),
          ],
        ),
      ),
    );
  }

  /// What is being signed, and for whom.
  List<Widget> _payloadLines(S str, SshApprovalRequest request, TextStyle warning) {
    final lines = <Widget>[];
    switch (request.payloadKind) {
      case SshApprovalPayloadKind.userAuth:
        final user = request.user;
        if (user != null) lines.add(Text(str.sshAgentApprovalUserAuth(user)));
        final hostFingerprint = request.hostFingerprint;
        if (!request.forwarded && hostFingerprint != null) {
          lines.add(Text(str.sshAgentApprovalToHost(hostFingerprint)));
        }
      case SshApprovalPayloadKind.sshSig:
        final namespace = request.namespace ?? '';
        lines.add(Text(str.sshAgentApprovalSignNamespace(namespace)));
        if (namespace == 'git') lines.add(Text(str.sshAgentApprovalNamespaceGit));
        if (namespace == 'file') lines.add(Text(str.sshAgentApprovalNamespaceFile));
      case SshApprovalPayloadKind.other:
        lines.add(Text(str.sshAgentApprovalOtherPayload, style: warning));
    }
    if (request.forwarded) {
      final hostFingerprint = request.hostFingerprint;
      lines.add(
        Text(
          hostFingerprint == null
              ? str.sshAgentApprovalForwardedUnknownHost
              : str.sshAgentApprovalForwarded(hostFingerprint),
          style: warning,
        ),
      );
    }
    return lines;
  }
}
