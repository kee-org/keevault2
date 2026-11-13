import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/custom_password_profile.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';

import 'fake_vault_port.dart';

// The GeneratePasswordFromProfile JSON-RPC method: the reply shape, the error names and texts, and member names in any
// case. Run with: flutter test test/kprpc/service/generate_password_from_profile_test.dart

const _alnum = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
const _noFeatures = <String>[];

class _Server {
  _Server() : port = FakeKprpcVaultPort(openFile: null) {
    KprpcService(port, standardIconsBase64: const []).registerOn(dispatcher);
  }

  final FakeKprpcVaultPort port;
  final KprpcDispatcher dispatcher = KprpcDispatcher();

  Future<Map<String, dynamic>> call(
    Object? profile, {
    Object? url = 'https://a.example/',
    KprpcSessionKind session = KprpcSessionKind.websocket,
    String method = 'GeneratePasswordFromProfile',
  }) async {
    final text = await dispatcher.handle(
      jsonEncode({
        'id': 7,
        'method': method,
        'params': [profile, url],
      }),
      KprpcCallContext(features: _noFeatures, sessionKind: session),
    );
    expect(text, isNotNull);
    return jsonDecode(text!) as Map<String, dynamic>;
  }
}

Map<String, dynamic> _error(Map<String, dynamic> reply) {
  expect(reply.containsKey('result'), isFalse);
  final error = reply['error'] as Map<String, dynamic>;
  expect(error['name'], 'JSONRPCError');
  final errors = error['errors'] as List<dynamic>;
  expect(errors, hasLength(1));
  final first = errors.single as Map<String, dynamic>;
  expect(error['message'], first['message']);
  return first;
}

