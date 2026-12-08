// The three passkey methods through the dispatcher, on both session kinds (plan P4.3). The C# counterparts are
// KeePassRPCTest/PasskeyServiceTests.cs, NoPromptTests.cs, PersistenceTests.cs and KpexInteropTests.cs; the names below
// carry the plan items they check (14.2 and 14.3 are the request rules, 14.4 the encodings, 14.6 the storage, 14.7 the
// durable write, 10.1 and 10.2 the flows, F-02 the no-prompt rule, F-14 the byte comparisons, D6 the durable write).
//
// The reply of every create and get is checked the way the extension checks it (serverResultVerification.ts): the flags,
// the sign count, the AAGUID, the credential id, the RP ID hash, and for a get the DER signature over
// authenticatorData || SHA-256(clientDataJson), verified with pointycastle against the COSE key of the create.
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as digest;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/passkeys/authenticator_data.dart';
import 'package:keevault/kprpc/passkeys/base64url.dart';
import 'package:keevault/kprpc/passkeys/client_data_canonical.dart';
import 'package:keevault/kprpc/passkeys/cose_key.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';
import 'package:keevault/kprpc/passkeys/passkey_crypto.dart';
import 'package:keevault/kprpc/passkeys/passkey_errors.dart';
import 'package:keevault/kprpc/passkeys/passkey_feature.dart';
import 'package:keevault/kprpc/passkeys/pkcs8_ec.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_passkeys.dart';
import 'package:keevault/kprpc/passkeys/passkey_removal.dart';
import 'package:keevault/kprpc/passkeys/passkey_store.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:pointycastle/ecc/api.dart';
import 'package:pointycastle/signers/ecdsa_signer.dart';
import 'package:pointycastle/api.dart' show PublicKeyParameter;

import '../matching/test_suffix_rules.dart';
import '../passkeys/cbor_test_reader.dart';
import '../passkeys/passkey_test_support.dart' show toHex;
import 'fake_vault_port.dart';

const _identity = KprpcDatabaseIdentity(fileName: 'keevault:passkey-test', name: 'Passkey vault');
const _origin = 'https://example.com';
const _rpId = 'example.com';
const _features = ['KPRPC_FEATURE_DTO_V2', 'KPRPC_FEATURE_PASSKEYS'];
const _uvPreferred = 'preferred';

KdbxFile _newVault() {
  return KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'passkey service test', header: KdbxHeader.createV3());
}

Uint8List _bytes(int length, int seed) => Uint8List.fromList([for (var i = 0; i < length; i++) (seed + i * 7) & 0xff]);

String _b64(Uint8List bytes) => Base64Url.encode(bytes);

String _requestId(int seed) => _b64(_bytes(16, seed));

String _challenge(int seed) => _b64(_bytes(32, seed));

/// Stores a passkey entry directly, as an earlier create would have, so find and get can be tested without a create.
KdbxEntry _storePasskey(
  KdbxFile file, {
  required Uint8List credentialId,
  String rpId = _rpId,
  String? pem,
  String title = 'stored',
}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
  entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('bob'));
  KpexFields.writeCredential(
    entry,
    credentialId: credentialId,
    rpId: rpId,
    userName: 'bob',
    userHandle: Uint8List.fromList([9, 9]),
    privateKeyPem: pem ?? PasskeyCrypto.generateKeyPair().privateKeyPem,
  );
  file.body.rootGroup.addEntry(entry);
  return entry;
}

/// The create parameters for a valid request. Tests change one member at a time.
Map<String, Object?> _createParams({int seed = 1, List<String> exclude = const [], String? uv}) {
  final challenge = _challenge(seed);
  return {
    'requestId': _requestId(seed),
    'dbFileName': _identity.fileName,
    'parentGroupUuid': null,
    'existingEntryUuid': null,
    'rpId': _rpId,
    'rpName': 'Example',
    'userHandle': _b64(_bytes(8, seed + 100)),
    'userName': 'alice',
    'userDisplayName': 'Alice',
    'origin': _origin,
    'challenge': challenge,
    'clientDataJson': ClientDataCanonical.build(ClientDataCanonical.typeCreate, challenge, _origin),
    'excludeCredentialIds': exclude,
    'uv': uv ?? _uvPreferred,
  };
}

/// The get parameters for a valid request against [entryUuid] and [credentialId].
Map<String, Object?> _getParams({
  required String entryUuid,
  required String credentialId,
  int seed = 2,
  bool includeUserHandle = false,
  String? clientDataType,
}) {
  final challenge = _challenge(seed);
  return {
    'requestId': _requestId(seed),
    'dbFileName': _identity.fileName,
    'entryUuid': entryUuid,
    'credentialId': credentialId,
    'rpId': _rpId,
    'origin': _origin,
    'challenge': challenge,
    'clientDataJson': ClientDataCanonical.build(clientDataType ?? ClientDataCanonical.typeGet, challenge, _origin),
    'uv': _uvPreferred,
    'includeUserHandle': includeUserHandle,
  };
}

Map<String, Object?> _findParams({List<String>? credentialIds, String? dbFileName = _identityFileName}) => {
  'rpId': _rpId,
  'origin': _origin,
  'credentialIds': credentialIds,
  'dbFileName': dbFileName,
};

const String _identityFileName = 'keevault:passkey-test';

/// The COSE key's x and y from the attested credential data of a create (the last 77 bytes of the authenticator data).
(Uint8List, Uint8List) _coseCoordinates(Uint8List authData) {
  final key = authData.sublist(authData.length - 77);
  return (Uint8List.fromList(key.sublist(10, 42)), Uint8List.fromList(key.sublist(45, 77)));
}

/// Option B: checks the `credentialPublicKey` member of a GetPasskeyAssertion reply. It must be the 77-byte canonical COSE
/// key of the point ([x], [y]).
void _expectCredentialPublicKey(Map<String, dynamic> assertion, Uint8List x, Uint8List y) {
  final cose = _b64ToBytes(assertion['credentialPublicKey'] as String);
  expect(cose, hasLength(77));
  expect(cose.sublist(0, 10), [0xA5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20]);
  expect(cose.sublist(10, 42), x);
  expect(cose.sublist(42, 45), [0x22, 0x58, 0x20]);
  expect(cose.sublist(45, 77), y);
  expect(cose, CoseKey.es256Public(x, y));
}

/// Checks an ES256 signature over [message] with the key [x], [y], as the relying party would.
bool _verifies(Uint8List x, Uint8List y, Uint8List message, Uint8List signatureDer) {
  final sig = EcdsaDer.decode(signatureDer);
  if (sig == null) return false;
  final point = Pkcs8Ec.domain.curve.createPoint(Pkcs8Ec.bigIntFromBytes(x), Pkcs8Ec.bigIntFromBytes(y));
  final verifier = ECDSASigner()..init(false, PublicKeyParameter<ECPublicKey>(ECPublicKey(point, Pkcs8Ec.domain)));
  final hash = Uint8List.fromList(digest.sha256.convert(message).bytes);
  return verifier.verifySignature(hash, ECSignature(sig.r, sig.s));
}

Uint8List _concat(List<int> a, List<int> b) => Uint8List.fromList([...a, ...b]);

/// The service with a fake vault, the gates the test sets, and the dispatcher that serves the three methods.
class _Harness {
  _Harness({KdbxFile? vault, this.gateEnabled = true, this.selfTest = true}) {
    port = FakeKprpcVaultPort(openFile: vault ?? _newVault(), identity: _identity);
    service = KprpcService(
      port,
      standardIconsBase64: const [],
      suffixRules: kTestSuffixRules,
      passkeys: KprpcPasskeyGate(enabled: () => gateEnabled, selfTestPassed: () => selfTest),
    );
    service.registerOn(dispatcher);
  }

  late final FakeKprpcVaultPort port;
  late final KprpcService service;
  final KprpcDispatcher dispatcher = KprpcDispatcher();

  /// The setting and the self-test, read on each call.
  bool gateEnabled;
  bool selfTest;

  KdbxFile get vault => port.openFile!;

  Future<Map<String, dynamic>> call(
    String method,
    Object? params, {
    KprpcSessionKind kind = KprpcSessionKind.websocket,
    List<String> features = _features,
    String clientName = '',
  }) async {
    final text = await dispatcher.handle(
      jsonEncode({
        'id': 7,
        'method': method,
        'params': [params],
      }),
      KprpcCallContext(features: features, sessionKind: kind, clientName: clientName),
    );
    expect(text, isNotNull, reason: '$method was answered');
    return jsonDecode(text!) as Map<String, dynamic>;
  }

  /// Sends [text] as it is, the way a client writes it, and returns the parsed reply.
  Future<Map<String, dynamic>> callText(
    String text, {
    KprpcSessionKind kind = KprpcSessionKind.websocket,
    List<String> features = _features,
  }) async {
    final reply = await dispatcher.handle(text, KprpcCallContext(features: features, sessionKind: kind));
    expect(reply, isNotNull, reason: 'the request was answered');
    return jsonDecode(reply!) as Map<String, dynamic>;
  }
}

/// The JSON text of a request with [params] as its positional parameters, as a client sends it.
String _request(String method, List<Object?> params) => jsonEncode({'id': 7, 'method': method, 'params': params});

/// The error message of a failed call, or null for a result.
String? _message(Map<String, dynamic> reply) {
  final error = reply['error'] as Map<String, dynamic>?;
  if (error == null) return null;
  return ((error['errors'] as List<dynamic>).single as Map<String, dynamic>)['message'] as String;
}

Map<String, dynamic> _result(Map<String, dynamic> reply) {
  expect(_message(reply), isNull, reason: 'the call succeeded');
  return reply['result'] as Map<String, dynamic>;
}

/// The reply is a passkey error whose message starts with [code] and ": ".
void _expectCode(Map<String, dynamic> reply, String code) {
  final message = _message(reply);
  expect(message, isNotNull, reason: 'the call failed with $code');
  expect(message, startsWith('$code: '));
}

/// Runs [body] once for each session kind, so every behaviour is checked on the WebSocket and on the event session.
void _bothSessions(String name, Future<void> Function(KprpcSessionKind kind) body) {
  for (final kind in KprpcSessionKind.values) {
    test('$name (${kind.name} session)', () => body(kind));
  }
}

