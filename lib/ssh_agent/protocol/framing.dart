import 'dart:math' as math;
import 'dart:typed_data';

import 'ssh_wire.dart';

/// Largest agent message body accepted or produced, in bytes (the length prefix is not counted).
const int sshAgentMaxFrameBytes = 256 * 1024;

/// A frame length is outside the allowed range: zero, or larger than the decoder's limit. Thrown before the body is
/// buffered. Extends [SshWireException] so callers that catch wire errors also catch framing errors.
class SshAgentFrameException extends SshWireException {
  const SshAgentFrameException(super.message);
}

/// Prefixes an agent message body with its uint32 big-endian length.
///
/// [body] is the message type byte followed by the contents. Empty bodies and bodies longer than
/// [sshAgentMaxFrameBytes] are rejected.
Uint8List encodeSshAgentFrame(Uint8List body) {
  if (body.isEmpty) throw const SshAgentFrameException('empty agent frame');
  if (body.length > sshAgentMaxFrameBytes) {
    throw SshAgentFrameException('agent frame of ${body.length} bytes exceeds $sshAgentMaxFrameBytes');
  }
  final out = Uint8List(4 + body.length);
  ByteData.sublistView(out).setUint32(0, body.length, Endian.big);
  out.setRange(4, out.length, body);
  return out;
}

/// Splits a byte stream into agent message bodies.
///
/// Accepts input split at any boundary. Each complete frame is returned as a fresh buffer that does not share memory
/// with the input. A zero length or a length above [maxFrameBytes] throws [SshAgentFrameException] as soon as the
/// four length bytes are complete, before any body is allocated. After any error the decoder stays failed: every
/// later call throws, so a broken stream cannot resynchronise.
class SshAgentFrameDecoder {
  SshAgentFrameDecoder({this.maxFrameBytes = sshAgentMaxFrameBytes});

  final int maxFrameBytes;

  final Uint8List _header = Uint8List(4);
  int _headerLength = 0;
  int _expectedLength = -1;
  Uint8List? _body;
  int _bodyLength = 0;
  bool _failed = false;

  /// True when no partial frame is buffered.
  bool get isIdle => _expectedLength < 0 && _headerLength == 0;

  /// Feeds [chunk] and returns every frame body it completes, in order.
  List<Uint8List> add(Uint8List chunk) {
    if (_failed) throw const SshAgentFrameException('decoder has failed');
    final frames = <Uint8List>[];
    try {
      var offset = 0;
      while (offset < chunk.length) {
        if (_expectedLength < 0) {
          final take = math.min(4 - _headerLength, chunk.length - offset);
          _header.setRange(_headerLength, _headerLength + take, chunk, offset);
          _headerLength += take;
          offset += take;
          if (_headerLength == 4) {
            final length = ByteData.sublistView(_header).getUint32(0, Endian.big);
            if (length == 0) throw const SshAgentFrameException('zero-length agent frame');
            if (length > maxFrameBytes) {
              throw SshAgentFrameException('agent frame of $length bytes exceeds $maxFrameBytes');
            }
            _expectedLength = length;
            _body = Uint8List(length);
            _bodyLength = 0;
          }
        } else {
          final body = _body!;
          final take = math.min(_expectedLength - _bodyLength, chunk.length - offset);
          body.setRange(_bodyLength, _bodyLength + take, chunk, offset);
          _bodyLength += take;
          offset += take;
          if (_bodyLength == _expectedLength) {
            frames.add(body);
            _resetFrame();
          }
        }
      }
    } catch (_) {
      _failed = true;
      _resetFrame();
      rethrow;
    }
    return frames;
  }

  void _resetFrame() {
    _headerLength = 0;
    _expectedLength = -1;
    _body = null;
    _bodyLength = 0;
  }
}
