import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

Uint8List _b(List<int> bytes) => Uint8List.fromList(bytes);

/// Runs [body] and asserts it throws [SshWireException] (and nothing else, such as a RangeError).
void expectWireError(void Function() body, {String? reason}) {
  expect(body, throwsA(isA<SshWireException>()), reason: reason);
}

void main() {
  group('SshReader primitives', () {
    test('reads byte, bool, uint32 and uint64 in big-endian order', () {
      final reader = SshReader(_b([0x7F, 0x01, 0x00, 0x00, 0x00, 0x2A, 0, 0, 0, 0, 0, 0, 0, 0x08]));
      expect(reader.readByte(), 0x7F);
      expect(reader.readBool(), isTrue);
      expect(reader.readUint32(), 42);
      expect(reader.readUint64(), BigInt.from(8));
      reader.expectEnd();
    });

    test('uint32 is big-endian and reads the full unsigned range', () {
      expect(SshReader(_b([0xFF, 0xFF, 0xFF, 0xFF])).readUint32(), 0xFFFFFFFF);
      expect(SshReader(_b([0x01, 0x02, 0x03, 0x04])).readUint32(), 0x01020304);
    });

    test('uint64 returns an exact BigInt, including the maximum', () {
      expect(SshReader(_b(List.filled(8, 0xFF))).readUint64(), (BigInt.one << 64) - BigInt.one);
      expect(SshReader(_b([0, 0, 0, 1, 0, 0, 0, 0])).readUint64(), BigInt.one << 32);
    });

    test('bool accepts only 0 and 1', () {
      expect(SshReader(_b([0])).readBool(), isFalse);
      expect(SshReader(_b([1])).readBool(), isTrue);
      expectWireError(() => SshReader(_b([2])).readBool());
      expectWireError(() => SshReader(_b([0xFF])).readBool());
    });

    test('readBytes rejects a negative length and lengths past the end', () {
      expectWireError(() => SshReader(_b([1, 2])).readBytes(-1));
      expectWireError(() => SshReader(_b([1, 2])).readBytes(3));
      expect(SshReader(_b([1, 2])).readBytes(2), [1, 2]);
    });

    test('readString checks the length against the remaining bytes and returns a view', () {
      final data = _b([0, 0, 0, 3, 9, 8, 7, 6]);
      final reader = SshReader(data);
      final s = reader.readString();
      expect(s, [9, 8, 7]);
      expect(reader.remaining, 1);
      data[4] = 0xAA;
      expect(s[0], 0xAA, reason: 'readString returns a view, not a copy');
    });

    test('readString rejects a length prefix larger than the buffer, without slicing', () {
      expectWireError(() => SshReader(_b([0xFF, 0xFF, 0xFF, 0xFF, 1, 2])).readString());
      expectWireError(() => SshReader(_b([0, 0, 0, 5, 1, 2, 3, 4])).readString());
    });

    test('readRest returns the unread bytes and consumes them', () {
      final reader = SshReader(_b([1, 2, 3, 4]), start: 1);
      expect(reader.readRest(), [2, 3, 4]);
      expect(reader.isAtEnd, isTrue);
      expect(reader.readRest(), isEmpty);
    });

    test('expectEnd throws on trailing bytes and passes at the end', () {
      expectWireError(() => SshReader(_b([1])).expectEnd());
      final reader = SshReader(_b([1]));
      reader.readByte();
      reader.expectEnd();
    });

    test('a reader over a sub-range never reads outside it', () {
      final reader = SshReader(_b([1, 2, 3, 4, 5]), start: 1, end: 3);
      expect(reader.remaining, 2);
      expectWireError(() => reader.readBytes(3));
      expect(reader.readBytes(2), [2, 3]);
      expectWireError(() => reader.readByte());
    });

    test('invalid reader bounds are a wire error', () {
      expectWireError(() => SshReader(_b([1, 2]), start: 3));
      expectWireError(() => SshReader(_b([1, 2]), start: -1));
      expectWireError(() => SshReader(_b([1, 2]), end: 3));
    });

    test('readStringUtf8 decodes strict UTF-8 and rejects invalid sequences', () {
      expect(SshReader(_b([0, 0, 0, 3, 0x61, 0xC3, 0xA9])).readStringUtf8().length, 2);
      expectWireError(() => SshReader(_b([0, 0, 0, 1, 0xFF])).readStringUtf8());
    });
  });

  group('SshReader mpint', () {
    // RFC 4251 section 5 examples and the boundaries around the sign bit.
    final vectors = <BigInt, List<int>>{
      BigInt.zero: [],
      BigInt.from(127): [0x7F],
      BigInt.from(128): [0x00, 0x80],
      BigInt.from(256): [0x01, 0x00],
      BigInt.from(0x9a378f9b2e332a7): [0x09, 0xa3, 0x78, 0xf9, 0xb2, 0xe3, 0x32, 0xa7],
      BigInt.from(-1): [0xFF],
      BigInt.from(-128): [0x80],
      BigInt.from(-129): [0xFF, 0x7F],
      BigInt.from(-255): [0xFF, 0x01],
      BigInt.from(-256): [0xFF, 0x00],
      BigInt.from(-32768): [0x80, 0x00],
    };

    vectors.forEach((value, bytes) {
      test('decodes $value from its minimal encoding', () {
        final encoded = [0, 0, 0, bytes.length, ...bytes];
        expect(SshReader(_b(encoded)).readMpint(), value);
      });
    });

    test('rejects a non-minimal positive encoding (redundant leading zero)', () {
      expectWireError(() => SshReader(_b([0, 0, 0, 2, 0x00, 0x7F])).readMpint());
    });

    test('rejects a single zero byte (zero must be empty)', () {
      expectWireError(() => SshReader(_b([0, 0, 0, 1, 0x00])).readMpint());
    });

    test('rejects a non-minimal negative encoding (redundant leading 0xff)', () {
      expectWireError(() => SshReader(_b([0, 0, 0, 2, 0xFF, 0x80])).readMpint());
    });

    test('rejects negative values when unsigned is required', () {
      expectWireError(() => SshReader(_b([0, 0, 0, 1, 0x80])).readMpint(unsigned: true));
      expect(SshReader(_b([0, 0, 0, 2, 0x00, 0x80])).readMpint(unsigned: true), BigInt.from(128));
      expect(SshReader(_b([0, 0, 0, 0])).readMpint(unsigned: true), BigInt.zero);
    });

    test('truncated mpint is a wire error', () {
      expectWireError(() => SshReader(_b([0, 0, 0, 4, 1, 2])).readMpint());
    });
  });

  group('SshReader name-list', () {
    test('reads comma-separated names', () {
      final bytes = 'aes128-ctr,aes256-ctr'.codeUnits;
      final data = _b([0, 0, 0, bytes.length, ...bytes]);
      expect(SshReader(data).readNameList(), ['aes128-ctr', 'aes256-ctr']);
    });

    test('an empty string is an empty list', () {
      expect(SshReader(_b([0, 0, 0, 0])).readNameList(), isEmpty);
    });

    test('rejects empty names, spaces, control characters and non-ASCII bytes', () {
      final bad = <List<int>>[
        'a,,b'.codeUnits,
        ',a'.codeUnits,
        'a,'.codeUnits,
        'a b'.codeUnits,
        [0x61, 0x01],
        [0x61, 0xC3, 0xA9],
      ];
      for (final bytes in bad) {
        final data = _b([0, 0, 0, bytes.length, ...bytes]);
        expectWireError(() => SshReader(data).readNameList(), reason: bytes.toString());
      }
    });
  });

  group('SshWriter', () {
    test('writes each type in wire format and round-trips through SshReader', () {
      final writer = SshWriter()
        ..writeByte(0x0D)
        ..writeBool(true)
        ..writeUint32(0xDEADBEEF)
        ..writeUint64((BigInt.one << 63) + BigInt.from(5))
        ..writeString([1, 2, 3])
        ..writeStringUtf8('hi')
        ..writeMpint(BigInt.from(-129))
        ..writeNameList(['ssh-ed25519', 'rsa-sha2-256']);
      final reader = SshReader(writer.toBytes());
      expect(reader.readByte(), 0x0D);
      expect(reader.readBool(), isTrue);
      expect(reader.readUint32(), 0xDEADBEEF);
      expect(reader.readUint64(), (BigInt.one << 63) + BigInt.from(5));
      expect(reader.readString(), [1, 2, 3]);
      expect(reader.readStringUtf8(), 'hi');
      expect(reader.readMpint(), BigInt.from(-129));
      expect(reader.readNameList(), ['ssh-ed25519', 'rsa-sha2-256']);
      reader.expectEnd();
    });

    test('writeMpint produces minimal encodings', () {
      Uint8List encode(BigInt v) => (SshWriter()..writeMpint(v)).toBytes();
      expect(encode(BigInt.zero), [0, 0, 0, 0]);
      expect(encode(BigInt.from(128)), [0, 0, 0, 2, 0x00, 0x80]);
      expect(encode(BigInt.from(127)), [0, 0, 0, 1, 0x7F]);
      expect(encode(BigInt.from(-128)), [0, 0, 0, 1, 0x80]);
      expect(encode(BigInt.from(-129)), [0, 0, 0, 2, 0xFF, 0x7F]);
    });

    test('rejects out-of-range numbers and bad name-lists', () {
      expectWireError(() => SshWriter().writeByte(256));
      expectWireError(() => SshWriter().writeByte(-1));
      expectWireError(() => SshWriter().writeUint32(0x100000000));
      expectWireError(() => SshWriter().writeUint32(-1));
      expectWireError(() => SshWriter().writeUint64(BigInt.one << 64));
      expectWireError(() => SshWriter().writeUint64(BigInt.from(-1)));
      expectWireError(() => SshWriter().writeNameList(['a,b']));
      expectWireError(() => SshWriter().writeNameList(['']));
      expectWireError(() => SshWriter().writeNameList(['a b']));
    });
  });
}
