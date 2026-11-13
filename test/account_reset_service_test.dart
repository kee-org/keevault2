import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/account/account_reset_service.dart';
import 'package:keevault/vault_backend/jwt.dart';
import 'package:keevault/vault_backend/remote_service.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_backend/user_service.dart';
import 'package:keevault/vault_backend/utils.dart';
import 'package:srp/client.dart' show deriveVerifier, derivePrivateKey;

class _Recorded {
  _Recorded(this.path, this.query, this.body);
  final String path;
  final Map<String, dynamic> query;
  final String body;
}

class _FakeAdapter implements HttpClientAdapter {
  final List<_Recorded> requests = [];
  final Map<String, ResponseBody Function(_Recorded)> handlers = {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bodyBytes = requestStream == null ? <int>[] : (await requestStream.toList()).expand((e) => e).toList();
    final recorded = _Recorded(options.path, options.queryParameters, utf8.decode(bodyBytes));
    requests.add(recorded);
    final handler = handlers[options.path];
    if (handler == null) return ResponseBody.fromString('not found', 404);
    return handler(recorded);
  }

  @override
  void close({bool force = false}) {}
}

String _jwt(Map<String, Object?> claims) {
  String part(Object o) => base64Url.encode(utf8.encode(json.encode(o))).replaceAll('=', '');
  return '${part({'alg': 'ES256'})}.${part(claims)}.signature';
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  json.encode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['text/plain'],
  },
);