void main() {
  const profile = {
    'length': 14,
    'allowedChars': _alnum,
    'requiredCharSets': ['0123456789', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'],
    'maxConsecutiveRepeats': 1,
    'excludeLookAlike': true,
    'noRepeatingCharacters': false,
  };

  test('a valid request returns a string password that satisfies the profile', () async {
    final server = _Server();
    final reply = await server.call(profile);

    expect(reply['id'], 7);
    final password = reply['result'];
    expect(password, isA<String>());
    final prepared = CustomPasswordProfile.prepare(CustomPasswordProfileDto.fromJson(profile));
    expect(CustomPasswordProfile.isValidResult(password as String, prepared), isTrue);
    expect(password.length, 14);
    for (final c in CustomPasswordProfile.lookAlikeChars.split('')) {
      expect(password.contains(c), isFalse);
    }
  });

  test('every request gets a fresh password', () async {
    final server = _Server();
    final seen = <String>{};
    for (var i = 0; i < 20; i++) {
      seen.add((await server.call(profile))['result'] as String);
    }
    expect(seen.length, greaterThan(15));
  });

  test('it needs no client feature and works while the vault is locked, on both session kinds', () async {
    final server = _Server();
    for (final kind in KprpcSessionKind.values) {
      final reply = await server.call(profile, session: kind);
      expect(reply['result'], isA<String>(), reason: kind.name);
    }
    expect(server.port.unlockRequests, 0);
  });

  test('the method name is found in any case, as Jayrock finds it', () async {
    final server = _Server();
    final reply = await server.call(profile, method: 'generatepasswordfromprofile');
    expect(reply['result'], isA<String>());
  });

  test('member names are matched in any case, and absent options take their defaults', () async {
    final server = _Server();
    final reply = await server.call({
      'LENGTH': 5,
      'ALLOWEDCHARS': 'ab',
      'RequiredCharSets': ['a', 'b'],
      'MaxConsecutiveRepeats': 1,
    });
    final password = reply['result'] as String;
    expect(password.length, 5);
    expect(CustomPasswordProfile.satisfiesMaxConsecutive(password, 1), isTrue);
    expect(password, anyOf('ababa', 'babab'));
  });

  test('unknown members are ignored and the URL is not needed', () async {
    final server = _Server();
    final reply = await server.call({'length': 3, 'allowedChars': 'xyz', 'colour': 'red'}, url: null);
    expect((reply['result'] as String).length, 3);
  });

  test('a null profile is the "profile is required" ArgumentException', () async {
    final error = _error(await _Server().call(null));
    expect(error['name'], 'ArgumentException');
    expect(error['message'], 'A password profile is required.');
  });

  test('a missing profile parameter is the same error', () async {
    final server = _Server();
    final text = await server.dispatcher.handle(
      '{"id":3,"method":"GeneratePasswordFromProfile","params":[]}',
      const KprpcCallContext(features: _noFeatures, sessionKind: KprpcSessionKind.websocket),
    );
    final error = _error(jsonDecode(text!) as Map<String, dynamic>);
    expect(error['message'], 'A password profile is required.');
  });

  test('an invalid profile is an ArgumentException with the C# text', () async {
    final server = _Server();
    final cases = <Map<String, Object?>, String>{
      {'length': 0, 'allowedChars': 'abc'}: 'Password profile length must be between 1 and 256 characters, not 0.',
      {'length': 257, 'allowedChars': 'abc'}: 'Password profile length must be between 1 and 256 characters, not 257.',
      {'length': 8}: 'Password profile allowedChars must contain at least one character.',
      {'length': 8, 'allowedChars': 'abc😀'}:
          'Password profile allowedChars must contain only Basic Multilingual Plane characters.',
      {'length': 8, 'allowedChars': 'a\tb'}: 'Password profile allowedChars must not contain control characters.',
      {'length': 8, 'allowedChars': 'abc', 'maxConsecutiveRepeats': -1}:
          'Password profile maxConsecutiveRepeats must be 0 (no limit) or greater, not -1.',
      {'length': 8, 'allowedChars': 'O0Il1|', 'excludeLookAlike': true}:
          'Password profile allowedChars has no characters left after look-alike characters are excluded.',
      {
        'length': 8,
        'allowedChars': 'abc',
        'requiredCharSets': ['xyz'],
      }: 'Password profile requiredCharSets[0] has no characters that are allowed by allowedChars.',
      {
        'length': 8,
        'allowedChars': 'abc',
        'requiredCharSets': ['a', null],
      }: 'Password profile requiredCharSets[1] must not be empty.',
      {
        'length': 1,
        'allowedChars': 'abc',
        'requiredCharSets': ['a', 'b'],
      }: 'Password profile has 2 requiredCharSets but a length of 1. Each required set needs its own character, so the '
          'length must be at least the number of sets.',
    };
    for (final entry in cases.entries) {
      final error = _error(await server.call(entry.key));
      expect(error['name'], 'ArgumentException', reason: '${entry.key}');
      expect(error['message'], entry.value, reason: '${entry.key}');
    }
  });

  test('a profile that is not a JSON object, or has a member of the wrong type, is an ArgumentException', () async {
    final server = _Server();
    for (final bad in <Object?>[
      'abc',
      12,
      true,
      [1, 2],
    ]) {
      final error = _error(await server.call(bad));
      expect(error['name'], 'ArgumentException', reason: '$bad');
      expect(error['message'], 'The password profile must be a JSON object.', reason: '$bad');
    }

    for (final bad in <Map<String, Object?>>[
      {'length': 'SECRET', 'allowedChars': 'abc'},
      {'length': 8, 'allowedChars': 'abc', 'requiredCharSets': 'SECRET'},
      {'length': 8, 'allowedChars': 5},
    ]) {
      final error = _error(await server.call(bad));
      expect(error['name'], 'ArgumentException', reason: '$bad');
      expect(error['message'], startsWith('The password profile is not valid: '), reason: '$bad');
      expect(error['message'], isNot(contains('SECRET')));
    }
  });

  test('an unsatisfiable profile is refused up front and never answered with a result', () async {
    // The generator's own InvalidOperationException cannot be provoked through a profile that prepare accepts.
    final error = _error(
      await _Server().call({
        'length': 2,
        'allowedChars': 'ab',
        'requiredCharSets': ['a', 'a'],
        'noRepeatingCharacters': true,
      }),
    );
    expect(error['name'], 'ArgumentException');
    expect(
      error['message'],
      'Password profile requiredCharSets cannot all be satisfied when noRepeatingCharacters is set, because some sets '
      'need the same character.',
    );
  });

  test('an error never contains the allowed characters', () async {
    final error = _error(
      await _Server().call({
        'length': 0,
        'allowedChars': 'sEcReTcHaRs',
        'requiredCharSets': ['sEcReT'],
      }),
    );
    expect(error['message'], isNot(contains('sEcReT')));
  });

  test('the result is a bare string on the event session, with the jsonrpc member first', () async {
    final server = _Server();
    final text = await server.dispatcher.handle(
      jsonEncode({
        'id': 1,
        'method': 'GeneratePasswordFromProfile',
        'params': [
          {'length': 4, 'allowedChars': 'q'},
          'u',
        ],
      }),
      const KprpcCallContext(features: _noFeatures, sessionKind: KprpcSessionKind.event),
    );
    final reply = jsonDecode(text!) as Map<String, dynamic>;
    expect(reply['jsonrpc'], '2.0');
    expect(reply['result'], 'qqqq');
  });

  group('GeneratePasswordFromProfileWithoutBackup', () {
    const method = 'GeneratePasswordFromProfileWithoutBackup';

    test('a valid profile returns a string password that satisfies it', () async {
      final server = _Server();
      final reply = await server.call(profile, method: method);

      expect(reply['id'], 7);
      final password = reply['result'];
      expect(password, isA<String>());
      final prepared = CustomPasswordProfile.prepare(CustomPasswordProfileDto.fromJson(profile));
      expect(CustomPasswordProfile.isValidResult(password as String, prepared), isTrue);
      expect(password.length, 14);
    });

    test('an invalid profile gives the same error as GeneratePasswordFromProfile', () async {
      final server = _Server();
      final cases = <Object?>[
        null,
        'abc',
        {'length': 0, 'allowedChars': 'abc'},
        {'length': 257, 'allowedChars': 'abc'},
        {'length': 8},
        {'length': 8, 'allowedChars': 'abc', 'maxConsecutiveRepeats': -1},
        {'length': 'SECRET', 'allowedChars': 'abc'},
      ];
      for (final bad in cases) {
        final expected = _error(await server.call(bad));
        final actual = _error(await server.call(bad, method: method));
        expect(actual, expected, reason: '$bad');
      }
      expect(
        _error(await server.call({'length': 0, 'allowedChars': 'abc'}, method: method))['name'],
        'ArgumentException',
      );
    });

    test('a missing profile parameter is the same error as GeneratePasswordFromProfile', () async {
      final server = _Server();
      final text = await server.dispatcher.handle(
        '{"id":3,"method":"$method","params":[]}',
        const KprpcCallContext(features: _noFeatures, sessionKind: KprpcSessionKind.websocket),
      );
      final error = _error(jsonDecode(text!) as Map<String, dynamic>);
      expect(error['name'], 'ArgumentException');
      expect(error['message'], 'A password profile is required.');
    });

    test('extra parameters are dropped, so a url does not change the reply', () async {
      final server = _Server();
      final text = await server.dispatcher.handle(
        '{"id":4,"method":"$method","params":[{"length":4,"allowedChars":"q"},"u","extra"]}',
        const KprpcCallContext(features: _noFeatures, sessionKind: KprpcSessionKind.event),
      );
      final reply = jsonDecode(text!) as Map<String, dynamic>;
      expect(reply['result'], 'qqqq');
    });
  });
}
