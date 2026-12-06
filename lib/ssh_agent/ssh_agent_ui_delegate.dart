// What the SSH agent needs from the user interface (plan "Approvals" and "Prompt content"). The controller calls these;
// the UI implements them. Stage 2D builds the real dialog and banner. Until then the app uses [SshAgentNoopUiDelegate],
// which refuses every approval at once, so a request never waits for a dialog that cannot be shown.
//
// Nothing passed through here is logged by the agent: titles and group paths are user data.
library;

import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/app/key_registry.dart';
import 'package:keevault/ssh_agent/app/vault_port_adapter.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';

/// The user's answer to an approval prompt.
enum SshApprovalDecision {
  /// Refuse. The client gets FAILURE. The default for Escape and for a closed dialog.
  deny,

  /// Allow this one request only.
  allowOnce,

  /// Allow, and remember the approval until the vault locks (only when [SshApprovalRequest.canRemember] is true).
  allowAndRemember,
}

/// The kind of request being approved: an SSH login (`userauth`), an SSHSIG message, or anything else.
enum SshApprovalPayloadKind { userAuth, sshSig, other }

/// What a prompt is asking about. Every field is for display; none of it is logged by the agent.
final class SshApprovalRequest {
  const SshApprovalRequest({
    required this.entryUuid,
    required this.title,
    required this.groupPath,
    required this.fingerprint,
    required this.keyType,
    required this.payloadKind,
    required this.forwarded,
    required this.peer,
    required this.reasons,
    required this.canRemember,
    required this.abandoned,
    this.user,
    this.namespace,
    this.hostFingerprint,
  });

  /// The key's entry uuid (32 upper-case hex characters).
  final String entryUuid;

  /// The entry's title.
  final String title;

  /// The groups above the entry, root excluded, joined with `/`.
  final String groupPath;

  /// `SHA256:...` of the key.
  final String fingerprint;

  /// The key's type (certificates report the certificate type).
  final SshKeyType keyType;

  /// What is being signed.
  final SshApprovalPayloadKind payloadKind;

  /// The user name of an SSH login request, or null for other requests.
  final String? user;

  /// The SSHSIG namespace (for example `git`), or null for other requests.
  final String? namespace;

  /// True when the request came through a forwarding hop. Forwarded requests always prompt.
  final bool forwarded;

  /// The fingerprint of the last host the connection was bound to, when there is one. For a forwarded request this is
  /// the host the request came through.
  final String? hostFingerprint;

  /// Who is asking (executable, pid, parent chain). Each field may be missing; a prompt must read well without them.
  final SshPeerInfo peer;

  /// Why the prompt is needed.
  final List<ApprovalAskReason> reasons;

  /// Whether "allow and remember until lock" is offered. False for forwarded and unrecognised requests, and for keys
  /// that ask every time.
  final bool canRemember;

  /// Completes when the request is no longer waiting for an answer (timed out, the vault locked, the agent stopped, or
  /// an answer was given). A dialog must close when this completes.
  final Future<void> abandoned;
}

/// How a signature was authorised, for [SshAgentUseNotice].
enum SshAgentUseAuthorisation {
  /// The mode is neverAsk, or the key needed no prompt.
  unprompted,

  /// A remembered approval matched.
  remembered,

  /// The user approved this request.
  prompted,
}

/// One signature made with a vault key. Stage 4C shows it as a notification.
final class SshAgentUseNotice {
  const SshAgentUseNotice({
    required this.entryUuid,
    required this.title,
    required this.fingerprint,
    required this.payloadKind,
    required this.authorisation,
    required this.forwarded,
    this.peer,
    this.hostFingerprint,
  });

  final String entryUuid;
  final String title;
  final String fingerprint;
  final SshApprovalPayloadKind payloadKind;
  final SshAgentUseAuthorisation authorisation;
  final bool forwarded;

  /// Who used the key. Null when not known. The notification rate limit is per (entry, program identity).
  final SshPeerInfo? peer;

  /// The fingerprint of the host the request came through, when [forwarded].
  final String? hostFingerprint;
}

/// What the agent asks of the user interface.
abstract interface class SshAgentUiDelegate {
  /// Brings the app forward and shows the "the SSH agent wants a key, unlock Kee Vault" banner. Called when a request
  /// needs the vault while it is locked. The request waits for the unlock for a limited time.
  void requestUnlock();

  /// Brings the app forward.
  void focusApp();

  /// Opens the entry with [entryUuid] (32 upper-case hex characters) in the editor.
  void openEntry(String entryUuid);

  /// Asks the user about one request. The returned future completes with the answer, or with
  /// [SshApprovalDecision.deny] when the dialog is closed without one. The dialog must close when
  /// [SshApprovalRequest.abandoned] completes.
  Future<SshApprovalDecision> requestApproval(SshApprovalRequest request);

  /// The listening path is used by another agent (a live socket answers on it). Nothing was changed.
  void reportConflict(String path);

  /// The agent could not start for a reason other than a conflict. [status] says which; nothing about the cause is user
  /// data.
  void reportFailure(SshAgentListenerStartStatus status);

  /// A key cannot be used because its passphrase is missing or wrong. Reported once per entry and vault session.
  void reportKeyProblem(String entryUuid, SshKeyRegistryReason reason);

  /// A signature was made with a vault key. Stage 4C shows it; until then nothing happens.
  void notifyUse(SshAgentUseNotice notice);
}

/// Refuses every approval at once and does nothing else. Used until the real user interface is wired (stage 2D).
final class SshAgentNoopUiDelegate implements SshAgentUiDelegate {
  const SshAgentNoopUiDelegate();

  @override
  void requestUnlock() {}

  @override
  void focusApp() {}

  @override
  void openEntry(String entryUuid) {}

  @override
  Future<SshApprovalDecision> requestApproval(SshApprovalRequest request) =>
      Future<SshApprovalDecision>.value(SshApprovalDecision.deny);

  @override
  void reportConflict(String path) {}

  @override
  void reportFailure(SshAgentListenerStartStatus status) {}

  @override
  void reportKeyProblem(String entryUuid, SshKeyRegistryReason reason) {}

  @override
  void notifyUse(SshAgentUseNotice notice) {}
}

/// The [SshAgentUiActions] of the vault port, passed to the delegate.
final class SshAgentDelegateActions implements SshAgentUiActions {
  const SshAgentDelegateActions(this.delegate);

  final SshAgentUiDelegate delegate;

  @override
  void requestUnlock() => delegate.requestUnlock();

  @override
  void focusApp() => delegate.focusApp();

  @override
  void openEntry(String uuid) => delegate.openEntry(uuid);
}