void main() {
  group('round trip (plan 10.1, 10.2, 14.4)', () {
    _bothSessions('create, find and get; the replies pass the extension checks and the signature verifies', (
      kind,
    ) async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(), kind: kind));

      // The attestation object is "none" with the attested credential data and the fixed flags (plan 14.4).
      final attestation = CborTestReader.read(_b64ToBytes(created['attestationObject'] as String)) as List<MapEntry>;
      expect(attestation.map((e) => e.key), ['fmt', 'attStmt', 'authData'], reason: 'map order of the attestation');
      final authData = attestation.singleWhere((e) => e.key == 'authData').value as Uint8List;
      expect(authData.sublist(0, 32), AuthenticatorData.rpIdHash(_rpId));
      expect(authData[32], 0x59, reason: 'UP | AT | BE | BS');
      expect(authData.sublist(33, 37), [0, 0, 0, 0], reason: 'sign count 0');
      expect(authData.sublist(37, 53), List.filled(16, 0), reason: 'zero AAGUID');
      final credentialId = _b64ToBytes(created['credentialId'] as String);
      expect(credentialId, hasLength(32));
      expect(authData.sublist(55, 55 + 32), credentialId, reason: 'the credential id is in the attested data');

      final found = _result(await h.call('FindPasskeys', _findParams(), kind: kind));
      final passkeys = found['passkeys'] as List<dynamic>;
      expect(passkeys, hasLength(1));
      final info = passkeys.single as Map<String, dynamic>;
      expect(info['entryUuid'], created['entryUuid']);
      expect(info['credentialId'], created['credentialId']);
      expect(info['rpId'], _rpId);
      expect(info['username'], 'alice');
      expect(info['title'], 'Example (Passkey)');
      expect(info['dbFileName'], _identity.fileName);
      expect(info['dbName'], _identity.name);
      expect(info['groupPath'], '', reason: 'the new entry is in the home group (the root here)');
      expect(info['backupEligible'], true);
      expect(info, isNot(contains('privateKeyPem')));
      expect(found['databases'], [
        {'dbFileName': _identity.fileName, 'dbName': _identity.name, 'canCreate': true, 'userVerification': <Object>[]},
      ]);

      final challenge = _challenge(5);
      final clientData = ClientDataCanonical.build(ClientDataCanonical.typeGet, challenge, _origin);
      final assertion = _result(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(
            entryUuid: created['entryUuid'] as String,
            credentialId: created['credentialId'] as String,
            seed: 5,
          ),
          kind: kind,
        ),
      );
      expect(assertion, isNot(contains('userHandle')), reason: 'userHandle only when requested');
      final assertAuth = _b64ToBytes(assertion['authenticatorData'] as String);
      expect(assertAuth, hasLength(37));
      expect(assertAuth.sublist(0, 32), AuthenticatorData.rpIdHash(_rpId));
      expect(assertAuth[32], 0x19, reason: 'UP | BE | BS from the stored flags, never UV');
      expect(assertAuth.sublist(33, 37), [0, 0, 0, 0]);
      expect(assertion['credentialId'], created['credentialId']);

      final (x, y) = _coseCoordinates(authData);
      // Option B: the public key in the reply is the stored key's COSE key, and the signature verifies with the point in it.
      _expectCredentialPublicKey(assertion, x, y);
      final replyKey = _b64ToBytes(assertion['credentialPublicKey'] as String);
      final signed = _concat(assertAuth, digest.sha256.convert(utf8.encode(clientData)).bytes);
      expect(
        _verifies(
          replyKey.sublist(10, 42),
          replyKey.sublist(45, 77),
          signed,
          _b64ToBytes(assertion['signature'] as String),
        ),
        isTrue,
        reason: 'the signature is over authenticatorData || SHA-256(clientDataJson)',
      );
    });

    test('userHandle is returned only when the request asks for it (plan 10.2 step 9)', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams()));
      final assertion = _result(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(
            entryUuid: created['entryUuid'] as String,
            credentialId: created['credentialId'] as String,
            includeUserHandle: true,
          ),
        ),
      );
      expect(_b64ToBytes(assertion['userHandle'] as String), _bytes(8, 101));
    });

    test('a stored passkey is listed and signed with the keys KPEX_PASSKEY holds (interop)', () async {
      final h = _Harness();
      final id = _bytes(32, 60);
      final stored = _storePasskey(h.vault, credentialId: id, title: 'interop');
      final found = _result(await h.call('FindPasskeys', _findParams()));
      expect((found['passkeys'] as List).single['entryUuid'], kprpcUuidHex(stored.uuid));
      final assertion = _result(
        await h.call('GetPasskeyAssertion', _getParams(entryUuid: kprpcUuidHex(stored.uuid), credentialId: _b64(id))),
      );
      expect(assertion['credentialId'], _b64(id));
    });

    test(
      'Option B: the interop reply carries the COSE key of the stored private key, and its signature verifies',
      () async {
        final h = _Harness();
        final id = _bytes(32, 61);
        // The expected point comes from key generation, not from the code under test.
        final pair = PasskeyCrypto.generateKeyPair();
        final stored = _storePasskey(h.vault, credentialId: id, pem: pair.privateKeyPem, title: 'option b');
        final params = _getParams(entryUuid: kprpcUuidHex(stored.uuid), credentialId: _b64(id));
        final assertion = _result(await h.call('GetPasskeyAssertion', params));

        _expectCredentialPublicKey(assertion, pair.x, pair.y);
        final authData = _b64ToBytes(assertion['authenticatorData'] as String);
        final clientDataHash = digest.sha256.convert(utf8.encode(params['clientDataJson']! as String)).bytes;
        final signed = _concat(authData, clientDataHash);
        expect(_verifies(pair.x, pair.y, signed, _b64ToBytes(assertion['signature'] as String)), isTrue);
      },
    );
  });

  group('FindPasskeys (plan 10.1, 14.2, F-11, F-14)', () {
    test('returns only the requested RP and the requested credential ids, compared as bytes', () async {
      final h = _Harness();
      final first = _bytes(32, 1);
      final second = _bytes(32, 2);
      _storePasskey(h.vault, credentialId: first);
      _storePasskey(h.vault, credentialId: second);
      _storePasskey(h.vault, credentialId: _bytes(32, 3), rpId: 'other.example.com');

      final all = _result(await h.call('FindPasskeys', _findParams()));
      expect(all['passkeys'], hasLength(2));

      final one = _result(await h.call('FindPasskeys', _findParams(credentialIds: [_b64(second)])));
      expect((one['passkeys'] as List).map((p) => p['credentialId']), [_b64(second)]);
    });

    test(
      'a rejected origin or RP ID is PASSKEY_RPID_INVALID, and a bad credential id is PASSKEY_INVALID_ARGUMENT',
      () async {
        final h = _Harness();
        final badOrigin = _findParams()..['origin'] = 'http://example.com';
        _expectCode(await h.call('FindPasskeys', badOrigin), PasskeyErrorCodes.rpIdInvalid);
        final otherRp = _findParams()..['rpId'] = 'other.com';
        _expectCode(await h.call('FindPasskeys', otherRp), PasskeyErrorCodes.rpIdInvalid);
        final padded = _findParams(credentialIds: ['AAAA=']);
        _expectCode(await h.call('FindPasskeys', padded), PasskeyErrorCodes.invalidArgument);
        final tooMany = _findParams(credentialIds: [for (var i = 0; i < 65; i++) _b64(_bytes(16, i))]);
        _expectCode(await h.call('FindPasskeys', tooMany), PasskeyErrorCodes.invalidArgument);
      },
    );

    test(
      'a different database name gives no passkeys and no database (NoPromptTests: AnUnknownDatabasePath)',
      () async {
        final h = _Harness();
        _storePasskey(h.vault, credentialId: _bytes(32, 1));
        final found = _result(await h.call('FindPasskeys', _findParams(dbFileName: 'keevault:other')));
        expect(found, {'passkeys': <Object>[], 'databases': <Object>[]});
      },
    );

    test('recycle bin, expired and hidden entries are not listed (plan 10.1, 14.2)', () async {
      final h = _Harness();
      final binned = _storePasskey(h.vault, credentialId: _bytes(32, 1), title: 'binned');
      h.vault.deleteEntry(binned);
      final expired = _storePasskey(h.vault, credentialId: _bytes(32, 2), title: 'expired');
      expired.times.expires.set(true);
      expired.times.expiryTime.set(DateTime.utc(2000));
      final hidden = _storePasskey(h.vault, credentialId: _bytes(32, 3), title: 'hidden');
      hidden.browserSettings = BrowserEntrySettings(
        matcherConfigs: [EntryMatcherConfig(matcherType: EntryMatcherType.Hide)],
      );
      final live = _storePasskey(h.vault, credentialId: _bytes(32, 4), title: 'live');

      final found = _result(await h.call('FindPasskeys', _findParams()));
      expect((found['passkeys'] as List).map((p) => p['entryUuid']), [kprpcUuidHex(live.uuid)]);
    });
  });

  group('locked vault (plan 7.2, F-02): no unlock, no prompt', () {
    test('FindPasskeys gives empty lists and never asks for an unlock', () async {
      final h = _Harness();
      _storePasskey(h.vault, credentialId: _bytes(32, 1));
      h.port.openFile = null;
      final found = _result(await h.call('FindPasskeys', _findParams()));
      expect(found, {'passkeys': <Object>[], 'databases': <Object>[]});
      expect(h.port.unlockRequests, 0);
      expect(h.port.focusRequests, 0);
    });

    _bothSessions('CreatePasskey and GetPasskeyAssertion give PASSKEY_DB_LOCKED, with no unlock request', (kind) async {
      final h = _Harness();
      h.port.openFile = null;
      _expectCode(await h.call('CreatePasskey', _createParams(), kind: kind), PasskeyErrorCodes.dbLocked);
      _expectCode(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(entryUuid: 'A' * 32, credentialId: _b64(_bytes(32, 1))),
          kind: kind,
        ),
        PasskeyErrorCodes.dbLocked,
      );
      expect(h.port.unlockRequests, 0);
      expect(h.port.focusRequests, 0);
    });

    test('a database name that is not the vault is PASSKEY_NOT_FOUND for create and get', () async {
      final h = _Harness();
      final create = _createParams()..['dbFileName'] = 'keevault:other';
      _expectCode(await h.call('CreatePasskey', create), PasskeyErrorCodes.notFound);
      final get = _getParams(entryUuid: 'A' * 32, credentialId: _b64(_bytes(32, 1)))..['dbFileName'] = 'keevault:other';
      _expectCode(await h.call('GetPasskeyAssertion', get), PasskeyErrorCodes.notFound);
    });
  });

  group('the feature gates (plan 14.1, KeePassRPCService.Passkeys.cs)', () {
    _bothSessions('a client without KPRPC_FEATURE_DTO_V2 is refused with the KeePassRPC message', (kind) async {
      final h = _Harness();
      for (final method in ['FindPasskeys', 'CreatePasskey', 'GetPasskeyAssertion']) {
        final reply = await h.call(method, _findParams(), kind: kind, features: ['KPRPC_FEATURE_PASSKEYS']);
        expect(_message(reply), 'Client feature missing: KPRPC_FEATURE_DTO_V2', reason: method);
      }
    });

    _bothSessions('a client without KPRPC_FEATURE_PASSKEYS is refused, and nothing is stored', (kind) async {
      final h = _Harness();
      final before = h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true).length;
      final reply = await h.call('CreatePasskey', _createParams(), kind: kind, features: ['KPRPC_FEATURE_DTO_V2']);
      expect(_message(reply), 'Client feature missing: KPRPC_FEATURE_PASSKEYS');
      expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true), hasLength(before));
    });

    test(
      'the client features are checked before the server state (a missing feature is not PASSKEY_DISABLED)',
      () async {
        final h = _Harness(gateEnabled: false);
        final reply = await h.call('FindPasskeys', _findParams(), features: const []);
        expect(_message(reply), 'Client feature missing: KPRPC_FEATURE_DTO_V2');
      },
    );

    _bothSessions('the setting off gives PASSKEY_DISABLED for all three methods', (kind) async {
      final h = _Harness(gateEnabled: false);
      _expectCode(await h.call('FindPasskeys', _findParams(), kind: kind), PasskeyErrorCodes.disabled);
      _expectCode(await h.call('CreatePasskey', _createParams(), kind: kind), PasskeyErrorCodes.disabled);
      _expectCode(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(entryUuid: 'A' * 32, credentialId: _b64(_bytes(32, 1))),
          kind: kind,
        ),
        PasskeyErrorCodes.disabled,
      );
    });

    test('a failed self-test gives PASSKEY_DISABLED, the same as the setting off (plan 14.1 item 1)', () async {
      final h = _Harness(selfTest: false);
      _expectCode(await h.call('CreatePasskey', _createParams()), PasskeyErrorCodes.disabled);
      expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true), isEmpty);
    });

    test('the gate is read on each call, so a change applies at once', () async {
      final h = _Harness(gateEnabled: false);
      _expectCode(await h.call('FindPasskeys', _findParams()), PasskeyErrorCodes.disabled);
      h.gateEnabled = true;
      final found = _result(await h.call('FindPasskeys', _findParams()));
      expect(found['databases'], isNotEmpty);
    });

    test('withPasskeyFeature adds the flag at the end only when offered; the lists are unchanged', () {
      final base = List<String>.of(websocketFeaturesOffered);
      expect(withPasskeyFeature(base, offered: false), base);
      expect(withPasskeyFeature(base, offered: true), [...base, kprpcFeaturePasskeys]);
      expect(withPasskeyFeature(eventFeaturesOffered, offered: true).last, kprpcFeaturePasskeys);
      expect(websocketFeaturesOffered, isNot(contains(kprpcFeaturePasskeys)));
      expect(eventFeaturesOffered, isNot(contains(kprpcFeaturePasskeys)));
      expect(kprpcFeaturePasskeys, 'KPRPC_FEATURE_PASSKEYS');
    });

    test('the gate is offered only when both the setting and the self-test allow it', () {
      var enabled = true;
      var selfTest = false;
      final gate = KprpcPasskeyGate(enabled: () => enabled, selfTestPassed: () => selfTest);
      expect(gate.offered, isFalse);
      selfTest = true;
      expect(gate.offered, isTrue);
      enabled = false;
      expect(gate.offered, isFalse);
    });
  });

  group('the request rules (plan 14.3, PasskeyRpc.cs order)', () {
    _bothSessions('a null request is PASSKEY_INVALID_ARGUMENT for every method', (kind) async {
      final h = _Harness();
      for (final method in ['FindPasskeys', 'CreatePasskey', 'GetPasskeyAssertion']) {
        _expectCode(await h.call(method, null, kind: kind), PasskeyErrorCodes.invalidArgument);
      }
    });

    _bothSessions('every create rule fails with its code, and the vault is not changed', (kind) async {
      // Each case has its own service, so a request id that one case records cannot make the next one a replay.
      final cases = <String, (Map<String, Object?>, String)>{
        'a request id that is not 16 bytes': (
          {..._createParams(), 'requestId': _b64(_bytes(15, 1))},
          PasskeyErrorCodes.invalidArgument,
        ),
        'a padded request id': (
          {..._createParams(), 'requestId': '${_requestId(1)}=='},
          PasskeyErrorCodes.invalidArgument,
        ),
        'an empty challenge': ({..._createParams(), 'challenge': ''}, PasskeyErrorCodes.invalidArgument),
        'a user handle of 65 bytes': (
          {..._createParams(), 'userHandle': _b64(_bytes(65, 1))},
          PasskeyErrorCodes.invalidArgument,
        ),
        'a user name over 256 UTF-8 bytes': (
          {..._createParams(), 'userName': 'é' * 129},
          PasskeyErrorCodes.invalidArgument,
        ),
        'an rpName over 256 UTF-8 bytes': (
          {..._createParams(), 'rpName': 'x' * 257},
          PasskeyErrorCodes.invalidArgument,
        ),
        'more than 64 excluded ids': (
          {
            ..._createParams(),
            'excludeCredentialIds': [for (var i = 0; i < 65; i++) _b64(_bytes(16, i))],
          },
          PasskeyErrorCodes.invalidArgument,
        ),
        'an unknown uv value': ({..._createParams(), 'uv': 'maybe'}, PasskeyErrorCodes.invalidArgument),
        'an insecure origin': ({..._createParams(), 'origin': 'http://example.com'}, PasskeyErrorCodes.rpIdInvalid),
        'an RP ID that is not a suffix of the origin': (
          {..._createParams(), 'rpId': 'other.com'},
          PasskeyErrorCodes.rpIdInvalid,
        ),
        'a single-label RP ID': (
          {..._createParams(), 'origin': 'https://com', 'rpId': 'com'},
          PasskeyErrorCodes.rpIdInvalid,
        ),
        'a clientDataJson of the get ceremony': (
          {
            ..._createParams(),
            'clientDataJson': ClientDataCanonical.build(ClientDataCanonical.typeGet, _challenge(1), _origin),
          },
          PasskeyErrorCodes.clientDataMismatch,
        ),
        'a clientDataJson with another challenge': (
          {
            ..._createParams(),
            'clientDataJson': ClientDataCanonical.build(ClientDataCanonical.typeCreate, _challenge(9), _origin),
          },
          PasskeyErrorCodes.clientDataMismatch,
        ),
        'uv required (never available)': (_createParams(uv: 'required'), PasskeyErrorCodes.uvUnavailable),
        'an existing entry uuid that is not in the vault': (
          {..._createParams(), 'existingEntryUuid': 'A' * 32},
          PasskeyErrorCodes.notFound,
        ),
      };
      for (final entry in cases.entries) {
        final h = _Harness();
        final reply = await h.call('CreatePasskey', entry.value.$1, kind: kind);
        expect(_message(reply), startsWith('${entry.value.$2}: '), reason: entry.key);
        expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true), isEmpty, reason: '${entry.key}: no change');
      }
    });

    _bothSessions('every get rule fails with its code', (kind) async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 3), kind: kind));
      final entry = created['entryUuid'] as String;
      final id = created['credentialId'] as String;
      final cases = <String, (Map<String, Object?>, String)>{
        'a credential id of 15 bytes': (
          {..._getParams(entryUuid: entry, credentialId: id, seed: 11), 'credentialId': _b64(_bytes(15, 1))},
          PasskeyErrorCodes.invalidArgument,
        ),
        'a clientDataJson of the create ceremony': (
          _getParams(entryUuid: entry, credentialId: id, seed: 12, clientDataType: ClientDataCanonical.typeCreate),
          PasskeyErrorCodes.clientDataMismatch,
        ),
        'uv required': (
          {..._getParams(entryUuid: entry, credentialId: id, seed: 13), 'uv': 'required'},
          PasskeyErrorCodes.uvUnavailable,
        ),
        'an unknown uv value': (
          {..._getParams(entryUuid: entry, credentialId: id, seed: 14), 'uv': 'x'},
          PasskeyErrorCodes.invalidArgument,
        ),
        'an entry that does not exist': (
          _getParams(entryUuid: 'B' * 32, credentialId: id, seed: 15),
          PasskeyErrorCodes.notFound,
        ),
        'an entry uuid that is not hex': (
          _getParams(entryUuid: 'not-a-uuid', credentialId: id, seed: 16),
          PasskeyErrorCodes.notFound,
        ),
        'a credential id the entry does not store': (
          _getParams(entryUuid: entry, credentialId: _b64(_bytes(32, 200)), seed: 17),
          PasskeyErrorCodes.notFound,
        ),
        'an RP ID the entry does not store': (
          {
            ..._getParams(entryUuid: entry, credentialId: id, seed: 18),
            'rpId': 'example.org',
            'origin': 'https://example.org',
            'clientDataJson': ClientDataCanonical.build(
              ClientDataCanonical.typeGet,
              _challenge(18),
              'https://example.org',
            ),
          },
          PasskeyErrorCodes.notFound,
        ),
      };
      for (final entry in cases.entries) {
        final reply = await h.call('GetPasskeyAssertion', entry.value.$1, kind: kind);
        expect(_message(reply), startsWith('${entry.value.$2}: '), reason: entry.key);
      }
    });

    test('a get of an expired or binned entry is PASSKEY_NOT_FOUND, as is a stored key that cannot be read', () async {
      final h = _Harness();
      final binned = _storePasskey(h.vault, credentialId: _bytes(32, 1));
      h.vault.deleteEntry(binned);
      final expired = _storePasskey(h.vault, credentialId: _bytes(32, 2));
      expired.times.expires.set(true);
      expired.times.expiryTime.set(DateTime.utc(2000));
      final notP256 = _storePasskey(h.vault, credentialId: _bytes(32, 3), pem: 'not a key');

      _expectCode(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(entryUuid: kprpcUuidHex(binned.uuid), credentialId: _b64(_bytes(32, 1)), seed: 21),
        ),
        PasskeyErrorCodes.notFound,
      );
      _expectCode(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(entryUuid: kprpcUuidHex(expired.uuid), credentialId: _b64(_bytes(32, 2)), seed: 22),
        ),
        PasskeyErrorCodes.notFound,
      );
      _expectCode(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(entryUuid: kprpcUuidHex(notP256.uuid), credentialId: _b64(_bytes(32, 3)), seed: 23),
        ),
        PasskeyErrorCodes.keyFormat,
      );
    });
  });

  group('replay (plan 14.3 item 2)', () {
    test('a repeated requestId is PASSKEY_REPLAY for create, and it is shared with get', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 4)));
      _expectCode(await h.call('CreatePasskey', _createParams(seed: 4)), PasskeyErrorCodes.replay);
      // The get uses the same request id as the create, so it is refused too.
      final reuse = _getParams(
        entryUuid: created['entryUuid'] as String,
        credentialId: created['credentialId'] as String,
        seed: 4,
      );
      _expectCode(await h.call('GetPasskeyAssertion', reuse), PasskeyErrorCodes.replay);
    });

    test('the request id is recorded before the origin check (PasskeyRpc.CreateCore: step 3 before step 5)', () async {
      final h = _Harness();
      final bad = _createParams(seed: 6)..['origin'] = 'http://example.com';
      _expectCode(await h.call('CreatePasskey', bad), PasskeyErrorCodes.rpIdInvalid);
      // The id was used by the refused request, so the same id is now a replay, as in C#.
      _expectCode(await h.call('CreatePasskey', _createParams(seed: 6)), PasskeyErrorCodes.replay);
    });
  });

  group('exclusion and uniqueness (plan 10.1 step 6, 14.7 rule 2, F-14)', () {
    test('a create that excludes a stored credential is PASSKEY_EXCLUDED, and the ids are compared as bytes', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 7)));
      final excluded = _createParams(seed: 8, exclude: [created['credentialId'] as String]);
      _expectCode(await h.call('CreatePasskey', excluded), PasskeyErrorCodes.excluded);
      expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true), hasLength(1));
    });

    test('a non-canonical spelling of an excluded id does not match (it is refused as malformed)', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 7)));
      final padded = '${created['credentialId']}==';
      _expectCode(
        await h.call('CreatePasskey', _createParams(seed: 8, exclude: [padded])),
        PasskeyErrorCodes.invalidArgument,
      );
    });

    test(
      'a credential id already in use is PASSKEY_INTERNAL (plan 14.6 uniqueness, checked again in the write)',
      () async {
        final vault = _newVault();
        final used = _bytes(32, 33);
        _storePasskey(vault, credentialId: used, rpId: 'elsewhere.example.org');
        // The generator always returns the id that is already stored, so the three tries all find it in use.
        final methods = KprpcPasskeyMethods(
          FakeKprpcVaultPort(openFile: vault, identity: _identity),
          suffixRules: kTestSuffixRules,
          gate: KprpcPasskeyGate(enabled: () => true, selfTestPassed: () => true),
          newCredentialId: () => used,
        );
        final dispatcher = KprpcDispatcher();
        methods.registerOn(dispatcher);
        final reply = jsonDecode(
          (await dispatcher.handle(
            jsonEncode({
              'id': 1,
              'method': 'CreatePasskey',
              'params': [_createParams(seed: 40)],
            }),
            const KprpcCallContext(features: _features, sessionKind: KprpcSessionKind.websocket),
          ))!,
        ) as Map<String, dynamic>;
        _expectCode(reply, PasskeyErrorCodes.internal);
        expect(
          vault.body.rootGroup.getAllEntries(enterRecycleBin: true),
          hasLength(1),
          reason: 'only the stored entry',
        );
      },
    );
  });

  group('the durable write (plan D6, 14.7, PersistenceTests.cs)', () {
    test(
      'a failed local save rolls the new entry back, leaves no tombstone and reports PASSKEY_STORAGE_FAILED',
      () async {
        final h = _Harness();
        final tombstones = h.vault.body.deletedObjects.length;
        h.port.failNextLocalSave = true;
        _expectCode(await h.call('CreatePasskey', _createParams(seed: 9)), PasskeyErrorCodes.storageFailed);
        expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true), isEmpty, reason: 'rolled back');
        expect(h.vault.body.deletedObjects.length, tombstones, reason: 'no DeletedObject tombstone');
        expect(h.port.durableFailures, 1);
        expect(h.port.durableSaves, 0);
      },
    );

    test('a busy vault for 20 s is PASSKEY_STORAGE_FAILED and nothing is written', () async {
      final h = _Harness();
      h.port.vaultBusy = true;
      _expectCode(await h.call('CreatePasskey', _createParams(seed: 10)), PasskeyErrorCodes.storageFailed);
      expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true), isEmpty);
    });

    test('a create the app will not allow (canCreate false) is PASSKEY_DB_NOT_WRITABLE before any change', () async {
      final h = _Harness();
      h.port.canCreatePasskeys = false;
      _expectCode(await h.call('CreatePasskey', _createParams(seed: 11)), PasskeyErrorCodes.dbNotWritable);
      expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true), isEmpty);
      // FindPasskeys still reports canCreate false, as the database list does.
      final found = _result(await h.call('FindPasskeys', _findParams()));
      expect(found['databases'], [
        {
          'dbFileName': _identity.fileName,
          'dbName': _identity.name,
          'canCreate': false,
          'userVerification': <Object>[],
        },
      ]);
    });

    test('the request order is database, canCreate, then the request id (PasskeyRpc.CreateCore)', () async {
      final h = _Harness();
      h.port.canCreatePasskeys = false;
      final badAndNotWritable = _createParams(seed: 12)..['requestId'] = 'short';
      _expectCode(await h.call('CreatePasskey', badAndNotWritable), PasskeyErrorCodes.dbNotWritable);
    });
  });

  group('GetPasskeyCapabilities and the new members (V2-C2)', () {
    _bothSessions('V2-C2: GetPasskeyCapabilities gives userVerification [] and algorithms [-7]', (kind) async {
      final h = _Harness();
      final caps = _result(await h.callText(_request('GetPasskeyCapabilities', []), kind: kind));
      expect(caps, {
        'userVerification': <Object>[],
        'algorithms': [-7],
      });
    });

    _bothSessions('V2-C2: GetPasskeyCapabilities is refused like the other methods (features, then the setting)', (
      kind,
    ) async {
      final request = _request('GetPasskeyCapabilities', []);
      final noDto = await _Harness().callText(request, kind: kind, features: ['KPRPC_FEATURE_PASSKEYS']);
      expect(_message(noDto), 'Client feature missing: KPRPC_FEATURE_DTO_V2');
      final noPasskeys = await _Harness().callText(request, kind: kind, features: ['KPRPC_FEATURE_DTO_V2']);
      expect(_message(noPasskeys), 'Client feature missing: KPRPC_FEATURE_PASSKEYS');
      _expectCode(await _Harness(gateEnabled: false).callText(request, kind: kind), PasskeyErrorCodes.disabled);
      _expectCode(await _Harness(selfTest: false).callText(request, kind: kind), PasskeyErrorCodes.disabled);
    });

    test('V2-C2: GetPasskeyCapabilities reads no database and never asks for an unlock or focus (F-02)', () async {
      final h = _Harness();
      h.port.openFile = null;
      final caps = _result(await h.callText(_request('GetPasskeyCapabilities', [])));
      expect(caps, {
        'userVerification': <Object>[],
        'algorithms': [-7],
      });
      expect(h.port.unlockRequests, 0);
      expect(h.port.focusRequests, 0);
    });

    test('V2-C2: a found passkey has alg -7, and its database has userVerification []', () async {
      final h = _Harness();
      _storePasskey(h.vault, credentialId: _bytes(32, 1));
      final found = _result(await h.call('FindPasskeys', _findParams()));
      final info = (found['passkeys'] as List<dynamic>).single as Map<String, dynamic>;
      expect(info['alg'], -7);
      expect(found['databases'], [
        {'dbFileName': _identity.fileName, 'dbName': _identity.name, 'canCreate': true, 'userVerification': <Object>[]},
      ]);
    });
  });

  group('unknown request members are ignored (V2-C3)', () {
    _bothSessions('V2-C3: an unknown request member is ignored by FindPasskeys', (kind) async {
      final h = _Harness();
      _storePasskey(h.vault, credentialId: _bytes(32, 1));
      final plain = await h.callText(_request('FindPasskeys', [_findParams()]), kind: kind);
      final withMember = await h.callText(
        _request('FindPasskeys', [
          {..._findParams(), 'futureMember': 1},
        ]),
        kind: kind,
      );
      expect(_message(plain), isNull);
      expect(withMember, plain);
      expect(_result(withMember)['passkeys'] as List<dynamic>, hasLength(1));
    });

    _bothSessions('V2-C3: an unknown request member is ignored by CreatePasskey', (kind) async {
      final plainHarness = _Harness();
      final withMemberHarness = _Harness();
      final plain = _result(
        await plainHarness.callText(_request('CreatePasskey', [_createParams(seed: 21)]), kind: kind),
      );
      final withMember = _result(
        await withMemberHarness.callText(
          _request('CreatePasskey', [
            {..._createParams(seed: 21), 'futureMember': 1},
          ]),
          kind: kind,
        ),
      );
      // The credential id, the key pair and the entry uuid are random, so only the shape and the stored fields are
      // compared.
      expect(withMember.keys.toList(), plain.keys.toList());
      expect(withMember['dbFileName'], plain['dbFileName']);
      final plainFound = _result(await plainHarness.call('FindPasskeys', _findParams()));
      final withMemberFound = _result(await withMemberHarness.call('FindPasskeys', _findParams()));
      Map<String, dynamic> withoutRandomMembers(Map<String, dynamic> info) => Map.of(info)
        ..remove('entryUuid')
        ..remove('credentialId')
        ..remove('createdAt')
        ..remove('lastUsedAt');
      expect(
        withoutRandomMembers((withMemberFound['passkeys'] as List<dynamic>).single as Map<String, dynamic>),
        withoutRandomMembers((plainFound['passkeys'] as List<dynamic>).single as Map<String, dynamic>),
      );

      final badPlain = await _Harness().callText(
        _request('CreatePasskey', [
          {..._createParams(seed: 22), 'uv': 'bogus'},
        ]),
        kind: kind,
      );
      final badWithMember = await _Harness().callText(
        _request('CreatePasskey', [
          {..._createParams(seed: 22), 'uv': 'bogus', 'futureMember': 1},
        ]),
        kind: kind,
      );
      expect(badWithMember, badPlain);
      _expectCode(badPlain, PasskeyErrorCodes.invalidArgument);
    });

    _bothSessions('V2-C3: an unknown request member is ignored by GetPasskeyAssertion', (kind) async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 23)));
      final getParams = _getParams(
        entryUuid: created['entryUuid'] as String,
        credentialId: created['credentialId'] as String,
        seed: 24,
      );
      final plain = await h.callText(_request('GetPasskeyAssertion', [getParams]), kind: kind);
      // A repeated requestId is PASSKEY_REPLAY, so the second request gets its own id. Its challenge is the same.
      final withMember = await h.callText(
        _request('GetPasskeyAssertion', [
          {...getParams, 'requestId': _requestId(25), 'futureMember': 1},
        ]),
        kind: kind,
      );
      // The signature is randomised, so it is checked for presence only.
      final plainResult = Map<String, dynamic>.of(_result(plain))..remove('signature');
      final withMemberResult = Map<String, dynamic>.of(_result(withMember))..remove('signature');
      expect(withMemberResult, plainResult);
      expect(_result(withMember)['signature'], isA<String>());

      final badPlain = await h.callText(
        _request('GetPasskeyAssertion', [
          {...getParams, 'requestId': _requestId(26), 'uv': 'bogus'},
        ]),
        kind: kind,
      );
      final badWithMember = await h.callText(
        _request('GetPasskeyAssertion', [
          {...getParams, 'requestId': _requestId(27), 'uv': 'bogus', 'futureMember': 1},
        ]),
        kind: kind,
      );
      expect(badWithMember, badPlain);
      _expectCode(badPlain, PasskeyErrorCodes.invalidArgument);
    });

    _bothSessions('V2-C3: an unknown request member is ignored by GetPasskeyCapabilities', (kind) async {
      final h = _Harness();
      final plain = await h.callText(_request('GetPasskeyCapabilities', []), kind: kind);
      // The request has no parameters, so the member goes at the top level, or in a parameter the method does not read.
      final topLevel = await h.callText(
        jsonEncode({'id': 7, 'method': 'GetPasskeyCapabilities', 'params': [], 'futureMember': 1}),
        kind: kind,
      );
      final inParameter = await h.callText(
        _request('GetPasskeyCapabilities', [
          {'futureMember': 1},
        ]),
        kind: kind,
      );
      expect(_result(plain), {
        'userVerification': <Object>[],
        'algorithms': [-7],
      });
      expect(topLevel, plain);
      expect(inParameter, plain);
    });
  });

  group('storage conventions and the reply (plan 14.6, 14.4)', () {
    test(
      'the created entry follows the storage rules: title, URL, tag, KPEX strings, BE and BS, the passkey method',
      () async {
        final h = _Harness();
        final created = _result(await h.call('CreatePasskey', _createParams(seed: 13)));
        final entry = h.vault.body.rootGroup
            .getAllEntries(enterRecycleBin: true)
            .values
            .singleWhere((e) => kprpcUuidHex(e.uuid) == created['entryUuid']);
        expect(entry.getString(KdbxKeyCommon.TITLE)?.getText(), 'Example (Passkey)');
        expect(entry.getString(KdbxKeyCommon.URL)?.getText(), 'https://example.com');
        expect(entry.getString(KdbxKeyCommon.USER_NAME)?.getText(), 'alice');
        expect(entry.tags.get(), contains('Passkey'));
        expect(KpexFields.readRelyingParty(entry), _rpId);
        expect(KpexFields.readBackupEligible(entry), isTrue);
        expect(KpexFields.readBackupState(entry), isTrue);
        expect(entry.browserSettings.authenticationMethods, ['passkey']);
        expect(entry.getString(KdbxKeyCommon.PASSWORD), isNull, reason: 'no Password string is created');
      },
    );

    test('the private key is never in a reply (no response carries PRIVATE KEY)', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 14)));
      final assertion = _result(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(
            entryUuid: created['entryUuid'] as String,
            credentialId: created['credentialId'] as String,
            seed: 15,
          ),
        ),
      );
      final found = _result(await h.call('FindPasskeys', _findParams()));
      for (final reply in [created, assertion, found]) {
        expect(jsonEncode(reply), isNot(contains('PRIVATE KEY')));
        expect(jsonEncode(reply), isNot(contains('privateKey')));
      }
    });

    test('the group asked for is used when it exists outside the recycle bin, else the home group', () async {
      final h = _Harness();
      final group = KdbxGroup.create(ctx: h.vault.ctx, parent: h.vault.body.rootGroup, name: 'Logins');
      h.vault.body.rootGroup.addGroup(group);
      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: 16)..['parentGroupUuid'] = kprpcUuidHex(group.uuid)),
      );
      expect(created['entryUuid'], isNotNull);
      final found = _result(await h.call('FindPasskeys', _findParams()));
      final info = (found['passkeys'] as List).singleWhere((p) => p['entryUuid'] == created['entryUuid']) as Map;
      expect(info['groupPath'], 'Logins');
    });

    test('attestation and assertion encodings are base64url without padding', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 17)));
      for (final value in [created['credentialId'], created['attestationObject']]) {
        expect(value as String, isNot(contains('=')));
        expect(value, isNot(contains('+')));
        expect(value, isNot(contains('/')));
      }
      expect(toHex(_b64ToBytes(created['credentialId'] as String)), hasLength(64));
    });
  });

  // ---- Section 1 (F2): create on an existing entry, spec 14.6 -------------------------------------------------------

  group('F2: create on an existing entry (spec 14.6, section 1)', () {
    _bothSessions('F2: an entry that is not in the vault or is in the recycle bin is PASSKEY_NOT_FOUND, unchanged', (
      kind,
    ) async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      final before = _stringsOf(entry);
      _expectCode(
        await h.call('CreatePasskey', _createParams(seed: 30)..['existingEntryUuid'] = 'B' * 32, kind: kind),
        PasskeyErrorCodes.notFound,
      );
      h.vault.deleteEntry(entry);
      _expectCode(
        await h.call(
          'CreatePasskey',
          _createParams(seed: 31)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid),
          kind: kind,
        ),
        PasskeyErrorCodes.notFound,
      );
      expect(_stringsOf(entry), before, reason: 'the entry in the bin is not changed');
      expect(KpexFields.hasPasskey(entry), isFalse);
    });

    _bothSessions('F2: an entry with a passkey that is not removed is PASSKEY_INVALID_ARGUMENT, unchanged', (
      kind,
    ) async {
      final h = _Harness();
      final first = _result(await h.call('CreatePasskey', _createParams(seed: 32), kind: kind));
      final entry = entryWithUuidHex(h.vault, first['entryUuid'] as String)!;
      final before = _stringsOf(entry);
      final history = entry.history.length;
      _expectCode(
        await h.call('CreatePasskey', _createParams(seed: 33)..['existingEntryUuid'] = first['entryUuid'], kind: kind),
        PasskeyErrorCodes.invalidArgument,
      );
      expect(_stringsOf(entry), before);
      expect(entry.history.length, history, reason: 'no history item for a refused create');
    });

    _bothSessions('F2: a history item is added before the change; the passkey strings, tag and method are added', (
      kind,
    ) async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      entry.clean();
      final before = _stringsOf(entry);
      final history = entry.history.length;
      final created = _result(
        await h.call(
          'CreatePasskey',
          _createParams(seed: 34)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid),
          kind: kind,
        ),
      );
      expect(created['entryUuid'], kprpcUuidHex(entry.uuid), reason: 'the reply names the existing entry');
      expect(entry.history.length, history + 1, reason: 'exactly one history item');
      expect(_stringsOf(entry.history.last), before, reason: 'the backup holds the state before the change');

      expect(KpexFields.hasPasskey(entry), isTrue);
      expect(KpexFields.readRelyingParty(entry), _rpId);
      expect(entry.tags.get(), containsAll(['bank', 'Passkey']));
      expect(entry.browserSettings.authenticationMethods, containsAll(['password', 'passkey']));
    });

    _bothSessions('F2: title, user name, password, URL and the other strings are unchanged', (kind) async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      final before = _stringsOf(entry);
      _result(
        await h.call(
          'CreatePasskey',
          _createParams(seed: 35)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid),
          kind: kind,
        ),
      );
      final after = _stringsOf(entry);
      for (final name in ['Title', 'UserName', 'Password', 'URL', 'Notes']) {
        expect(after[name], before[name], reason: name);
      }
    });

    test('F2: a failed save rolls back: the entry is restored exactly and the history item is removed', () async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      entry.clean();
      final before = _stringsOf(entry);
      final history = entry.history.length;
      final tags = List.of(entry.tags.get() ?? const <String>[]);
      final methods = List.of(entry.browserSettings.authenticationMethods ?? const <String>[]);
      final tombstones = h.vault.body.deletedObjects.length;
      h.port.failNextLocalSave = true;
      _expectCode(
        await h.call('CreatePasskey', _createParams(seed: 36)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid)),
        PasskeyErrorCodes.storageFailed,
      );
      expect(_stringsOf(entry), before, reason: 'strings restored');
      expect(entry.tags.get(), tags, reason: 'tags restored');
      expect(entry.browserSettings.authenticationMethods, methods, reason: 'methods restored');
      expect(entry.history.length, history, reason: 'the backup is removed');
      expect(h.vault.body.deletedObjects.length, tombstones, reason: 'no tombstone');
      expect(KpexFields.hasPasskey(entry), isFalse);
    });

    test('F2: a new entry whose parent group is in the recycle bin lands in the home group, never the bin', () async {
      final h = _Harness();
      final bin = h.vault.getRecycleBinOrCreate();
      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: 37)..['parentGroupUuid'] = kprpcUuidHex(bin.uuid)),
      );
      final entry = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
      expect(entry.parent, isNot(bin));
      expect(entry.parent, h.vault.body.rootGroup, reason: 'the home group is the root when no root is set');
    });

    test('F2: an unknown parent group falls back to the home group', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 38)..['parentGroupUuid'] = 'D' * 32));
      final entry = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
      expect(entry.parent, h.vault.body.rootGroup);
    });

    test(
      'F2 with 5.3a: a removed passkey may be replaced; the marker stays and the new credential is listed',
      () async {
        final h = _Harness();
        final first = _result(await h.call('CreatePasskey', _createParams(seed: 39)));
        final entryUuid = first['entryUuid'] as String;
        final oldId = first['credentialId'] as String;
        _result(await h.call('RemovePasskey', _removeParams(entryUuid: entryUuid, credentialId: oldId, seed: 40)));

        final second = _result(
          await h.call('CreatePasskey', _createParams(seed: 41)..['existingEntryUuid'] = entryUuid),
        );
        expect(second['entryUuid'], entryUuid);
        final entry = entryWithUuidHex(h.vault, entryUuid)!;
        expect(isPasskeyRemoved(entry, Base64Url.decodeStrict(oldId)!), isTrue, reason: 'the marker stays');
        final found = _result(await h.call('FindPasskeys', _findParams()));
        final ids = [for (final p in found['passkeys'] as List) (p as Map)['credentialId']];
        expect(ids, [second['credentialId']], reason: 'only the new passkey is listed');
      },
    );
  });

  // ---- Sections 2 and 3 (F5, 5.3a): the summary, RemovePasskey and the removal marker -------------------------------

  group('F5: the Entry2 passkey summary (section 2a)', () {
    _bothSessions('F5: FindEntries carries the summary only when the client and the server offer passkeys', (
      kind,
    ) async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      _result(
        await h.call(
          'CreatePasskey',
          _createParams(seed: 42)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid),
          kind: kind,
        ),
      );
      final args = [
        ['https://example.com/login'],
        false,
        '',
        '',
        '',
        '',
      ];
      final offered = _list(await h.callText(_request('FindEntries', args), kind: kind));
      expect(_entryWithTitle(offered, 'Bank').containsKey('passkey'), isTrue);

      final clientLacks = _list(
        await h.callText(_request('FindEntries', args), kind: kind, features: ['KPRPC_FEATURE_DTO_V2']),
      );
      expect(_entryWithTitle(clientLacks, 'Bank').containsKey('passkey'), isFalse);

      final serverLacks = _list(
        await _Harness(vault: h.vault, gateEnabled: false).callText(_request('FindEntries', args), kind: kind),
      );
      expect(_entryWithTitle(serverLacks, 'Bank').containsKey('passkey'), isFalse);
    });

    test('F5: the summary holds the RP ID, the user name, the canonical credential id and siteUnknown false', () async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: 43)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid)),
      );
      final listed = _list(
        await h.callText(
          _request('FindEntries', [
            ['https://example.com/login'],
            false,
            '',
            '',
            '',
            '',
          ]),
        ),
      );
      final summary = _entryWithTitle(listed, 'Bank')['passkey'] as Map<String, dynamic>;
      expect(summary, {
        'rpId': _rpId,
        'userName': 'alice',
        'credentialId': created['credentialId'],
        'siteUnknown': false,
      });
      final text = jsonEncode(listed);
      expect(text, isNot(contains('PRIVATE KEY')));
      expect(text, isNot(contains('KPEX_PASSKEY_PRIVATE')));
    });

    test('F5: a removed passkey is left out of the summary, and an entry with no passkey has none', () async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: 44)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid)),
      );
      await h.call(
        'RemovePasskey',
        _removeParams(entryUuid: kprpcUuidHex(entry.uuid), credentialId: created['credentialId'] as String, seed: 45),
      );
      final listed = _list(
        await h.callText(
          _request('FindEntries', [
            ['https://example.com/login'],
            false,
            '',
            '',
            '',
            '',
          ]),
        ),
      );
      expect(_entryWithTitle(listed, 'Bank').containsKey('passkey'), isFalse);
    });
  });

  group('F5: the light entry passkey summary (section 2a)', () {
    _bothSessions('F5: light entries carry the summary only when the client and the server offer passkeys', (
      kind,
    ) async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      final created = _result(
        await h.call(
          'CreatePasskey',
          _createParams(seed: 46)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid),
          kind: kind,
        ),
      );
      final offered = _databasesOf(await h.callText(_request('AllDatabases', [false]), kind: kind));
      expect(_lightEntryNamed(offered, 'Bank')['passkey'], {
        'rpId': _rpId,
        'userName': 'alice',
        'credentialId': created['credentialId'],
        'siteUnknown': false,
      });
      expect(jsonEncode(offered), isNot(contains('KPEX_PASSKEY_PRIVATE')));

      // Entry2 still carries it on the full form.
      final full = _list(
        await h.callText(
          _request('FindEntries', [
            ['https://example.com/login'],
            false,
            '',
            '',
            '',
            '',
          ]),
          kind: kind,
        ),
      );
      expect(_entryWithTitle(full, 'Bank')['passkey'], isNotNull);

      final clientLacks = _databasesOf(
        await h.callText(_request('AllDatabases', [false]), kind: kind, features: ['KPRPC_FEATURE_DTO_V2']),
      );
      expect(_lightEntryNamed(clientLacks, 'Bank').containsKey('passkey'), isFalse);

      final serverLacks = _databasesOf(
        await _Harness(vault: h.vault, gateEnabled: false).callText(_request('AllDatabases', [false]), kind: kind),
      );
      expect(_lightEntryNamed(serverLacks, 'Bank').containsKey('passkey'), isFalse);
    });

    test('F5: a light entry with a removed passkey has no passkey member', () async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: 47)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid)),
      );
      await h.call(
        'RemovePasskey',
        _removeParams(entryUuid: kprpcUuidHex(entry.uuid), credentialId: created['credentialId'] as String, seed: 48),
      );
      final listed = _databasesOf(await h.callText(_request('AllDatabases', [false])));
      expect(_lightEntryNamed(listed, 'Bank').containsKey('passkey'), isFalse);
    });
  });

  group('F5: RemovePasskey (section 2b)', () {
    test('F5: the checks run in the contract order and each refusal changes nothing', () async {
      final cases = <String, (void Function(_Harness, KdbxEntry), Map<String, Object?> Function(String), String)>{
        'an unknown entry is PASSKEY_NOT_FOUND': (
          (h, entry) {},
          (uuid) => {'entryUuid': 'C' * 32},
          PasskeyErrorCodes.notFound,
        ),
        'a credential id that is not the entry passkey is PASSKEY_NOT_FOUND': (
          (h, entry) {},
          (uuid) => {'credentialId': _b64(_bytes(32, 99))},
          PasskeyErrorCodes.notFound,
        ),
        'a mode that is neither passkey nor entry is PASSKEY_INVALID_ARGUMENT': (
          (h, entry) {},
          (uuid) => {'mode': 'everything'},
          PasskeyErrorCodes.invalidArgument,
        ),
        'mode entry with other sign-in methods is PASSKEY_INVALID_ARGUMENT': (
          (h, entry) =>
              entry.browserSettings = entry.browserSettings.copyWith(authenticationMethods: ['password', 'passkey']),
          (uuid) => {'mode': 'entry'},
          PasskeyErrorCodes.invalidArgument,
        ),
        'an entry in the recycle bin is PASSKEY_NOT_FOUND': (
          (h, entry) => h.vault.deleteEntry(entry),
          (uuid) => {},
          PasskeyErrorCodes.notFound,
        ),
      };
      for (final c in cases.entries) {
        final h = _Harness();
        final created = _result(await h.call('CreatePasskey', _createParams(seed: 46)));
        final entry = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
        c.value.$1(h, entry);
        final before = _stringsOf(entry);
        final params = _removeParams(
          entryUuid: created['entryUuid'] as String,
          credentialId: created['credentialId'] as String,
          seed: 47,
        )..addAll(c.value.$2(created['entryUuid'] as String));
        _expectCode(await h.call('RemovePasskey', params), c.value.$3);
        expect(_stringsOf(entry), before, reason: c.key);
        expect(entry.tags.get(), isNot(isEmpty), reason: c.key);
        expect(isPasskeyRemoved(entry, Base64Url.decodeStrict(created['credentialId'] as String)!), isFalse);
      }
    });

    test('F5: the request id is recorded first and a repeat is PASSKEY_REPLAY, shared with CreatePasskey', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 48)));
      final params = _removeParams(
        entryUuid: created['entryUuid'] as String,
        credentialId: created['credentialId'] as String,
        seed: 49,
      );
      _result(await h.call('RemovePasskey', params));
      _expectCode(await h.call('RemovePasskey', params), PasskeyErrorCodes.replay);
      _expectCode(await h.call('CreatePasskey', _createParams(seed: 49)), PasskeyErrorCodes.replay);
    });

    test(
      'F5: a locked vault is PASSKEY_DB_LOCKED and a vault that does not accept changes is PASSKEY_DB_NOT_WRITABLE',
      () async {
        final h = _Harness();
        final created = _result(await h.call('CreatePasskey', _createParams(seed: 50)));
        final file = h.vault;
        Map<String, Object?> paramsFor(int seed) => _removeParams(
          entryUuid: created['entryUuid'] as String,
          credentialId: created['credentialId'] as String,
          seed: seed,
        );
        h.port.canCreatePasskeys = false;
        _expectCode(await h.call('RemovePasskey', paramsFor(51)), PasskeyErrorCodes.dbNotWritable);
        h.port.canCreatePasskeys = true;
        h.port.openFile = null;
        _expectCode(await h.call('RemovePasskey', paramsFor(52)), PasskeyErrorCodes.dbLocked);
        h.port.openFile = file;
        expect(KpexFields.hasPasskey(entryWithUuidHex(file, created['entryUuid'] as String)!), isTrue);
      },
    );

    test('F5: the feature checks come first, then the setting', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 52)));
      final params = _removeParams(
        entryUuid: created['entryUuid'] as String,
        credentialId: created['credentialId'] as String,
        seed: 53,
      );
      final noPasskeys = await h.callText(_request('RemovePasskey', [params]), features: ['KPRPC_FEATURE_DTO_V2']);
      expect(_message(noPasskeys), 'Client feature missing: KPRPC_FEATURE_PASSKEYS');
      _expectCode(
        await _Harness(gateEnabled: false).callText(_request('RemovePasskey', [params])),
        PasskeyErrorCodes.disabled,
      );
    });

    _bothSessions('F5 mode passkey: passkey strings, the Passkey tag and the method go; the rest stays', (kind) async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      final created = _result(
        await h.call(
          'CreatePasskey',
          _createParams(seed: 54)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid),
          kind: kind,
        ),
      );
      final kept = _stringsOf(entry)..removeWhere((k, _) => k.startsWith('KPEX_') || k.startsWith('KPXC_'));
      _result(
        await h.call(
          'RemovePasskey',
          _removeParams(
            entryUuid: created['entryUuid'] as String,
            credentialId: created['credentialId'] as String,
            seed: 55,
          ),
          kind: kind,
        ),
      );
      expect(entry.stringEntries.where((e) => isPasskeyOwnedStringName(e.key.key)), isEmpty);
      expect(entry.tags.get(), ['bank']);
      expect(entry.browserSettings.authenticationMethods, ['password']);
      final after = _stringsOf(entry);
      for (final name in ['Title', 'UserName', 'Password', 'URL']) {
        expect(after[name], kept[name], reason: name);
      }
      expect(isPasskeyRemoved(entry, Base64Url.decodeStrict(created['credentialId'] as String)!), isTrue);
    });

    test('F5 mode passkey: an entry that had only the passkey method gets "password" back', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 56)));
      _result(
        await h.call(
          'RemovePasskey',
          _removeParams(
            entryUuid: created['entryUuid'] as String,
            credentialId: created['credentialId'] as String,
            seed: 57,
          ),
        ),
      );
      final entry = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
      expect(entry.browserSettings.authenticationMethods, ['password']);
    });

    test(
      'F5 history scrub: every KPEX_PASSKEY_PRIVATE string leaves every history item, the backup included',
      () async {
        final h = _Harness();
        final entry = _plainEntry(h.vault);
        final created = _result(
          await h.call('CreatePasskey', _createParams(seed: 58)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid)),
        );
        entry.clean();
        // A later edit backs up the state that still holds the private key.
        entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('alice-2'));
        expect(entry.history.any((item) => _stringsOf(item).containsKey(KpexFields.privateKeyPem)), isTrue);
        // As after a save: kdbx backs an entry up on its first change after one.
        entry.clean();
        final history = entry.history.length;
        _result(
          await h.call(
            'RemovePasskey',
            _removeParams(
              entryUuid: created['entryUuid'] as String,
              credentialId: created['credentialId'] as String,
              seed: 59,
            ),
          ),
        );
        expect(entry.history.length, history + 1, reason: 'the backup made by the removal');
        for (final item in entry.history) {
          for (final name in _stringsOf(item).keys) {
            expect(name.toUpperCase().startsWith('KPEX_PASSKEY_PRIVATE'), isFalse, reason: name);
          }
        }
        // The other passkey strings of the history are kept.
        expect(_stringsOf(entry.history.last).containsKey(KpexFields.relyingParty), isTrue);
      },
    );

    test('F5 mode entry: the entry goes to the recycle bin, is marked and scrubbed, and keeps its strings', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 60)));
      final entry = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
      entry.clean();
      final before = _stringsOf(entry);
      _result(
        await h.call(
          'RemovePasskey',
          _removeParams(
            entryUuid: created['entryUuid'] as String,
            credentialId: created['credentialId'] as String,
            seed: 61,
            mode: 'entry',
          ),
        ),
      );
      expect(entry.parent, h.vault.recycleBin);
      expect(_stringsOf(entry), before, reason: 'the strings are not touched in mode entry');
      expect(isPasskeyRemoved(entry, Base64Url.decodeStrict(created['credentialId'] as String)!), isTrue);
      expect(entry.history.last.stringEntries.any((e) => e.key.key == KpexFields.privateKeyPem), isFalse);
      final found = _result(await h.call('FindPasskeys', _findParams()));
      expect(found['passkeys'], isEmpty);
    });

    test('F5 mode entry is refused when the recycle bin is turned off, and nothing changes', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 62)));
      final entry = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
      h.vault.body.meta.recycleBinEnabled.set(false);
      final before = _stringsOf(entry);
      _expectCode(
        await h.call(
          'RemovePasskey',
          _removeParams(
            entryUuid: created['entryUuid'] as String,
            credentialId: created['credentialId'] as String,
            seed: 63,
            mode: 'entry',
          ),
        ),
        PasskeyErrorCodes.invalidArgument,
      );
      expect(entry.parent, h.vault.body.rootGroup);
      expect(_stringsOf(entry), before);
      expect(entry.history.length, 0, reason: 'no backup for a refused removal');
    });

    test('F5 rollback: a failed save restores a mode passkey removal exactly', () async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: 64)..['existingEntryUuid'] = kprpcUuidHex(entry.uuid)),
      );
      entry.clean();
      final before = _stringsOf(entry);
      final tags = List.of(entry.tags.get() ?? const <String>[]);
      final methods = List.of(entry.browserSettings.authenticationMethods ?? const <String>[]);
      final history = entry.history.length;
      final historyStrings = [for (final item in entry.history) _stringsOf(item)];
      final json = entry.browserSettings.toJson();
      h.port.failNextLocalSave = true;
      _expectCode(
        await h.call(
          'RemovePasskey',
          _removeParams(
            entryUuid: created['entryUuid'] as String,
            credentialId: created['credentialId'] as String,
            seed: 65,
          ),
        ),
        PasskeyErrorCodes.storageFailed,
      );
      expect(_stringsOf(entry), before);
      expect(entry.tags.get(), tags);
      expect(entry.browserSettings.authenticationMethods, methods);
      expect(entry.browserSettings.toJson(), json);
      expect(entry.history.length, history);
      expect([for (final item in entry.history) _stringsOf(item)], historyStrings, reason: 'history restored');
      expect(entry.getCustomData(kPasskeyRemovedMarkerKey), isNull, reason: 'no marker');
      expect(KpexFields.hasPasskey(entry), isTrue);
    });

    test('F5 rollback: a failed save puts a mode entry removal back, and removes the bin it created', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 66)));
      final entry = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
      final root = h.vault.body.rootGroup;
      expect(h.vault.recycleBin, isNull);
      h.port.failNextLocalSave = true;
      _expectCode(
        await h.call(
          'RemovePasskey',
          _removeParams(
            entryUuid: created['entryUuid'] as String,
            credentialId: created['credentialId'] as String,
            seed: 67,
            mode: 'entry',
          ),
        ),
        PasskeyErrorCodes.storageFailed,
      );
      expect(entry.parent, root);
      expect(h.vault.recycleBin, isNull, reason: 'the bin the change created is removed again');
      expect(h.vault.body.deletedObjects, isEmpty, reason: 'no tombstone');
      expect(entry.getCustomData(kPasskeyRemovedMarkerKey), isNull);
      expect(entry.history, isEmpty);
    });

    test('F5 marker in a history item only: the passkey stays absent from every read and the summary', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 68)));
      final entryUuid = created['entryUuid'] as String;
      final entry = entryWithUuidHex(h.vault, entryUuid)!;
      entry.clean();
      final pem = KpexFields.readPrivateKeyPemForSigning(entry)!;
      final strings = _stringsOf(entry);
      _result(
        await h.call(
          'RemovePasskey',
          _removeParams(entryUuid: entryUuid, credentialId: created['credentialId'] as String, seed: 69),
        ),
      );
      // A later save and edit back up the state that has the marker. Then another copy of the entry becomes current: it
      // has the passkey back and no marker, and the marker survives in the history.
      entry.clean();
      entry.setString(KdbxKeyCommon.NOTES, PlainValue('edited later'));
      entry.setCustomData(kPasskeyRemovedMarkerKey, null);
      for (final name in strings.keys.where(isPasskeyOwnedStringName)) {
        entry.setString(KdbxKey(name), PlainValue(strings[name]!));
      }
      entry.setString(KdbxKey(KpexFields.privateKeyPem), ProtectedValue.fromString(pem));
      expect(entry.getCustomData(kPasskeyRemovedMarkerKey), isNull);
      expect(entry.history.any((item) => item.getCustomData(kPasskeyRemovedMarkerKey) != null), isTrue);

      expect(_result(await h.call('FindPasskeys', _findParams()))['passkeys'], isEmpty);
      _expectCode(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(entryUuid: entryUuid, credentialId: created['credentialId'] as String, seed: 70),
        ),
        PasskeyErrorCodes.notFound,
      );
      _expectCode(
        await h.call(
          'RemovePasskey',
          _removeParams(entryUuid: entryUuid, credentialId: created['credentialId'] as String, seed: 72),
        ),
        PasskeyErrorCodes.notFound,
      );
      final again = _result(
        await h.call('CreatePasskey', _createParams(seed: 71, exclude: [created['credentialId'] as String])),
      );
      expect(again['credentialId'], isNot(created['credentialId']), reason: 'a removed passkey does not exclude');
    });
  });

  group('F6: SignalPasskeys (section 4)', () {
    _bothSessions('F6: the reply is {} whether or not anything changes, on both session kinds', (kind) async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 80), kind: kind));
      final marked = await h.call(
        'SignalPasskeys',
        _signalParams(kind: 'unknownCredential', seed: 81, members: {'credentialId': created['credentialId']}),
        kind: kind,
      );
      expect(_result(marked), isEmpty);
      final unchanged = await h.call(
        'SignalPasskeys',
        _signalParams(kind: 'unknownCredential', seed: 82, members: {'credentialId': _b64(_bytes(32, 200))}),
        kind: kind,
      );
      expect(_result(unchanged), isEmpty);
    });

    test('F6: each member rule refuses the request with its code, and nothing changes', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 83)));
      final id = created['credentialId'] as String;
      final applied = h.port.appliedEntryUuids.length;
      final tooLong = _b64(_bytes(1024, 1));
      final tooShort = _b64(_bytes(15, 2));
      final handle = _b64(_handle(1));
      final ids256 = [for (var i = 0; i < 257; i++) _b64(_bytes(32, i))];
      final name257 = 'a' * 257;
      final name258Bytes = 'é' * 129;
      final refusals = <(String, Map<String, Object?>, String)>[
        ('requestId missing', _signalParams(kind: 'unknownCredential', seed: 110)..remove('requestId'), 'INVALID'),
        (
          'requestId 15 bytes',
          _signalParams(kind: 'unknownCredential', seed: 111)..['requestId'] = tooShort,
          'INVALID',
        ),
        (
          'origin of another site',
          _signalParams(kind: 'unknownCredential', seed: 112, origin: 'https://evil.example'),
          'RPID',
        ),
        ('rpId missing', _signalParams(kind: 'unknownCredential', seed: 113)..remove('rpId'), 'RPID'),
        ('kind missing', _signalParams(kind: 'x', seed: 114)..remove('kind'), 'INVALID'),
        ('kind unknown', _signalParams(kind: 'deleteAll', seed: 115), 'INVALID'),
        ('kind not a string', _signalParams(kind: 'x', seed: 116)..['kind'] = 5, 'INVALID'),
        ('unknownCredential without credentialId', _signalParams(kind: 'unknownCredential', seed: 117), 'INVALID'),
        (
          'unknownCredential credentialId 15 bytes',
          _signalParams(kind: 'unknownCredential', seed: 118, members: {'credentialId': tooShort}),
          'INVALID',
        ),
        (
          'unknownCredential credentialId 1024 bytes',
          _signalParams(kind: 'unknownCredential', seed: 119, members: {'credentialId': tooLong}),
          'INVALID',
        ),
        (
          'unknownCredential credentialId padded',
          _signalParams(kind: 'unknownCredential', seed: 120, members: {'credentialId': '$id='}),
          'INVALID',
        ),
        (
          'unknownCredential credentialId as a number',
          _signalParams(kind: 'unknownCredential', seed: 121, members: {'credentialId': 5}),
          'INVALID',
        ),
        (
          'unknownCredential with a userHandle',
          _signalParams(kind: 'unknownCredential', seed: 122, members: {'credentialId': id, 'userHandle': handle}),
          'INVALID',
        ),
        (
          'unknownCredential with a name',
          _signalParams(kind: 'unknownCredential', seed: 123, members: {'credentialId': id, 'name': 'carol'}),
          'INVALID',
        ),
        (
          'allAcceptedCredentials without userHandle',
          _signalParams(kind: 'allAcceptedCredentials', seed: 124, members: {'acceptedCredentialIds': <String>[]}),
          'INVALID',
        ),
        (
          'allAcceptedCredentials with an empty userHandle',
          _signalParams(
            kind: 'allAcceptedCredentials',
            seed: 125,
            members: {'userHandle': '', 'acceptedCredentialIds': <String>[]},
          ),
          'INVALID',
        ),
        (
          'allAcceptedCredentials with a 65-byte userHandle',
          _signalParams(
            kind: 'allAcceptedCredentials',
            seed: 126,
            members: {'userHandle': _b64(_bytes(65, 3)), 'acceptedCredentialIds': <String>[]},
          ),
          'INVALID',
        ),
        (
          'allAcceptedCredentials without acceptedCredentialIds',
          _signalParams(kind: 'allAcceptedCredentials', seed: 127, members: {'userHandle': handle}),
          'INVALID',
        ),
        (
          'allAcceptedCredentials with 257 ids',
          _signalParams(
            kind: 'allAcceptedCredentials',
            seed: 128,
            members: {'userHandle': handle, 'acceptedCredentialIds': ids256},
          ),
          'INVALID',
        ),
        (
          'allAcceptedCredentials with a 15-byte id inside',
          _signalParams(
            kind: 'allAcceptedCredentials',
            seed: 129,
            members: {
              'userHandle': handle,
              'acceptedCredentialIds': [tooShort],
            },
          ),
          'INVALID',
        ),
        (
          'allAcceptedCredentials with a credentialId',
          _signalParams(
            kind: 'allAcceptedCredentials',
            seed: 130,
            members: {'userHandle': handle, 'acceptedCredentialIds': <String>[], 'credentialId': id},
          ),
          'INVALID',
        ),
        (
          'currentUserDetails without userHandle',
          _signalParams(kind: 'currentUserDetails', seed: 131, members: {'name': 'carol'}),
          'INVALID',
        ),
        (
          'currentUserDetails without name',
          _signalParams(kind: 'currentUserDetails', seed: 132, members: {'userHandle': handle}),
          'INVALID',
        ),
        (
          'currentUserDetails with an empty name',
          _signalParams(kind: 'currentUserDetails', seed: 133, members: {'userHandle': handle, 'name': ''}),
          'INVALID',
        ),
        (
          'currentUserDetails with a 257-byte name',
          _signalParams(kind: 'currentUserDetails', seed: 134, members: {'userHandle': handle, 'name': name257}),
          'INVALID',
        ),
        (
          'currentUserDetails with a 258-byte name of two-byte characters',
          _signalParams(kind: 'currentUserDetails', seed: 135, members: {'userHandle': handle, 'name': name258Bytes}),
          'INVALID',
        ),
        (
          'currentUserDetails with a 257-byte displayName',
          _signalParams(
            kind: 'currentUserDetails',
            seed: 136,
            members: {'userHandle': handle, 'name': 'carol', 'displayName': name257},
          ),
          'INVALID',
        ),
        (
          'currentUserDetails with a credentialId',
          _signalParams(
            kind: 'currentUserDetails',
            seed: 137,
            members: {'userHandle': handle, 'name': 'carol', 'credentialId': id},
          ),
          'INVALID',
        ),
      ];
      for (final (label, params, code) in refusals) {
        final reply = await h.call('SignalPasskeys', params);
        final message = _message(reply);
        expect(message, isNotNull, reason: label);
        final expected = switch (code) {
          'RPID' => PasskeyErrorCodes.rpIdInvalid,
          _ => PasskeyErrorCodes.invalidArgument,
        };
        expect(message, startsWith('$expected: '), reason: label);
      }
      expect(h.port.appliedEntryUuids.length, applied, reason: 'a refused signal saves nothing');
      expect(isPasskeySiteUnknown(entryWithUuidHex(h.vault, created['entryUuid'] as String)!), isFalse);
    });

    test('F6: the members that are allowed are accepted at their limits', () async {
      final h = _Harness();
      final handle = _b64(_handle(1));
      final ids256 = [for (var i = 0; i < 256; i++) _b64(_bytes(32, i))];
      expect(
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(
              kind: 'allAcceptedCredentials',
              seed: 140,
              members: {'userHandle': handle, 'acceptedCredentialIds': ids256},
            ),
          ),
        ),
        isEmpty,
        reason: '256 ids is the limit',
      );
      expect(
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(
              kind: 'allAcceptedCredentials',
              seed: 141,
              members: {'userHandle': handle, 'acceptedCredentialIds': <String>[]},
            ),
          ),
        ),
        isEmpty,
        reason: 'an empty list is allowed',
      );
      expect(
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(
              kind: 'currentUserDetails',
              seed: 142,
              members: {'userHandle': handle, 'name': 'a' * 256, 'displayName': 'b' * 256},
            ),
          ),
        ),
        isEmpty,
        reason: '256-byte name and displayName are the limit',
      );
      expect(
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(kind: 'unknownCredential', seed: 143, members: {'credentialId': _b64(_bytes(1023, 4))}),
          ),
        ),
        isEmpty,
        reason: 'a 1023-byte credential id is the limit',
      );
      expect(
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(kind: 'unknownCredential', seed: 144, members: {'credentialId': _b64(_bytes(16, 5))}),
          ),
        ),
        isEmpty,
        reason: 'a 16-byte credential id is the limit',
      );
    });

    test('F6: a member the server does not know is ignored (V2-C3)', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 145)));
      final reply = await h.call(
        'SignalPasskeys',
        _signalParams(
          kind: 'unknownCredential',
          seed: 146,
          members: {'credentialId': created['credentialId'], 'futureMember': 7},
        ),
      );
      expect(_result(reply), isEmpty);
      expect(isPasskeySiteUnknown(entryWithUuidHex(h.vault, created['entryUuid'] as String)!), isTrue);
    });

    test('F6: a repeated requestId is PASSKEY_REPLAY, and the request id is shared with CreatePasskey', () async {
      final h = _Harness();
      final params = _signalParams(
        kind: 'unknownCredential',
        seed: 150,
        members: {'credentialId': _b64(_bytes(32, 150))},
      );
      expect(_result(await h.call('SignalPasskeys', params)), isEmpty);
      _expectCode(await h.call('SignalPasskeys', params), PasskeyErrorCodes.replay);
      _expectCode(await h.call('CreatePasskey', _createParams(seed: 150)), PasskeyErrorCodes.replay);
    });

    test('F6: a locked vault is skipped silently: {}, nothing changed, nothing asked for', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 151)));
      final vault = h.vault;
      final entry = entryWithUuidHex(vault, created['entryUuid'] as String)!;
      h.port.openFile = null;
      final reply = await h.call(
        'SignalPasskeys',
        _signalParams(kind: 'unknownCredential', seed: 152, members: {'credentialId': created['credentialId']}),
      );
      expect(_result(reply), isEmpty);
      h.port.openFile = vault;
      expect(isPasskeySiteUnknown(entry), isFalse);
      expect(h.port.unlockRequests, 0);
      expect(h.port.focusRequests, 0);
      expect(h.port.openedEntries, isEmpty);
    });

    test('F6: a vault that does not accept passkey changes is skipped silently and never marked', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 153)));
      final applied = h.port.appliedEntryUuids.length;
      h.port.canCreatePasskeys = false;
      final reply = await h.call(
        'SignalPasskeys',
        _signalParams(kind: 'unknownCredential', seed: 154, members: {'credentialId': created['credentialId']}),
      );
      expect(_result(reply), isEmpty);
      expect(isPasskeySiteUnknown(entryWithUuidHex(h.vault, created['entryUuid'] as String)!), isFalse);
      expect(h.port.appliedEntryUuids.length, applied);
    });

    test('F6: unknownCredential marks only the passkey with that RP and credential id', () async {
      final h = _Harness();
      final vault = h.vault;
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 160)));
      final stored = entryWithUuidHex(vault, created['entryUuid'] as String)!;
      final otherRp = _storeUserPasskey(
        vault,
        credentialId: _bytes(32, 161),
        userHandle: _handle(1),
        rpId: 'other.example',
      );
      final otherId = _storeUserPasskey(vault, credentialId: _bytes(32, 162), userHandle: _handle(1));

      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 163, members: {'credentialId': created['credentialId']}),
        ),
      );
      expect(isPasskeySiteUnknown(stored), isTrue);
      expect(isPasskeySiteUnknown(otherRp), isFalse, reason: 'another RP is not touched');
      expect(isPasskeySiteUnknown(otherId), isFalse, reason: 'another credential is not touched');

      final marker = stored.getString(KdbxKey(kPasskeySiteUnknownKey))!.getText();
      expect(marker, matches(RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$')), reason: 'ISO 8601 UTC');
      expect(stored.getCustomData(kPasskeySiteUnknownKey), isNull, reason: 'the marker is a string, not custom data');
    });

    test(
      'F6: marking is idempotent: a second signal keeps the first time, makes no history item and no save',
      () async {
        final h = _Harness();
        final created = _result(await h.call('CreatePasskey', _createParams(seed: 170)));
        final stored = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 171, members: {'credentialId': created['credentialId']}),
        );
        final marker = stored.getString(KdbxKey(kPasskeySiteUnknownKey))!.getText();
        final history = stored.history.length;
        final applied = h.port.appliedEntryUuids.length;
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(kind: 'unknownCredential', seed: 172, members: {'credentialId': created['credentialId']}),
          ),
        );
        expect(stored.getString(KdbxKey(kPasskeySiteUnknownKey))!.getText(), marker);
        expect(stored.history.length, history);
        expect(h.port.appliedEntryUuids.length, applied, reason: 'no change, so no save');
      },
    );

    test('F6: the history backup holds the state before the change, one item per changed entry', () async {
      final h = _Harness();
      final plain = _plainEntry(h.vault);
      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: 173)..['existingEntryUuid'] = kprpcUuidHex(plain.uuid)),
      );
      final stored = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
      stored.clean();
      final before = _stringsOf(stored);
      final history = stored.history.length;
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 174, members: {'credentialId': created['credentialId']}),
        ),
      );
      expect(stored.history.length, history + 1);
      expect(_stringsOf(stored.history.last), before, reason: 'the backup is the state before the marker');
    });

    test(
      'F6: allAcceptedCredentials marks what the list leaves out, unmarks what it lists, and never touches other users',
      () async {
        final h = _Harness();
        final vault = h.vault;
        final a = _storeUserPasskey(vault, credentialId: _bytes(32, 180), userHandle: _handle(2));
        final b = _storeUserPasskey(vault, credentialId: _bytes(32, 181), userHandle: _handle(2));
        final c = _storeUserPasskey(vault, credentialId: _bytes(32, 182), userHandle: _handle(3));

        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(
              kind: 'allAcceptedCredentials',
              seed: 183,
              members: {
                'userHandle': _b64(_handle(2)),
                'acceptedCredentialIds': [_b64(_bytes(32, 181))],
              },
            ),
          ),
        );
        expect(isPasskeySiteUnknown(a), isTrue);
        expect(isPasskeySiteUnknown(b), isFalse);
        expect(isPasskeySiteUnknown(c), isFalse, reason: 'another user handle is not touched');

        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(
              kind: 'allAcceptedCredentials',
              seed: 184,
              members: {
                'userHandle': _b64(_handle(2)),
                'acceptedCredentialIds': [_b64(_bytes(32, 180)), _b64(_bytes(32, 181))],
              },
            ),
          ),
        );
        expect(isPasskeySiteUnknown(a), isFalse, reason: 'listed again, so unmarked');
        expect(isPasskeySiteUnknown(b), isFalse);
      },
    );

    test('F6: an empty acceptedCredentialIds marks every passkey of that user', () async {
      final h = _Harness();
      final a = _storeUserPasskey(h.vault, credentialId: _bytes(32, 190), userHandle: _handle(4));
      final b = _storeUserPasskey(h.vault, credentialId: _bytes(32, 191), userHandle: _handle(4));
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(
            kind: 'allAcceptedCredentials',
            seed: 192,
            members: {'userHandle': _b64(_handle(4)), 'acceptedCredentialIds': <String>[]},
          ),
        ),
      );
      expect(isPasskeySiteUnknown(a), isTrue);
      expect(isPasskeySiteUnknown(b), isTrue);
    });

    test(
      'F6: a marked passkey is left out of FindPasskeys and GetPasskeyAssertion, and the summary says siteUnknown',
      () async {
        final h = _Harness();
        final plain = _plainEntry(h.vault);
        final created = _result(
          await h.call('CreatePasskey', _createParams(seed: 200)..['existingEntryUuid'] = kprpcUuidHex(plain.uuid)),
        );
        final id = created['credentialId'] as String;
        final uuid = created['entryUuid'] as String;
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(kind: 'unknownCredential', seed: 201, members: {'credentialId': id}),
          ),
        );

        expect(_result(await h.call('FindPasskeys', _findParams()))['passkeys'], isEmpty);
        _expectCode(
          await h.call('GetPasskeyAssertion', _getParams(entryUuid: uuid, credentialId: id, seed: 202)),
          PasskeyErrorCodes.notFound,
        );
        final listed = _list(
          await h.callText(
            _request('FindEntries', [
              ['https://example.com/login'],
              false,
              '',
              '',
              '',
              '',
            ]),
          ),
        );
        final summary = _entryWithTitle(listed, 'Bank')['passkey'] as Map<String, dynamic>;
        expect(summary['siteUnknown'], isTrue);
        expect(summary['credentialId'], id);
      },
    );

    test('F6: a marked passkey still counts for the exclusion list', () async {
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 210)));
      final id = created['credentialId'] as String;
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 211, members: {'credentialId': id}),
        ),
      );
      _expectCode(await h.call('CreatePasskey', _createParams(seed: 212, exclude: [id])), PasskeyErrorCodes.excluded);
    });

    test('F6: unmarking makes the passkey findable and the summary false again', () async {
      final h = _Harness();
      final plain = _plainEntry(h.vault);
      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: 220)..['existingEntryUuid'] = kprpcUuidHex(plain.uuid)),
      );
      final id = created['credentialId'] as String;
      final handle = _createParams(seed: 220)['userHandle'] as String;
      await h.call(
        'SignalPasskeys',
        _signalParams(kind: 'unknownCredential', seed: 221, members: {'credentialId': id}),
      );
      expect(_result(await h.call('FindPasskeys', _findParams()))['passkeys'], isEmpty);

      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(
            kind: 'allAcceptedCredentials',
            seed: 222,
            members: {
              'userHandle': handle,
              'acceptedCredentialIds': [id],
            },
          ),
        ),
      );
      expect(_result(await h.call('FindPasskeys', _findParams()))['passkeys'], hasLength(1));
      final listed = _list(
        await h.callText(
          _request('FindEntries', [
            ['https://example.com/login'],
            false,
            '',
            '',
            '',
            '',
          ]),
        ),
      );
      expect((_entryWithTitle(listed, 'Bank')['passkey'] as Map<String, dynamic>)['siteUnknown'], isFalse);
    });

    test('F6: a removed passkey is never marked, and the signal leaves its marker alone', () async {
      final h = _Harness();
      final vault = h.vault;
      final stored = _storeUserPasskey(vault, credentialId: _bytes(32, 230), userHandle: _handle(5));
      markPasskeyRemoved(stored, _bytes(32, 230));
      final applied = h.port.appliedEntryUuids.length;
      final history = stored.history.length;
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 231, members: {'credentialId': _b64(_bytes(32, 230))}),
        ),
      );
      expect(isPasskeySiteUnknown(stored), isFalse);
      expect(h.port.appliedEntryUuids.length, applied);
      expect(stored.history.length, history);
    });

    test('F6: a signal reaches entries in the recycle bin and expired entries too', () async {
      final h = _Harness();
      final vault = h.vault;
      final binned = _storeUserPasskey(vault, credentialId: _bytes(32, 240), userHandle: _handle(6));
      vault.deleteEntry(binned);
      final expired = _storeUserPasskey(vault, credentialId: _bytes(32, 241), userHandle: _handle(6));
      expired.times.expires.set(true);
      expired.times.expiryTime.set(DateTime.utc(2001));
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 242, members: {'credentialId': _b64(_bytes(32, 240))}),
        ),
      );
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 243, members: {'credentialId': _b64(_bytes(32, 241))}),
        ),
      );
      expect(isPasskeySiteUnknown(binned), isTrue);
      expect(isPasskeySiteUnknown(expired), isTrue);
    });

    test(
      'F6: currentUserDetails sets KPEX_PASSKEY_USERNAME, and KPXC_PASSKEY_USERNAME only where the entry has it',
      () async {
        final h = _Harness();
        final vault = h.vault;
        final withKpxc = _storeUserPasskey(
          vault,
          credentialId: _bytes(32, 250),
          userHandle: _handle(7),
          title: 'with kpxc',
          withKpxcUserName: true,
        );
        final without = _storeUserPasskey(
          vault,
          credentialId: _bytes(32, 251),
          userHandle: _handle(7),
          title: 'without',
        );
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(
              kind: 'currentUserDetails',
              seed: 252,
              members: {'userHandle': _b64(_handle(7)), 'name': 'carol', 'displayName': 'Carol C'},
            ),
          ),
        );
        expect(withKpxc.getString(KdbxKey(KpexFields.userName))!.getText(), 'carol');
        expect(withKpxc.getString(KdbxKey(KpexFields.kpxcUserName))!.getText(), 'carol');
        expect(without.getString(KdbxKey(KpexFields.userName))!.getText(), 'carol');
        expect(without.getString(KdbxKey(KpexFields.kpxcUserName)), isNull, reason: 'no KPXC string is added');
        expect(withKpxc.getString(KdbxKeyCommon.TITLE)!.getText(), 'with kpxc', reason: 'the title never changes');
        expect(without.getString(KdbxKeyCommon.TITLE)!.getText(), 'without');
        for (final entry in [withKpxc, without]) {
          expect(
            entry.stringEntries.any((e) => e.key.key.toLowerCase().contains('display')),
            isFalse,
            reason: 'displayName is not stored',
          );
        }
      },
    );

    test('F6: UserName changes only for a passkey-only entry whose UserName was the old passkey user name', () async {
      final h = _Harness();
      final vault = h.vault;
      final passkeyOnly = _storeUserPasskey(
        vault,
        credentialId: _bytes(32, 260),
        userHandle: _handle(8),
        methods: ['passkey'],
      );
      final mixed = _storeUserPasskey(
        vault,
        credentialId: _bytes(32, 261),
        userHandle: _handle(8),
        methods: ['passkey', 'password'],
      );
      final different = _storeUserPasskey(
        vault,
        credentialId: _bytes(32, 262),
        userHandle: _handle(8),
        methods: ['passkey'],
      )..setString(KdbxKeyCommon.USER_NAME, PlainValue('someone else'));
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(
            kind: 'currentUserDetails',
            seed: 263,
            members: {'userHandle': _b64(_handle(8)), 'name': 'carol'},
          ),
        ),
      );
      expect(passkeyOnly.getString(KdbxKeyCommon.USER_NAME)!.getText(), 'carol');
      expect(mixed.getString(KdbxKeyCommon.USER_NAME)!.getText(), 'bob', reason: 'not passkey-only');
      expect(
        different.getString(KdbxKeyCommon.USER_NAME)!.getText(),
        'someone else',
        reason: 'UserName was not the old passkey name',
      );
    });

    test('F6: a currentUserDetails signal with nothing to change makes no history item and no save', () async {
      final h = _Harness();
      final entry = _storeUserPasskey(h.vault, credentialId: _bytes(32, 270), userHandle: _handle(9));
      final applied = h.port.appliedEntryUuids.length;
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(
            kind: 'currentUserDetails',
            seed: 271,
            members: {'userHandle': _b64(_handle(9)), 'name': 'bob'},
          ),
        ),
      );
      expect(entry.history, isEmpty);
      expect(h.port.appliedEntryUuids.length, applied);
    });

    test('F6: no signal deletes an entry or a string: the passkeys and their KPEX strings all survive', () async {
      final h = _Harness();
      final vault = h.vault;
      final a = _storeUserPasskey(
        vault,
        credentialId: _bytes(32, 280),
        userHandle: _handle(10),
        withKpxcUserName: true,
      );
      final b = _storeUserPasskey(vault, credentialId: _bytes(32, 281), userHandle: _handle(10));
      final before = {
        for (final e in [a, b]) e.uuid.uuid: _kpexNames(e),
      };
      final entries = vault.body.rootGroup.getAllEntries(enterRecycleBin: true).length;
      await h.call(
        'SignalPasskeys',
        _signalParams(kind: 'unknownCredential', seed: 290, members: {'credentialId': _b64(_bytes(32, 280))}),
      );
      await h.call(
        'SignalPasskeys',
        _signalParams(
          kind: 'allAcceptedCredentials',
          seed: 291,
          members: {'userHandle': _b64(_handle(10)), 'acceptedCredentialIds': <String>[]},
        ),
      );
      await h.call(
        'SignalPasskeys',
        _signalParams(
          kind: 'currentUserDetails',
          seed: 292,
          members: {'userHandle': _b64(_handle(10)), 'name': 'carol'},
        ),
      );
      expect(vault.body.rootGroup.getAllEntries(enterRecycleBin: true).length, entries);
      for (final e in [a, b]) {
        expect(_kpexNames(e), containsAll(before[e.uuid.uuid]!));
      }
    });

    test('F6: a save that fails is logged and the reply is still {}', () async {
      final logs = <String>[];
      void capture(OutputEvent event) => logs.addAll(event.lines);
      Logger.addOutputListener(capture);
      addTearDown(() => Logger.removeOutputListener(capture));

      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 300)));
      final id = created['credentialId'] as String;
      h.port.failNextChange = true;
      expect(
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(kind: 'unknownCredential', seed: 301, members: {'credentialId': id}),
          ),
        ),
        isEmpty,
      );
      final text = logs.join('\n');
      expect(text, contains('could not be saved'));
      expect(text, isNot(contains(id)), reason: 'no credential id in the log');
    });

    test('F6: the audit line says what the signal did, with no secret', () async {
      final logs = <String>[];
      void capture(OutputEvent event) => logs.addAll(event.lines);
      Logger.addOutputListener(capture);
      addTearDown(() => Logger.removeOutputListener(capture));

      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 310)));
      final id = created['credentialId'] as String;
      logs.clear();
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 311, members: {'credentialId': id}),
          clientName: 'test-client',
        ),
      );
      var text = logs.join('\n');
      expect(text, contains('kprpc: passkey signal'));
      expect(text, contains('outcome=changed'));
      expect(text, contains('client=test-client'));
      expect(text, isNot(contains(id)));

      logs.clear();
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 312, members: {'credentialId': id}),
        ),
      );
      text = logs.join('\n');
      expect(text, contains('outcome=unchanged'));

      logs.clear();
      h.port.openFile = null;
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 313, members: {'credentialId': id}),
        ),
      );
      expect(
        logs.join('\n'),
        isNot(contains('kprpc: passkey signal')),
        reason: 'a locked vault is not processed, so no line',
      );
    });
  });

  group('F6: the marker and RemovePasskey', () {
    test(
      'F6: RemovePasskey mode passkey also removes a site-unknown marker, so it cannot mark the next passkey',
      () async {
        final h = _Harness();
        final plain = _plainEntry(h.vault);
        final created = _result(
          await h.call('CreatePasskey', _createParams(seed: 400)..['existingEntryUuid'] = kprpcUuidHex(plain.uuid)),
        );
        final id = created['credentialId'] as String;
        final entry = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
        _result(
          await h.call(
            'SignalPasskeys',
            _signalParams(kind: 'unknownCredential', seed: 401, members: {'credentialId': id}),
          ),
        );
        expect(isPasskeySiteUnknown(entry), isTrue);
        _result(
          await h.call(
            'RemovePasskey',
            _removeParams(entryUuid: created['entryUuid'] as String, credentialId: id, seed: 402),
          ),
        );
        expect(isPasskeySiteUnknown(entry), isFalse);
        expect(isPasskeyRemoved(entry, _b64ToBytes(id)), isTrue);
      },
    );
  });

  group('F4: conditional create (section 5)', () {
    _bothSessions(
      'F4: a conditional create without an existing entry is PASSKEY_INVALID_ARGUMENT, nothing is created',
      (kind) async {
        final h = _Harness();
        final entries = h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true).length;
        _expectCode(
          await h.call('CreatePasskey', _createParams(seed: 320)..['mediation'] = 'conditional', kind: kind),
          PasskeyErrorCodes.invalidArgument,
        );
        _expectCode(
          await h.call(
            'CreatePasskey',
            _createParams(seed: 321)
              ..['mediation'] = 'conditional'
              ..['existingEntryUuid'] = '',
            kind: kind,
          ),
          PasskeyErrorCodes.invalidArgument,
        );
        expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true).length, entries);
      },
    );

    _bothSessions('F4: a conditional create clears UP and keeps AT, BE and BS; the entry gets its passkey', (
      kind,
    ) async {
      final h = _Harness();
      final entry = _plainEntry(h.vault);
      final created = _result(
        await h.call(
          'CreatePasskey',
          _createParams(seed: 322)
            ..['existingEntryUuid'] = kprpcUuidHex(entry.uuid)
            ..['mediation'] = 'conditional',
          kind: kind,
        ),
      );
      expect(_attestedFlags(created), 0x58, reason: 'AT, BE and BS set, UP unset');
      expect(KpexFields.hasPasskey(entry), isTrue);
    });

    _bothSessions('F4: a normal create (mediation absent) still sets UP', (kind) async {
      final h = _Harness();
      final absent = _result(await h.call('CreatePasskey', _createParams(seed: 323), kind: kind));
      expect(_attestedFlags(absent), 0x59);
    });

    test(
      'F4: a mediation that is not normal or conditional is PASSKEY_INVALID_ARGUMENT, and nothing changes',
      () async {
        final h = _Harness();
        final entries = h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true).length;
        final applied = h.port.appliedEntryUuids.length;
        var seed = 330;
        for (final value in <Object?>['normal', 'silent', '', 'Conditional', 5, true]) {
          _expectCode(
            await h.call('CreatePasskey', _createParams(seed: seed++)..['mediation'] = value),
            PasskeyErrorCodes.invalidArgument,
          );
        }
        expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true).length, entries);
        expect(h.port.appliedEntryUuids.length, applied);
      },
    );

    test('F4: an invalid mediation is refused before the origin and RP ID are checked', () async {
      final h = _Harness();
      final params = _createParams(seed: 340)
        ..['mediation'] = 'silent'
        ..['origin'] = 'https://evil.example';
      _expectCode(await h.call('CreatePasskey', params), PasskeyErrorCodes.invalidArgument);
    });

    test('F4: the audit line records the mode and never the value of an invalid one', () async {
      final logs = <String>[];
      void capture(OutputEvent event) => logs.addAll(event.lines);
      Logger.addOutputListener(capture);
      addTearDown(() => Logger.removeOutputListener(capture));

      final h = _Harness();
      final entry = _plainEntry(h.vault);
      logs.clear();
      _result(
        await h.call(
          'CreatePasskey',
          _createParams(seed: 350)
            ..['existingEntryUuid'] = kprpcUuidHex(entry.uuid)
            ..['mediation'] = 'conditional',
          clientName: 'test-client',
        ),
      );
      var text = logs.join('\n');
      expect(text, contains('kprpc: passkey create'));
      expect(text, contains('mediation=conditional'));
      expect(text, contains('outcome=created'));

      logs.clear();
      _result(await h.call('CreatePasskey', _createParams(seed: 351)));
      expect(logs.join('\n'), contains('mediation=normal'));

      logs.clear();
      _expectCode(
        await h.call('CreatePasskey', _createParams(seed: 352)..['mediation'] = 'silent'),
        PasskeyErrorCodes.invalidArgument,
      );
      text = logs.join('\n');
      expect(text, contains('outcome=${PasskeyErrorCodes.invalidArgument}'));
      expect(text, isNot(contains('silent')));
    });
  });

  group('5.3b: replacing a removed passkey scrubs its private key from the history', () {
    /// A passkey created on an existing entry, then marked removed without the scrub, so the removed passkey's private key
    /// is in the history backup and the entry still holds it with the marker naming it. That is the state a KDBX merge
    /// can leave behind.
    Future<_RemovedState> removedButUnscrubbed(_Harness h, {required int seed}) async {
      final plain = _plainEntry(h.vault);
      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: seed)..['existingEntryUuid'] = kprpcUuidHex(plain.uuid)),
      );
      final entry = entryWithUuidHex(h.vault, created['entryUuid'] as String)!;
      final oldId = _b64ToBytes(created['credentialId'] as String);
      final oldPem = entry.getString(KdbxKey(KpexFields.privateKeyPem))!.getText();
      entry.clean();
      entry.setString(KdbxKeyCommon.NOTES, PlainValue('edited'));
      markPasskeyRemoved(entry, oldId);
      expect(isPasskeyRemoved(entry, oldId), isTrue);
      expect(
        entry.history.any((item) => item.getString(KdbxKey(KpexFields.privateKeyPem)) != null),
        isTrue,
        reason: 'precondition: the history holds the removed private key',
      );
      // As after a save, so the next change takes its own history backup.
      entry.clean();
      return _RemovedState(created['entryUuid'] as String, oldId, oldPem);
    }

    _bothSessions('5.3b: the replacement removes the private key from every history item and keeps the new passkey', (
      kind,
    ) async {
      final h = _Harness();
      final r = await removedButUnscrubbed(h, seed: 360);
      final entry = entryWithUuidHex(h.vault, r.uuid)!;
      final historyBefore = entry.history.length;

      final created = _result(
        await h.call('CreatePasskey', _createParams(seed: 361)..['existingEntryUuid'] = r.uuid, kind: kind),
      );

      expect(entry.history.length, historyBefore + 1, reason: 'the backup of this change');
      for (final item in entry.history) {
        expect(item.stringEntries.any((e) => isPasskeyPrivateStringName(e.key.key)), isFalse);
        expect(item.stringEntries.any((e) => e.value?.getText() == r.oldPem), isFalse);
      }
      expect(entry.getString(KdbxKey(KpexFields.privateKeyPem))!.getText(), isNot(r.oldPem));
      expect(KpexFields.readCredentialId(entry), _b64ToBytes(created['credentialId'] as String));
      expect(isPasskeyRemoved(entry, r.oldId), isTrue, reason: 'the marker stays');
      expect(entry.getString(KdbxKeyCommon.TITLE)!.getText(), 'Bank');
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'correct horse');
      final found = _result(await h.call('FindPasskeys', _findParams()));
      expect((found['passkeys'] as List).map((p) => (p as Map)['credentialId']), [created['credentialId']]);
    });

    test('5.3b: a failed save rolls the scrub back: the history and the entry are exactly as before', () async {
      final h = _Harness();
      final r = await removedButUnscrubbed(h, seed: 370);
      final entry = entryWithUuidHex(h.vault, r.uuid)!;
      final historyBefore = [for (final item in entry.history) _stringsOf(item)];
      final before = _stringsOf(entry);
      final marker = entry.getCustomData(kPasskeyRemovedMarkerKey);
      expect(historyBefore.any((s) => s.containsKey(KpexFields.privateKeyPem)), isTrue, reason: 'precondition');

      h.port.failNextLocalSave = true;
      _expectCode(
        await h.call('CreatePasskey', _createParams(seed: 371)..['existingEntryUuid'] = r.uuid),
        PasskeyErrorCodes.storageFailed,
      );
      expect([for (final item in entry.history) _stringsOf(item)], historyBefore);
      expect(_stringsOf(entry), before);
      expect(entry.getCustomData(kPasskeyRemovedMarkerKey), marker);
      expect(isPasskeyRemoved(entry, r.oldId), isTrue);
    });

    test('F6: replacing a removed passkey also clears a site-unknown marker that named the old passkey', () async {
      final h = _Harness();
      final r = await removedButUnscrubbed(h, seed: 380);
      final entry = entryWithUuidHex(h.vault, r.uuid)!;
      entry.setString(KdbxKey(kPasskeySiteUnknownKey), PlainValue('2026-12-07T10:00:00Z'));
      _result(await h.call('CreatePasskey', _createParams(seed: 381)..['existingEntryUuid'] = r.uuid));
      expect(isPasskeySiteUnknown(entry), isFalse);
    });
  });

  group('5.2: the client name in the audit line', () {
    late List<String> logs;
    void captureLogs() {
      logs = <String>[];
      void capture(OutputEvent event) => logs.addAll(event.lines);
      Logger.addOutputListener(capture);
      addTearDown(() => Logger.removeOutputListener(capture));
    }

    /// The audit line for [operation], or '' when none was written.
    String auditLine(String operation) =>
        logs.firstWhere((line) => line.contains('kprpc: passkey $operation '), orElse: () => '');

    _bothSessions('5.2: create, get, signal and remove name the client on both session kinds', (kind) async {
      captureLogs();
      final h = _Harness();
      final created = _result(await h.call('CreatePasskey', _createParams(seed: 500), kind: kind, clientName: 'Kee'));
      final entryUuid = created['entryUuid'] as String;
      final credentialId = created['credentialId'] as String;

      _result(
        await h.call(
          'GetPasskeyAssertion',
          _getParams(entryUuid: entryUuid, credentialId: credentialId, seed: 501),
          kind: kind,
          clientName: 'Kee',
        ),
      );
      _result(
        await h.call(
          'SignalPasskeys',
          _signalParams(kind: 'unknownCredential', seed: 503, members: {'credentialId': credentialId}),
          kind: kind,
          clientName: 'Kee',
        ),
      );
      _result(
        await h.call(
          'RemovePasskey',
          _removeParams(entryUuid: entryUuid, credentialId: credentialId, seed: 502),
          kind: kind,
          clientName: 'Kee',
        ),
      );

      for (final operation in ['create', 'get', 'signal', 'remove']) {
        expect(auditLine(operation), contains('client=Kee'), reason: '$operation audit line on ${kind.name}');
      }
    });

    _bothSessions('5.2: with no client name the audit line shows client=- on both session kinds', (kind) async {
      captureLogs();
      final h = _Harness();
      _result(await h.call('CreatePasskey', _createParams(seed: 510), kind: kind));
      expect(auditLine('create'), contains('client=-'), reason: 'create audit line on ${kind.name}');
      expect(auditLine('create'), isNot(contains('client=Kee')));
    });
  });

  group('own Kee Vault RP IDs (quick unlock plan 2.1)', () {
    /// [params] moved to [rpId]: the origin and clientDataJson follow, so only the RP ID decides the reply.
    Map<String, Object?> movedTo(Map<String, Object?> params, String rpId, String type) {
      final origin = 'https://$rpId';
      final challenge = params['challenge'] as String;
      return params
        ..['rpId'] = rpId
        ..['origin'] = origin
        ..['clientDataJson'] = ClientDataCanonical.build(type, challenge, origin);
    }

    _bothSessions('FindPasskeys lists nothing for an own RP ID, though the vault holds a passkey for it', (kind) async {
      final h = _Harness();
      _storePasskey(h.vault, credentialId: _bytes(32, 1), rpId: 'app.kee.pm');
      final params = _findParams()
        ..['rpId'] = 'app.kee.pm'
        ..['origin'] = 'https://app.kee.pm';
      final found = _result(await h.call('FindPasskeys', params, kind: kind));
      expect(found['passkeys'], isEmpty);
      expect(found['databases'], hasLength(1), reason: 'the database is named as for any other find');
    });

    _bothSessions('CreatePasskey for an own RP ID is PASSKEY_NOT_FOUND and adds no entry', (kind) async {
      final h = _Harness();
      final entries = h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true).length;
      final applied = h.port.appliedEntryUuids.length;
      final params = movedTo(_createParams(seed: 3), 'keevault.pm', ClientDataCanonical.typeCreate);
      _expectCode(await h.call('CreatePasskey', params, kind: kind), PasskeyErrorCodes.notFound);
      expect(h.vault.body.rootGroup.getAllEntries(enterRecycleBin: true), hasLength(entries));
      expect(h.port.appliedEntryUuids, hasLength(applied), reason: 'nothing was written');
    });

    _bothSessions('GetPasskeyAssertion for an own RP ID is PASSKEY_NOT_FOUND, though the entry is otherwise valid', (
      kind,
    ) async {
      final h = _Harness();
      final entry = _storePasskey(h.vault, credentialId: _bytes(32, 1), rpId: 'app-dev.kee.pm');
      final params = movedTo(
        _getParams(entryUuid: kprpcUuidHex(entry.uuid), credentialId: _b64(_bytes(32, 1)), seed: 4),
        'app-dev.kee.pm',
        ClientDataCanonical.typeGet,
      );
      _expectCode(await h.call('GetPasskeyAssertion', params, kind: kind), PasskeyErrorCodes.notFound);
    });

    _bothSessions('SignalPasskeys for an own RP ID answers {} and changes no entry', (kind) async {
      final h = _Harness();
      final entry = _storePasskey(h.vault, credentialId: _bytes(32, 1), rpId: 'app-beta.kee.pm');
      final before = _stringsOf(entry);
      final applied = h.port.appliedEntryUuids.length;
      final params = _signalParams(
        kind: 'unknownCredential',
        seed: 5,
        rpId: 'app-beta.kee.pm',
        origin: 'https://app-beta.kee.pm',
        members: {'credentialId': _b64(_bytes(32, 1))},
      );
      expect(_result(await h.call('SignalPasskeys', params, kind: kind)), isEmpty);
      expect(isPasskeySiteUnknown(entry), isFalse);
      expect(_stringsOf(entry), before);
      expect(entry.history, isEmpty);
      expect(h.port.appliedEntryUuids, hasLength(applied), reason: 'nothing was saved');
    });
  });
}

