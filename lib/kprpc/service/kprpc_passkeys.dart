/// The four passkey methods of KeePassRPC for Kee Vault 2: `FindPasskeys`, `CreatePasskey`, `GetPasskeyAssertion` and
/// `GetPasskeyCapabilities` (plan P4.3, V2-C2), and from the V2 contract `RemovePasskey` (2b) and `SignalPasskeys` (4).
/// Port of KeePassRPC `Passkeys/PasskeyRpc.cs` (the rules and their order)
/// and `KeePassRPCService.Passkeys.cs` (the feature gate and the method wrappers), with the Kee Vault 2 differences of
/// plan 7.2: one vault whose identity is `dbFileName`, `canCreate` from the port, a locked vault that gives empty lists
/// from `FindPasskeys` and `PASSKEY_DB_LOCKED` from the other two (never an unlock request), and writes through
/// `applyChangeDurably`.
///
/// Every check runs in the order PasskeyRpc.cs gives, and each failure is a `PASSKEY_*` code at the start of the
/// JSON-RPC error message (`PasskeyRpc.cs` `Fail`/`Invalid`). Each create and get outcome writes one info line with the
/// RP ID, the entry UUID, the client name and the outcome. Nothing else is logged: no challenge, credential id, user
/// handle, signature, key or parameter.
///
/// Web-safe: no dart:io.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/config/kee_vault_hosts.dart';
import 'package:keevault/kprpc/dto/passkey_dtos.dart';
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
import 'package:keevault/kprpc/passkeys/passkey_removal.dart';
import 'package:keevault/kprpc/passkeys/passkey_site_signals.dart';
import 'package:keevault/kprpc/passkeys/passkey_store.dart';
import 'package:keevault/kprpc/passkeys/request_replay_cache.dart';
import 'package:keevault/kprpc/passkeys/rp_id_validator.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:keevault/logging/logger.dart';
import 'package:public_suffix/public_suffix.dart';

const int _requestIdBytes = 16;
const int _challengeMin = 1;
const int _challengeMax = 1024;
const int _userHandleMax = 64;
const int _credentialIdMin = 16;
const int _credentialIdMax = 1023;
const int _listMax = 64;
const int _textMaxBytes = 256;
const int _newCredentialIdBytes = 32;
const int _newCredentialIdAttempts = 3;
const int _logFieldMax = 256;
const int _signalListMax = 256;

/// The COSE algorithm identifier of ES256 (ECDSA P-256 with SHA-256).
const int _es256 = -7;

const String _uvRequired = 'required';
const String _uvPreferred = 'preferred';
const String _uvDiscouraged = 'discouraged';

/// The name of the exception a failed passkey call reports (`errors[0].name`).
const String _passkeyExceptionName = 'PasskeyException';

/// What a durable create wrote: the entry's uuid, the flags its authenticator data carries, and for an existing entry
/// the state it had before (null for a new entry).
class _Written {
  const _Written(this.uuid, this.flags, this.before);

  final String uuid;
  final int flags;
  final PasskeyEntrySnapshot? before;
}

/// The one-line audit record of a create or get: what was asked and what came of it. It holds no secret.
class _Audit {
  _Audit(this.operation, this.clientName);

  final String operation;
  final String clientName;
  String rpId = '-';
  String entryUuid = '-';

  /// The create's mode (`normal` or `conditional`, F4). Null for the other methods, and for a mediation that was refused.
  String? mediation;

  void record(String outcome) {
    final mode = mediation == null ? '' : ' mediation=$mediation';
    l.i(
      'kprpc: passkey $operation rpId=${_shortForLog(rpId)} entry=$entryUuid client=${clientName.isEmpty ? '-' : clientName}'
      '$mode outcome=$outcome',
    );
  }

  static String _shortForLog(String text) => text.length > _logFieldMax ? text.substring(0, _logFieldMax) : text;
}

/// The passkey methods of one vault service. [KprpcService] registers them with [registerOn].
class KprpcPasskeyMethods {
  KprpcPasskeyMethods(
    this.port, {
    required this.suffixRules,
    required this.gate,
    RequestReplayCache? replayCache,
    DateTime Function()? clock,
    Uint8List Function()? newCredentialId,
    PasskeyKeyPair Function()? generateKeyPair,
  }) : _replay = replayCache ?? RequestReplayCache(),
       _clock = clock ?? DateTime.now,
       _newCredentialId = newCredentialId ?? _randomCredentialId,
       _generateKeyPair = generateKeyPair ?? PasskeyCrypto.generateKeyPair;

  /// The vault and its identity.
  final KprpcVaultPort port;

