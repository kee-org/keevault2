// Approval decisions for one SIGN_REQUEST (plan section "Approvals" and decision D10).
//
// Order of checks, each one a refusal that cannot be overridden by a later one:
//   1. the payload kind against the key's use (SshKeyUse) and allowOther;
//   2. the userauth request against the bound session;
//   3. the key's destination constraints;
//   4. forwarded use: refused unless allowForwarded, and always asks (never remembered, never auto-approved);
//   5. unrecognised ("other") payloads: always ask, never remembered;
//   6. the effective approval mode: ask every time, neverAsk (allow), or rememberUntilLock (allow when the cache holds
//      this key, peer and scope, otherwise ask and offer to remember).
//
// The layer decides and remembers; it shows no prompt and sends no notification. The caller shows the prompt, calls
// [ApprovalCache.remember] with [ApprovalAsk.rememberKey] after an approval, and calls [ApprovalCache.clear] on lock.
import 'package:keevault/ssh_agent/agent/connection_context.dart' show kUnknownPeerIdentity;
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/policy/destination_constraints.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/policy/session_bind.dart';

/// The vault-wide (device or synced) approval default. Entries that say `inherit` take it.
///
/// Different from [SshApprovalMode] (per entry: inherit, ask, remember), because it also has the neverAsk choice, which
/// an entry cannot express.
enum SshApprovalDefault {
  /// Ask every time.
  askEveryTime('ask-every-time'),

  /// Ask once per key, peer and scope, then allow until the vault locks. The default.
  rememberUntilLock('remember-until-lock'),

  /// Allow without asking, except forwarded and unrecognised requests, which still ask. Clearly labelled in the UI,
  /// because then access is restricted only by the socket permissions.
  neverAsk('never-ask');

  const SshApprovalDefault(this.storageName);

  /// The stable name used when this value is stored.
  final String storageName;
}

/// Vault-wide approval inputs.
final class SshApprovalSettings {
  const SshApprovalSettings({this.defaultMode = SshApprovalDefault.rememberUntilLock, this.alwaysConfirm = false});

  /// The default for entries that say `inherit`.
  final SshApprovalDefault defaultMode;

  /// The "require confirmation for every key" vault setting. Forces ask-every-time for every key.
  final bool alwaysConfirm;
}

/// The key-specific inputs to a decision.
final class SshKeyApprovalInput {
  const SshKeyApprovalInput({
    required this.entryUuid,
    required this.keyFingerprint,
    required this.policy,
    this.keeAgentConfirm = false,
    this.destinationConstraints = const [],
  });

  /// The entry's UUID string.
  final String entryUuid;

  /// `SHA256:...` fingerprint of the key being asked for.
  final String keyFingerprint;

  /// Kee Vault's per-key policy (`KeeVault.SshAgent`).
  final KeeVaultSshPolicy policy;

  /// KeeAgent's "confirm" constraint for this key (`UseConfirmConstraintWhenAdding`). Forces ask-every-time.
  final bool keeAgentConfirm;

  /// KeeAgent's destination constraints. Pass the stored list; an empty list means no destination checks.
  final List<KeeAgentDestinationConstraint> destinationConstraints;
}

/// Where a request comes from, derived from the connection's bindings.
sealed class ApprovalScope {
  const ApprovalScope();

  /// The text used in cache keys and logs: `unknown`, `local:<hostfp>` or `forwarded:<hostfp>`.
  String get value;

  /// True for a forwarded scope.
  bool get isForwarded => false;
}

/// No verified binding: the request may come from PuTTY, a client that never binds, or an old hop.
final class ApprovalScopeUnknown extends ApprovalScope {
  const ApprovalScopeUnknown();

  @override
  String get value => 'unknown';
}

/// A direct (authentication) bind to the host with this fingerprint.
final class ApprovalScopeLocal extends ApprovalScope {
  const ApprovalScopeLocal(this.hostFingerprint);

  final String hostFingerprint;

  @override
  String get value => 'local:$hostFingerprint';
}

/// A connection that was forwarded; the host with this fingerprint is the last bound host. Never remembered.
final class ApprovalScopeForwarded extends ApprovalScope {
  const ApprovalScopeForwarded(this.hostFingerprint);

  final String hostFingerprint;

  @override
  String get value => 'forwarded:$hostFingerprint';

  @override
  bool get isForwarded => true;
}

