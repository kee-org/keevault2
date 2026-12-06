import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/protocol/extensions.dart';
import 'package:keevault/ssh_agent/protocol/framing.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

// Deterministic fuzzing. Each property runs a fixed number of seeded iterations. A non-SshWireException error (RangeError,
// FormatException, ...) escapes the try/catch and fails the test, which is the point.

const int _seed = 0x5EED5517;

Uint8List _randomBytes(Random random, int length) =>
    Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));

/// Runs [body], accepting only SshWireException (which includes SshAgentFrameException) as a failure.
/// Returns true if [body] completed, false if it threw a wire error.
bool _wireOrOk(void Function() body) {
  try {
    body();
    return true;
  } on SshWireException {
    return false;
  }
}

Uint8List _mutate(Random random, Uint8List input) {
  final out = Uint8List.fromList(input);
  switch (random.nextInt(4)) {
    case 0:
      // Flip some bytes.
      final flips = 1 + random.nextInt(4);
      for (var i = 0; i < flips && out.isNotEmpty; i++) {
        out[random.nextInt(out.length)] = random.nextInt(256);
      }
      return out;
    case 1:
      // Truncate.
      return Uint8List.sublistView(out, 0, out.isEmpty ? 0 : random.nextInt(out.length + 1));
    case 2:
      // Append junk.
      return Uint8List.fromList([...out, ..._randomBytes(random, 1 + random.nextInt(8))]);
    default:
      // Overwrite a 4-byte run with an extreme length value, which is the usual overflow attempt.
      if (out.length < 4) return out;
      final at = random.nextInt(out.length - 3);
      const extremes = [0x00000000, 0x00000001, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFE, 0xFFFFFFFF];
      final value = extremes[random.nextInt(extremes.length)];
      out[at] = (value >> 24) & 0xFF;
      out[at + 1] = (value >> 16) & 0xFF;
      out[at + 2] = (value >> 8) & 0xFF;
      out[at + 3] = value & 0xFF;
      return out;
  }
}

List<Uint8List> _validMessages() {
  final keyBlob = Uint8List.fromList(List.generate(51, (i) => i));
  final data = Uint8List.fromList(List.generate(64, (i) => 255 - i));
  return [
    encodeIdentitiesRequest(),
    encodeSignRequest(keyBlob: keyBlob, data: data, flags: sshAgentRsaSha2_256Flag),
    encodeExtensionRequest('query'),
    encodeExtensionRequest(
      sshAgentExtensionSessionBind,
      SessionBindMessage(hostKey: keyBlob, sessionId: data, signature: keyBlob, isForwarding: true).encodePayload(),
    ),
    SshAgentResponse.identitiesAnswer([SshAgentIdentity(keyBlob: keyBlob, comment: 'fuzz')]),
    SshAgentResponse.signResponse(data),
  ];
}