/// A saved entry in the root group, with a user name, a password, a URL and a note, as a user has it before a passkey
/// is added to it. It is clean, so the next change makes a history item.
KdbxEntry _plainEntry(KdbxFile file) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue('Bank'));
  entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('alice'));
  entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('correct horse'));
  entry.setString(KdbxKeyCommon.URL, PlainValue('https://example.com/login'));
  entry.setString(KdbxKeyCommon.NOTES, PlainValue('a note'));
  entry.tags.set(['bank']);
  entry.browserSettings = entry.browserSettings.copyWith(authenticationMethods: ['password']);
  file.body.rootGroup.addEntry(entry);
  entry.clean();
  return entry;
}

/// Every string of [entry] by name, with its text (the protected ones included).
Map<String, String?> _stringsOf(KdbxEntry entry) => {
  for (final kv in entry.stringEntries) kv.key.key: kv.value?.getText(),
};

/// The parameters of a RemovePasskey request.
Map<String, Object?> _removeParams({
  required String entryUuid,
  required String credentialId,
  int seed = 1,
  String mode = 'passkey',
}) => {
  'requestId': _requestId(seed),
  'dbFileName': _identityFileName,
  'entryUuid': entryUuid,
  'credentialId': credentialId,
  'mode': mode,
};

