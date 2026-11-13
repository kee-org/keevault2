import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';

import '../kprpc_fixtures.g.dart';
import '../test_helpers.dart';

const _dtoV2 = 'KPRPC_FEATURE_DTO_V2';
const _iconRefs = 'KPRPC_FEATURE_ICON_REFERENCES';

KprpcCallContext _event([List<String> features = const [_dtoV2]]) {
  return KprpcCallContext(features: features, sessionKind: KprpcSessionKind.event);
}

KprpcCallContext _websocket([List<String> features = const [_dtoV2]]) {
  return KprpcCallContext(features: features, sessionKind: KprpcSessionKind.websocket);
}

Map<String, dynamic> _decode(String? text) => jsonDecode(text!) as Map<String, dynamic>;

/// Reads the golden reply text for [caseFile] from the compiled-in fixtures.
Map<String, dynamic> _golden(String caseFile) => _decode(kprpcGolden[caseFile]);

void main() {
  late KprpcDispatcher dispatcher;
  late int echoCalls;

  setUp(() {
    echoCalls = 0;
    dispatcher = KprpcDispatcher();
    dispatcher.register('Echo', (params, context) async {
      echoCalls++;
      return params;
    });
    dispatcher.register('Features', (params, context) async => context.features);
    dispatcher.register('Kind', (params, context) async => context.sessionKind.name);
    dispatcher.register('Three', (params, context) async => params, parameterCount: 3);
    dispatcher.register('AllIcons', (params, context) async {
      if (!context.hasFeature(_iconRefs)) {
        throw const KprpcMethodException('Client feature missing: KPRPC_FEATURE_ICON_REFERENCES');
      }
      return params.first == '/kprpc-fixtures/not-open.kdbx' ? null : {'databaseFilename': params.first};
    }, parameterCount: 1);
    dispatcher.register('AllDatabasesAndIcons', (params, context) async {
      if (!context.hasFeature(_iconRefs)) {
        throw const KprpcMethodException('Client feature missing: KPRPC_FEATURE_ICON_REFERENCES');
      }
      return <Object?>[];
    }, parameterCount: 1);
  });

  group('reply shape', () {
    test('a success is {"id", "result"} with the request id', () async {
      final reply = await dispatcher.handle('{"id":7,"method":"Echo","params":[1,"a"]}', _websocket());
      expect(
        jsonDeepEquals(_decode(reply), {
          'id': 7,
          'result': [1, 'a'],
        }),
        isTrue,
      );
    });

    test('a null result is written as "result":null', () async {
      final reply = _decode(
        await dispatcher.handle(
          '{"id":2,"method":"AllIcons","params":["/kprpc-fixtures/not-open.kdbx"]}',
          _websocket([_dtoV2, _iconRefs]),
        ),
      );
      expect(reply.containsKey('result'), isTrue);
      expect(reply['result'], isNull);
    });

    test('the id is echoed as sent, including a string id', () async {
      final reply = _decode(await dispatcher.handle('{"id":"abc","method":"Echo","params":[]}', _websocket()));
      expect(reply['id'], 'abc');
    });

    test('a missing feature error matches the golden error reply (AllIcons)', () async {
      final reply = await dispatcher.handle(
        '{"id":1,"method":"AllIcons","params":["/kprpc-fixtures/kprpc-main.kdbx"]}',
        _websocket(),
      );
      expect(jsonDifference(_decode(reply), _golden('allicons-main-no-icon-refs.json')), isNull);
    });

    test('a missing feature error matches the golden error reply (AllDatabasesAndIcons)', () async {
      final reply = await dispatcher.handle('{"id":1,"method":"AllDatabasesAndIcons","params":[false]}', _websocket());
      expect(jsonDifference(_decode(reply), _golden('alldatabasesandicons-light-no-icon-refs-main.json')), isNull);
    });

    test('an unknown database reply matches the golden null result (AllIcons)', () async {
      final reply = await dispatcher.handle(
        '{"id":1,"method":"AllIcons","params":["/kprpc-fixtures/not-open.kdbx"]}',
        _websocket([_dtoV2, _iconRefs]),
      );
      expect(jsonDifference(_decode(reply), _golden('allicons-unknown-db-icon-refs.json')), isNull);
    });
  });

  group('requests Jayrock refuses or ignores', () {
    test('an unknown method is MethodNotFoundException, with the id', () async {
      final reply = await dispatcher.handle('{"id":3,"method":"Nope","params":[]}', _websocket());
      expect(
        jsonDeepEquals(_decode(reply), {
          'id': 3,
          'error': {
            'name': 'JSONRPCError',
            'message': 'Method not found.',
            'errors': [
              {'name': 'MethodNotFoundException', 'message': 'Method not found.'},
            ],
          },
        }),
        isTrue,
      );
    });

    test('an unknown method that comes before the id has a null id, as Jayrock reads members in order', () async {
      final reply = _decode(await dispatcher.handle('{"method":"Nope","id":3}', _websocket()));
      expect(reply['id'], isNull);
      expect((reply['error'] as Map)['name'], 'JSONRPCError');
    });

    test('method names match case-insensitively when no exact name exists', () async {
      final reply = _decode(await dispatcher.handle('{"id":4,"method":"echo","params":[1]}', _websocket()));
      expect(reply['result'], [1]);
    });

    test('a batch is refused and no method runs', () async {
      final reply = _decode(await dispatcher.handle('[{"id":1,"method":"Echo","params":[1]}]', _websocket()));
      expect(reply['id'], isNull);
      expect((reply['error'] as Map)['message'], 'Batch requests are not supported.');
      expect(echoCalls, 0);
    });

    test('an empty batch is refused too', () async {
      final reply = _decode(await dispatcher.handle('[]', _websocket()));
      expect(reply.containsKey('error'), isTrue);
    });

    test('text that is not JSON gets an error with a null id', () async {
      final reply = _decode(await dispatcher.handle('{"id":1,', _websocket()));
      expect(reply['id'], isNull);
      expect(((reply['error'] as Map)['errors'] as List).first, {
        'name': 'JsonException',
        'message': 'The request is not valid JSON.',
      });
    });

    test('a request without an id is a notification: no reply, no call', () async {
      expect(await dispatcher.handle('{"method":"Echo","params":[1]}', _websocket()), isNull);
      expect(echoCalls, 0);
    });

    test('a null id is also a notification', () async {
      expect(await dispatcher.handle('{"id":null,"method":"Echo","params":[1]}', _websocket()), isNull);
      expect(echoCalls, 0);
    });

    test('a request without a method name gets no reply', () async {
      expect(await dispatcher.handle('{"id":1,"params":[1]}', _websocket()), isNull);
    });

    test('named parameters are refused with an error', () async {
      final reply = _decode(await dispatcher.handle('{"id":6,"method":"Echo","params":{"x":1}}', _websocket()));
      expect((reply['error'] as Map)['message'], 'Named parameters are not supported.');
      expect(echoCalls, 0);
    });
  });

  group('parameters', () {
    test('fewer parameters than the method declares are padded with null', () async {
      final reply = _decode(await dispatcher.handle('{"id":5,"method":"Three","params":["a"]}', _websocket()));
      expect(reply['result'], ['a', null, null]);
    });

    test('extra parameters beyond the declared count are dropped, as Jayrock drops them', () async {
      final reply = _decode(
        await dispatcher.handle('{"id":5,"method":"Three","params":["a","b","c","d"]}', _websocket()),
      );
      expect(reply['result'], ['a', 'b', 'c']);
    });

    test('without a declared count the parameters are passed as sent', () async {
      final reply = _decode(await dispatcher.handle('{"id":5,"method":"Echo","params":["a"]}', _websocket()));
      expect(reply['result'], ['a']);
    });

    test('a missing params member is an empty list', () async {
      final reply = _decode(await dispatcher.handle('{"id":5,"method":"Echo"}', _websocket()));
      expect(reply['result'], <Object?>[]);
    });

    test('params that are neither an array nor an object get an error', () async {
      final reply = _decode(await dispatcher.handle('{"id":5,"method":"Echo","params":3}', _websocket()));
      expect((reply['error'] as Map)['message'], 'Parameters must be a JSON array.');
    });
  });

  group('context', () {
    test('the handler receives the features the client sent', () async {
      final features = [_dtoV2, _iconRefs, 'KPRPC_FEATURE_ENTRY_CLIENT_MATCHERS'];
      final reply = _decode(await dispatcher.handle('{"id":8,"method":"Features","params":[]}', _websocket(features)));
      expect(reply['result'], features);
    });

    test('the handler receives the session kind', () async {
      final onEvent = _decode(await dispatcher.handle('{"id":9,"method":"Kind","params":[]}', _event()));
      final onSocket = _decode(await dispatcher.handle('{"id":9,"method":"Kind","params":[]}', _websocket()));
      expect(onEvent['result'], 'event');
      expect(onSocket['result'], 'websocket');
    });
  });

  group('event session envelope', () {
    test('a success reply starts with "jsonrpc":"2.0" on the event session only', () async {
      final onEvent = await dispatcher.handle('{"id":7,"method":"Echo","params":[1]}', _event());
      final onSocket = await dispatcher.handle('{"id":7,"method":"Echo","params":[1]}', _websocket());
      expect(
        jsonDeepEquals(_decode(onEvent), {
          'jsonrpc': '2.0',
          'id': 7,
          'result': [1],
        }),
        isTrue,
      );
      expect(
        jsonDeepEquals(_decode(onSocket), {
          'id': 7,
          'result': [1],
        }),
        isTrue,
      );
      expect(onEvent!.startsWith('{"jsonrpc":"2.0","id":7,'), isTrue);
    });

    test('an error reply on the event session has the same body with "jsonrpc":"2.0"', () async {
      final reply = _decode(await dispatcher.handle('{"id":3,"method":"Nope","params":[]}', _event()));
      expect(reply['jsonrpc'], '2.0');
      expect((reply['error'] as Map)['name'], 'JSONRPCError');
    });
  });

  group('signals', () {
    test('a WebSocket signal is an id-numbered KPRPCListener call, counting from 1', () {
      final first = dispatcher.buildSignal(4, kind: KprpcSessionKind.websocket);
      final second = dispatcher.buildSignal(8, kind: KprpcSessionKind.websocket);
      expect(
        jsonDeepEquals(jsonDecode(first), {
          'id': 1,
          'method': 'KPRPCListener',
          'params': [4],
        }),
        isTrue,
      );
      expect(
        jsonDeepEquals(jsonDecode(second), {
          'id': 2,
          'method': 'KPRPCListener',
          'params': [8],
        }),
        isTrue,
      );
    });

    test('an event session signal is a notification with "jsonrpc":"2.0" and no id', () {
      final text = dispatcher.buildSignal(8, kind: KprpcSessionKind.event);
      expect(
        jsonDeepEquals(jsonDecode(text), {
          'jsonrpc': '2.0',
          'method': 'KPRPCListener',
          'params': [8],
        }),
        isTrue,
      );
      expect(text, '{"jsonrpc":"2.0","method":"KPRPCListener","params":[8]}');
    });

    test('the event session counter does not advance the WebSocket counter', () {
      dispatcher.buildSignal(4, kind: KprpcSessionKind.event);
      final socket = dispatcher.buildSignal(4, kind: KprpcSessionKind.websocket);
      expect(jsonDecode(socket), {
        'id': 1,
        'method': 'KPRPCListener',
        'params': [4],
      });
    });
  });

  group('errors from handlers', () {
    test('an unexpected exception is a generic error, and its message is not sent', () async {
      dispatcher.register('Explode', (params, context) async => throw StateError('hunter2 is the password'));
      final reply = _decode(await dispatcher.handle('{"id":10,"method":"Explode","params":["hunter2"]}', _websocket()));
      final error = reply['error'] as Map;
      expect(error['message'], 'The JSON-RPC request could not be completed due to an error.');
      expect(error['errors'], [
        {'name': 'StateError', 'message': 'The JSON-RPC request could not be completed due to an error.'},
      ]);
      expect(jsonEncode(reply), isNot(contains('hunter2')));
    });

    test('a KprpcMethodException keeps its message and type name', () async {
      dispatcher.register(
        'Typed',
        (params, context) async => throw const KprpcMethodException('nope', typeName: 'InvalidOperationException'),
      );
      final reply = _decode(await dispatcher.handle('{"id":11,"method":"Typed","params":[]}', _websocket()));
      expect(
        jsonDeepEquals(reply, {
          'id': 11,
          'error': {
            'name': 'JSONRPCError',
            'message': 'nope',
            'errors': [
              {'name': 'InvalidOperationException', 'message': 'nope'},
            ],
          },
        }),
        isTrue,
      );
    });
  });

  group('logging', () {
    final events = <OutputEvent>[];
    void capture(OutputEvent event) => events.add(event);

    setUp(() {
      events.clear();
      Logger.addOutputListener(capture);
    });

    tearDown(() => Logger.removeOutputListener(capture));

    test('a normal call logs nothing at info or above', () async {
      await dispatcher.handle('{"id":1,"method":"Echo","params":["hunter2"]}', _websocket());
      await dispatcher.handle('{"id":2,"method":"Features","params":[]}', _event());
      final loud = events.where((event) => event.level.value >= Level.info.value);
      expect(loud, isEmpty);
    });

    test('a failing handler logs its type, never its parameters', () async {
      dispatcher.register('Explode', (params, context) async => throw StateError('hunter2 is the password'));
      await dispatcher.handle('{"id":10,"method":"Explode","params":["hunter2"]}', _websocket());
      final text = events.expand((event) => event.lines).join('\n');
      expect(text, contains('StateError'));
      expect(text, isNot(contains('hunter2')));
    });
  });
}