void main() {
  test('random bodies: parseSshAgentRequest returns or throws only SshWireException', () {
    final random = Random(_seed);
    var parsed = 0;
    for (var i = 0; i < 10000; i++) {
      final body = _randomBytes(random, random.nextInt(300));
      if (_wireOrOk(() => parseSshAgentRequest(body))) parsed++;
    }
    // Most random bodies are malformed, but some (unknown types) parse. Both outcomes must be exercised.
    expect(parsed, greaterThan(0));
    expect(parsed, lessThan(10000));
  });

  test('mutated valid messages: parseSshAgentRequest returns or throws only SshWireException', () {
    final random = Random(_seed + 1);
    final seeds = _validMessages();
    for (var i = 0; i < 10000; i++) {
      final base = seeds[random.nextInt(seeds.length)];
      final mutated = _mutate(random, base);
      _wireOrOk(() {
        final request = parseSshAgentRequest(mutated);
        if (request is SshAgentExtensionRequest) {
          // The extension payload parser is the next layer that sees these bytes.
          _wireOrOk(() => SessionBindMessage.parse(request.payload));
        }
      });
    }
  });

  test('mutated valid streams: the frame decoder throws only SshWireException', () {
    final random = Random(_seed + 2);
    final seeds = _validMessages();
    for (var i = 0; i < 4000; i++) {
      final stream = <int>[];
      final frames = 1 + random.nextInt(3);
      for (var f = 0; f < frames; f++) {
        stream.addAll(encodeSshAgentFrame(seeds[random.nextInt(seeds.length)]));
      }
      final mutated = _mutate(random, Uint8List.fromList(stream));
      final decoder = SshAgentFrameDecoder();
      var offset = 0;
      _wireOrOk(() {
        while (offset < mutated.length) {
          final take = 1 + random.nextInt(16);
          final end = min(mutated.length, offset + take);
          for (final body in decoder.add(Uint8List.sublistView(mutated, offset, end))) {
            _wireOrOk(() => parseSshAgentRequest(body));
          }
          offset = end;
        }
      });
    }
  });

  test('random streams with random chunking: decoder returns or throws only SshWireException', () {
    final random = Random(_seed + 3);
    for (var i = 0; i < 4000; i++) {
      final decoder = SshAgentFrameDecoder();
      final stream = _randomBytes(random, random.nextInt(600));
      var offset = 0;
      _wireOrOk(() {
        while (offset < stream.length) {
          final end = min(stream.length, offset + 1 + random.nextInt(32));
          decoder.add(Uint8List.sublistView(stream, offset, end));
          offset = end;
        }
      });
    }
  });

  test('valid frames split at random points always decode to the originals', () {
    final random = Random(_seed + 4);
    for (var i = 0; i < 500; i++) {
      final bodies = List.generate(1 + random.nextInt(4), (_) => _randomBytes(random, 1 + random.nextInt(2000)));
      final stream = Uint8List.fromList([for (final b in bodies) ...encodeSshAgentFrame(b)]);
      final decoder = SshAgentFrameDecoder();
      final decoded = <Uint8List>[];
      var offset = 0;
      while (offset < stream.length) {
        final end = min(stream.length, offset + 1 + random.nextInt(97));
        decoded.addAll(decoder.add(Uint8List.sublistView(stream, offset, end)));
        offset = end;
      }
      expect(decoded.length, bodies.length);
      for (var j = 0; j < bodies.length; j++) {
        expect(decoded[j], bodies[j]);
      }
    }
  });

  test('random reader operations on random bytes throw only SshWireException', () {
    final random = Random(_seed + 5);
    for (var i = 0; i < 10000; i++) {
      final reader = SshReader(_randomBytes(random, random.nextInt(64)));
      for (var step = 0; step < 12 && !reader.isAtEnd; step++) {
        final op = random.nextInt(9);
        _wireOrOk(() {
          switch (op) {
            case 0:
              reader.readByte();
            case 1:
              reader.readBool();
            case 2:
              reader.readUint32();
            case 3:
              reader.readUint64();
            case 4:
              reader.readString();
            case 5:
              reader.readMpint(unsigned: random.nextBool());
            case 6:
              reader.readNameList();
            case 7:
              reader.readStringUtf8();
            default:
              // Length values from negative through past the end.
              reader.readBytes(random.nextInt(200) - 20);
          }
        });
      }
    }
  });

  test('huge uint32 length prefixes are refused before any allocation', () {
    final random = Random(_seed + 6);
    for (var i = 0; i < 2000; i++) {
      // A 4-byte prefix that can never fit in the 8 bytes that follow: the check must fail on the prefix alone.
      final length = 9 + random.nextInt(0xFFFFFFFF - 9);
      final bytes = Uint8List(12)..buffer.asByteData().setUint32(0, length, Endian.big);
      expect(() => SshReader(bytes).readString(), throwsA(isA<SshWireException>()), reason: 'length $length');
    }
  });

  test('truncation at every offset of a valid message throws only SshWireException', () {
    for (final body in _validMessages()) {
      for (var cut = 0; cut < body.length; cut++) {
        _wireOrOk(() => parseSshAgentRequest(Uint8List.sublistView(body, 0, cut)));
      }
    }
  });

  test('mpint and name-list truncated at every offset throw only SshWireException', () {
    final mpint = (SshWriter()..writeMpint(BigInt.parse('-123456789012345678901234567890'))).toBytes();
    final names = (SshWriter()..writeNameList(['ssh-ed25519', 'rsa-sha2-512', 'ecdsa-sha2-nistp256'])).toBytes();
    for (var cut = 0; cut < mpint.length; cut++) {
      expect(
        () => SshReader(Uint8List.sublistView(mpint, 0, cut)).readMpint(),
        throwsA(isA<SshWireException>()),
        reason: 'mpint cut $cut',
      );
    }
    for (var cut = 0; cut < names.length; cut++) {
      _wireOrOk(() => SshReader(Uint8List.sublistView(names, 0, cut)).readNameList());
    }
    expect(SshReader(names).readNameList(), ['ssh-ed25519', 'rsa-sha2-512', 'ecdsa-sha2-nistp256']);
  });
}
