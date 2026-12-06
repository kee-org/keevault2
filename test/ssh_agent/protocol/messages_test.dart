import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

Uint8List _b(List<int> bytes) => Uint8List.fromList(bytes);

void main() {
  group('message numbers match RFC 9987', () {
    test('every number', () {
      expect(sshAgentFailure, 5);
      expect(sshAgentSuccess, 6);
      expect(sshAgentRequestIdentities, 11);
      expect(sshAgentIdentitiesAnswer, 12);
      expect(sshAgentSignRequest, 13);
      expect(sshAgentSignResponse, 14);
      expect(sshAgentAddIdentity, 17);
      expect(sshAgentRemoveIdentity, 18);
      expect(sshAgentRemoveAllIdentities, 19);
      expect(sshAgentAddSmartcardKey, 20);
      expect(sshAgentRemoveSmartcardKey, 21);
      expect(sshAgentLock, 22);
      expect(sshAgentUnlock, 23);
      expect(sshAgentAddIdConstrained, 25);
      expect(sshAgentAddSmartcardKeyConstrained, 26);
      expect(sshAgentExtension, 27);
      expect(sshAgentExtensionFailure, 28);
      expect(sshAgentExtensionResponse, 29);
      expect(sshAgentRsaSha2_256Flag, 2);
      expect(sshAgentRsaSha2_512Flag, 4);
    });
  });

  group('parseSshAgentRequest', () {
    test('REQUEST_IDENTITIES', () {
      final request = parseSshAgentRequest(encodeIdentitiesRequest());
      expect(request, isA<SshAgentRequestIdentities>());
      expect(request.type, 11);
    });

    test('REQUEST_IDENTITIES with trailing bytes is malformed', () {
      expect(() => parseSshAgentRequest(_b([11, 0])), throwsA(isA<SshWireException>()));
    });

    test('SIGN_REQUEST carries key blob, data and flags', () {
      final body = encodeSignRequest(keyBlob: _b([1, 2, 3]), data: _b([4, 5]), flags: sshAgentRsaSha2_512Flag);
      final request = parseSshAgentRequest(body);
      expect(request, isA<SshAgentSignRequest>());
      final sign = request as SshAgentSignRequest;
      expect(sign.keyBlob, [1, 2, 3]);
      expect(sign.data, [4, 5]);
      expect(sign.flags, 4);
      expect(sign.type, 13);
    });

    test('SIGN_REQUEST with unknown flag bits is parsed, for the session to reject', () {
      final body = encodeSignRequest(keyBlob: _b([1]), data: _b([2]), flags: 0x80000001);
      expect((parseSshAgentRequest(body) as SshAgentSignRequest).flags, 0x80000001);
    });

    test('SIGN_REQUEST with trailing bytes is malformed', () {
      final body = encodeSignRequest(keyBlob: _b([1]), data: _b([2]), flags: 0);
      expect(() => parseSshAgentRequest(_b([...body, 0])), throwsA(isA<SshWireException>()));
    });

    test('SIGN_REQUEST truncated at every offset is a wire error', () {
      final body = encodeSignRequest(keyBlob: _b([1, 2, 3, 4]), data: _b([5, 6, 7]), flags: 2);
      for (var cut = 0; cut < body.length; cut++) {
        final truncated = Uint8List.sublistView(body, 0, cut);
        expect(() => parseSshAgentRequest(truncated), throwsA(isA<SshWireException>()), reason: 'cut at $cut');
      }
    });

    test('an empty body is malformed', () {
      expect(() => parseSshAgentRequest(Uint8List(0)), throwsA(isA<SshWireException>()));
    });

    test('EXTENSION returns the name and the untouched payload', () {
      final body = encodeExtensionRequest('query', _b([9, 8]));
      final request = parseSshAgentRequest(body);
      expect(request, isA<SshAgentExtensionRequest>());
      final ext = request as SshAgentExtensionRequest;
      expect(ext.name, 'query');
      expect(ext.payload, [9, 8]);
      expect(ext.type, 27);
    });

    test('EXTENSION with no payload has an empty payload', () {
      final ext = parseSshAgentRequest(encodeExtensionRequest('query')) as SshAgentExtensionRequest;
      expect(ext.payload, isEmpty);
    });

    test('EXTENSION with a non-UTF-8 name is malformed', () {
      expect(() => parseSshAgentRequest(_b([27, 0, 0, 0, 1, 0xFF])), throwsA(isA<SshWireException>()));
    });

    test('EXTENSION with a name length past the end is malformed', () {
      expect(() => parseSshAgentRequest(_b([27, 0, 0, 0, 40, 0x71])), throwsA(isA<SshWireException>()));
    });

    test('add, remove, smartcard, lock and unlock are parsed as unsupported with their type', () {
      for (final type in [17, 18, 19, 20, 21, 22, 23, 25, 26]) {
        final request = parseSshAgentRequest(_b([type, 1, 2, 3]));
        expect(request, isA<SshAgentUnsupportedRequest>(), reason: 'type $type');
        expect(request.type, type);
      }
    });

    test('an unknown type is unsupported and its body is not parsed', () {
      final request = parseSshAgentRequest(_b([200, 0xFF, 0xFF, 0xFF, 0xFF]));
      expect(request, isA<SshAgentUnsupportedRequest>());
      expect(request.type, 200);
    });

    test('the sealed request type is exhaustive over the four variants', () {
      String describe(SshAgentRequest request) => switch (request) {
        SshAgentRequestIdentities() => 'identities',
        SshAgentSignRequest() => 'sign',
        SshAgentExtensionRequest() => 'extension',
        SshAgentUnsupportedRequest() => 'unsupported',
      };
      expect(describe(parseSshAgentRequest(_b([11]))), 'identities');
      expect(describe(parseSshAgentRequest(_b([99]))), 'unsupported');
    });
  });

  group('SshAgentResponse', () {
    test('failure, success and extension failure have empty bodies', () {
      expect(SshAgentResponse.failure(), [5]);
      expect(SshAgentResponse.success(), [6]);
      expect(SshAgentResponse.extensionFailure(), [28]);
    });

    test('identitiesAnswer writes the count, then key blob and comment strings', () {
      final body = SshAgentResponse.identitiesAnswer([
        SshAgentIdentity(keyBlob: _b([1, 2]), comment: 'work'),
        SshAgentIdentity(keyBlob: Uint8List(0), comment: ''),
      ]);
      final reader = SshReader(body);
      expect(reader.readByte(), 12);
      expect(reader.readUint32(), 2);
      expect(reader.readString(), [1, 2]);
      expect(reader.readStringUtf8(), 'work');
      expect(reader.readString(), isEmpty);
      expect(reader.readStringUtf8(), '');
      reader.expectEnd();
    });

    test('identitiesAnswer with no keys', () {
      expect(SshAgentResponse.identitiesAnswer(const []), [12, 0, 0, 0, 0]);
    });

    test('signResponse wraps the signature blob in a string', () {
      expect(SshAgentResponse.signResponse(_b([7, 8])), [14, 0, 0, 0, 2, 7, 8]);
    });

    test('extensionResponse is type 29 followed by the payload', () {
      expect(SshAgentResponse.extensionResponse(_b([1, 2, 3])), [29, 1, 2, 3]);
    });

    test('responses and requests use the same frame-level message numbers', () {
      final sign = encodeSignRequest(keyBlob: _b([1]), data: _b([2]), flags: 0);
      expect(sign[0], sshAgentSignRequest);
      expect(SshAgentResponse.signResponse(_b([1]))[0], sshAgentSignResponse);
    });
  });
}
