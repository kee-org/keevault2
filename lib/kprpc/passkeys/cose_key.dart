import 'dart:typed_data';

import 'cbor_writer.dart';

/// COSE_Key encoding for ES256 (ECDSA P-256 with SHA-256) public keys. Port of KeePassRPC `Passkeys/CoseKey.cs`.
///
/// The map is in CTAP2 canonical order: kty 2 (EC2), alg -7 (ES256), crv 1 (P-256), x and y as 32-byte big-endian
/// coordinates.
class CoseKey {
  CoseKey._();

  static const int _coordinateLength = 32;

  /// `A5 01 02 03 26 20 01 21 58 20 <x> 22 58 20 <y>` for 32-byte [x] and [y].
  static Uint8List es256Public(Uint8List x, Uint8List y) {
    _checkCoordinate(x, 'x');
    _checkCoordinate(y, 'y');

    final writer = CborWriter()
      ..writeMapHeader(5)
      ..writeUnsigned(1)
      ..writeUnsigned(2)
      ..writeUnsigned(3)
      ..writeNegative(-7)
      ..writeNegative(-1)
      ..writeUnsigned(1)
      ..writeNegative(-2)
      ..writeBytes(x)
      ..writeNegative(-3)
      ..writeBytes(y);
    return writer.toBytes();
  }

  static void _checkCoordinate(Uint8List coordinate, String name) {
    if (coordinate.length != _coordinateLength) {
      throw ArgumentError.value(coordinate.length, name, 'P-256 coordinates must be 32 bytes.');
    }
  }
}
