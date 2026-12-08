import 'dart:async';

import 'package:keevault/device_approval/device_approval_crypto.dart';
import 'package:keevault/device_approval/device_approval_payload.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';

/// A running approval request on the locked device.
///
/// Two phases. Until an approver accepts, there is no code to show: [code] is not complete. Once the approver has
/// accepted, the requester reveals its key and [code] completes with the 6 digits the user types into the phone.
/// [result] completes with the payload, or a [DeviceApprovalException] with code 'denied', 'expired', 'cancelled',
/// 'wrong-user', 'corrupt' or 'not-found'.
class DeviceApprovalSession {
  final String requestId;
  final DateTime expiresAt;

  final Completer<String> _code = Completer<String>();
  final Completer<DeviceApprovalPayload> _result = Completer<DeviceApprovalPayload>();
  final Future<void> Function() _onCancel;
  bool _finished = false;

  DeviceApprovalSession._(this.requestId, this.expiresAt, this._onCancel) {
    // Errors reach the caller through [code] and [result]. Nobody may be listening yet, so do not report them as
    // unhandled.
    _code.future.ignore();
    _result.future.ignore();
  }

  /// The code to type into the phone. Completes once the approver has accepted and the key is revealed. Completes
  /// with an error if the attempt ends before that.
  Future<String> get code => _code.future;

  Future<DeviceApprovalPayload> get result => _result.future;

  bool get isFinished => _finished;

  /// Stops polling and tells the relay (best effort). [result] completes with 'cancelled'.
  Future<void> cancel() async {
    if (_finished) {
      return;
    }
    _fail(DeviceApprovalException('cancelled'));
    await _onCancel();
  }

  void _showCode(String code) {
    if (!_code.isCompleted) {
      _code.complete(code);
    }
  }

  void _succeed(DeviceApprovalPayload payload) {
    if (_finished) {
      return;
    }
    _finished = true;
    _result.complete(payload);
  }

  void _fail(DeviceApprovalException error) {
    if (_finished) {
      return;
    }
    _finished = true;
    if (!_code.isCompleted) {
      _code.completeError(error);
    }
    _result.completeError(error);
  }
}

/// Requester side: creates a request on the relay, reveals its key once an approver accepts, and polls until the
/// request is approved, denied or expired.
class DeviceApprovalRequester {
  final DeviceApprovalRelay _relay;
  final Duration pollInterval;
  final DateTime Function() _clock;

  DeviceApprovalRequester(this._relay, {this.pollInterval = const Duration(seconds: 2), DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  Future<DeviceApprovalSession> start({
    required String emailHashed,
    required String expectedUserId,
    required String deviceDescription,
  }) async {
    final keys = await DeviceApprovalRequesterKeys.generate();
    final created = await _relay.createRequest(
      emailHashed: emailHashed,
      commitment: keys.commitment,
      pollTokenHash: keys.pollTokenHash,
      deviceDescription: deviceDescription,
    );
    final session = DeviceApprovalSession._(created.requestId, created.expiresAt, () async {
      try {
        await _relay.cancel(requestId: created.requestId, pollSecret: keys.pollSecret);
      } on DeviceApprovalException {
        // Best effort: the request expires on its own.
      }
    });
    unawaited(_run(session, keys, expectedUserId: expectedUserId, emailHashed: emailHashed));
    return session;
  }

  Future<void> _run(
    DeviceApprovalSession session,
    DeviceApprovalRequesterKeys keys, {
    required String expectedUserId,
    required String emailHashed,
  }) async {
    final requestId = session.requestId;
    List<int>? approverKey; // pubA, fixed at the first accepted poll
    var revealed = false;

    while (!session.isFinished) {
      if (!_clock().isBefore(session.expiresAt)) {
        session._fail(DeviceApprovalException('expired'));
        return;
      }
      await Future<void>.delayed(pollInterval);
      if (session.isFinished) {
        return;
      }
      if (!_clock().isBefore(session.expiresAt)) {
        session._fail(DeviceApprovalException('expired'));
        return;
      }

      final ApprovalRequestStatus status;
      try {
        status = await _relay.poll(requestId: requestId, pollSecret: keys.pollSecret);
      } on DeviceApprovalException catch (e) {
        if (e.code == 'network') {
          continue;
        }
        session._fail(e);
        return;
      } catch (_) {
        session._fail(DeviceApprovalException('error'));
        return;
      }
      if (session.isFinished) {
        return;
      }

      switch (status.state) {
        case ApprovalRequestState.pending:
          continue;
        case ApprovalRequestState.denied:
          session._fail(DeviceApprovalException('denied'));
          return;
        case ApprovalRequestState.expired:
          session._fail(DeviceApprovalException('expired'));
          return;
        case ApprovalRequestState.accepted:
          final pubA = status.approverPublicKey;
          if (pubA == null || pubA.length != 32) {
            session._fail(DeviceApprovalException('corrupt'));
            return;
          }
          if (revealed) {
            // The relay must not change the approver's key after accept.
            if (!_sameKey(approverKey!, pubA)) {
              session._fail(DeviceApprovalException('corrupt'));
              return;
            }
            continue;
          }
          try {
            await _relay.reveal(requestId: requestId, pollSecret: keys.pollSecret, requesterPublicKey: keys.publicKey);
          } on DeviceApprovalException catch (e) {
            if (e.code == 'network') {
              continue;
            }
            session._fail(e);
            return;
          } catch (_) {
            session._fail(DeviceApprovalException('error'));
            return;
          }
          if (session.isFinished) {
            return;
          }
          revealed = true;
          approverKey = pubA;
          session._showCode(sasCode(requestId, keys.publicKey, pubA));
          continue;
        case ApprovalRequestState.approved:
          final sealed = status.sealed;
          final pubA = approverKey;
          if (!revealed || pubA == null || sealed == null) {
            // Approval without an accept and reveal from this device is not a valid flow.
            session._fail(DeviceApprovalException('corrupt'));
            return;
          }
          await _complete(session, keys, pubA, sealed, expectedUserId: expectedUserId, emailHashed: emailHashed);
          return;
      }
    }
  }

  Future<void> _complete(
    DeviceApprovalSession session,
    DeviceApprovalRequesterKeys keys,
    List<int> approverKey,
    SealedApprovalPayload sealed, {
    required String expectedUserId,
    required String emailHashed,
  }) async {
    try {
      final payload = await openPayload(
        requestId: session.requestId,
        requesterKeyPair: keys.keyPair,
        approverPublicKey: approverKey,
        sealed: sealed,
      );
      if (payload.userId != expectedUserId || payload.emailHashed != emailHashed) {
        session._fail(DeviceApprovalException('wrong-user'));
      } else {
        session._succeed(payload);
      }
    } on DeviceApprovalException catch (e) {
      session._fail(e);
    }
  }

  bool _sameKey(List<int> a, List<int> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }
}
