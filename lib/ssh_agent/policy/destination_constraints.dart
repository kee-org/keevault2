// KeeAgent's destination constraints, enforced by Kee Vault because Kee Vault is the agent. Follows OpenSSH's ssh-agent.c:
// match_key_hop, permitted_by_dest_constraints and identity_permitted, simplified as the plan describes (see the
// comments on each function for what is kept and what is not).
//
// HostKey text (KeeAgentHostKey.hostKey) accepts two forms:
//   * an OpenSSH public key line, `<type> <base64> [comment]`, compared by key blob. This is what KeeAgent writes and
//     reads (`SshPublicKey.Parse(k.HostKey)` in KeeAgent/UI/HostKeysDialog.cs and ExtensionMethods.cs);
//   * a `SHA256:<base64>` fingerprint as printed by ssh-keygen, compared with the host key's fingerprint. KeeAgent
//     itself rejects this form, so it only appears if a user typed it in another client; accepting it is harmless.
// Anything else never matches (fail closed). CA entries (IsCA) never match: a host key that is a CA can only vouch for
// host certificates, and session-bind refuses host certificates, so a CA entry can never be satisfied.
import 'dart:typed_data';

import 'package:keevault/ssh_agent/crypto/bytes.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/policy/session_bind.dart';

/// Result of a destination check. [DestinationDenied.reason] names the rule, never key material.
sealed class DestinationDecision {
  const DestinationDecision();
}

final class DestinationAllowed extends DestinationDecision {
  const DestinationAllowed();
}

final class DestinationDenied extends DestinationDecision {
  const DestinationDenied(this.reason);

  final String reason;
}

/// Decides whether a key with [constraints] may sign [payload] on [bindings].
///
/// Follows OpenSSH's sign path (process_sign_request2 and identity_permitted):
/// - no constraints: allowed (the function returns at once);
/// - an unbound connection is refused, and so is any payload that is not SSH userauth (OpenSSH refuses unidentified
///   signatures for constrained keys);
/// - each hop must be permitted by some constraint: hop 0 from the origin (the constraint has no FromHost and no
///   FromHostKeys), hop n from the key of hop n-1 (FromHostKeys), always to the key of hop n (ToHostKeys);
/// - the user (ToUser, a glob as OpenSSH's match_pattern) is checked at the final hop only;
/// - the final hop must not be a forwarding bind when signing userauth, and every earlier hop must be a forwarding bind.
DestinationDecision checkDestinationForSign({
  required List<KeeAgentDestinationConstraint> constraints,
  required ConnectionBindings bindings,
  required SshSignPayload payload,
}) {
  if (constraints.isEmpty) return const DestinationAllowed();
  final hops = bindings.bindings;
  if (hops.isEmpty) return const DestinationDenied('destination-constrained key on an unbound connection');
  if (payload is! UserAuthPayload) {
    return const DestinationDenied('destination-constrained key used for a request that is not user authentication');
  }
  return _walkHops(constraints, hops, user: payload.user);
}

/// Whether a destination-constrained key may be listed on [bindings] (OpenSSH identity_permitted with no user).
///
/// An unbound connection lists everything, as OpenSSH does (it is "local use"); signing is refused separately. On a
/// forwarded last hop the key is listed only if some constraint permits it to be used beyond that host.
bool constraintsPermitListing({
  required List<KeeAgentDestinationConstraint> constraints,
  required ConnectionBindings bindings,
}) {
  if (constraints.isEmpty) return true;
  final hops = bindings.bindings;
  if (hops.isEmpty) return true;
  if (_walkHops(constraints, hops, user: null) is! DestinationAllowed) return false;
  final last = hops.last;
  if (last.isForwarding) {
    return constraints.any((c) => _fromMatches(c, last.hostKey, isFirstHop: false));
  }
  return true;
}