  /// The public suffix rules for the RP ID check.
  final SuffixRules? suffixRules;

  /// Whether the server offers passkeys: the setting and the self-test.
  final KprpcPasskeyGate gate;

  final RequestReplayCache _replay;
  final DateTime Function() _clock;
  final Uint8List Function() _newCredentialId;
  final PasskeyKeyPair Function() _generateKeyPair;

  /// Registers `FindPasskeys`, `CreatePasskey`, `GetPasskeyAssertion`, `RemovePasskey` and `SignalPasskeys`, each with one
  /// object parameter, and `GetPasskeyCapabilities`, which takes none.
  void registerOn(KprpcDispatcher dispatcher) {
    dispatcher
      ..register('FindPasskeys', _find, parameterCount: 1)
      ..register('CreatePasskey', _create, parameterCount: 1)
      ..register('GetPasskeyAssertion', _getAssertion, parameterCount: 1)
      ..register('RemovePasskey', _remove, parameterCount: 1)
      ..register('SignalPasskeys', _signal, parameterCount: 1)
      ..register('GetPasskeyCapabilities', _capabilities, parameterCount: 0);
  }

  // ---- The four methods ----------------------------------------------------------------------------------------------

  /// `GetPasskeyCapabilities` (V2-C2). It reads no database and never opens, unlocks or prompts (F-02), so a locked or
  /// closed vault gives the same answer.
  Future<Object?> _capabilities(List<Object?> params, KprpcCallContext context) async {
    _requireServer(context);
    return const PasskeyCapabilities(userVerification: [], algorithms: [_es256]);
  }

  Future<Object?> _find(List<Object?> params, KprpcCallContext context) async {
    _requireServer(context);
    try {
      return _findCore(_parse(params[0], PasskeyFindRequest.fromJson));
    } on PasskeyError catch (error) {
      throw _failure(error.code, error.message);
    } catch (error) {
      l.e('kprpc: passkey find failed (${error.runtimeType})');
      throw _failure(PasskeyErrorCodes.internal, 'unexpected failure');
    }
  }

  Future<Object?> _create(List<Object?> params, KprpcCallContext context) async {
    _requireServer(context);
    final audit = _Audit('create', _clientName(context));
    try {
      final response = await _createCore(_parse(params[0], PasskeyCreateRequest.fromJson), audit);
      audit.record('created');
      return response;
    } on PasskeyError catch (error) {
      audit.record(error.code);
      throw _failure(error.code, error.message);
    } catch (error) {
      audit.record(PasskeyErrorCodes.internal);
      l.e('kprpc: passkey create failed (${error.runtimeType})');
      throw _failure(PasskeyErrorCodes.internal, 'unexpected failure');
    }
  }

  Future<Object?> _remove(List<Object?> params, KprpcCallContext context) async {
    _requireServer(context);
    final audit = _Audit('remove', _clientName(context));
    try {
      final response = await _removeCore(_parse(params[0], PasskeyRemoveRequest.fromJson), audit);
      audit.record('removed');
      return response;
    } on PasskeyError catch (error) {
      audit.record(error.code);
      throw _failure(error.code, error.message);
    } catch (error) {
      audit.record(PasskeyErrorCodes.internal);
      l.e('kprpc: passkey remove failed (${error.runtimeType})');
      throw _failure(PasskeyErrorCodes.internal, 'unexpected failure');
    }
  }

  Future<Object?> _getAssertion(List<Object?> params, KprpcCallContext context) async {
    _requireServer(context);
    final audit = _Audit('get', _clientName(context));
    try {
      final response = await _getCore(_parse(params[0], PasskeyAssertionRequest.fromJson), audit);
      audit.record('asserted');
      return response;
    } on PasskeyError catch (error) {
      audit.record(error.code);
      throw _failure(error.code, error.message);
    } catch (error) {
      audit.record(PasskeyErrorCodes.internal);
      l.e('kprpc: passkey get failed (${error.runtimeType})');
      throw _failure(PasskeyErrorCodes.internal, 'unexpected failure');
    }
  }

  // ---- FindPasskeys (PasskeyRpc.FindCore) -----------------------------------------------------------------------------