/// The entries of a FindEntries reply (a list, not an object).
List<dynamic> _list(Map<String, dynamic> reply) {
  expect(_message(reply), isNull, reason: 'the call succeeded');
  return reply['result'] as List<dynamic>;
}

/// The databases of an AllDatabases reply: a list on the WebSocket session, and under `dbs` on the event session.
List<dynamic> _databasesOf(Map<String, dynamic> reply) {
  expect(_message(reply), isNull, reason: 'the call succeeded');
  final result = reply['result'];
  return result is Map ? result['dbs'] as List<dynamic> : result as List<dynamic>;
}

/// The light entry titled [title] in the tree of an AllDatabases reply (every `childLightEntries` list, at any depth).
Map<String, dynamic> _lightEntryNamed(Object? databases, String title) {
  final found = <Map<String, dynamic>>[];
  void walk(Object? node) {
    if (node is Map<String, dynamic>) {
      final lights = node['childLightEntries'];
      if (lights is List) {
        found.addAll(lights.cast<Map<String, dynamic>>().where((e) => e['title'] == title));
      }
      node.values.forEach(walk);
    } else if (node is List) {
      node.forEach(walk);
    }
  }

  walk(databases);
  expect(found, hasLength(1), reason: 'one light entry titled $title');
  return found.single;
}

