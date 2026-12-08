import 'package:crypto/crypto.dart' as crypto;
import 'package:keevault/device_approval/device_approval_crypto.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';

class _FakeRequest {
  final String emailHashed;
  final String commitment;
  final String pollTokenHash;
  final String deviceDescription;
  final DateTime createdAt;
  final DateTime expiresAt;
  ApprovalRequestState state = ApprovalRequestState.pending;
  List<int>? approverPublicKey;
  List<int>? requesterPublicKey;
  SealedApprovalPayload? sealed;
  bool cancelled = false;

  _FakeRequest({
    required this.emailHashed,
    required this.commitment,
    required this.pollTokenHash,
    required this.deviceDescription,
    required this.createdAt,
    required this.expiresAt,
  });
}

/// In-memory stand-in for the Kee Vault relay, following the v2 rules: one accept per request, the requester key is
/// revealed only after accept, and requests expire by [clock]. The hooks let a test play a malicious relay.
class FakeDeviceApprovalRelay implements DeviceApprovalRelay {
  final DateTime Function() clock;
  final Duration ttl;

  /// Access token to the account's emailHashed, which is how the fake scopes the approver calls.
  final Map<String, String> accountByToken;

  /// Rewrites the requester key the relay stores at reveal time (a relay substituting the requester's key).
  List<int> Function(List<int> requesterPublicKey)? onReveal;

  /// Rewrites the approver key the relay shows the requester when it polls (a relay substituting the approver's key).
  List<int> Function(List<int> approverPublicKey)? onPollApproverKey;

  final Map<String, _FakeRequest> _requests = {};
  final List<String> cancelledRequestIds = [];
  int _networkFailures = 0;
  int _counter = 0;

  FakeDeviceApprovalRelay({required this.clock, this.ttl = const Duration(minutes: 2), this.accountByToken = const {}});

  @override
  bool get isEnabled => true;

  /// The next [count] requester polls fail with 'network'.
  void failNextPolls(int count) => _networkFailures = count;

  /// The state as the relay holds it (no expiry applied).
  ApprovalRequestState stateOf(String requestId) => _requests[requestId]!.state;

  bool isSealedFor(String requestId) => _requests[requestId]!.sealed != null;

  List<String> get requestIds => _requests.keys.toList();

  @override
  Future<CreatedApprovalRequest> createRequest({
    required String emailHashed,
    required String commitment,
    required String pollTokenHash,
    required String deviceDescription,
  }) async {
    final now = clock();
    final requestId = 'req-${++_counter}';
    final expiresAt = now.add(ttl);
    _requests[requestId] = _FakeRequest(
      emailHashed: emailHashed,
      commitment: commitment,
      pollTokenHash: pollTokenHash,
      deviceDescription: deviceDescription,
      createdAt: now,
      expiresAt: expiresAt,
    );
    return CreatedApprovalRequest(requestId: requestId, expiresAt: expiresAt);
  }

  _FakeRequest _authenticated(String requestId, List<int> pollSecret) {
    final request = _requests[requestId];
    if (request == null) {
      throw DeviceApprovalException('not-found');
    }
    final hash = approvalBase64Url(crypto.sha256.convert(pollSecret).bytes);
    if (hash != request.pollTokenHash) {
      throw DeviceApprovalException('not-found');
    }
    return request;
  }

  /// Moves a request to expired once its time has passed, unless it has already been answered.
  void _applyExpiry(_FakeRequest request) {
    final open = request.state == ApprovalRequestState.pending || request.state == ApprovalRequestState.accepted;
    if (open && !clock().isBefore(request.expiresAt)) {
      request.state = ApprovalRequestState.expired;
    }
  }

  @override
  Future<ApprovalRequestStatus> poll({required String requestId, required List<int> pollSecret}) async {
    final request = _authenticated(requestId, pollSecret);
    if (_networkFailures > 0) {
      _networkFailures--;
      throw DeviceApprovalException('network');
    }
    if (request.cancelled) {
      return const ApprovalRequestStatus(ApprovalRequestState.expired);
    }
    _applyExpiry(request);
    switch (request.state) {
      case ApprovalRequestState.pending:
        return const ApprovalRequestStatus(ApprovalRequestState.pending);
      case ApprovalRequestState.accepted:
        var pubA = request.approverPublicKey!;
        if (onPollApproverKey != null) {
          pubA = onPollApproverKey!(pubA);
        }
        return ApprovalRequestStatus(ApprovalRequestState.accepted, approverPublicKey: pubA);
      case ApprovalRequestState.approved:
        return ApprovalRequestStatus(
          ApprovalRequestState.approved,
          approverPublicKey: request.approverPublicKey,
          sealed: request.sealed,
        );
      case ApprovalRequestState.denied:
        return const ApprovalRequestStatus(ApprovalRequestState.denied);
      case ApprovalRequestState.expired:
        return const ApprovalRequestStatus(ApprovalRequestState.expired);
    }
  }