  PasskeyFindResponse _findCore(PasskeyFindRequest r) {
    // Plan 14.2: an origin or RP ID that fails validation is PASSKEY_RPID_INVALID (F-11).
    _requireOriginAndRpId(r.origin, r.rpId);
    final rpId = r.rpId!;
    final credentialIds = _idList(r.credentialIds);

    // Only the vault, when it is open and named (or named by nothing). A locked vault contributes nothing and is never
    // unlocked (F-02, no-prompt rule).
    final file = port.openFile;
    if (file == null || !_namesVault(r.dbFileName)) {
      return const PasskeyFindResponse(passkeys: [], databases: []);
    }

    // Kee Vault never answers a passkey for its own hosts (quick unlock plan section 2.1): the list is empty, as if no
    // entry matched.
    final candidates = isKeeVaultOwnRpId(rpId)
        ? const <PasskeyCandidate>[]
        : findPasskeys(file, rpId, credentialIds: credentialIds, now: _clock());
    return PasskeyFindResponse(
      passkeys: [for (final candidate in candidates) _infoFor(candidate)],
      databases: [
        PasskeyDbInfo(
          dbFileName: port.identity.fileName,
          dbName: port.identity.name,
          canCreate: port.canCreatePasskeys,
          userVerification: const [],
        ),
      ],
    );
  }

  // ---- CreatePasskey (PasskeyRpc.CreateCore) ---------------------------------------------------------------------------

  Future<PasskeyCreateResponse> _createCore(PasskeyCreateRequest r, _Audit audit) async {
    audit.rpId = r.rpId ?? '-';
    audit.entryUuid = '-';

    // Plan 10.1 step 1 and 14.7 rule 1: a database that does not accept passkeys is refused before anything else.
    final file = _databaseFor(r.dbFileName);
    if (!port.canCreatePasskeys) {
      throw const PasskeyError(PasskeyErrorCodes.dbNotWritable, 'the database does not accept new passkeys');
    }

    // Plan 14.3 item 2, then item 3 (strict encodings and length caps).
    _recordRequestId(r.requestId);
    _strictBytes(r.challenge, _challengeMin, _challengeMax, 'challenge');
    final userHandle = _strictBytes(r.userHandle, 1, _userHandleMax, 'userHandle');
    _checkText(r.rpName, 'rpName');
    _checkText(r.userName, 'userName');
    _checkText(r.userDisplayName, 'userDisplayName');
    final excluded = _idList(r.excludeCredentialIds);
    _checkUv(r.uv);

    // Section 5 (F4): an absent mediation is a normal create. "conditional" is an automatic upgrade of an existing passkey
    // entry, so it needs one, and it sets no UP flag. Any other value is refused before anything is read or written.
    final conditional = _checkMediation(r.mediation, audit);
    final existing = r.existingEntryUuid;
    final existingUuid = existing == null || existing.isEmpty ? null : existing;
    if (conditional && existingUuid == null) {
      throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'a conditional create needs an existing entry');
    }

    // Plan 14.3 items 4 to 6.
    _requireOriginAndRpId(r.origin, r.rpId);
    final rpId = r.rpId!;
    // Kee Vault never creates a passkey for its own hosts (quick unlock plan section 2.1). Refused before anything is
    // written.
    if (isKeeVaultOwnRpId(rpId)) throw _noMatch();
    _requireClientData(r.clientDataJson, ClientDataCanonical.typeCreate, r.challenge!, r.origin!);

    // Plan 14.5: user verification is never available.
    if (r.uv == _uvRequired) {
      throw const PasskeyError(PasskeyErrorCodes.uvUnavailable, 'user verification is not available');
    }

    // Plan 10.1 step 6: a stored credential for this RP that the request excludes refuses the create (F-14). A passkey the
    // site said is unknown still counts here (section 4).
    if (excluded.isNotEmpty &&
        findPasskeys(file, rpId, credentialIds: excluded, now: _clock(), includeSiteUnknown: true).isNotEmpty) {
      throw const PasskeyError(PasskeyErrorCodes.excluded, 'a passkey for this site is already stored');
    }

    // Plan 14.6: an existing entry gets the passkey added to it (the checks are in addPasskeyToExistingEntry).

    // Plan 10.1 step 7: a new credential id, unique in the vault, and a new key pair.
    final credentialId = _uniqueCredentialId(file);
    final pair = _newKeyPair();