Map<String, dynamic> _entryWithTitle(List<dynamic> entries, String title) {
  return entries.cast<Map<String, dynamic>>().singleWhere((e) => e['title'] == title);
}

Uint8List _b64ToBytes(String value) {
  final bytes = Base64Url.decodeStrict(value);
  expect(bytes, isNotNull, reason: 'base64url without padding');
  return bytes!;
}

/// The parameters of a SignalPasskeys request. [members] are the kind's own members; the rest is the same for all kinds.
Map<String, Object?> _signalParams({
  required String kind,
  int seed = 80,
  String rpId = _rpId,
  String origin = _origin,
  Map<String, Object?> members = const {},
}) => {'requestId': _requestId(seed), 'rpId': rpId, 'origin': origin, 'kind': kind, ...members};

Uint8List _handle(int seed) => _bytes(8, seed);

/// A passkey entry as an earlier create would have left it: the key is a real P-256 key, the handle is [userHandle].
/// [methods] is the Kee configuration's authentication methods. The entry is clean, so its next change makes a history
/// item.
KdbxEntry _storeUserPasskey(
  KdbxFile file, {
  required Uint8List credentialId,
  required Uint8List userHandle,
  String rpId = _rpId,
  String userName = 'bob',
  String title = 'stored',
  List<String> methods = const ['passkey', 'password'],
  bool withKpxcUserName = false,
}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
  entry.setString(KdbxKeyCommon.USER_NAME, PlainValue(userName));
  KpexFields.writeCredential(
    entry,
    credentialId: credentialId,
    rpId: rpId,
    userName: userName,
    userHandle: userHandle,
    privateKeyPem: PasskeyCrypto.generateKeyPair().privateKeyPem,
  );
  if (withKpxcUserName) entry.setString(KdbxKey(KpexFields.kpxcUserName), PlainValue(userName));
  entry.browserSettings = entry.browserSettings.copyWith(authenticationMethods: methods);
  file.body.rootGroup.addEntry(entry);
  entry.clean();
  return entry;
}

/// The KPEX_PASSKEY* and KPXC_PASSKEY* string names of [entry].
Set<String> _kpexNames(KdbxEntry entry) => {
  for (final kv in entry.stringEntries)
    if (kv.key.key.startsWith('KPEX_PASSKEY') || kv.key.key.startsWith('KPXC_PASSKEY')) kv.key.key,
};

/// The attestation's flags byte (the byte after the RP ID hash) of a create reply.
int _attestedFlags(Map<String, dynamic> created) {
  final attestation = CborTestReader.read(_b64ToBytes(created['attestationObject'] as String)) as List<MapEntry>;
  final authData = attestation.singleWhere((e) => e.key == 'authData').value as Uint8List;
  return authData[32];
}

/// What [_removedButUnscrubbed] leaves: the entry's uuid, the removed credential id and the removed private key's PEM.
class _RemovedState {
  _RemovedState(this.uuid, this.oldId, this.oldPem);

  final String uuid;
  final Uint8List oldId;
  final String oldPem;
}
