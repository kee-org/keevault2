import 'dart:typed_data';

import 'package:public_suffix/public_suffix.dart';

/// Helpers shared by the passkey tests. Byte values are written as lowercase hex, as in the C# tests.

/// The suffix list of KeePassRPCTest's `PublicSuffixTestData.cs`, as Dart rules. The RP ID tests use this instead of
/// the app's list, as the C# tests do, so that their results do not depend on the machine's list.
final SuffixRules testSuffixFixture = SuffixRules.fromString('''
// test fixture: ICANN section
com
de
io
uk
co.uk
// ===BEGIN PRIVATE DOMAINS===
github.io
''');

/// The bytes of a lowercase or uppercase hex string.
Uint8List hexBytes(String hex) {
  final result = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < result.length; i++) {
    result[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return result;
}

/// Lowercase hex of [bytes].
String toHex(List<int> bytes) {
  final buffer = StringBuffer();
  for (final byte in bytes) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// [length] bytes, all [value].
Uint8List fill(int length, int value) => Uint8List(length)..fillRange(0, length, value);

/// The SHA-256 of "example.com". The C# tests pin it with sha256sum.
const String exampleComRpIdHashHex = 'a379a6f6eeafb9a55e378c118034e2751e682fab9f2d30ab13d2125586ce1947';

/// The SHA-256 of "localhost".
const String localhostRpIdHashHex = '49960de5880e8c687434170f6476605b8fe4aeb9a28632c7995cf3ba831d9763';

/// The COSE key used by the C# tests: x = 0x11 * 32, y = 0x22 * 32.
const String coseKeyHex =
    'a501020326200121582011111111111111111111111111111111111111111111111111111111111111112258202222222222222222222222222222222222222222222222222222222222222222';
