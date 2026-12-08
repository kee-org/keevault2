import 'package:cryptography/cryptography.dart';
import 'package:keevault/device_approval/device_approval_crypto.dart';
import 'package:keevault/device_approval/device_approval_payload.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';

/// A pending request as the approving phone lists it. It has no public key: that is revealed only after accept.
class PendingApprovalView {
  final PendingApprovalRequest request;

  const PendingApprovalView(this.request);

  String get requestId => request.requestId;
  String get commitment => request.commitment;
  String get deviceDescription => request.deviceDescription;
  DateTime get createdAt => request.createdAt;
  DateTime get expiresAt => request.expiresAt;
}

/// Approver side (the Kee Vault mobile app): lists pending requests and accepts one.
class DeviceApprovalApprover {
  final DeviceApprovalRelay _relay;
  final Duration pollInterval;
  final DateTime Function() _clock;

  DeviceApprovalApprover(this._relay, {this.pollInterval = const Duration(seconds: 2), DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Pending requests that have not expired.
  Future<List<PendingApprovalView>> pending(String accessToken) async {
    final requests = await _relay.listPending(accessToken: accessToken);
    final now = _clock();
    return [
      for (final request in requests)
        if (now.isBefore(request.expiresAt)) PendingApprovalView(request),
    ];
  }

  /// Takes the request. Makes the approver's static X25519 pair, sends its public half to the relay, and returns the
  /// handshake that waits for the requester's reveal and then checks the code.
  Future<ApprovalHandshake> accept({required String accessToken, required PendingApprovalView request}) async {
    if (!_clock().isBefore(request.expiresAt)) {
      throw DeviceApprovalException('expired');
    }
    final keyPair = await X25519().newKeyPair();
    final approverPublicKey = (await keyPair.extractPublicKey()).bytes;
    await _relay.accept(accessToken: accessToken, requestId: request.requestId, approverPublicKey: approverPublicKey);
    return ApprovalHandshake._(_relay, accessToken, request, keyPair, approverPublicKey, pollInterval, _clock);
  }
}

/// One accepted request, from the approver's side.
///
/// [code] completes once the requester has revealed its key and the commitment checks out. If it does not check out,
/// [code] fails with 'commitment-mismatch' and the request is denied. The user then types the code shown on the
/// requesting screen into [confirm]. A wrong code gives 'code-mismatch' and nothing is sent. After three wrong codes
/// the request is denied. [deny] refuses it at any time.
class ApprovalHandshake {
  static const maxCodeAttempts = 3;

  final DeviceApprovalRelay _relay;
  final String _accessToken;
  final PendingApprovalView _request;
  final SimpleKeyPair _keyPair;
  final List<int> _approverPublicKey;
  final Duration _pollInterval;
  final DateTime Function() _clock;

  late final Future<String> _codeFuture;
  List<int>? _requesterPublicKey;
  int _wrongAttempts = 0;
  bool _closed = false;

  ApprovalHandshake._(
    this._relay,
    this._accessToken,
    this._request,
    this._keyPair,
    this._approverPublicKey,
    this._pollInterval,
    this._clock,
  ) {
    _codeFuture = _waitForReveal();
    _codeFuture.ignore();
  }

  String get requestId => _request.requestId;

  /// The 6 digits the requesting screen shows, as the approver computes them. Completes after the reveal.
  Future<String> get code => _codeFuture;

  Future<String> _waitForReveal() async {
    while (true) {
      if (!_clock().isBefore(_request.expiresAt)) {
        throw DeviceApprovalException('expired');
      }
      await Future<void>.delayed(_pollInterval);
      final ApprovalRevealStatus status;
      try {
        status = await _relay.pollAccepted(accessToken: _accessToken, requestId: requestId);
      } on DeviceApprovalException catch (e) {
        if (e.code == 'network') {
          continue;
        }
        rethrow;
      }
      switch (status.state) {
        case ApprovalRevealState.waiting:
          continue;
        case ApprovalRevealState.cancelled:
          throw DeviceApprovalException('cancelled');
        case ApprovalRevealState.expired:
          throw DeviceApprovalException('expired');
        case ApprovalRevealState.revealed:
          final pubR = status.requesterPublicKey;
          if (pubR == null) {
            throw DeviceApprovalException('corrupt');
          }
          if (!commitmentMatches(_request.commitment, pubR)) {
            // The key the requester revealed is not the one it committed to. Refuse, and do not show a code.
            _closed = true;
            try {
              await _relay.deny(accessToken: _accessToken, requestId: requestId);
            } on DeviceApprovalException {
              // The request ends on its own if the deny fails.
            }
            throw DeviceApprovalException('commitment-mismatch');
          }
          _requesterPublicKey = pubR;
          return sasCode(requestId, pubR, _approverPublicKey);
      }
    }
  }

  /// Seals [payload] to the requester and sends it, if [typedCode] is the code on the requesting screen. Spaces are
  /// ignored. A wrong code sends nothing and throws 'code-mismatch'. The third wrong code also denies the request.
  Future<void> confirm({required String typedCode, required DeviceApprovalPayload payload}) async {
    if (_closed) {
      throw DeviceApprovalException('denied');
    }
    final expected = await code;
    if (_closed) {
      throw DeviceApprovalException('denied');
    }
    if (typedCode.replaceAll(' ', '') != expected) {
      _wrongAttempts++;
      if (_wrongAttempts >= maxCodeAttempts) {
        await deny();
      }
      throw DeviceApprovalException('code-mismatch');
    }
    if (!_clock().isBefore(_request.expiresAt)) {
      throw DeviceApprovalException('expired');
    }
    final requesterPublicKey = _requesterPublicKey;
    if (requesterPublicKey == null) {
      throw DeviceApprovalException('corrupt');
    }
    final sealed = await sealPayload(
      requestId: requestId,
      approverKeyPair: _keyPair,
      requesterPublicKey: requesterPublicKey,
      payload: payload,
    );
    await _relay.approve(accessToken: _accessToken, requestId: requestId, sealed: sealed);
    _closed = true;
  }

  /// Refuses the request. Does nothing if it is already closed.
  Future<void> deny() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await _relay.deny(accessToken: _accessToken, requestId: requestId);
  }
}