/// The scope of a connection. The plan's bare `local` scope is not produced: a connection without a binding is
/// `unknown`, not local, so every local request carries the host fingerprint.
ApprovalScope approvalScopeFor(ConnectionBindings bindings) {
  final last = bindings.lastBinding;
  if (last == null) return const ApprovalScopeUnknown();
  if (bindings.isForwarded) return ApprovalScopeForwarded(last.hostKeyFingerprint);
  return ApprovalScopeLocal(last.hostKeyFingerprint);
}

/// Key of a remembered approval: (entry UUID, key fingerprint, peer identity, scope). Two keys are equal when all four
/// parts are equal; the separator never matters.
final class ApprovalCacheKey {
  const ApprovalCacheKey({
    required this.entryUuid,
    required this.keyFingerprint,
    required this.peerIdentity,
    required this.scope,
    required this.payloadKind,
  });

  final String entryUuid;
  final String keyFingerprint;

  /// What was approved: `userauth`, or `sshsig:<namespace>` (see [approvalKindFor]). Remembering a login therefore never
  /// approves a signature, and approving Git signing never approves signing in another namespace.
  final String payloadKind;

  /// The peer's identity as the transport reports it (PID plus start time where known, otherwise a placeholder).
  final String peerIdentity;
  final ApprovalScope scope;

  @override
  bool operator ==(Object other) =>
      other is ApprovalCacheKey &&
      other.entryUuid == entryUuid &&
      other.keyFingerprint == keyFingerprint &&
      other.peerIdentity == peerIdentity &&
      other.scope.value == scope.value &&
      other.payloadKind == payloadKind;

  @override
  int get hashCode => Object.hash(entryUuid, keyFingerprint, peerIdentity, scope.value, payloadKind);
}

/// The [ApprovalCacheKey.payloadKind] for [payload]. Other payloads are never remembered, so their kind is only
/// descriptive.
String approvalKindFor(SshSignPayload payload) => switch (payload) {
  UserAuthPayload() => 'userauth',
  SshSigPayload(:final namespace) => 'sshsig:$namespace',
  OtherPayload() => 'other',
};

/// Approvals remembered until the vault locks. Forwarded approvals are never stored.
final class ApprovalCache {
  final Set<ApprovalCacheKey> _approved = {};

  /// Number of remembered approvals.
  int get length => _approved.length;

  /// Whether [key] has been approved and remembered.
  bool contains(ApprovalCacheKey key) => _approved.contains(key);

  /// Remembers an approval. Returns false, storing nothing, for a forwarded scope or for a peer whose identity is unknown
  /// (no pid, start time or executable: a remembered approval must not outlive the process it was given to).
  bool remember(ApprovalCacheKey key) {
    if (key.scope.isForwarded || key.peerIdentity == kUnknownPeerIdentity) return false;
    _approved.add(key);
    return true;
  }

  /// Forgets everything. Called on every lock and on every closed edge that ends the vault session.
  void clear() => _approved.clear();
}

/// Why a request needs a prompt.
enum ApprovalAskReason {
  /// The mode is ask-every-time (from the entry, the vault default, or a confirm setting).
  askEveryTime,

  /// Remember-until-lock and no approval is cached for this key, peer and scope.
  notYetApproved,

  /// The request was forwarded. Forwarded requests always prompt.
  forwardedUse,

  /// The payload is neither userauth nor SSHSIG. Never auto-approved.
  unrecognisedRequest,

  /// The "require confirmation for every key" setting or KeeAgent's confirm constraint forces the prompt.
  confirmationRequired,
}

/// Why a request is allowed without a prompt.
enum ApprovalAllowReason {
  /// The mode is neverAsk.
  neverAsk,

  /// A remembered approval matches.
  remembered,
}

/// The decision for one request.
sealed class ApprovalDecision {
  const ApprovalDecision();
}

final class ApprovalAllow extends ApprovalDecision {
  const ApprovalAllow(this.reason);

  final ApprovalAllowReason reason;
}

final class ApprovalAsk extends ApprovalDecision {
  const ApprovalAsk({required this.reasons, required this.scope, this.rememberKey});

  final List<ApprovalAskReason> reasons;
  final ApprovalScope scope;

  /// Pass to [ApprovalCache.remember] if the user approves. Null when the approval must not be remembered (forwarded,
  /// unrecognised requests, and ask-every-time).
  final ApprovalCacheKey? rememberKey;
}

final class ApprovalDeny extends ApprovalDecision {
  const ApprovalDeny(this.reason);

  /// Names the rule that refused the request. Never contains key, session or payload data.
  final String reason;
}

/// The approval policy. Stateless apart from [settings]; the cache is passed in.
final class SshApprovalPolicy {
  const SshApprovalPolicy({this.settings = const SshApprovalSettings()});