void main() {
  const email = 'person@example.com';
  late _FakeAdapter adapter;
  late _FakeAdapter identityAdapter;
  late UserService userService;
  late AccountResetService service;
  late String emailHashed;

  setUp(() async {
    adapter = _FakeAdapter();
    identityAdapter = _FakeAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://reset.test/', contentType: 'text/plain'))
      ..httpClientAdapter = adapter;
    final identityDio = Dio(BaseOptions(baseUrl: 'https://identity.test/', contentType: 'text/plain'))
      ..httpClientAdapter = identityAdapter;
    userService = UserService(
      Stage.beta,
      null,
      identityService: RemoteService.withDio('identity', identityDio),
      resetService: RemoteService.withDio('reset', dio),
    );
    service = AccountResetService(userService);
    emailHashed = await hashString(email, EMAIL_ID_SALT);
  });

  group('start', () {
    test('asks for a challenge, solves it and starts the reset', () async {
      identityAdapter.handlers['resetPasswordRequest'] = (r) {
        expect(json.decode(r.body), {'emailHashed': emailHashed});
        return _json({
          'jwt': _jwt({'sub': emailHashed, 'exp': 1, 'costFactor': 1, 'costTarget': 'target'}),
        });
      };
      identityAdapter.handlers['resetPasswordStart'] = (r) => _json({});
      expect(await service.start(email), isTrue);
      final startBody = json.decode(identityAdapter.requests.last.body) as Map<String, dynamic>;
      expect(startBody['authToken'], startsWith('eyJ'));
      // the nonce solves the hashcash challenge
      final hash = await hashStringToHex('target${startBody['costNonce']}');
      expect(checkNonce(hash, 1), isTrue);
    });

    test('a failure to reach the server is reported as false', () async {
      identityAdapter.handlers['resetPasswordRequest'] = (r) => _json({}, 500);
      expect(await service.start(email), isFalse);
    });

    test('a response with no challenge is false', () async {
      identityAdapter.handlers['resetPasswordRequest'] = (r) => _json({
        'jwt': _jwt({'sub': emailHashed}),
      });
      expect(await service.start(email), isFalse);
      expect(identityAdapter.requests, hasLength(1));
    });
  });

  group('finish', () {
    String clientToken() => _jwt({
      'sub': 'user-id-123',
      'iss': 'idBeta',
      'aud': 'storage',
      'exp': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'iat': 0,
      'features': ['storage-kee'],
      'featureExpiry': 0,
    });

    String resetToken({String? sub}) => _jwt({
      'sub': sub ?? emailHashed,
      'exp': DateTime.now().add(const Duration(minutes: 30)).millisecondsSinceEpoch,
    });

    test('sends a verifier derived from the new password and returns the signed-in user', () async {
      final token = resetToken();
      adapter.handlers['resetPasswordConfirm'] = (r) {
        expect(r.query['t'], token);
        return _json({
          'JWTs': [clientToken()],
        });
      };
      User? created;
      final outcome = await service.finish(
        email: email,
        authToken: token,
        password: 'a new password',
        createVault: (user) async => created = user,
      );
      expect(outcome, AccountResetOutcome.success);
      expect(created!.tokens!.storage, isNotNull);
      expect(created!.email, email);

      final body = json.decode(adapter.requests.single.body) as Map<String, dynamic>;
      // The verifier must be the one for the new password and the salt that was sent, or the user could never sign in
      final passKey = created!.passKey!;
      final expectedVerifier = hex2base64(
        deriveVerifier(derivePrivateKey(base642hex(body['salt']), emailHashed, passKey)),
      );
      expect(body['verifier'], expectedVerifier);
    });

    test('a link for a different address is refused before anything is sent', () async {
      var created = false;
      final outcome = await service.finish(
        email: email,
        authToken: resetToken(sub: 'someone-elses-hash'),
        password: 'pw',
        createVault: (user) async => created = true,
      );
      expect(outcome, AccountResetOutcome.failed);
      expect(adapter.requests, isEmpty);
      expect(created, isFalse);
    });

    test('a rejected or garbled link is a failure', () async {
      adapter.handlers['resetPasswordConfirm'] = (r) => _json({}, 403);
      expect(
        await service.finish(email: email, authToken: resetToken(), password: 'pw', createVault: (u) async {}),
        AccountResetOutcome.failed,
      );
      expect(
        await service.finish(email: email, authToken: 'not a token', password: 'pw', createVault: (u) async {}),
        AccountResetOutcome.failed,
      );
    });

    test('no storage token means the subscription must be re-enabled first', () async {
      adapter.handlers['resetPasswordConfirm'] = (r) => _json({
        'JWTs': [
          _jwt({
            'sub': 'user-id-123',
            'iss': 'idBeta',
            'aud': 'identity',
            'exp': 1,
            'iat': 0,
            'features': [],
            'featureExpiry': 0,
          }),
        ],
      });
      var created = false;
      final outcome = await service.finish(
        email: email,
        authToken: resetToken(),
        password: 'pw',
        createVault: (u) async => created = true,
      );
      expect(outcome, AccountResetOutcome.resetWithoutVault);
      expect(created, isFalse);
    });

    test('a failure to create the new vault is reported separately from a failed reset', () async {
      adapter.handlers['resetPasswordConfirm'] = (r) => _json({
        'JWTs': [clientToken()],
      });
      final outcome = await service.finish(
        email: email,
        authToken: resetToken(),
        password: 'pw',
        createVault: (u) async => throw Exception('storage down'),
      );
      expect(outcome, AccountResetOutcome.resetWithoutVault);
    });
  });

  group('ResetToken', () {
    test('remaining minutes comes from the claimed expiry', () {
      final now = DateTime.utc(2026, 11, 2, 12);
      final token = _jwt({'exp': now.add(const Duration(minutes: 42, seconds: 30)).millisecondsSinceEpoch});
      expect(ResetToken.allegedRemainingMinutes(token, now: now), 42);
      expect(ResetToken.allegedRemainingMinutes(_jwt({'exp': now.millisecondsSinceEpoch - 5000}), now: now), 0);
    });

    test('anything that is not a usable token has no time left', () {
      expect(ResetToken.allegedRemainingMinutes(null), 0);
      expect(ResetToken.allegedRemainingMinutes(''), 0);
      expect(ResetToken.allegedRemainingMinutes('garbage'), 0);
      expect(ResetToken.allegedRemainingMinutes('a.%%%.c'), 0);
    });
  });
}