  @override
  Future<void> reveal({
    required String requestId,
    required List<int> pollSecret,
    required List<int> requesterPublicKey,
  }) async {
    final request = _authenticated(requestId, pollSecret);
    _applyExpiry(request);
    if (request.state == ApprovalRequestState.expired) {
      throw DeviceApprovalException('expired');
    }
    if (request.state != ApprovalRequestState.accepted || request.requesterPublicKey != null) {
      throw DeviceApprovalException('conflict');
    }
    var stored = requesterPublicKey;
    if (onReveal != null) {
      stored = onReveal!(stored);
    }
    request.requesterPublicKey = stored;
  }

  @override
  Future<void> cancel({required String requestId, required List<int> pollSecret}) async {
    final request = _authenticated(requestId, pollSecret);
    request.cancelled = true;
    cancelledRequestIds.add(requestId);
  }

  _FakeRequest _forAccount(String accessToken, String requestId) {
    final account = accountByToken[accessToken];
    final request = _requests[requestId];
    if (account == null || request == null || request.emailHashed != account) {
      throw DeviceApprovalException('not-found');
    }
    return request;
  }

  @override
  Future<List<PendingApprovalRequest>> listPending({required String accessToken}) async {
    final account = accountByToken[accessToken];
    if (account == null) {
      throw DeviceApprovalException('error');
    }
    final now = clock();
    return [
      for (final entry in _requests.entries)
        if (entry.value.emailHashed == account &&
            entry.value.state == ApprovalRequestState.pending &&
            !entry.value.cancelled &&
            now.isBefore(entry.value.expiresAt))
          PendingApprovalRequest(
            requestId: entry.key,
            commitment: entry.value.commitment,
            deviceDescription: entry.value.deviceDescription,
            createdAt: entry.value.createdAt,
            expiresAt: entry.value.expiresAt,
          ),
    ];
  }

  @override
  Future<void> accept({
    required String accessToken,
    required String requestId,
    required List<int> approverPublicKey,
  }) async {
    final request = _forAccount(accessToken, requestId);
    _applyExpiry(request);
    if (request.state == ApprovalRequestState.expired || request.cancelled) {
      throw DeviceApprovalException('expired');
    }
    if (request.state != ApprovalRequestState.pending) {
      throw DeviceApprovalException('conflict');
    }
    request.state = ApprovalRequestState.accepted;
    request.approverPublicKey = approverPublicKey;
  }

  @override
  Future<ApprovalRevealStatus> pollAccepted({required String accessToken, required String requestId}) async {
    final request = _forAccount(accessToken, requestId);
    if (request.cancelled) {
      return const ApprovalRevealStatus(ApprovalRevealState.cancelled);
    }
    _applyExpiry(request);
    if (request.state == ApprovalRequestState.expired) {
      return const ApprovalRevealStatus(ApprovalRevealState.expired);
    }
    final revealed = request.requesterPublicKey;
    if (revealed == null) {
      return const ApprovalRevealStatus(ApprovalRevealState.waiting);
    }
    return ApprovalRevealStatus(ApprovalRevealState.revealed, requesterPublicKey: revealed);
  }

  @override
  Future<void> approve({
    required String accessToken,
    required String requestId,
    required SealedApprovalPayload sealed,
  }) async {
    final request = _forAccount(accessToken, requestId);
    _applyExpiry(request);
    if (request.state == ApprovalRequestState.expired || request.cancelled) {
      throw DeviceApprovalException('expired');
    }
    if (request.state != ApprovalRequestState.accepted || request.requesterPublicKey == null) {
      throw DeviceApprovalException('conflict');
    }
    request.state = ApprovalRequestState.approved;
    request.sealed = sealed;
  }

  @override
  Future<void> deny({required String accessToken, required String requestId}) async {
    final request = _forAccount(accessToken, requestId);
    if (request.state == ApprovalRequestState.approved) {
      throw DeviceApprovalException('conflict');
    }
    request.state = ApprovalRequestState.denied;
  }
}