    // Plan 14.7: one change and a save that must succeed before the call does. The change repeats the exclusion and
    // uniqueness checks (createPasskeyEntry); a failed save removes the new entry again (removeUnsavedPasskeyEntry).
    final draft = PasskeyCredentialDraft(
      rpId: rpId,
      rpName: r.rpName ?? '',
      userName: r.userName ?? '',
      userHandle: userHandle,
      credentialId: credentialId,
      privateKeyPem: pair.privateKeyPem,
      excludeCredentialIds: excluded,
      parentGroupUuid: r.parentGroupUuid,
    );
    final written = await port.applyChangeDurably<_Written>(
      (f) {
        if (existingUuid == null) {
          final uuid = createPasskeyEntry(f, draft, now: _clock());
          final entry = entryWithUuidHex(f, uuid)!;
          return _Written(uuid, _createFlags(entry, conditional: false), null);
        }
        final change = addPasskeyToExistingEntry(f, existingUuid, draft, now: _clock());
        final entry = entryWithUuidHex(f, change.uuid)!;
        return _Written(change.uuid, _createFlags(entry, conditional: conditional), change.before);
      },
      (f, result) {
        final before = result.before;
        if (before == null) {
          removeUnsavedPasskeyEntry(f, result.uuid);
        } else {
          before.restore(f);
        }
      },
      entryUuid: existingUuid?.toUpperCase(),
    );
    audit.entryUuid = written.uuid;

