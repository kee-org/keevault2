import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'cbor_writer.dart';

/// Builds WebAuthn authenticator data and attestation objects for the v1 server profile. Port of KeePassRPC
/// `Passkeys/AuthenticatorData.cs`.
///
/// The flags are as in plan section 14.4: a signature counter that is always zero, an all-zero AAGUID, and the
/// attestation format "none". Every builder validates its flags with [areFlagsValid], so UV, reserved bits and
/// extension data can never be emitted (SI-19c, review F-15).
class AuthenticatorData {
  AuthenticatorData._();

  static const int flagUserPresent = 0x01;
  static const int flagUserVerified = 0x04;
  static const int flagBackupEligible = 0x08;
  static const int flagBackupState = 0x10;
  static const int flagAttestedCredentialData = 0x40;
  static const int flagExtensionData = 0x80;

  static const int minCredentialIdLength = 16;
  static const int maxCredentialIdLength = 1023;

  static const int _reservedFlagBits = 0x22;
  static const int _rpIdHashLength = 32;
  static const int _assertionLength = 37;
  static const int _aaguidLength = 16;

  /// SHA-256 of the UTF-8 bytes of [rpId].
  static Uint8List rpIdHash(String rpId) => Uint8List.fromList(sha256.convert(utf8.encode(rpId)).bytes);

  /// True if [flags] is valid for v1: UP set, UV clear, reserved bits clear, ED clear, BS only with BE, and AT set
  /// exactly when attested credential data is present. Flags outside 0..255 are never valid.
  ///
  /// [userPresentRequired] is false only for a conditional create (F4 of the V2 contract), which is the one place UP may be
  /// unset. Every other flag rule still applies.
  static bool areFlagsValid(int flags, {required bool attestedCredentialData, bool userPresentRequired = true}) {
    if (flags < 0 || flags > 0xff) return false;
    if (userPresentRequired && (flags & flagUserPresent) == 0) return false;
    if (!userPresentRequired && (flags & flagUserPresent) != 0) return false;
    if ((flags & (flagUserVerified | flagExtensionData | _reservedFlagBits)) != 0) return false;
    if (((flags & flagAttestedCredentialData) != 0) != attestedCredentialData) return false;
    if ((flags & flagBackupState) != 0 && (flags & flagBackupEligible) == 0) return false;
    return true;
  }

  /// rpIdHash (32) || flags (1) || signCount (4, always zero).
  static Uint8List buildAssertion(Uint8List rpIdHash, int flags) {
    _checkRpIdHash(rpIdHash);
    _checkFlags(flags, attestedCredentialData: false);

    final result = Uint8List(_assertionLength);
    result.setRange(0, _rpIdHashLength, rpIdHash);
    result[_rpIdHashLength] = flags;
    return result;
  }

  /// rpIdHash (32) || flags (1) || signCount (4, zero) || AAGUID (16, zero) || credentialIdLength (2, big endian)
  /// || credentialId || COSE public key.
  static Uint8List buildCreation(
    Uint8List rpIdHash,
    int flags,
    Uint8List credentialId,
    Uint8List coseKey, {
    bool conditional = false,
  }) {
    _checkRpIdHash(rpIdHash);
    _checkFlags(flags, attestedCredentialData: true, userPresentRequired: !conditional);
    _checkCredentialId(credentialId);

    const credentialIdOffset = _assertionLength + _aaguidLength + 2;
    final result = Uint8List(credentialIdOffset + credentialId.length + coseKey.length);
    result.setRange(0, _rpIdHashLength, rpIdHash);
    result[_rpIdHashLength] = flags;
    // The AAGUID stays zero. The credential id length is written big endian.
    result[_assertionLength + _aaguidLength] = credentialId.length >> 8;
    result[_assertionLength + _aaguidLength + 1] = credentialId.length & 0xff;
    result.setRange(credentialIdOffset, credentialIdOffset + credentialId.length, credentialId);
    result.setRange(credentialIdOffset + credentialId.length, result.length, coseKey);
    return result;
  }

  /// CBOR map `{ "fmt": "none", "attStmt": {}, "authData": authData }` in CTAP2 canonical order.
  static Uint8List buildAttestationObject(Uint8List authData) {
    final writer = CborWriter()
      ..writeMapHeader(3)
      ..writeText('fmt')
      ..writeText('none')
      ..writeText('attStmt')
      ..writeMapHeader(0)
      ..writeText('authData')
      ..writeBytes(authData);
    return writer.toBytes();
  }

  static void _checkRpIdHash(Uint8List rpIdHash) {
    if (rpIdHash.length != _rpIdHashLength) {
      throw ArgumentError.value(rpIdHash.length, 'rpIdHash', 'The RP ID hash must be 32 bytes.');
    }
  }

  static void _checkFlags(int flags, {required bool attestedCredentialData, bool userPresentRequired = true}) {
    if (!areFlagsValid(
      flags,
      attestedCredentialData: attestedCredentialData,
      userPresentRequired: userPresentRequired,
    )) {
      throw ArgumentError.value(flags, 'flags', 'Authenticator flags are not valid for v1.');
    }
  }

  static void _checkCredentialId(Uint8List credentialId) {
    if (credentialId.length < minCredentialIdLength || credentialId.length > maxCredentialIdLength) {
      throw ArgumentError.value(credentialId.length, 'credentialId', 'Credential ids must be 16 to 1023 bytes.');
    }
  }
}
