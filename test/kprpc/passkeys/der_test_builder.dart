import 'dart:convert';
import 'dart:typed_data';

import 'passkey_test_support.dart';

/// Hex, DER and PEM builders for the key and signature tests. Deliberately independent of the production writers, so that a
/// bug in a writer cannot hide a bug in a reader. Port of the `DerBuild` class in KeePassRPCTest/Pkcs8Tests.cs.
class DerBuild {
  DerBuild._();

  /// Concatenates byte lists.
  static Uint8List concat(List<List<int>> parts) {
    final builder = BytesBuilder(copy: false);
    for (final part in parts) {
      builder.add(part);
    }
    return builder.toBytes();
  }

  /// Bytes [offset] to the end of [source].
  static Uint8List slice(Uint8List source, int offset) => Uint8List.sublistView(source, offset);

  /// A DER element with a minimal definite length.
  static Uint8List element(int tag, [List<List<int>> parts = const []]) {
    final content = concat(parts);
    final header = <int>[tag];
    if (content.length < 0x80) {
      header.add(content.length);
    } else if (content.length <= 0xFF) {
      header
        ..add(0x81)
        ..add(content.length);
    } else {
      header
        ..add(0x82)
        ..add(content.length >> 8)
        ..add(content.length & 0xFF);
    }
    return concat([header, content]);
  }

  /// A small non-negative INTEGER.
  static Uint8List integer(int value) => element(0x02, [
    [value],
  ]);

  /// `[0] { OID }` with the OID given as its content hex.
  static Uint8List curveParameters(String oidContentHex) => element(0xA0, [
    element(0x06, [hexBytes(oidContentHex)]),
  ]);

  /// `[1] { BIT STRING 00 04 x y }`.
  static Uint8List publicKey(Uint8List x, Uint8List y) => element(0xA1, [
    element(0x03, [
      [0x00, 0x04],
      x,
      y,
    ]),
  ]);

  /// SEC1 ECPrivateKey: `SEQUENCE { INTEGER 1, OCTET STRING d, [0] params, [1] public key }`, with the optional parts omitted
  /// when null.
  static Uint8List sec1(Uint8List d, Uint8List? parameters, Uint8List? publicKey) {
    return element(0x30, [
      integer(1),
      element(0x04, [d]),
      ?parameters,
      ?publicKey,
    ]);
  }

  /// PKCS#8 with the standard ecPublicKey and prime256v1 algorithm identifier.
  static Uint8List pkcs8(Uint8List sec1Der) {
    return pkcs8Raw(
      element(0x06, [hexBytes('2A8648CE3D0201')]),
      element(0x06, [hexBytes('2A8648CE3D030107')]),
      sec1Der,
    );
  }

  /// PKCS#8 with an arbitrary algorithm identifier: the OID element and an optional parameters element.
  static Uint8List pkcs8Raw(Uint8List algorithmOid, Uint8List? algorithmParameters, Uint8List sec1Der) {
    final algorithm = algorithmParameters == null
        ? element(0x30, [algorithmOid])
        : element(0x30, [algorithmOid, algorithmParameters]);
    return element(0x30, [
      integer(0),
      algorithm,
      element(0x04, [sec1Der]),
    ]);
  }

  /// A PEM block with the given label: 64-character base64 lines, each ending in LF.
  static String pem(String label, Uint8List der) {
    final b64 = base64.encode(der);
    final sb = StringBuffer('-----BEGIN $label-----\n');
    for (var i = 0; i < b64.length; i += 64) {
      final stop = i + 64 < b64.length ? i + 64 : b64.length;
      sb.write('${b64.substring(i, stop)}\n');
    }
    sb.write('-----END $label-----\n');
    return sb.toString();
  }
}
