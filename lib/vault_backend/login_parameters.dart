import 'package:srp/types.dart';

class LoginParameters {
  Ephemeral clientEphemeral;
  String B;
  String authId;
  String nonce;

  /// Sent to the server in a loginFinish request. The server accepts each authId once only: it is revoked by a failed
  /// attempt and active after a successful one. Another attempt needs a new loginStart.
  bool used = false;

  LoginParameters({required this.clientEphemeral, required this.B, required this.authId, required this.nonce});
}
