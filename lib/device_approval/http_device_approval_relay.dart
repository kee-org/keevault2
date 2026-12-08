import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:keevault/device_approval/device_approval_crypto.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';
import 'package:keevault/vault_backend/remote_service.dart';

/// The relay over HTTP, as docs/device_approval_relay.md describes it. Every request is sent once: the requester polls
/// again on its own schedule, so retries here would only hide a rate limit (429) or a state change (410).
///
/// Approver calls carry the account's identity access token as `Authorization: Bearer`. That is not what
/// [RemoteService]'s token parameter does (it sends the token in the query string), so they go through
/// [RemoteService.sendSingleAttempt].
class HttpDeviceApprovalRelay implements DeviceApprovalRelay {
  static const _base = 'device-approval/requests';

  final RemoteService _service;

  HttpDeviceApprovalRelay(this._service);

  @override
  bool get isEnabled => true;

  @override
  Future<CreatedApprovalRequest> createRequest({
    required String emailHashed,
    required String commitment,
    required String pollTokenHash,
    required String deviceDescription,
  }) async {
    final response = await _send('POST', _base, {
      'emailHashed': emailHashed,
      'commitment': commitment,
      'pollTokenHash': pollTokenHash,
      'deviceDescription': deviceDescription,
    });
    final body = _object(response);
    return CreatedApprovalRequest(requestId: _string(body, 'requestId'), expiresAt: _time(_string(body, 'expiresAt')));
  }

  @override
  Future<ApprovalRequestStatus> poll({required String requestId, required List<int> pollSecret}) async {
    final response = await _send('POST', '$_base/${_id(requestId)}/poll', {'pollSecret': _encode(pollSecret)});
    final body = _object(response);
    switch (_string(body, 'state')) {
      case 'pending':
        return const ApprovalRequestStatus(ApprovalRequestState.pending);
      case 'accepted':
        return ApprovalRequestStatus(ApprovalRequestState.accepted, approverPublicKey: _key(body, 'approverPublicKey'));
      case 'approved':
        final sealed = _asObject(body['sealed']);
        return ApprovalRequestStatus(
          ApprovalRequestState.approved,
          approverPublicKey: _key(body, 'approverPublicKey'),
          sealed: SealedApprovalPayload(
            approverPublicKey: _string(sealed, 'approverPublicKey'),
            iv: _string(sealed, 'iv'),
            ciphertext: _string(sealed, 'ciphertext'),
          ),
        );
      case 'denied':
        return const ApprovalRequestStatus(ApprovalRequestState.denied);
      case 'expired':
        return const ApprovalRequestStatus(ApprovalRequestState.expired);
    }
    throw DeviceApprovalException('corrupt');
  }

  @override
  Future<void> reveal({
    required String requestId,
    required List<int> pollSecret,
    required List<int> requesterPublicKey,
  }) async {
    await _send('POST', '$_base/${_id(requestId)}/reveal', {
      'pollSecret': _encode(pollSecret),
      'requesterPublicKey': _encode(requesterPublicKey),
    });
  }

  @override
  Future<void> cancel({required String requestId, required List<int> pollSecret}) async {
    await _send('POST', '$_base/${_id(requestId)}/cancel', {'pollSecret': _encode(pollSecret)});
  }

  @override
  Future<List<PendingApprovalRequest>> listPending({required String accessToken}) async {
    final response = await _send('GET', '$_base/pending', null, accessToken: accessToken);
    final requests = _object(response)['requests'];
    if (requests is! List) {
      throw DeviceApprovalException('corrupt');
    }
    return [
      for (final item in requests)
        PendingApprovalRequest(
          requestId: _string(_asObject(item), 'requestId'),
          commitment: _string(_asObject(item), 'commitment'),
          deviceDescription: _optionalString(_asObject(item), 'deviceDescription'),
          createdAt: _time(_string(_asObject(item), 'createdAt')),
          expiresAt: _time(_string(_asObject(item), 'expiresAt')),
        ),
    ];
  }

  @override
  Future<void> accept({
    required String accessToken,
    required String requestId,
    required List<int> approverPublicKey,
  }) async {
    await _send('POST', '$_base/${_id(requestId)}/accept', {
      'approverPublicKey': _encode(approverPublicKey),
    }, accessToken: accessToken);
  }

