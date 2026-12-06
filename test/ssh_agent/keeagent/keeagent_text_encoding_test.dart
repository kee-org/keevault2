import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_text_encoding.dart';

Uint8List _bytes(List<int> values) => Uint8List.fromList(values);

void main() {
  group('KeeAgentTextEncoding.decode', () {
    test('UTF-16LE with a BOM', () {
      final decoded = KeeAgentTextEncoding.decode(_bytes([0xFF, 0xFE, 0x3C, 0x00, 0x41, 0x00]));
      expect(decoded.encoding, KeeAgentEncoding.utf16LeBom);
      expect(decoded.text, '<A');
    });

    test('UTF-16LE without a BOM, sniffed from "<" followed by NUL', () {
      final decoded = KeeAgentTextEncoding.decode(_bytes([0x3C, 0x00, 0x41, 0x00]));
      expect(decoded.encoding, KeeAgentEncoding.utf16LeNoBom);
      expect(decoded.text, '<A');
    });

    test('UTF-8 with a BOM', () {
      final decoded = KeeAgentTextEncoding.decode(_bytes([0xEF, 0xBB, 0xBF, 0x3C, 0x41]));
      expect(decoded.encoding, KeeAgentEncoding.utf8Bom);
      expect(decoded.text, '<A');
    });

    test('UTF-8 without a BOM, sniffed from "<"', () {
      final decoded = KeeAgentTextEncoding.decode(_bytes('<?xml?>'.codeUnits));
      expect(decoded.encoding, KeeAgentEncoding.utf8);
      expect(decoded.text, '<?xml?>');
    });

    test('surrogate pairs survive UTF-16 decoding', () {
      // U+1F600 is D83D DE00 in UTF-16LE.
      final decoded = KeeAgentTextEncoding.decode(_bytes([0x3C, 0x00, 0x3D, 0xD8, 0x00, 0xDE]));
      expect(decoded.text, '<\u{1F600}');
    });

    test('rejects an odd number of UTF-16 bytes', () {
      expect(() => KeeAgentTextEncoding.decode(_bytes([0x3C, 0x00, 0x41])), throwsA(isA<KeeAgentFormatException>()));
    });

    test('rejects UTF-16BE', () {
      expect(
        () => KeeAgentTextEncoding.decode(_bytes([0xFE, 0xFF, 0x00, 0x3C])),
        throwsA(isA<KeeAgentFormatException>()),
      );
    });

    test('rejects invalid UTF-8', () {
      expect(() => KeeAgentTextEncoding.decode(_bytes([0x3C, 0xFF, 0xFE])), throwsA(isA<KeeAgentFormatException>()));
    });

    test('rejects empty and unrecognised input', () {
      expect(() => KeeAgentTextEncoding.decode(_bytes([])), throwsA(isA<KeeAgentFormatException>()));
      expect(() => KeeAgentTextEncoding.decode(_bytes([0x41, 0x42])), throwsA(isA<KeeAgentFormatException>()));
    });
  });

  group('KeeAgentTextEncoding.encodeUtf16LeNoBom', () {
    test('writes little-endian code units with no BOM', () {
      expect(KeeAgentTextEncoding.encodeUtf16LeNoBom('<a'), _bytes([0x3C, 0x00, 0x61, 0x00]));
    });

    test('writes a surrogate pair as two code units, matching UTF-16LE', () {
      final bytes = KeeAgentTextEncoding.encodeUtf16LeNoBom('a\u{1F600}');
      expect(bytes, _bytes([0x61, 0x00, 0x3D, 0xD8, 0x00, 0xDE]));
    });

    test('round trips through decode, including non-ASCII text', () {
      const text = 'Kee Vault é 中 \u{1F600} end';
      final decoded = KeeAgentTextEncoding.decode(KeeAgentTextEncoding.encodeUtf16LeNoBom('<$text'));
      expect(decoded.text, '<$text');
      expect(decoded.encoding, KeeAgentEncoding.utf16LeNoBom);
    });
  });
}
