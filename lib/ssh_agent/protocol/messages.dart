// SSH agent message types and codecs (draft-miller-ssh-agent, RFC 9987 sections 5 and 8).
//
// Request bodies start with the message type byte. Parsing is strict: a message the protocol defines must have exactly
// the fields it lists, and any trailing bytes are an error. The one exception is the extension payload, which
// belongs to the extension and is returned whole for the extension's own parser.

import 'dart:convert';
import 'dart:typed_data';

import 'ssh_wire.dart';

// Response types.
const int sshAgentFailure = 5;
const int sshAgentSuccess = 6;
const int sshAgentIdentitiesAnswer = 12;
const int sshAgentSignResponse = 14;
const int sshAgentExtensionFailure = 28;
const int sshAgentExtensionResponse = 29;

// Request types.
const int sshAgentRequestIdentities = 11;
const int sshAgentSignRequest = 13;
const int sshAgentAddIdentity = 17;
const int sshAgentRemoveIdentity = 18;
const int sshAgentRemoveAllIdentities = 19;
const int sshAgentAddSmartcardKey = 20;
const int sshAgentRemoveSmartcardKey = 21;
const int sshAgentLock = 22;
const int sshAgentUnlock = 23;
const int sshAgentAddIdConstrained = 25;
const int sshAgentAddSmartcardKeyConstrained = 26;
const int sshAgentExtension = 27;

/// Signature flags for SIGN_REQUEST (RFC 9987 section 8.3). Flag 0x01 is reserved for historical use.
const int sshAgentRsaSha2_256Flag = 0x02;
const int sshAgentRsaSha2_512Flag = 0x04;

/// A key offered in an IDENTITIES_ANSWER.
class SshAgentIdentity {
  const SshAgentIdentity({required this.keyBlob, required this.comment});

  /// The public key blob (RFC 4253 section 6.6 format, or a certificate blob).
  final Uint8List keyBlob;

  /// Shown to the user by ssh clients. Encoded as UTF-8.
  final String comment;
}

/// A request from a client, after parsing.
sealed class SshAgentRequest {
  const SshAgentRequest();

  /// The message type byte of the request this was parsed from.
  int get type;
}

final class SshAgentRequestIdentities extends SshAgentRequest {
  const SshAgentRequestIdentities();

  @override
  int get type => sshAgentRequestIdentities;
}

final class SshAgentSignRequest extends SshAgentRequest {
  const SshAgentSignRequest({required this.keyBlob, required this.data, required this.flags});

  /// Public key blob of the key to sign with. A view over the frame: copy it to keep it past the frame.
  final Uint8List keyBlob;

  /// The data to sign. A view over the frame.
  final Uint8List data;

  /// Raw flags word. Unknown bits are left for the caller to reject.
  final int flags;

  @override
  int get type => sshAgentSignRequest;
}

/// An EXTENSION request. [payload] is everything after the extension name, for the extension's own parser.
final class SshAgentExtensionRequest extends SshAgentRequest {
  const SshAgentExtensionRequest({required this.name, required this.payload});

  final String name;
  final Uint8List payload;

  @override
  int get type => sshAgentExtension;
}

/// Any other message type, including the add, remove, smartcard, lock and unlock messages. The body is not parsed.
final class SshAgentUnsupportedRequest extends SshAgentRequest {
  const SshAgentUnsupportedRequest(this.type);

  @override
  final int type;
}

/// Parses one agent message body (the bytes of one frame, type byte first).
///
/// Throws [SshWireException] for an empty body, a truncated or over-long field, or trailing bytes.
SshAgentRequest parseSshAgentRequest(Uint8List body) {
  if (body.isEmpty) throw const SshWireException('empty agent message');
  final type = body[0];
  final reader = SshReader(body, start: 1);
  switch (type) {
    case sshAgentRequestIdentities:
      reader.expectEnd();
      return const SshAgentRequestIdentities();
    case sshAgentSignRequest:
      final keyBlob = reader.readString();
      final data = reader.readString();
      final flags = reader.readUint32();
      reader.expectEnd();
      return SshAgentSignRequest(keyBlob: keyBlob, data: data, flags: flags);
    case sshAgentExtension:
      final name = reader.readStringUtf8();
      final payload = reader.readRest();
      return SshAgentExtensionRequest(name: name, payload: payload);
    default:
      return SshAgentUnsupportedRequest(type);
  }
}

/// Encodes a REQUEST_IDENTITIES body.
Uint8List encodeIdentitiesRequest() => Uint8List.fromList(const [sshAgentRequestIdentities]);

/// Encodes a SIGN_REQUEST body.
Uint8List encodeSignRequest({required Uint8List keyBlob, required Uint8List data, required int flags}) {
  final writer = SshWriter()
    ..writeByte(sshAgentSignRequest)
    ..writeString(keyBlob)
    ..writeString(data)
    ..writeUint32(flags);
  return writer.toBytes();
}

/// Encodes an EXTENSION request body with [name] and the extension-specific [payload].
Uint8List encodeExtensionRequest(String name, [Uint8List? payload]) {
  final writer = SshWriter()
    ..writeByte(sshAgentExtension)
    ..writeStringUtf8(name);
  if (payload != null) writer.writeRaw(payload);
  return writer.toBytes();
}

/// Response bodies, to be wrapped with [encodeSshAgentFrame].
abstract final class SshAgentResponse {
  /// SSH_AGENT_FAILURE with an empty body. Used for every request the agent refuses or does not support.
  static Uint8List failure() => Uint8List.fromList(const [sshAgentFailure]);

  /// SSH_AGENT_SUCCESS with an empty body (for example the reply to session-bind).
  static Uint8List success() => Uint8List.fromList(const [sshAgentSuccess]);

  /// SSH_AGENT_EXTENSION_FAILURE: a recognised extension failed (RFC 9987 section 5.8).
  static Uint8List extensionFailure() => Uint8List.fromList(const [sshAgentExtensionFailure]);

  /// IDENTITIES_ANSWER: a uint32 count, then for each key a string key blob and a string comment.
  static Uint8List identitiesAnswer(List<SshAgentIdentity> identities) {
    final writer = SshWriter()
      ..writeByte(sshAgentIdentitiesAnswer)
      ..writeUint32(identities.length);
    for (final identity in identities) {
      writer
        ..writeString(identity.keyBlob)
        ..writeString(utf8.encode(identity.comment));
    }
    return writer.toBytes();
  }

  /// SIGN_RESPONSE with the signature blob (a string `algorithm`, `signature` pair, RFC 4253 section 6.6).
  static Uint8List signResponse(Uint8List signatureBlob) {
    final writer = SshWriter()
      ..writeByte(sshAgentSignResponse)
      ..writeString(signatureBlob);
    return writer.toBytes();
  }

  /// EXTENSION_RESPONSE: the type byte, then [payload] (extension-specific bytes, written as given).
  static Uint8List extensionResponse(Uint8List payload) {
    final out = Uint8List(1 + payload.length)..[0] = sshAgentExtensionResponse;
    out.setRange(1, out.length, payload);
    return out;
  }
}