    // Plan 10.1 steps 10 and 11: attested credential data with the AT flag, a zero AAGUID, sign count 0, format "none".
    final authData = AuthenticatorData.buildCreation(
      AuthenticatorData.rpIdHash(rpId),
      written.flags,
      credentialId,
      CoseKey.es256Public(pair.x, pair.y),
      conditional: conditional,
    );
    return PasskeyCreateResponse(
      credentialId: Base64Url.encode(credentialId),
      attestationObject: Base64Url.encode(AuthenticatorData.buildAttestationObject(authData)),
      entryUuid: written.uuid,
      dbFileName: port.identity.fileName,
    );
  }

  /// Section 5 (F4): the mediation of a create. Null is normal and `conditional` is conditional. Any other value is
  /// `PASSKEY_INVALID_ARGUMENT`. The audit line gets the mode for a known value only, so a page's value is never logged.
  static bool _checkMediation(String? mediation, _Audit audit) {
    if (mediation == null) {
      audit.mediation = 'normal';
      return false;
    }
    if (mediation == _mediationConditional) {
      audit.mediation = _mediationConditional;
      return true;
    }
    throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid mediation');
  }

  // ---- GetPasskeyAssertion (PasskeyRpc.AssertCore) ---------------------------------------------------------------------

  Future<PasskeyAssertionResponse> _getCore(PasskeyAssertionRequest r, _Audit audit) async {
    audit.rpId = r.rpId ?? '-';
    audit.entryUuid = r.entryUuid ?? '-';

    final file = _databaseFor(r.dbFileName);
    _recordRequestId(r.requestId);
    final credentialId = _strictBytes(r.credentialId, _credentialIdMin, _credentialIdMax, 'credentialId');
    _strictBytes(r.challenge, _challengeMin, _challengeMax, 'challenge');
    _requireOriginAndRpId(r.origin, r.rpId);
    final rpId = r.rpId!;
    // Kee Vault never answers a passkey for its own hosts (quick unlock plan section 2.1).
    if (isKeeVaultOwnRpId(rpId)) throw _noMatch();
    _requireClientData(r.clientDataJson, ClientDataCanonical.typeGet, r.challenge!, r.origin!);
    _checkUv(r.uv);
    if (r.uv == _uvRequired) {
      throw const PasskeyError(PasskeyErrorCodes.uvUnavailable, 'user verification is not available');
    }

    // Plan 10.2 step 3 and SI-19: every refusal here is PASSKEY_NOT_FOUND, so the reply does not say which check failed.
    final entry = usablePasskeyEntry(file, r.entryUuid ?? '', now: _clock());
    if (entry == null) throw _noMatch();

    if (KpexFields.readRelyingParty(entry) != rpId) throw _noMatch();
    final storedId = KpexFields.readCredentialId(entry);
    if (!Base64Url.bytesEqual(storedId, credentialId)) throw _noMatch();

    final pem = KpexFields.readPrivateKeyPemForSigning(entry);
    if (pem == null) throw _noMatch();
    if (!PasskeyCrypto.isP256PrivateKey(pem)) {
      throw const PasskeyError(PasskeyErrorCodes.keyFormat, 'the stored key is not a P-256 key');
    }

    // Plan 14.4: UP always, UV never, sign count 0. BS is sent only together with BE.
    final flags = _assertionFlags(entry, attested: false);
    final authData = AuthenticatorData.buildAssertion(AuthenticatorData.rpIdHash(rpId), flags);

    // Plan 10.2 step 8: ECDSA over authData || SHA-256(clientDataJson). signSha256Der hashes its input once more.
    final clientDataHash = Uint8List.fromList(sha256.convert(utf8.encode(r.clientDataJson!)).bytes);
    final signature = PasskeyCrypto.signSha256Der(pem, _concat(authData, clientDataHash));
    if (signature == null) {
      throw const PasskeyError(PasskeyErrorCodes.keyFormat, 'the stored key could not sign');
    }

    // Option B: the extension verifies the signature with this public key before the page sees the result.
    final publicKeyCose = PasskeyCrypto.publicKeyCose(pem);
    if (publicKeyCose == null) {
      throw const PasskeyError(PasskeyErrorCodes.keyFormat, 'the stored key could not sign');
    }

    String? userHandle;
    if (r.includeUserHandle) {
      final handle = KpexFields.readUserHandle(entry);
      userHandle = handle == null ? null : Base64Url.encode(handle);
    }

    // Plan 10.2 step 9: the usage time only. Nothing is saved on a get.
    entry.times.accessedNow();

    return PasskeyAssertionResponse(
      credentialId: Base64Url.encode(storedId!),
      authenticatorData: Base64Url.encode(authData),
      signature: Base64Url.encode(signature),
      credentialPublicKey: Base64Url.encode(publicKeyCose),
      userHandle: userHandle,
    );
  }

  // ---- RemovePasskey (section 2b of the V2 contract) ----------------------------------------------------------------

  Future<Map<String, Object?>> _removeCore(PasskeyRemoveRequest r, _Audit audit) async {
    audit.entryUuid = r.entryUuid ?? '-';

    // The request id is recorded first, as for create (the replay cache is shared by every passkey method).
    _recordRequestId(r.requestId);
    if (r.dbFileName != port.identity.fileName) {
      throw const PasskeyError(PasskeyErrorCodes.notFound, 'no open database matches dbFileName');
    }
    final file = port.openFile;
    if (file == null) throw const PasskeyError(PasskeyErrorCodes.dbLocked, 'the database is not open');
    if (!port.canCreatePasskeys) {
      throw const PasskeyError(PasskeyErrorCodes.dbNotWritable, 'the database does not accept passkey changes');
    }
    final credentialId = _strictBytes(r.credentialId, _credentialIdMin, _credentialIdMax, 'credentialId');
    final entryUuid = r.entryUuid ?? '';
    final mode = r.mode;

    // The checks run again inside the change, against the vault as it is when the write runs.
    await port.applyChangeDurably<PasskeyEntrySnapshot>(
      (f) {
        final entry = liveEntryWithUuidHex(f, entryUuid);
        if (entry == null) throw _noMatch();
        audit.rpId = KpexFields.readRelyingParty(entry) ?? '-';
        final stored = livePasskeyCredentialId(entry);
        if (stored == null || !Base64Url.bytesEqual(stored, credentialId)) throw _noMatch();
        if (mode != _modePasskey && mode != _modeEntry) {
          throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid mode');
        }

        if (mode == _modeEntry) {
          final methods = entry.browserSettings.authenticationMethods ?? const <String>[];
          if (methods.length != 1 || methods.first != 'passkey') {
            throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'the entry has other sign-in methods');
          }
          // The app's delete removes the entry for good when the recycle bin is off. A page must not do that (G6), and
          // a prompt is not allowed (F-02), so the removal is refused.
          if (!f.isRecycleBinEnabled) {
            throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'the recycle bin is turned off');
          }
        }

        // Taken before the first change, so the snapshot and the history backup describe the same state.
        final snapshot = PasskeyEntrySnapshot.of(f, entry);
        if (mode == _modeEntry) {
          markPasskeyRemoved(entry, credentialId);
          scrubPasskeyPrivateFromHistory(entry);
          f.deleteEntry(entry);
        } else {
          removePasskeyFromEntry(entry);
        }
        return snapshot;
      },
      (f, snapshot) => snapshot.restore(f),
      entryUuid: entryUuid.toUpperCase(),
    );
    return const <String, Object?>{};
  }

  // ---- SignalPasskeys (section 4, F6) ----------------------------------------------------------------------------------

  /// `SignalPasskeys`: the site tells Kee which of its passkeys it still knows. It never deletes anything, never prompts
  /// and never unlocks. A locked or read-only vault is skipped without an error. The reply is `{}` in every case that
  /// passes the request checks, and a save that fails is logged, not reported.
  Future<Object?> _signal(List<Object?> params, KprpcCallContext context) async {
    _requireServer(context);
    final audit = _Audit('signal', _clientName(context));
    try {
      await _signalCore(_parse(params[0], PasskeySignalRequest.fromJson), audit);
      return const <String, Object?>{};
    } on PasskeyError catch (error) {
      audit.record(error.code);
      throw _failure(error.code, error.message);
    } catch (error) {
      audit.record(PasskeyErrorCodes.internal);
      l.e('kprpc: passkey signal failed (${error.runtimeType})');
      throw _failure(PasskeyErrorCodes.internal, 'unexpected failure');
    }
  }

  Future<void> _signalCore(PasskeySignalRequest r, _Audit audit) async {
    // The request id is recorded first, as for the other methods (the replay cache is shared).
    _recordRequestId(r.requestId);
    _requireOriginAndRpId(r.origin, r.rpId);
    final signal = _signalFrom(r);
    audit.rpId = signal.rpId;

    // Kee Vault never marks a passkey for its own hosts (quick unlock plan section 2.1): nothing changes, and the reply
    // is still {}.
    if (isKeeVaultOwnRpId(signal.rpId)) {
      audit.record('unchanged');
      return;
    }

    // A locked vault, or one that does not accept passkey changes, is skipped without an error and without an audit line
    // (it was not processed).
    final file = port.openFile;
    if (file == null || !port.canCreatePasskeys) return;

    // Nothing that would change means nothing is saved, so the entries get no history item either.
    final now = _clock();
    if (planPasskeySiteSignal(file, signal, now: now).isEmpty) {
      audit.record('unchanged');
      return;
    }
    try {
      await port.applyChange<void>((f) {
        for (final edit in planPasskeySiteSignal(f, signal, now: now)) {
          edit();
        }
      });
      audit.record('changed');
    } catch (error) {
      // The error type only: a save failure never shows the vault or the signal to the log.
      l.w('kprpc: a passkey site signal could not be saved (${error.runtimeType})');
      audit.record('saveFailed');
    }
  }

  /// The signal the request asks for. Each kind takes its own members, and a member that the kind does not use is refused
  /// (`PASSKEY_INVALID_ARGUMENT`), as is a missing required member. Members the server does not know at all are ignored
  /// (V2-C3).
  static PasskeySiteSignal _signalFrom(PasskeySignalRequest r) {
    final rpId = KpexFields.asciiLower(r.rpId!);
    switch (r.kind) {
      case _kindUnknownCredential:
        _onlyMembers(r, const {'credentialId'});
        final credentialId = _strictBytes(r.credentialId, _credentialIdMin, _credentialIdMax, 'credentialId');
        return UnknownCredentialSignal(rpId: rpId, credentialId: credentialId);
      case _kindAllAcceptedCredentials:
        _onlyMembers(r, const {'userHandle', 'acceptedCredentialIds'});
        final userHandle = _strictBytes(r.userHandle, 1, _userHandleMax, 'userHandle');
        final accepted = r.acceptedCredentialIds;
        // An empty list is allowed: it marks every passkey of the user. Null is refused.
        if (accepted == null || accepted.length > _signalListMax) {
          throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid acceptedCredentialIds');
        }
        return AllAcceptedCredentialsSignal(
          rpId: rpId,
          userHandle: userHandle,
          acceptedCredentialIds: [
            for (final id in accepted) _strictBytes(id, _credentialIdMin, _credentialIdMax, 'acceptedCredentialIds'),
          ],
        );
      case _kindCurrentUserDetails:
        _onlyMembers(r, const {'userHandle', 'name', 'displayName'});
        final userHandle = _strictBytes(r.userHandle, 1, _userHandleMax, 'userHandle');
        final name = r.name;
        if (name == null || name.isEmpty) {
          throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid name');
        }
        _checkText(name, 'name');
        _checkText(r.displayName, 'displayName');
        return CurrentUserDetailsSignal(rpId: rpId, userHandle: userHandle, name: name);
      default:
        throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid kind');
    }
  }

  /// Refuses a request that sends a member the kind does not use. The message names the member, never its value.
  static void _onlyMembers(PasskeySignalRequest r, Set<String> allowed) {
    final present = {
      'credentialId': r.credentialId != null,
      'userHandle': r.userHandle != null,
      'acceptedCredentialIds': r.acceptedCredentialIds != null,
      'name': r.name != null,
      'displayName': r.displayName != null,
    };
    for (final entry in present.entries) {
      if (entry.value && !allowed.contains(entry.key)) {
        throw PasskeyError(PasskeyErrorCodes.invalidArgument, '${entry.key} does not apply to this kind');
      }
    }
  }

  // ---- Shared checks ----------------------------------------------------------------------------------------------------

  /// `KeePassRPCService.RequirePasskeyFeatures`: the client features first, then the server's own feature state. The
  /// client messages are KeePassRPC's `Client feature missing: <feature>`, and the server one is `PASSKEY_DISABLED`.
  void _requireServer(KprpcCallContext context) {
    _requireClientFeature(context, kprpcFeatureDtoV2);
    _requireClientFeature(context, kprpcFeaturePasskeys);
    if (!gate.offered) {
      throw _failure(PasskeyErrorCodes.disabled, 'passkeys are turned off in Kee Vault');
    }
  }

  static void _requireClientFeature(KprpcCallContext context, String feature) {
    if (!context.hasFeature(feature)) {
      throw KprpcMethodException('Client feature missing: $feature');
    }
  }

  /// The database a create or get names: exactly the vault's identity. A closed or locked vault is `PASSKEY_DB_LOCKED`.
  k.KdbxFile _databaseFor(String? dbFileName) {
    if (dbFileName == null || dbFileName.isEmpty || dbFileName != port.identity.fileName) {
      throw const PasskeyError(PasskeyErrorCodes.notFound, 'no open database matches dbFileName');
    }
    final file = port.openFile;
    if (file == null) throw const PasskeyError(PasskeyErrorCodes.dbLocked, 'the database is not open');
    return file;
  }

  /// Whether a find names the vault (or names nothing, which means every open database).
  bool _namesVault(String? dbFileName) =>
      dbFileName == null || dbFileName.isEmpty || dbFileName == port.identity.fileName;

  /// Plan 14.3 item 2: strict base64url of 16 bytes, then the replay cache. A repeat is `PASSKEY_REPLAY`.
  void _recordRequestId(String? requestId) {
    final bytes = requestId == null ? null : Base64Url.decodeStrict(requestId);
    if (bytes == null || bytes.length != _requestIdBytes) {
      throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid requestId');
    }
    if (!_replay.tryRecord(requestId, _clock().toUtc())) {
      throw const PasskeyError(PasskeyErrorCodes.replay, 'requestId was already used');
    }
  }

  /// Plan 14.3 items 4 and 5. Every origin or RP ID failure is `PASSKEY_RPID_INVALID` (F-11).
  void _requireOriginAndRpId(String? origin, String? rpId) {
    final check = RpIdValidator.validate(origin, rpId, suffixRules: suffixRules);
    if (!check.isValid) {
      throw PasskeyError(PasskeyErrorCodes.rpIdInvalid, 'the origin or RP ID is not allowed (${check.reason})');
    }
  }

  /// Plan 14.3 item 6: exact match with the canonical string the server would build.
  static void _requireClientData(String? clientDataJson, String type, String challenge, String origin) {
    if (!ClientDataCanonical.matches(clientDataJson, type, challenge, origin)) {
      throw const PasskeyError(PasskeyErrorCodes.clientDataMismatch, 'clientDataJson does not match the request');
    }
  }

  static void _checkUv(String? uv) {
    if (uv != _uvRequired && uv != _uvPreferred && uv != _uvDiscouraged) {
      throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid uv');
    }
  }

  static void _checkText(String? value, String field) {
    if (value != null && utf8.encode(value).length > _textMaxBytes) {
      throw PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid $field');
    }
  }

  /// Strict base64url with a decoded length in range (plan 14.3 item 3).
  static Uint8List _strictBytes(String? value, int min, int max, String field) {
    final bytes = value == null ? null : Base64Url.decodeStrict(value);
    if (bytes == null || bytes.length < min || bytes.length > max) {
      throw PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid $field');
    }
    return bytes;
  }

  /// An optional list of at most 64 credential ids, each a valid credential id (F-14). Null or empty is an empty list.
  static List<Uint8List> _idList(List<String>? values) {
    if (values == null) return const [];
    if (values.length > _listMax) {
      throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid credentialIds');
    }
    return [for (final value in values) _strictBytes(value, _credentialIdMin, _credentialIdMax, 'credentialIds')];
  }

  /// The "no match" refusal of get: the same for a missing entry, a wrong RP, a wrong credential id or no key.
  static PasskeyError _noMatch() =>
      const PasskeyError(PasskeyErrorCodes.notFound, 'no matching passkey in that database');

  // ---- Helpers --------------------------------------------------------------------------------------------------------

  /// A new credential id, unique in the vault, in up to three tries (plan 14.4). Throws `PASSKEY_INTERNAL` after that.
  Uint8List _uniqueCredentialId(k.KdbxFile file) {
    for (var attempt = 0; attempt < _newCredentialIdAttempts; attempt++) {
      final id = _newCredentialId();
      if (!_credentialIdInUse(file, id)) return id;
    }
    throw const PasskeyError(PasskeyErrorCodes.internal, 'no unique credential id was found');
  }

  PasskeyKeyPair _newKeyPair() {
    try {
      return _generateKeyPair();
    } catch (_) {
      throw const PasskeyError(PasskeyErrorCodes.internal, 'the key could not be generated');
    }
  }

  /// Whether any entry in [file], including the recycle bin and expired entries, stores [id].
  static bool _credentialIdInUse(k.KdbxFile file, Uint8List id) {
    for (final entry in file.body.rootGroup.getAllEntries(enterRecycleBin: true).values) {
      if (Base64Url.bytesEqual(KpexFields.readCredentialId(entry), id)) return true;
    }
    return false;
  }

  PasskeyInfo _infoFor(PasskeyCandidate candidate) {
    final entry = candidate.entry;
    return PasskeyInfo(
      entryUuid: candidate.entryUuid,
      dbFileName: port.identity.fileName,
      dbName: port.identity.name,
      groupPath: _groupPath(entry.parent),
      title: candidate.title,
      username: candidate.userName,
      credentialId: Base64Url.encode(candidate.credentialId),
      rpId: candidate.rpId,
      createdAt: _isoUtc(entry.times.creationTime.get()),
      lastUsedAt: _isoUtc(entry.times.lastAccessTime.get()),
      backupEligible: KpexFields.readBackupEligible(entry),
      // findPasskeys lists only entries whose stored key is a P-256 private key (PasskeyCrypto.isP256PrivateKey), so
      // the algorithm is always ES256 (V2-C2).
      alg: _es256,
    );
  }

  /// The group path without the root group, as `GetFullPath("/", false)` gives it. Empty for an entry in the root.
  static String _groupPath(k.KdbxGroup? group) {
    final names = <String>[];
    for (var current = group; current != null && current.parent != null; current = current.parent) {
      names.add(current.name.get() ?? '');
    }
    return names.reversed.join('/');
  }

  /// `yyyy-MM-ddTHH:mm:ssZ` in UTC, or null.
  static String? _isoUtc(DateTime? value) => value == null ? null : isoUtcSeconds(value);

  /// The client's name for the audit line (`ClientMetadata.Name` in C#), or empty.
  static String _clientName(KprpcCallContext context) => context.clientName;

  /// Parses a request object. A missing or non-object request, or a member of the wrong type, is
  /// `PASSKEY_INVALID_ARGUMENT`, so the message never shows a value.
  static T _parse<T>(Object? raw, T Function(Map<String, dynamic> json) fromJson) {
    if (raw is! Map<String, dynamic>) {
      throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid request');
    }
    try {
      return fromJson(raw);
    } on FormatException {
      throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'invalid request');
    }
  }

  static KprpcMethodException _failure(String code, String message) {
    return KprpcMethodException('$code: $message', typeName: _passkeyExceptionName);
  }

  static Uint8List _concat(Uint8List first, Uint8List second) {
    final out = Uint8List(first.length + second.length)
      ..setRange(0, first.length, first)
      ..setRange(first.length, first.length + second.length, second);
    return out;
  }

  static Uint8List _randomCredentialId() {
    final rng = Random.secure();
    return Uint8List.fromList([for (var i = 0; i < _newCredentialIdBytes; i++) rng.nextInt(256)]);
  }
}