/// Walks the hop chain as identity_permitted does.
DestinationDecision _walkHops(
  List<KeeAgentDestinationConstraint> constraints,
  List<SessionBinding> hops, {
  required String? user,
}) {
  Uint8List? fromKey;
  for (var i = 0; i < hops.length; i++) {
    final hop = hops[i];
    final isLast = i == hops.length - 1;
    if (isLast) {
      if (hop.isForwarding && user != null) {
        return const DestinationDenied('signing on a forwarded hop is not permitted for this key');
      }
    } else if (!hop.isForwarding) {
      return const DestinationDenied('forwarding through a signing bind is not permitted for this key');
    }
    final testUser = isLast ? user : null;
    final permitted = constraints.any(
      (c) =>
          _fromMatches(c, fromKey, isFirstHop: fromKey == null) &&
          _toMatches(c, hop.hostKey) &&
          _userMatches(c, testUser),
    );
    if (!permitted) {
      return DestinationDenied(
        isLast
            ? 'no destination constraint permits this key for the destination'
            : 'no destination constraint permits this key for hop ${i + 1}',
      );
    }
    fromKey = hop.hostKey;
  }
  return const DestinationAllowed();
}

/// Origin hop: the constraint must have no FromHost and no FromHostKeys (OpenSSH: `d->from.hostname != NULL ||
/// d->from.nkeys != 0` skips it). Later hops: one of the FromHostKeys must be [fromKey].
bool _fromMatches(KeeAgentDestinationConstraint c, Uint8List? fromKey, {required bool isFirstHop}) {
  if (isFirstHop) {
    return _isEmpty(c.fromHost) && c.fromHostKeys.isEmpty;
  }
  return _anyKeyMatches(c.fromHostKeys, fromKey!);
}

/// ToHostKeys must contain the hop key. An empty list never matches, as in OpenSSH's match_key_hop.
bool _toMatches(KeeAgentDestinationConstraint c, Uint8List hopKey) => _anyKeyMatches(c.toHostKeys, hopKey);

/// ToUser null or empty means any user. With no user (listing, or a non-final hop) there is nothing to test.
bool _userMatches(KeeAgentDestinationConstraint c, String? user) {
  final pattern = c.toUser;
  if (_isEmpty(pattern) || user == null) return true;
  return sshPatternMatches(pattern!, user);
}

bool _isEmpty(String? value) => value == null || value.trim().isEmpty;

/// Whether any of [keys] matches [keyBlob] (a plain host key, as every session-bind host key is).
bool _anyKeyMatches(List<KeeAgentHostKey> keys, Uint8List keyBlob) {
  for (final spec in keys) {
    if (spec.isCA) continue;
    final parsed = _parseHostKeySpec(spec.hostKey);
    if (parsed == null) continue;
    if (parsed.blob != null) {
      if (bytesEqual(parsed.blob!, keyBlob)) return true;
    } else if (parsed.fingerprint == _fingerprintOf(keyBlob)) {
      return true;
    }
  }
  return false;
}

/// A parsed HostKey entry: either a key blob or a SHA256 fingerprint.
final class _HostKeySpec {
  const _HostKeySpec.blob(Uint8List this.blob) : fingerprint = null;
  const _HostKeySpec.fingerprint(String this.fingerprint) : blob = null;

  final Uint8List? blob;
  final String? fingerprint;
}

_HostKeySpec? _parseHostKeySpec(String text) {
  final trimmed = text.trim();
  if (trimmed.startsWith('SHA256:')) {
    return trimmed.length > 'SHA256:'.length ? _HostKeySpec.fingerprint(trimmed) : null;
  }
  try {
    final key = SshPublicKey.parseAuthorizedKeysLine(trimmed);
    // A certificate line never matches: it is not the plain host key a binding carries.
    if (key is SshCertificate) return null;
    return _HostKeySpec.blob(Uint8List.fromList(key.blob));
  } catch (_) {
    return null;
  }
}

String _fingerprintOf(Uint8List blob) => SshPublicKey.parseBlob(blob).fingerprintSha256();

/// OpenSSH's match_pattern: `*` matches any run of characters, `?` one character, everything else literally. Case
/// sensitive.
bool sshPatternMatches(String pattern, String text) {
  var p = 0;
  var t = 0;
  int? starP;
  int? starT;
  while (t < text.length) {
    if (p < pattern.length && (pattern[p] == '?' || pattern[p] == text[t])) {
      p++;
      t++;
    } else if (p < pattern.length && pattern[p] == '*') {
      starP = p++;
      starT = t;
    } else if (starP != null) {
      p = starP + 1;
      starT = starT! + 1;
      t = starT;
    } else {
      return false;
    }
  }
  while (p < pattern.length && pattern[p] == '*') {
    p++;
  }
  return p == pattern.length;
}
