// The two agent extensions Kee Vault answers: `query` and `session-bind@openssh.com` (RFC 9987 section 5.8.1 and
// PROTOCOL.agent). This file only parses and encodes. It does not verify the host signature; that is the policy layer's
// job (session_bind.dart).

import 'dart:typed_data';

import 'messages.dart';
import 'ssh_wire.dart';

/// Extension name for the query extension, which lists the extensions the agent supports.
const String sshAgentExtensionQuery = 'query';

/// Extension name for the OpenSSH session-bind extension.
const String sshAgentExtensionSessionBind = 'session-bind@openssh.com';

/// A parsed session-bind@openssh.com payload. Fields are as sent; nothing is verified here.
class SessionBindMessage {
  const SessionBindMessage({
    required this.hostKey,
    required this.sessionId,
    required this.signature,
    required this.isForwarding,
  });

  /// The server's host public key blob.
  final Uint8List hostKey;

  /// The session identifier the server signed (the exchange hash).
  final Uint8List sessionId;

  /// The server's signature blob over [sessionId].
  final Uint8List signature;

  /// True when the connection is forwarded from another host.
  final bool isForwarding;

  /// Parses the payload that follows the extension name: string hostkey, string session identifier,
  /// string signature, bool is_forwarding, and nothing after them.
  ///
  /// Throws [SshWireException] on malformed input.
  factory SessionBindMessage.parse(Uint8List payload) {
    final reader = SshReader(payload);
    final hostKey = reader.readString();
    final sessionId = reader.readString();
    final signature = reader.readString();
    final isForwarding = reader.readBool();
    reader.expectEnd();
    return SessionBindMessage(hostKey: hostKey, sessionId: sessionId, signature: signature, isForwarding: isForwarding);
  }

  /// The payload bytes for this message (the part after the extension name). Used by tests and clients.
  Uint8List encodePayload() {
    final writer = SshWriter()
      ..writeString(hostKey)
      ..writeString(sessionId)
      ..writeString(signature)
      ..writeBool(isForwarding);
    return writer.toBytes();
  }
}

/// The body of the reply to a `query` request: EXTENSION_RESPONSE, the string "query", then each supported extension
/// name as its own string. This follows RFC 9987 section 5.8.1. Whether OpenSSH's `ssh` accepts this exact layout is
/// still to be checked against a real agent (spike 0A).
Uint8List encodeQueryReply(List<String> supportedExtensions) {
  final writer = SshWriter()..writeStringUtf8(sshAgentExtensionQuery);
  for (final name in supportedExtensions) {
    writer.writeStringUtf8(name);
  }
  return SshAgentResponse.extensionResponse(writer.toBytes());
}
