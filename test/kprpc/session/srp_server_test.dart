import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto/crypto.dart' as digest;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/session/kprpc_error_code.dart';
import 'package:keevault/kprpc/session/srp_server.dart';

import 'session_support.dart';

String _sha256Hex(String text) => hex.encode(digest.sha256.convert(utf8.encode(text)).bytes);

BigInt _hexBig(String text) => BigInt.parse(text, radix: 16);

/// The client side of the same SRP variant, written independently of the server class so that the vectors' client
/// values (A, S.client, M.client, M2.client, K) are checked too.
final class _ClientSrp {
  _ClientSrp({required this.x, required this.a, required this.bigB});

  final BigInt x;
  final BigInt a;
  final BigInt bigB;

  static final BigInt _n = KprpcSrpServer.modulusN;
  static final BigInt _g = KprpcSrpServer.generatorG;
  static final BigInt _k = KprpcSrpServer.multiplierK;

  BigInt get bigA => _g.modPow(a, _n);

  String get aText => bigA.toRadixString(16).toUpperCase();

  // u uses the B text exactly as the server sent it.
  BigInt uFor(String bText) => _hexBig(_sha256Hex(aText + bText));

  BigInt sharedS(String bText) {
    final u = uFor(bText);
    final base = (bigB - _k * _g.modPow(x, _n)) % _n;
    return base.modPow(a + u * x, _n);
  }

  String m(String bText) {
    final s = sharedS(bText).toRadixString(16).toUpperCase();
    return _sha256Hex(aText + bText + s);
  }

  String m2(String bText) {
    final s = sharedS(bText).toRadixString(16).toUpperCase();
    return _sha256Hex(aText + m(bText).toLowerCase() + s);
  }

  String key(String bText) {
    final s = sharedS(bText).toRadixString(16).toUpperCase();
    return _sha256Hex(s);
  }
}

