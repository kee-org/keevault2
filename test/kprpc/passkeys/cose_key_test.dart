import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/cose_key.dart';

import 'cbor_test_reader.dart';
import 'passkey_test_support.dart';

// Port of KeePassRPCTest/CoseKeyTests.cs. Test names match the C# names.
//
// Not ported: Es256KeyRejectsNullCoordinates. The Dart parameters are non-nullable, so the compiler rules null out.
void main() {
  group('CoseKeyTests', () {
    test('Es256KeyMatchesPinnedBytes', () {
      // A5 01 02 03 26 20 01 21 58 20 <x> 22 58 20 <y>
      final key = CoseKey.es256Public(fill(32, 0x11), fill(32, 0x22));

      expect(toHex(key), 'a5010203262001215820${'1' * 64}225820${'2' * 64}');
      expect(key, hasLength(77));
    });

    test('Es256KeyEncodesCoordinatesWithLeadingZeros', () {
      final x = fill(32, 0x00)..[31] = 0x01;
      final key = CoseKey.es256Public(x, fill(32, 0xff));

      expect(toHex(key), 'a5010203262001215820${'0' * 62}01225820${'f' * 64}');
    });

    test('Es256KeyDecodesToFiveCanonicallyOrderedEntries', () {
      final key = CoseKey.es256Public(fill(32, 0x11), fill(32, 0x22));

      final map = CborTestReader.read(key) as List<MapEntry<Object?, Object?>>;

      expect(map, hasLength(5));
      expect(map[0].key, 1);
      expect(map[0].value, 2);
      expect(map[1].key, 3);
      expect(map[1].value, -7);
      expect(map[2].key, -1);
      expect(map[2].value, 1);
      expect(map[3].key, -2);
      expect(map[3].value, fill(32, 0x11));
      expect(map[4].key, -3);
      expect(map[4].value, fill(32, 0x22));
    });

    test('Es256KeyRejectsWrongCoordinateLengths', () {
      expect(() => CoseKey.es256Public(fill(31, 0x11), fill(32, 0x22)), throwsArgumentError);
      expect(() => CoseKey.es256Public(fill(32, 0x11), fill(33, 0x22)), throwsArgumentError);
      expect(() => CoseKey.es256Public(fill(0, 0x11), fill(32, 0x22)), throwsArgumentError);
    });
  });
}
