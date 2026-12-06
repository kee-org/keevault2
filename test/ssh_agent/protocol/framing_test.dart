import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/protocol/framing.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

Uint8List _b(List<int> bytes) => Uint8List.fromList(bytes);

Uint8List _body(int length, [int seed = 1]) => Uint8List.fromList(List.generate(length, (i) => (i * 31 + seed) & 0xFF));

void main() {
  group('encodeSshAgentFrame', () {
    test('prefixes the body with its uint32 big-endian length', () {
      expect(encodeSshAgentFrame(_b([11])), [0, 0, 0, 1, 11]);
      expect(encodeSshAgentFrame(_b([13, 1, 2])), [0, 0, 0, 3, 13, 1, 2]);
    });

    test('accepts a body of exactly sshAgentMaxFrameBytes', () {
      final frame = encodeSshAgentFrame(_body(sshAgentMaxFrameBytes));
      expect(frame.length, sshAgentMaxFrameBytes + 4);
    });

    test('rejects an empty body and a body over the limit', () {
      expect(() => encodeSshAgentFrame(Uint8List(0)), throwsA(isA<SshAgentFrameException>()));
      expect(() => encodeSshAgentFrame(_body(sshAgentMaxFrameBytes + 1)), throwsA(isA<SshAgentFrameException>()));
    });

    test('sshAgentMaxFrameBytes is 256 KiB', () {
      expect(sshAgentMaxFrameBytes, 256 * 1024);
    });
  });

  group('SshAgentFrameDecoder', () {
    test('decodes one whole frame', () {
      final decoder = SshAgentFrameDecoder();
      final frames = decoder.add(encodeSshAgentFrame(_b([11])));
      expect(frames, hasLength(1));
      expect(frames.single, [11]);
      expect(decoder.isIdle, isTrue);
    });

    test('decodes several frames in one chunk, in order', () {
      final decoder = SshAgentFrameDecoder();
      final chunk = _b([
        ...encodeSshAgentFrame(_b([11])),
        ...encodeSshAgentFrame(_b([13, 9, 9])),
        ...encodeSshAgentFrame(_b([27, 0, 0, 0, 0])),
      ]);
      final frames = decoder.add(chunk);
      expect(frames.map((f) => f.toList()).toList(), [
        [11],
        [13, 9, 9],
        [27, 0, 0, 0, 0],
      ]);
    });

    test('handles every split point of a two-frame stream', () {
      final stream = _b([...encodeSshAgentFrame(_body(7, 3)), ...encodeSshAgentFrame(_body(40, 5))]);
      final expected = [_body(7, 3), _body(40, 5)];
      for (var split = 0; split <= stream.length; split++) {
        final decoder = SshAgentFrameDecoder();
        final frames = <Uint8List>[
          ...decoder.add(Uint8List.sublistView(stream, 0, split)),
          ...decoder.add(Uint8List.sublistView(stream, split)),
        ];
        expect(
          frames.map((f) => f.toList()).toList(),
          expected.map((f) => f.toList()).toList(),
          reason: 'split $split',
        );
        expect(decoder.isIdle, isTrue, reason: 'split $split');
      }
    });

    test('decodes byte by byte', () {
      final stream = encodeSshAgentFrame(_body(20, 2));
      final decoder = SshAgentFrameDecoder();
      final frames = <Uint8List>[];
      for (final byte in stream) {
        frames.addAll(decoder.add(_b([byte])));
      }
      expect(frames, hasLength(1));
      expect(frames.single, _body(20, 2));
    });

    test('returned frames do not share memory with the input chunk', () {
      final chunk = encodeSshAgentFrame(_b([1, 2, 3]));
      final frames = SshAgentFrameDecoder().add(chunk);
      chunk.fillRange(0, chunk.length, 0xEE);
      expect(frames.single, [1, 2, 3]);
    });

    test('a zero length is rejected', () {
      final decoder = SshAgentFrameDecoder();
      expect(() => decoder.add(_b([0, 0, 0, 0])), throwsA(isA<SshAgentFrameException>()));
    });

    test('a length over the limit is rejected as soon as the header is complete, before any body arrives', () {
      final decoder = SshAgentFrameDecoder();
      final header = ByteData(4)..setUint32(0, sshAgentMaxFrameBytes + 1, Endian.big);
      expect(
        () => decoder.add(header.buffer.asUint8List()),
        throwsA(isA<SshAgentFrameException>()),
        reason: 'no body bytes were supplied, so the error must come from the header alone',
      );
    });

    test('a length of 0xFFFFFFFF is rejected without allocating a body', () {
      final decoder = SshAgentFrameDecoder();
      expect(() => decoder.add(_b([0xFF, 0xFF, 0xFF, 0xFF])), throwsA(isA<SshAgentFrameException>()));
    });

    test('a length equal to the limit is accepted', () {
      final decoder = SshAgentFrameDecoder();
      final frames = decoder.add(encodeSshAgentFrame(_body(sshAgentMaxFrameBytes)));
      expect(frames.single.length, sshAgentMaxFrameBytes);
    });

    test('a custom limit is honoured', () {
      final decoder = SshAgentFrameDecoder(maxFrameBytes: 4);
      expect(() => decoder.add(encodeSshAgentFrame(_body(5))), throwsA(isA<SshAgentFrameException>()));
    });

    test('after an error the decoder stays failed, even for valid input', () {
      final decoder = SshAgentFrameDecoder();
      expect(() => decoder.add(_b([0, 0, 0, 0])), throwsA(isA<SshAgentFrameException>()));
      expect(() => decoder.add(encodeSshAgentFrame(_b([11]))), throwsA(isA<SshAgentFrameException>()));
    });

    test('frame errors are SshWireException too', () {
      expect(() => SshAgentFrameDecoder().add(_b([0, 0, 0, 0])), throwsA(isA<SshWireException>()));
    });

    test('a partial frame is buffered until complete', () {
      final decoder = SshAgentFrameDecoder();
      expect(decoder.add(_b([0, 0, 0, 3, 11])), isEmpty);
      expect(decoder.isIdle, isFalse);
      expect(decoder.add(_b([1])), isEmpty);
      expect(decoder.add(_b([2])).single, [11, 1, 2]);
      expect(decoder.isIdle, isTrue);
    });
  });
}