void main() {
  group('pairing password', () {
    test('matches the typed password of every pairing vector', () {
      for (final id in ['srp-1', 'srp-2', 'srp-3-leading-zero-A', 'srp-4-leading-zero-S']) {
        final c = srpCase(id);
        expect(kprpcPairingCode(bytesOf(c['password']['pw4'] as String)), c['password']['typed'], reason: id);
      }
    });

    test('srp-5: the server code differs from the typed code, and the server x uses the server code', () {
      final c = srpCase('srp-5-wrong-password');
      final serverCode = kprpcPairingCode(bytesOf(c['password']['pw4'] as String));
      expect(serverCode, isNot(c['password']['typed']));
      final server = KprpcSrpServer(random: ScriptedRandom([c['s']['randomBytes'] as String]).draw);
      server.calculatePasswordHash(serverCode);
      expect(server.x.toRadixString(16), c['x']['hex']);
    });

    test('edge values, including high bytes that a 32-bit shift would get wrong', () {
      expect(kprpcPairingCode(Uint8List.fromList([0, 0, 0, 0])), 'y');
      expect(kprpcPairingCode(Uint8List.fromList([0xff, 0xff, 0xff, 0xff])), 'd999999');
      expect(kprpcPairingCode(Uint8List.fromList([0, 0, 0, 0x80])), 'nyyyyyy');
      expect(() => kprpcPairingCode(Uint8List(3)), throwsArgumentError);
    });

    test('codes are 1 to 7 characters from the alphabet and never start with y', () {
      final random = ScriptedRandom(List.generate(200, (i) => hex.encode(List.filled(4, i * 37 % 256))));
      for (var i = 0; i < 200; i++) {
        final code = kprpcPairingCode(random.draw(4));
        expect(code.length, inInclusiveRange(1, 7));
        expect(code.startsWith('y') && code.length > 1, isFalse, reason: code);
        for (final c in code.split('')) {
          expect(kprpcPairingAlphabet.contains(c), isTrue);
        }
      }
    });
  });

  for (final id in ['srp-1', 'srp-2', 'srp-3-leading-zero-A', 'srp-4-leading-zero-S', 'srp-5-wrong-password']) {
    group(id, () {
      final c = srpCase(id);
      final pw4 = c['password']['pw4'] as String;
      final salt = c['s']['randomBytes'] as String;
      final bRandom = c['b']['randomBytes'] as String;
      final clientA = (c['wire']['identifyToServer'] as String);
      final clientAText = wireJson(clientA)['srp']['A'] as String;

      late KprpcSrpServer server;
      late String serverCode;

      setUp(() {
        serverCode = kprpcPairingCode(bytesOf(pw4));
        // SRP draws the salt then b. The 4 pairing-code bytes are drawn by the session, not by SRP.
        server = KprpcSrpServer(random: ScriptedRandom([salt, bRandom]).draw);
      });

      test('salt s, x and v', () {
        expect(server.calculatePasswordHash(serverCode), c['s']['decimal']);
        expect(server.saltDecimal, c['s']['decimal']);
        expect(server.x.toRadixString(16), c['x']['hex']);
        expect(server.v.toRadixString(16), c['v']['hex']);
      });

      test('b and B (unreduced, uppercase on the wire)', () {
        server.calculatePasswordHash(serverCode);
        expect(server.setup(), c['B']['hex'].toString().toUpperCase());
        expect(server.b.toRadixString(16), c['b']['hex']);
        expect(server.bigB.toRadixString(16), (c['B']['hex'] as String).toLowerCase());
        expect(server.bHex, (c['B']['hex'] as String).toUpperCase());
        expect(server.bigB > KprpcSrpServer.modulusN, isTrue, reason: 'B is not reduced mod N');
      });

      test('client A, u, S, M, M2 and K on both sides', () {
        server.calculatePasswordHash(serverCode);
        server.setup();

        // The client derives x from the password it typed, which is the server's password except in srp-5.
        final clientX = _hexBig(_sha256Hex((c['s']['decimal'] as String) + (c['password']['typed'] as String)));
        final client = _ClientSrp(
          x: clientX,
          a: _hexBig(c['a']['randomBytes'] as String),
          bigB: _hexBig(c['B']['hex'] as String),
        );
        final bText = c['B']['hex'] as String;
        expect(client.aText, (c['A']['hex'] as String).toUpperCase());
        expect(client.uFor(bText.toUpperCase()).toRadixString(16), c['u']['hex']);
        expect(client.sharedS(bText.toUpperCase()).toRadixString(16), c['S']['client']);
        expect(client.m(bText.toUpperCase()).toLowerCase(), c['M']['client']);
        expect(client.m2(bText.toUpperCase()).toLowerCase(), c['M2']['client']);
        expect(client.key(bText.toUpperCase()), c['K']['hex']);

        expect(server.handshake(clientAText), KprpcErrorCode.success);
        expect(server.bigA.toRadixString(16), (c['A']['hex'] as String).toLowerCase());
        expect(server.u.toRadixString(16), c['u']['hex']);
        expect(server.sharedS.toRadixString(16), c['S']['server']);
        expect(server.m.toLowerCase(), c['M']['server']);
        expect(server.m2, (c['M2']['server'] as String).toUpperCase());
      });

      test('authenticate accepts the vector M only for the matching password', () {
        server.calculatePasswordHash(serverCode);
        server.setup();
        expect(server.handshake(clientAText), KprpcErrorCode.success);
        expect(server.handshakeComplete, isTrue);
        expect(server.authenticated, isFalse);
        expect(() => server.key, throwsStateError);

        final clientM = c['M']['client'] as String;
        if (id == 'srp-5-wrong-password') {
          expect(server.authenticate(clientM), isFalse);
          expect(server.authenticated, isFalse);
          expect(() => server.key, throwsStateError);
        } else {
          expect(server.authenticate(clientM.toUpperCase()), isTrue, reason: 'comparison ignores case');
          expect(server.authenticated, isTrue);
          expect(server.key, c['K']['hex']);
        }
      });
    });
  }

  group('handshake rejects bad A', () {
    KprpcSrpServer prepared() {
      final c = srpCase('srp-1');
      final server = KprpcSrpServer(
        random: ScriptedRandom([c['s']['randomBytes'] as String, c['b']['randomBytes'] as String]).draw,
      );
      server.calculatePasswordHash(kprpcPairingCode(bytesOf(c['password']['pw4'] as String)));
      server.setup();
      return server;
    }

    test('A of zero, and A equal to N, are AUTH_INVALID_PARAM', () {
      expect(prepared().handshake('0'), KprpcErrorCode.authInvalidParam);
      expect(
        prepared().handshake(KprpcSrpServer.modulusN.toRadixString(16).toUpperCase()),
        KprpcErrorCode.authInvalidParam,
      );
    });

    test('A that is not hex, empty or too long is AUTH_INVALID_PARAM', () {
      expect(prepared().handshake(''), KprpcErrorCode.authInvalidParam);
      expect(prepared().handshake('12G4'), KprpcErrorCode.authInvalidParam);
      expect(prepared().handshake('-1'), KprpcErrorCode.authInvalidParam);
      expect(prepared().handshake('f' * (KprpcSrpServer.maxClientAHexLength + 1)), KprpcErrorCode.authInvalidParam);
    });

    test('the longest A accepted is as long as N (128 hex digits), and one digit more is refused', () {
      expect(KprpcSrpServer.maxClientAHexLength, 128);
      expect(KprpcSrpServer.modulusN.toRadixString(16).length, 128);
      // 128 digits and not a multiple of N: N + 1 would need 128 digits too, so use N - 1.
      final belowN = (KprpcSrpServer.modulusN - BigInt.one).toRadixString(16);
      expect(belowN.length, 128);
      expect(prepared().handshake(belowN), KprpcErrorCode.success);
      expect(prepared().handshake('1${'0' * 128}'), KprpcErrorCode.authInvalidParam);
    });

    test('setup must run before handshake', () {
      final server = KprpcSrpServer(random: ScriptedRandom([]).draw);
      expect(() => server.handshake('AB'), throwsStateError);
    });
  });

  test('the fixed parameters match SRP.cs', () {
    final constants = vectors['constants'] as Map<String, dynamic>;
    expect(KprpcSrpServer.modulusN.toRadixString(16), constants['N']);
    expect(KprpcSrpServer.generatorG, BigInt.from(2));
    expect(KprpcSrpServer.multiplierK.toRadixString(16), constants['k']);
    expect(kprpcProtocolVersion, (vectors['version'] as Map<String, dynamic>)['csharp']);
  });

  test('secureRandomBytes returns the requested length', () {
    expect(secureRandomBytes(32).length, 32);
    expect(secureRandomBytes(4).length, 4);
  });
}
