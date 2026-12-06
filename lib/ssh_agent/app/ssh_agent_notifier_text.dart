// The words of the SSH agent's desktop notifications. They come from CurrentStrings (the notifier has no BuildContext).
// Titles and program names are user data and are shown as they are; nothing here holds a secret.
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';
import 'package:path/path.dart' as p;

String useNotificationSummary() => CurrentStrings.current.sshAgentNotifyUseSummary;

String useNotificationBody(SshAgentUseNotice notice) {
  final str = CurrentStrings.current;
  final lines = <String>[
    str.sshAgentNotifyUseBody(notice.title, _program(str, notice.peer)),
    if (notice.forwarded) _forwarded(str, notice.hostFingerprint),
  ];
  return lines.join('\n');
}

String approvalNotificationSummary() => CurrentStrings.current.sshAgentNotifyApprovalSummary;

String approvalNotificationBody(SshApprovalRequest request) {
  final str = CurrentStrings.current;
  final lines = <String>[
    str.sshAgentNotifyApprovalBody(request.title, _program(str, request.peer), _kind(str, request)),
    if (request.forwarded) _forwarded(str, request.hostFingerprint),
    str.sshAgentNotifyRememberNote,
  ];
  return lines.join('\n');
}

String approveNotificationLabel() => CurrentStrings.current.sshAgentNotifyApprove;

String denyNotificationLabel() => CurrentStrings.current.sshAgentNotifyDeny;

String _program(S str, SshPeerInfo? peer) {
  final exe = peer?.exePath;
  if (exe == null || exe.isEmpty) return str.sshAgentNotifyUnknownProgram;
  final name = p.basename(exe);
  return (peer?.verified ?? false) ? name : str.sshAgentNotifyUnverifiedProgram(name);
}

String _forwarded(S str, String? hostFingerprint) =>
    hostFingerprint == null ? str.sshAgentNotifyForwardedUnknown : str.sshAgentNotifyForwarded(hostFingerprint);

String _kind(S str, SshApprovalRequest request) => switch (request.payloadKind) {
  SshApprovalPayloadKind.userAuth =>
    request.user == null ? str.sshAgentNotifyKindUserAuthNoUser : str.sshAgentNotifyKindUserAuth(request.user!),
  SshApprovalPayloadKind.sshSig => str.sshAgentNotifyKindSshSig(request.namespace ?? ''),
  SshApprovalPayloadKind.other => str.sshAgentNotifyKindOther,
};