  final SshApprovalSettings settings;

  /// The mode that applies to [key] after the always-confirm setting, KeeAgent's confirm constraint, the entry's own
  /// mode and the vault default, in that order of precedence.
  SshApprovalDefault effectiveMode(SshKeyApprovalInput key) {
    if (settings.alwaysConfirm || key.keeAgentConfirm) return SshApprovalDefault.askEveryTime;
    switch (key.policy.approval) {
      case SshApprovalMode.ask:
        return SshApprovalDefault.askEveryTime;
      case SshApprovalMode.remember:
        return SshApprovalDefault.rememberUntilLock;
      case SshApprovalMode.inherit:
        return settings.defaultMode;
    }
  }

  /// Decides one request. [peerIdentity] is the transport's identity string for the client (re-checked by the caller
  /// on each request). Records a userauth request on [bindings] before any check. Never throws.
  ApprovalDecision decide({
    required SshKeyApprovalInput key,
    required SshSignPayload payload,
    required ConnectionBindings bindings,
    required String peerIdentity,
    required ApprovalCache cache,
  }) {
    final policy = key.policy;
    final scope = approvalScopeFor(bindings);
    final cacheKey = ApprovalCacheKey(
      entryUuid: key.entryUuid,
      keyFingerprint: key.keyFingerprint,
      peerIdentity: peerIdentity,
      scope: scope,
      payloadKind: approvalKindFor(payload),
    );
    final confirmForced = settings.alwaysConfirm || key.keeAgentConfirm;

    // A userauth request ends binding on this connection, whatever the decision (see ConnectionBindings).
    if (payload is UserAuthPayload) bindings.noteUserAuthRequest();

    // 1. Kind and use.
    switch (payload) {
      case UserAuthPayload():
        if (policy.use == SshKeyUse.sign) {
          return const ApprovalDeny('key is restricted to signing and cannot authenticate');
        }
      case SshSigPayload():
        if (policy.use == SshKeyUse.auth) {
          return const ApprovalDeny('key is restricted to authentication and cannot sign');
        }
      case OtherPayload():
        if (!policy.allowOther) {
          return const ApprovalDeny('unrecognised requests are not allowed for this key');
        }
        if (policy.use != SshKeyUse.both) {
          return const ApprovalDeny('key use does not allow unrecognised requests');
        }
    }

    // 2. The userauth request must fit the bound session.
    if (payload is UserAuthPayload) {
      if (!bindings.userAuthMatchesLastBinding(payload)) {
        return const ApprovalDeny('user authentication does not match the bound session');
      }
    }

    // 3. Destination constraints.
    if (key.destinationConstraints.isNotEmpty) {
      final destination = checkDestinationForSign(
        constraints: key.destinationConstraints,
        bindings: bindings,
        payload: payload,
      );
      if (destination is DestinationDenied) return ApprovalDeny(destination.reason);
    }

    // 4. Forwarded use always asks, and is never remembered.
    if (bindings.isForwarded) {
      if (!policy.allowForwarded) {
        return const ApprovalDeny('forwarded use is not allowed for this key');
      }
      return ApprovalAsk(
        reasons: [ApprovalAskReason.forwardedUse, if (confirmForced) ApprovalAskReason.confirmationRequired],
        scope: scope,
      );
    }

    // 5. Unrecognised requests always ask, and are never remembered.
    if (payload is OtherPayload) {
      return ApprovalAsk(
        reasons: [ApprovalAskReason.unrecognisedRequest, if (confirmForced) ApprovalAskReason.confirmationRequired],
        scope: scope,
      );
    }

    // 6. Mode.
    switch (effectiveMode(key)) {
      case SshApprovalDefault.askEveryTime:
        return ApprovalAsk(
          reasons: [ApprovalAskReason.askEveryTime, if (confirmForced) ApprovalAskReason.confirmationRequired],
          scope: scope,
        );
      case SshApprovalDefault.neverAsk:
        return const ApprovalAllow(ApprovalAllowReason.neverAsk);
      case SshApprovalDefault.rememberUntilLock:
        if (cache.contains(cacheKey)) return const ApprovalAllow(ApprovalAllowReason.remembered);
        // An unidentifiable peer is asked every time: its approval is never remembered (see ApprovalCache.remember).
        final canRemember = peerIdentity != kUnknownPeerIdentity;
        return ApprovalAsk(
          reasons: [ApprovalAskReason.notYetApproved],
          scope: scope,
          rememberKey: canRemember ? cacheKey : null,
        );
    }
  }
}
