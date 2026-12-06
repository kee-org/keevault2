import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/protocol/extensions.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

Uint8List _b(List<int> bytes) => Uint8List.fromList(bytes);

void main() {
  final hostKey = _b([0, 0, 0, 3, 1, 2, 3]);
  final sessionId = _b(List.generate(32, (i) => i));
  final signature = _b([0, 0, 0, 4, 9, 9, 9, 9]);

  group('session-bind@openssh.com', () {
    test('extension names', () {
      expect(sshAgentExtensionSessionBind, 'session-bind@openssh.com');
      expect(sshAgentExtensionQuery, 'query');
    });

    test('parses hostkey, session id, signature and is_forwarding', () {
      final message = SessionBindMessage(
        hostKey: hostKey,
        sessionId: sessionId,
        signature: signature,
        isForwarding: true,
      );
      final parsed = SessionBindMessage.parse(message.encodePayload());
      expect(parsed.hostKey, hostKey);
      expect(parsed.sessionId, sessionId);
      expect(parsed.signature, signature);
      expect(parsed.isForwarding, isTrue);
    });

    test('is_forwarding false round-trips', () {
      final payload = SessionBindMessage(
        hostKey: hostKey,
        sessionId: sessionId,
        signature: signature,
        isForwarding: false,
      ).encodePayload();
      expect(SessionBindMessage.parse(payload).isForwarding, isFalse);
      expect(payload.last, 0);
    });

    test('the full EXTENSION request parses to the name and the payload', () {
      final payload = SessionBindMessage(
        hostKey: hostKey,
        sessionId: sessionId,
        signature: signature,
        isForwarding: false,
      ).encodePayload();
      final request = parseSshAgentRequest(encodeExtensionRequest(sshAgentExtensionSessionBind, payload));
      expect(request, isA<SshAgentExtensionRequest>());
      final ext = request as SshAgentExtensionRequest;
      expect(ext.name, sshAgentExtensionSessionBind);
      expect(SessionBindMessage.parse(ext.payload).sessionId, sessionId);
    });

    test('truncated at every offset is a wire error', () {
      final payload = SessionBindMessage(
        hostKey: hostKey,
        sessionId: sessionId,
        signature: signature,
        isForwarding: true,
      ).encodePayload();
      for (var cut = 0; cut < payload.length; cut++) {
        expect(
          () => SessionBindMessage.parse(Uint8List.sublistView(payload, 0, cut)),
          throwsA(isA<SshWireException>()),
          reason: 'cut at $cut',
        );
      }
    });

    test('a forwarding flag other than 0 or 1 is malformed', () {
      final payload = SessionBindMessage(
        hostKey: hostKey,
        sessionId: sessionId,
        signature: signature,
        isForwarding: true,
      ).encodePayload();
      payload[payload.length - 1] = 2;
      expect(() => SessionBindMessage.parse(payload), throwsA(isA<SshWireException>()));
    });

    test('trailing bytes after is_forwarding are malformed', () {
      final payload = _b([
        ...SessionBindMessage(
          hostKey: hostKey,
          sessionId: sessionId,
          signature: signature,
          isForwarding: false,
        ).encodePayload(),
        0,
      ]);
      expect(() => SessionBindMessage.parse(payload), throwsA(isA<SshWireException>()));
    });

    test('a length prefix larger than the payload is malformed', () {
      expect(() => SessionBindMessage.parse(_b([0xFF, 0xFF, 0xFF, 0xFF, 1])), throwsA(isA<SshWireException>()));
    });

    test('parse does not check the signature (verification is policy work)', () {
      final parsed = SessionBindMessage.parse(
        SessionBindMessage(
          hostKey: _b([1]),
          sessionId: _b([2]),
          signature: _b([3]),
          isForwarding: false,
        ).encodePayload(),
      );
      expect(parsed.signature, [3]);
    });
  });

  group('query extension reply', () {
    test('is EXTENSION_RESPONSE, then the string query, then each supported name as a string', () {
      final body = encodeQueryReply(['query', 'session-bind@openssh.com']);
      expect(body[0], sshAgentExtensionResponse);
      final reader = SshReader(body, start: 1);
      expect(reader.readStringUtf8(), 'query');
      expect(reader.readStringUtf8(), 'query');
      expect(reader.readStringUtf8(), 'session-bind@openssh.com');
      reader.expectEnd();
    });

    test('an empty list still names query', () {
      final reader = SshReader(encodeQueryReply(const []), start: 1);
      expect(reader.readStringUtf8(), 'query');
      reader.expectEnd();
    });
  });
}
