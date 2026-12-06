// The boundary between the protocol session and whatever decides and signs (the controller, in stage 2C). The session
// never sees keys or vault objects; it only passes requests in and frames back out.
import 'dart:typed_data';

import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';

/// Answers the requests a session cannot answer itself. Calls for one connection never overlap: the session waits for
/// each reply before it asks for the next request.
abstract interface class SshAgentRequestHandler {
  /// The keys to list for this connection, in the order they should be shown.
  Future<List<SshAgentIdentity>> identities(SshAgentConnectionContext ctx);

  /// The signature blob for [request], or null to refuse (the client gets FAILURE). [payload] is what the request was
  /// classified as. The session has already checked the flags and the session binding. Throwing is the same as
  /// returning null.
  Future<Uint8List?> sign(SshAgentConnectionContext ctx, SshAgentSignRequest request, SshSignPayload payload);
}
