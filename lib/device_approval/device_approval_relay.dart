import 'package:keevault/device_approval/device_approval_crypto.dart';

/// Whether the build offers "Approve from your phone" at all. Off unless the build defines it.
const bool deviceApprovalBuildEnabled = bool.fromEnvironment('KEEVAULT_DEVICE_APPROVAL');

/// Failure of a device approval step. [code] is one of:
/// 'disabled', 'expired', 'denied', 'not-found', 'rate-limited', 'network', 'corrupt', 'wrong-user',
/// 'cancelled', 'conflict' (a second accept, or a step out of order), 'commitment-mismatch' (the revealed key is not
/// the one committed to), 'code-mismatch' (the typed code is wrong; the local code check, not the relay), 'error'.
class DeviceApprovalException implements Exception {
  final String code;

  DeviceApprovalException(this.code);

  @override
  String toString() => 'DeviceApprovalException($code)';
}

class CreatedApprovalRequest {
  final String requestId;
  final DateTime expiresAt;

  const CreatedApprovalRequest({required this.requestId, required this.expiresAt});
}

/// Requester view of a request. 'accepted' means an approver took it: [approverPublicKey] is set from then on.
enum ApprovalRequestState { pending, accepted, approved, denied, expired }

class ApprovalRequestStatus {
  final ApprovalRequestState state;

  /// Set when [state] is accepted or approved: the approver's static public key pubA.
  final List<int>? approverPublicKey;

  /// Only present when [state] is approved.
  final SealedApprovalPayload? sealed;

  const ApprovalRequestStatus(this.state, {this.approverPublicKey, this.sealed});
}

/// A request as an approver sees it in the list. No public key: that is revealed only after the approver accepts.
class PendingApprovalRequest {
  final String requestId;

  /// The requester's commitment (see [requesterCommitment]).
  final String commitment;
  final String deviceDescription;
  final DateTime createdAt;
  final DateTime expiresAt;

  const PendingApprovalRequest({
    required this.requestId,
    required this.commitment,
    required this.deviceDescription,
    required this.createdAt,
    required this.expiresAt,
  });
}

/// What the approver sees while it waits for the requester to reveal its key.
enum ApprovalRevealState { waiting, revealed, cancelled, expired }

class ApprovalRevealStatus {
  final ApprovalRevealState state;

  /// Set when [state] is revealed: the requester's public key pubR, to be checked against the commitment.
  final List<int>? requesterPublicKey;

  const ApprovalRevealStatus(this.state, {this.requesterPublicKey});
}

/// The relay run by the Kee Vault service. It sees only public keys, hashes and ciphertext.
/// See docs/device_approval_relay.md for the HTTP mapping.
abstract class DeviceApprovalRelay {
  bool get isEnabled;

  // Requester side: not authenticated with a token, because the requester is locked and may have no live tokens.

  /// Creates a request. Only the commitment to the requester's key is sent, not the key itself.
  Future<CreatedApprovalRequest> createRequest({
    required String emailHashed,
    required String commitment,
    required String pollTokenHash,
    required String deviceDescription,
  });

  Future<ApprovalRequestStatus> poll({required String requestId, required List<int> pollSecret});

  /// Reveals the requester's public key. Only valid once the request is accepted. The relay checks it against the
  /// commitment too (the approver checks it again).
  Future<void> reveal({
    required String requestId,
    required List<int> pollSecret,
    required List<int> requesterPublicKey,
  });

  Future<void> cancel({required String requestId, required List<int> pollSecret});

  // Approver side: authenticated with the signed-in account's access token. The implementation will take it
  // from the existing service layer later.

  Future<List<PendingApprovalRequest>> listPending({required String accessToken});

  /// Takes the request with the approver's static public key. Only one accept per request: a second one is 'conflict'.
  Future<void> accept({required String accessToken, required String requestId, required List<int> approverPublicKey});

  Future<ApprovalRevealStatus> pollAccepted({required String accessToken, required String requestId});

  Future<void> approve({required String accessToken, required String requestId, required SealedApprovalPayload sealed});

  Future<void> deny({required String accessToken, required String requestId});
}

/// Used when the build does not define KEEVAULT_DEVICE_APPROVAL. Every call fails with 'disabled'.
class DisabledDeviceApprovalRelay implements DeviceApprovalRelay {
  const DisabledDeviceApprovalRelay();

  @override
  bool get isEnabled => false;

  @override
  Future<CreatedApprovalRequest> createRequest({
    required String emailHashed,
    required String commitment,
    required String pollTokenHash,
    required String deviceDescription,
  }) => Future.error(DeviceApprovalException('disabled'));

  @override
  Future<ApprovalRequestStatus> poll({required String requestId, required List<int> pollSecret}) =>
      Future.error(DeviceApprovalException('disabled'));

  @override
  Future<void> reveal({
    required String requestId,
    required List<int> pollSecret,
    required List<int> requesterPublicKey,
  }) => Future.error(DeviceApprovalException('disabled'));

  @override
  Future<void> cancel({required String requestId, required List<int> pollSecret}) =>
      Future.error(DeviceApprovalException('disabled'));

  @override
  Future<List<PendingApprovalRequest>> listPending({required String accessToken}) =>
      Future.error(DeviceApprovalException('disabled'));

  @override
  Future<void> accept({required String accessToken, required String requestId, required List<int> approverPublicKey}) =>
      Future.error(DeviceApprovalException('disabled'));

  @override
  Future<ApprovalRevealStatus> pollAccepted({required String accessToken, required String requestId}) =>
      Future.error(DeviceApprovalException('disabled'));

  @override
  Future<void> approve({
    required String accessToken,
    required String requestId,
    required SealedApprovalPayload sealed,
  }) => Future.error(DeviceApprovalException('disabled'));

  @override
  Future<void> deny({required String accessToken, required String requestId}) =>
      Future.error(DeviceApprovalException('disabled'));
}
