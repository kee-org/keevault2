import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/device_approval/device_approval_crypto.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';
import 'package:keevault/device_approval/http_device_approval_relay.dart';
import 'package:keevault/vault_backend/remote_service.dart';

/// One request the fake transport received.
class _Sent {
  _Sent(this.method, this.path, this.headers, this.body);

  final String method;
  final String path;
  final Map<String, dynamic> headers;
  final Map<String, dynamic>? body;
}

/// Answers each request with [respond]. Records what was sent. A null response from [respond] is a connection failure.
class _FakeTransport implements HttpClientAdapter {
  _FakeTransport(this.respond);

  final ResponseBody? Function(_Sent sent) respond;
  final List<_Sent> sent = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final data = options.data;
    final body = data is String && data.isNotEmpty ? jsonDecode(data) as Map<String, dynamic> : null;
    final record = _Sent(options.method, options.uri.path, options.headers, body);
    sent.add(record);
    final response = respond(record);
    if (response == null) {
      throw DioException.connectionError(requestOptions: options, reason: 'fake: no connection');
    }
    return response;
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

ResponseBody _empty(int status) => ResponseBody.fromString('', status);

/// A 32-byte key, as base64url.
String _key(int seed) => approvalBase64Url(List<int>.generate(32, (i) => (i + seed) & 0xff));

const _token = 'identity-token-1';

HttpDeviceApprovalRelay _relay(_FakeTransport transport) {
  final dio = Dio(BaseOptions(baseUrl: 'https://approve.test/'))..httpClientAdapter = transport;
  return HttpDeviceApprovalRelay(RemoteService.withDio('deviceApproval', dio));
}

/// The failure code of [future], or 'ok' when it completed.
Future<String> _codeOf<T>(Future<T> future) async {
  try {
    await future;
    return 'ok';
  } on DeviceApprovalException catch (e) {
    return e.code;
  }
}

void main() {
  group('endpoints', () {
    test('every stage has the provisional deviceApproval host', () {
      expect(endpoints[Stage.dev]!['deviceApproval'], 'https://approve-dev.kee.pm/');
      expect(endpoints[Stage.beta]!['deviceApproval'], 'https://approve-beta.kee.pm/');
      expect(endpoints[Stage.prod]!['deviceApproval'], 'https://approve.kee.pm/');
    });
  });

  group('requester endpoints (no token)', () {
    test('create posts the request body and reads the id and expiry', () async {
      final transport = _FakeTransport((_) => _json(201, {'requestId': 'req-1', 'expiresAt': '2026-12-08T10:02:00Z'}));
      final relay = _relay(transport);

      final created = await relay.createRequest(
        emailHashed: 'hash-1',
        commitment: _key(1),
        pollTokenHash: _key(2),
        deviceDescription: 'Kee Vault on Linux',
      );

      expect(created.requestId, 'req-1');
      expect(created.expiresAt, DateTime.utc(2026, 12, 8, 10, 2));
      expect(created.expiresAt.isUtc, isTrue);
      final sent = transport.sent.single;
      expect(sent.method, 'POST');
      expect(sent.path, '/device-approval/requests');
      expect(sent.headers.containsKey('Authorization'), isFalse);
      expect(sent.body, {
        'emailHashed': 'hash-1',
        'commitment': _key(1),
        'pollTokenHash': _key(2),
        'deviceDescription': 'Kee Vault on Linux',
      });
    });

    test('poll sends the secret and reads pending', () async {
      final transport = _FakeTransport((_) => _json(200, {'state': 'pending'}));
      final status = await _relay(transport).poll(requestId: 'req-1', pollSecret: List<int>.filled(32, 9));

      expect(status.state, ApprovalRequestState.pending);
      expect(status.approverPublicKey, isNull);
      final sent = transport.sent.single;
      expect(sent.method, 'POST');
      expect(sent.path, '/device-approval/requests/req-1/poll');
      expect(sent.headers.containsKey('Authorization'), isFalse);
      expect(sent.body, {'pollSecret': approvalBase64Url(List<int>.filled(32, 9))});
    });

    test('poll reads accepted with the approver key', () async {
      final transport = _FakeTransport((_) => _json(200, {'state': 'accepted', 'approverPublicKey': _key(3)}));
      final status = await _relay(transport).poll(requestId: 'req-1', pollSecret: const [1]);

      expect(status.state, ApprovalRequestState.accepted);
      expect(approvalBase64Url(status.approverPublicKey!), _key(3));
    });

    test('poll reads approved with the sealed payload', () async {
      final transport = _FakeTransport(
        (_) => _json(200, {
          'state': 'approved',
          'approverPublicKey': _key(3),
          'sealed': {'approverPublicKey': _key(3), 'iv': 'aXY', 'ciphertext': 'Y3Q'},
        }),
      );
      final status = await _relay(transport).poll(requestId: 'req-1', pollSecret: const [1]);

      expect(status.state, ApprovalRequestState.approved);
      expect(status.sealed!.approverPublicKey, _key(3));
      expect(status.sealed!.iv, 'aXY');
      expect(status.sealed!.ciphertext, 'Y3Q');
    });

    test('poll reads denied and expired', () async {
      final denied = _FakeTransport((_) => _json(200, {'state': 'denied'}));
      expect((await _relay(denied).poll(requestId: 'r', pollSecret: const [1])).state, ApprovalRequestState.denied);
      final expired = _FakeTransport((_) => _json(200, {'state': 'expired'}));
      expect((await _relay(expired).poll(requestId: 'r', pollSecret: const [1])).state, ApprovalRequestState.expired);
    });

    test('reveal posts the requester key and accepts 204', () async {
      final transport = _FakeTransport((_) => _empty(204));
      await _relay(transport)
          .reveal(requestId: 'req-1', pollSecret: const [1, 2], requesterPublicKey: List.filled(32, 5));

      final sent = transport.sent.single;
      expect(sent.path, '/device-approval/requests/req-1/reveal');
      expect(sent.body, {
        'pollSecret': approvalBase64Url(const [1, 2]),
        'requesterPublicKey': approvalBase64Url(List.filled(32, 5)),
      });
    });

    test('cancel posts the poll secret', () async {
      final transport = _FakeTransport((_) => _empty(204));
      await _relay(transport).cancel(requestId: 'req-1', pollSecret: const [7]);

      final sent = transport.sent.single;
      expect(sent.method, 'POST');
      expect(sent.path, '/device-approval/requests/req-1/cancel');
      expect(sent.body, {
        'pollSecret': approvalBase64Url(const [7]),
      });
    });
  });

  group('approver endpoints (Bearer token)', () {
    test('listPending sends the token and reads the requests', () async {
      final transport = _FakeTransport(
        (_) => _json(200, {
          'requests': [
            {
              'requestId': 'req-1',
              'commitment': _key(4),
              'deviceDescription': 'Kee Vault on Windows',
              'createdAt': '2026-12-08T10:00:00Z',
              'expiresAt': '2026-12-08T10:02:00Z',
            },
          ],
        }),
      );
      final requests = await _relay(transport).listPending(accessToken: _token);

      expect(requests.single.requestId, 'req-1');
      expect(requests.single.commitment, _key(4));
      expect(requests.single.deviceDescription, 'Kee Vault on Windows');
      expect(requests.single.createdAt, DateTime.utc(2026, 12, 8, 10));
      expect(requests.single.expiresAt, DateTime.utc(2026, 12, 8, 10, 2));
      final sent = transport.sent.single;
      expect(sent.method, 'GET');
      expect(sent.path, '/device-approval/requests/pending');
      expect(sent.headers['Authorization'], 'Bearer $_token');
      expect(sent.body, isNull);
    });

    test('accept posts the approver key with the token', () async {
      final transport = _FakeTransport((_) => _empty(204));
      await _relay(transport).accept(accessToken: _token, requestId: 'req-1', approverPublicKey: List.filled(32, 6));

      final sent = transport.sent.single;
      expect(sent.method, 'POST');
      expect(sent.path, '/device-approval/requests/req-1/accept');
      expect(sent.headers['Authorization'], 'Bearer $_token');
      expect(sent.body, {'approverPublicKey': approvalBase64Url(List.filled(32, 6))});
    });

    test('pollAccepted reads each state', () async {
      final waiting = _FakeTransport((_) => _json(200, {'state': 'waiting'}));
      expect(
        (await _relay(waiting).pollAccepted(accessToken: _token, requestId: 'req-1')).state,
        ApprovalRevealState.waiting,
      );

      final revealed = _FakeTransport((_) => _json(200, {'state': 'revealed', 'requesterPublicKey': _key(8)}));
      final status = await _relay(revealed).pollAccepted(accessToken: _token, requestId: 'req-1');
      expect(status.state, ApprovalRevealState.revealed);
      expect(approvalBase64Url(status.requesterPublicKey!), _key(8));
      expect(revealed.sent.single.method, 'GET');
      expect(revealed.sent.single.path, '/device-approval/requests/req-1/accepted');
      expect(revealed.sent.single.headers['Authorization'], 'Bearer $_token');

      final cancelled = _FakeTransport((_) => _json(200, {'state': 'cancelled'}));
      expect(
        (await _relay(cancelled).pollAccepted(accessToken: _token, requestId: 'req-1')).state,
        ApprovalRevealState.cancelled,
      );
      final expired = _FakeTransport((_) => _json(200, {'state': 'expired'}));
      expect(
        (await _relay(expired).pollAccepted(accessToken: _token, requestId: 'req-1')).state,
        ApprovalRevealState.expired,
      );
    });

    test('approve posts the sealed payload with the token', () async {
      final transport = _FakeTransport((_) => _empty(204));
      await _relay(transport).approve(
        accessToken: _token,
        requestId: 'req-1',
        sealed: SealedApprovalPayload(approverPublicKey: _key(3), iv: 'aXY', ciphertext: 'Y3Q'),
      );

      final sent = transport.sent.single;
      expect(sent.method, 'POST');
      expect(sent.path, '/device-approval/requests/req-1/approve');
      expect(sent.headers['Authorization'], 'Bearer $_token');
      expect(sent.body, {'approverPublicKey': _key(3), 'iv': 'aXY', 'ciphertext': 'Y3Q'});
    });

    test('deny posts with the token', () async {
      final transport = _FakeTransport((_) => _empty(204));
      await _relay(transport).deny(accessToken: _token, requestId: 'req-1');

      final sent = transport.sent.single;
      expect(sent.path, '/device-approval/requests/req-1/deny');
      expect(sent.headers['Authorization'], 'Bearer $_token');
    });
  });

  group('error mapping', () {
    Future<String> pollWith(int status, {Object? body}) async {
      final transport = _FakeTransport((_) => body == null ? _empty(status) : _json(status, body));
      return _codeOf(_relay(transport).poll(requestId: 'req-1', pollSecret: const [1]));
    }

    test('404 is not-found', () async {
      expect(await pollWith(404, body: {'error': 'not-found'}), 'not-found');
    });

    test('409 is conflict', () async {
      expect(await pollWith(409, body: {'error': 'conflict'}), 'conflict');
    });

    test('410 is expired', () async {
      expect(await pollWith(410, body: {'error': 'expired'}), 'expired');
    });

    test('429 is rate-limited', () async {
      expect(await pollWith(429, body: {'error': 'rate-limited'}), 'rate-limited');
    });

    test('500 is error', () async {
      expect(await pollWith(500), 'error');
    });

    test('401 is error', () async {
      expect(await pollWith(401, body: {'error': 'unauthenticated'}), 'error');
    });

    test('400 invalid is corrupt', () async {
      expect(await pollWith(400, body: {'error': 'invalid'}), 'corrupt');
    });

    test('400 commitment-mismatch is commitment-mismatch', () async {
      final transport = _FakeTransport((_) => _json(400, {'error': 'commitment-mismatch'}));
      expect(
        await _codeOf(
          _relay(transport).reveal(requestId: 'req-1', pollSecret: const [1], requesterPublicKey: List.filled(32, 1)),
        ),
        'commitment-mismatch',
      );
    });

    test('a connection failure is network, and the request was sent once', () async {
      final transport = _FakeTransport((_) => null);
      expect(await _codeOf(_relay(transport).poll(requestId: 'req-1', pollSecret: const [1])), 'network');
      expect(transport.sent.length, 1);
    });

    test('a 2xx body that is not what the doc describes is corrupt', () async {
      final notJson = _FakeTransport((_) => ResponseBody.fromString('not json', 200));
      expect(await _codeOf(_relay(notJson).poll(requestId: 'req-1', pollSecret: const [1])), 'corrupt');

      final badState = _FakeTransport((_) => _json(200, {'state': 'maybe'}));
      expect(await _codeOf(_relay(badState).poll(requestId: 'req-1', pollSecret: const [1])), 'corrupt');

      final shortKey = _FakeTransport((_) => _json(200, {'state': 'accepted', 'approverPublicKey': 'AAAA'}));
      expect(await _codeOf(_relay(shortKey).poll(requestId: 'req-1', pollSecret: const [1])), 'corrupt');
    });
  });
}
