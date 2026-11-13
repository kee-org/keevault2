import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/vault_backend/messages_service.dart';
import 'package:keevault/vault_backend/remote_service.dart';
import 'package:keevault/vault_backend/tokens.dart';
import 'package:keevault/vault_backend/user.dart';

class _Recorded {
  _Recorded(this.method, this.path, this.query, this.body);
  final String method;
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
    final recorded = _Recorded(options.method, options.path, options.queryParameters, utf8.decode(bodyBytes));
    requests.add(recorded);
    final handler = handlers[options.path];
    if (handler == null) return ResponseBody.fromString('not found', 404);
    return handler(recorded);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  json.encode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['text/plain'],
  },
);

void main() {
  late _FakeAdapter adapter;
  late MessagesService service;
  late User user;

  setUp(() {
    adapter = _FakeAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://messages.test/', contentType: 'text/plain'))
      ..httpClientAdapter = adapter;
    user = User()
      ..email = 'person@example.com'
      ..tokens = (Tokens()..identity = 'tok');
    service = MessagesService(
      Stage.beta,
      (_, _) async => user.tokens!,
      service: RemoteService.withDio('messages', dio),
    );
  });

  group('list', () {
    test('parses the user and messages', () async {
      adapter.handlers['v1/'] = (r) => _json({
        'user': {'firstname': 'Ada', 'lastname': 'Lovelace', 'useEmail': true},
        'messages': [
          {'at': '2026-01-01T10:00:00Z', 'from': 'me', 'body': 'Hello'},
          {'at': '2026-01-01T11:00:00Z', 'from': 'support', 'body': 'Hi there'},
        ],
      });

      final conversation = await service.list(user);

      expect(adapter.requests.single.method, 'GET');
      expect(adapter.requests.single.query['t'], 'tok');
      expect(conversation.hasSupportAccount, isTrue);
      expect(conversation.user!.firstname, 'Ada');
      expect(conversation.user!.lastname, 'Lovelace');
      expect(conversation.user!.useEmail, isTrue);
      expect(conversation.messages, hasLength(2));
      expect(conversation.messages[0].isFromMe, isTrue);
      expect(conversation.messages[0].at, '2026-01-01T10:00:00Z');
      expect(conversation.messages[0].body, 'Hello');
      expect(conversation.messages[1].isFromMe, isFalse);
      expect(conversation.messages[1].from, 'support');
    });

    test('an empty user object means there is no support account', () async {
      adapter.handlers['v1/'] = (r) => _json({'user': {}, 'messages': []});

      final conversation = await service.list(user);

      expect(conversation.user, isNull);
      expect(conversation.hasSupportAccount, isFalse);
      expect(conversation.messages, isEmpty);
    });

    test('a null or missing user means there is no support account', () async {
      adapter.handlers['v1/'] = (r) => _json({'user': null});
      expect((await service.list(user)).hasSupportAccount, isFalse);

      adapter.handlers['v1/'] = (r) => _json({});
      expect((await service.list(user)).hasSupportAccount, isFalse);
    });

    test('missing messages gives an empty list and missing fields get defaults', () async {
      adapter.handlers['v1/'] = (r) => _json({'user': {}});
      expect((await service.list(user)).messages, isEmpty);

      adapter.handlers['v1/'] = (r) => _json({
        'user': {'firstname': 'Grace'},
      });
      final conversation = await service.list(user);
      expect(conversation.user!.firstname, 'Grace');
      expect(conversation.user!.lastname, '');
      expect(conversation.user!.useEmail, isFalse);
    });

    test('a non-200 status throws', () async {
      adapter.handlers['v1/'] = (r) => _json({}, 204);

      await expectLater(service.list(user), throwsA(isA<KeeUnexpectedException>()));
    });

    test('an unparseable response throws', () async {
      adapter.handlers['v1/'] = (r) => ResponseBody.fromString('not json', 200);

      await expectLater(service.list(user), throwsA(isA<KeeUnexpectedException>()));
    });
  });

  group('create', () {
    test('sends a POST with the profile and first message and returns true on 200', () async {
      adapter.handlers['v1/'] = (r) => _json({});

      final ok = await service.create(
        user,
        const SupportUser(firstname: 'Ada', lastname: 'Lovelace', useEmail: true),
        'Help me',
      );

      expect(ok, isTrue);
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.query['t'], 'tok');
      expect(json.decode(request.body), {
        'user': {'firstname': 'Ada', 'lastname': 'Lovelace', 'useEmail': true},
        'message': {'body': 'Help me'},
      });
    });

    test('returns false on a non-200 status', () async {
      adapter.handlers['v1/'] = (r) => _json({}, 204);

      final ok = await service.create(user, const SupportUser(firstname: '', lastname: '', useEmail: false), 'x');

      expect(ok, isFalse);
    });
  });

  group('add', () {
    test('with only a body sends user as null', () async {
      adapter.handlers['v1/'] = (r) => _json({});

      expect(await service.add(user, body: 'More details'), isTrue);

      final request = adapter.requests.single;
      expect(request.method, 'PUT');
      expect(request.query['t'], 'tok');
      expect(json.decode(request.body), {
        'user': null,
        'message': {'body': 'More details'},
      });
    });

    test('with only changes sends message as null', () async {
      adapter.handlers['v1/'] = (r) => _json({});

      expect(await service.add(user, changes: {'useEmail': false}), isTrue);

      expect(json.decode(adapter.requests.single.body), {
        'user': {'useEmail': false},
        'message': null,
      });
    });

    test('returns false on a non-200 status', () async {
      adapter.handlers['v1/'] = (r) => _json({}, 204);

      expect(await service.add(user, body: 'x'), isFalse);
    });
  });

  test('message bodies are truncated to maxMessageLength', () async {
    adapter.handlers['v1/'] = (r) => _json({});
    final longBody = 'a' * (MessagesService.maxMessageLength + 50);

    await service.add(user, body: longBody);

    final sent = json.decode(adapter.requests.single.body) as Map<String, dynamic>;
    final sentBody = (sent['message'] as Map<String, dynamic>)['body'] as String;
    expect(MessagesService.maxMessageLength, 102400);
    expect(sentBody, hasLength(102400));
    expect(sentBody, longBody.substring(0, 102400));
  });

  test('a missing identity token throws KeeLoginRequiredException without a request', () async {
    user.tokens = Tokens();

    await expectLater(service.list(user), throwsA(isA<KeeLoginRequiredException>()));
    await expectLater(
      service.create(user, const SupportUser(firstname: '', lastname: '', useEmail: false), 'x'),
      throwsA(isA<KeeLoginRequiredException>()),
    );
    await expectLater(service.add(user, body: 'x'), throwsA(isA<KeeLoginRequiredException>()));

    user.tokens = (Tokens()..identity = '');
    await expectLater(service.list(user), throwsA(isA<KeeLoginRequiredException>()));

    expect(adapter.requests, isEmpty);
  });
}