const String _modePasskey = 'passkey';
const String _modeEntry = 'entry';
const String _mediationConditional = 'conditional';
const String _kindUnknownCredential = 'unknownCredential';
const String _kindAllAcceptedCredentials = 'allAcceptedCredentials';
const String _kindCurrentUserDetails = 'currentUserDetails';

/// The flags of a create's attestation (plan 14.4, F4): UP, AT and the backup flags as the entry stores them. A
/// conditional create (F4) has UP unset and everything else as normal.
int _createFlags(k.KdbxEntry entry, {required bool conditional}) {
  final flags = _assertionFlags(entry, attested: true);
  return conditional ? flags & ~AuthenticatorData.flagUserPresent : flags;
}

/// The flags of the authenticator data: UP always, UV never, AT for an attestation, and BE and BS as the entry stores
/// them (absent BE means set; BS only together with BE). Plan 14.4. Port of `PasskeyRpc.AssertionFlags`.
int _assertionFlags(k.KdbxEntry entry, {required bool attested}) {
  var flags = AuthenticatorData.flagUserPresent;
  if (attested) flags |= AuthenticatorData.flagAttestedCredentialData;
  final backupEligible = KpexFields.readBackupEligible(entry);
  final backupState = backupEligible && KpexFields.readBackupState(entry);
  if (backupEligible) flags |= AuthenticatorData.flagBackupEligible;
  if (backupState) flags |= AuthenticatorData.flagBackupState;
  return flags;
}