  @override
  Future<ApprovalRevealStatus> pollAccepted({required String accessToken, required String requestId}) async {
    final response = await _send('GET', '$_base/${_id(requestId)}/accepted', null, accessToken: accessToken);
    final body = _object(response);
    switch (_string(body, 'state')) {
      case 'waiting':
        return const ApprovalRevealStatus(ApprovalRevealState.waiting);
      case 'revealed':
        return ApprovalRevealStatus(ApprovalRevealState.revealed, requesterPublicKey: _key(body, 'requesterPublicKey'));
      case 'cancelled':
        return const ApprovalRevealStatus(ApprovalRevealState.cancelled);
      case 'expired':
        return const ApprovalRevealStatus(ApprovalRevealState.expired);
    }
    throw DeviceApprovalException('corrupt');
  }

  @override
  Future<void> approve({
    required String accessToken,
    required String requestId,
    required SealedApprovalPayload sealed,
  }) async {
    await _send('POST', '$_base/${_id(requestId)}/approve', {
      'approverPublicKey': sealed.approverPublicKey,
      'iv': sealed.iv,
      'ciphertext': sealed.ciphertext,
    }, accessToken: accessToken);
  }

  @override
  Future<void> deny({required String accessToken, required String requestId}) async {
    await _send('POST', '$_base/${_id(requestId)}/deny', null, accessToken: accessToken);
  }

  /// One request. Any status outside 2xx becomes the [DeviceApprovalException] the doc assigns to it. No response at
  /// all (connection failure, timeout) is 'network'.
  Future<Response<dynamic>> _send(String method, String path, Object? body, {String? accessToken}) async {
    final Response<dynamic> response;
    try {
      response = await _service.sendSingleAttempt<dynamic>(method, path, body: body, bearerToken: accessToken);
    } on DioException {
      throw DeviceApprovalException('network');
    }
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw _statusFailure(response);
    }
    return response;
  }

  static DeviceApprovalException _statusFailure(Response<dynamic> response) {
    switch (response.statusCode) {
      case 400:
        // The body says which: a commitment that does not match the revealed key, or a malformed request.
        return DeviceApprovalException(
          _errorCode(response) == 'commitment-mismatch' ? 'commitment-mismatch' : 'corrupt',
        );
      case 404:
        return DeviceApprovalException('not-found');
      case 409:
        return DeviceApprovalException('conflict');
      case 410:
        return DeviceApprovalException('expired');
      case 429:
        return DeviceApprovalException('rate-limited');
      default:
        // 401, other 4xx and every 5xx.
        return DeviceApprovalException('error');
    }
  }

  static String? _errorCode(Response<dynamic> response) {
    try {
      final body = _decode(response.data);
      final error = body is Map ? body['error'] : null;
      return error is String ? error : null;
    } on DeviceApprovalException {
      return null;
    }
  }

  /// The body of a response that should carry JSON. The transport may hand back the text or the decoded value.
  static dynamic _decode(dynamic data) {
    if (data is String) {
      if (data.isEmpty) {
        return null;
      }
      try {
        return jsonDecode(data);
      } on FormatException {
        throw DeviceApprovalException('corrupt');
      }
    }
    return data;
  }

  static Map<String, dynamic> _object(Response<dynamic> response) => _asObject(_decode(response.data));

  static Map<String, dynamic> _asObject(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }
    throw DeviceApprovalException('corrupt');
  }

  static String _string(Map<String, dynamic> body, String name) {
    final value = body[name];
    if (value is! String || value.isEmpty) {
      throw DeviceApprovalException('corrupt');
    }
    return value;
  }

  static String _optionalString(Map<String, dynamic> body, String name) {
    final value = body[name];
    return value is String ? value : '';
  }

  /// A 32-byte key, base64url.
  static List<int> _key(Map<String, dynamic> body, String name) {
    final bytes = approvalBase64UrlDecode(_string(body, name));
    if (bytes.length != 32) {
      throw DeviceApprovalException('corrupt');
    }
    return bytes;
  }

  static DateTime _time(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) {
      throw DeviceApprovalException('corrupt');
    }
    return parsed.toUtc();
  }

  static String _encode(List<int> bytes) => approvalBase64Url(bytes);

  static String _id(String requestId) => Uri.encodeComponent(requestId);
}
