// Per-connection record of session-bind@openssh.com messages, following OpenSSH's ssh-agent.c (process_ext_session_bind
// and the limits in identity_permitted). The host signature is verified here, before anything is recorded.
//
// Fail-closed: every rejected bind closes the connection (the caller must close it when addSessionBind returns
// SessionBindRejected). Plan section "Approvals": a malformed or unverifiable binding, including a host certificate
// this code cannot check, is never treated as local. A forwarded flag is sticky for the connection.
import 'dart:typed_data';

import 'package:keevault/ssh_agent/crypto/bytes.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/protocol/extensions.dart';

/// At most this many session bindings per connection (OpenSSH AGENT_MAX_SESSION_IDS).
const int sshSessionBindMaxBindings = 16;

/// A session identifier may be at most this many bytes (the limit this agent applies; OpenSSH has no byte limit).
const int sshSessionBindMaxSessionIdBytes = 128;

/// What a connection has been bound to.
enum ConnectionBindingState {
  /// No verified binding. This is "unknown", not "local": the client may be PuTTY, a client that never binds, or an
  /// old forwarding hop.
  unbound,

  /// The last hop is a direct (authentication) binding.
  local,

  /// Some hop on the connection was forwarded. Sticky: no later bind can clear it.
  forwarded,
}

/// One verified session binding.
final class SessionBinding {
  SessionBinding._({
    required this.hostKey,
    required this.hostKeyFingerprint,
    required this.sessionId,
    required this.isForwarding,
  });

  /// The plain host key blob, as verified.
  final Uint8List hostKey;

  /// `SHA256:...` fingerprint of [hostKey], for display and approval cache keys.
  final String hostKeyFingerprint;

  /// The session identifier the host key signed.
  final Uint8List sessionId;

  /// The `is_forwarding` flag of this bind.
  final bool isForwarding;
}

/// Outcome of [ConnectionBindings.addSessionBind].
sealed class SessionBindResult {
  const SessionBindResult();
}

final class SessionBindAccepted extends SessionBindResult {
  const SessionBindAccepted(this.binding);

  final SessionBinding binding;
}

/// The bind was refused. The connection must be closed. [reason] names the rule, never any key or session data.
final class SessionBindRejected extends SessionBindResult {
  const SessionBindRejected(this.reason);

  final String reason;
}

/// The bindings of one connection, plus the userauth state that ends binding.
///
/// Call [noteUserAuthRequest] for every userauth SIGN_REQUEST on the connection, whatever its outcome. A bind after that
/// is refused, as is a bind after a local (non-forwarded) bind, which OpenSSH also refuses.
final class ConnectionBindings {
  final List<SessionBinding> _bindings = [];
  bool _userAuthSeen = false;
  bool _forwardedSeen = false;
  String? _closeReason;

  /// The verified bindings in the order they were received.
  List<SessionBinding> get bindings => List.unmodifiable(_bindings);

  /// The current state, derived from the bindings.
  ConnectionBindingState get state {
    if (_bindings.isEmpty) return ConnectionBindingState.unbound;
    return _forwardedSeen ? ConnectionBindingState.forwarded : ConnectionBindingState.local;
  }

  /// The most recent binding, whose host key is the destination of the connection. Null when unbound.
  SessionBinding? get lastBinding => _bindings.isEmpty ? null : _bindings.last;

  /// True once any forwarded binding has been seen. Never becomes false again.
  bool get isForwarded => _forwardedSeen;

  /// Whether a userauth request has been seen on this connection.
  bool get userAuthSeen => _userAuthSeen;

  /// Non-null after a rejected bind. The caller must close the connection. Every later bind is refused too.
  String? get closeReason => _closeReason;

  /// Records that a userauth request reached the signing path on this connection.
  void noteUserAuthRequest() {
    _userAuthSeen = true;
  }

  /// Verifies and records a session-bind. The host signature is checked with [verifySshSignature] over the session id,
  /// so this is asynchronous. Every limit is checked again after the await, so two binds cannot race past them.
  Future<SessionBindResult> addSessionBind(SessionBindMessage message) async {
    final early = _refusal(message.sessionId);
    if (early != null) return _reject(early);

    final String? keyProblem = _hostKeyProblem(message.hostKey);
    if (keyProblem != null) return _reject(keyProblem);

    final verified = await verifySshSignature(message.hostKey, message.sessionId, message.signature);
    if (!verified) return _reject('host signature over the session id did not verify');

    final late = _refusal(message.sessionId);
    if (late != null) return _reject(late);

    final hostKey = Uint8List.fromList(message.hostKey);
    final binding = SessionBinding._(
      hostKey: hostKey,
      hostKeyFingerprint: SshPublicKey.parseBlob(hostKey).fingerprintSha256(),
      sessionId: Uint8List.fromList(message.sessionId),
      isForwarding: message.isForwarding,
    );
    _bindings.add(binding);
    if (message.isForwarding) _forwardedSeen = true;
    return SessionBindAccepted(binding);
  }

  /// Whether a userauth request is consistent with the last binding, when there is one. The session id must be the
  /// last bound one (OpenSSH requires this for destination-constrained keys), and a hostbound request must name the
  /// last bound host key. With no bindings there is nothing to contradict, so this is true.
  bool userAuthMatchesLastBinding(UserAuthPayload payload) {
    final last = lastBinding;
    if (last == null) return true;
    if (!bytesEqual(payload.sessionId, last.sessionId)) return false;
    final hostKey = payload.hostKey;
    if (hostKey != null && !bytesEqual(hostKey, last.hostKey)) return false;
    return true;
  }

  SessionBindRejected _reject(String reason) {
    _closeReason ??= reason;
    return SessionBindRejected(reason);
  }

  /// The rule that refuses a bind with this session id before any crypto, or null when the bind may proceed.
  String? _refusal(Uint8List sessionId) {
    if (_closeReason != null) return 'connection already closed';
    if (_userAuthSeen) return 'session bind after a userauth request';
    if (_bindings.length >= sshSessionBindMaxBindings) return 'too many session bindings';
    if (sessionId.isEmpty || sessionId.length > sshSessionBindMaxSessionIdBytes) {
      return 'session id length is outside the allowed range';
    }
    for (final existing in _bindings) {
      if (bytesEqual(existing.sessionId, sessionId)) return 'duplicate session id';
      if (!existing.isForwarding) return 'session bind after a local (authentication) bind';
    }
    return null;
  }
}

/// Returns a refusal for a host key that cannot be verified, or null. Only plain Ed25519, ECDSA and RSA keys pass.
String? _hostKeyProblem(Uint8List hostKeyBlob) {
  final SshPublicKey key;
  try {
    key = SshPublicKey.parseBlob(hostKeyBlob);
  } catch (_) {
    return 'host key is not a valid public key';
  }
  if (key is SshCertificate) return 'host certificates cannot be verified in session-bind';
  switch (key.type) {
    case SshKeyType.ed25519:
    case SshKeyType.ecdsaP256:
    case SshKeyType.ecdsaP384:
    case SshKeyType.ecdsaP521:
    case SshKeyType.rsa:
      return null;
    default:
      return 'host key type is not supported for session-bind';
  }
}
