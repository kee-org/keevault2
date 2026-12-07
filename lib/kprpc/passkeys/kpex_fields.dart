import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';

import 'base64url.dart';

/// Reads and writes the KeePassXC-compatible passkey string fields of an entry (plan section 14.6). Port of KeePassRPC
/// `Passkeys/KpexFields.cs`.
///
/// Kee writes only the canonical forms: credential id and user handle as unpadded base64url and protected, the RP ID
/// lower-case and unprotected, the private key PEM protected, both backup flags `"1"`. Readers are lenient about
/// encodings and apply the precedence rules of the table in plan section 14.6.
///
/// DTO and RPC response code must never read the private key. [readPrivateKeyPemForSigning] is the only accessor for
/// it, and only signing code may call it. This library is also the one place where the passkey prefixes are defined:
/// the secret field guard (`service/secret_field_guard.dart`) imports [prefix] and [privateKeyPrefix] from here.
class KpexFields {
  KpexFields._();

  /// The prefix of every KeePassXC passkey string.
  static const String prefix = 'KPEX_PASSKEY';

  /// The prefix of the private key strings (the PEM is `KPEX_PASSKEY_PRIVATE_KEY_PEM`).
  static const String privateKeyPrefix = 'KPEX_PASSKEY_PRIVATE_KEY';

  /// The prefix of every secret Kee stores for a passkey (V2-C6). Rule: every such secret is named
  /// `KPEX_PASSKEY_PRIVATE_<NAME>`, so the secret guard withholds all of them, not only the PEM. Matching is
  /// case-insensitive and needs no separator, so `KPEX_PASSKEY_PRIVATEX` is in the block too.
  static const String privatePrefix = 'KPEX_PASSKEY_PRIVATE';

  static const String credentialId = 'KPEX_PASSKEY_CREDENTIAL_ID';
  static const String generatedUserId = 'KPEX_PASSKEY_GENERATED_USER_ID';
  static const String privateKeyPem = 'KPEX_PASSKEY_PRIVATE_KEY_PEM';
  static const String relyingParty = 'KPEX_PASSKEY_RELYING_PARTY';
  static const String userName = 'KPEX_PASSKEY_USERNAME';
  static const String kpxcUserName = 'KPXC_PASSKEY_USERNAME';
  static const String userHandle = 'KPEX_PASSKEY_USER_HANDLE';
  static const String flagBackupEligible = 'KPEX_PASSKEY_FLAG_BE';
  static const String flagBackupState = 'KPEX_PASSKEY_FLAG_BS';

  static final KdbxKey _credentialIdKey = KdbxKey(credentialId);
  static final KdbxKey _generatedUserIdKey = KdbxKey(generatedUserId);
  static final KdbxKey _privateKeyPemKey = KdbxKey(privateKeyPem);
  static final KdbxKey _relyingPartyKey = KdbxKey(relyingParty);
  static final KdbxKey _userNameKey = KdbxKey(userName);
  static final KdbxKey _kpxcUserNameKey = KdbxKey(kpxcUserName);
  static final KdbxKey _userHandleKey = KdbxKey(userHandle);
  static final KdbxKey _flagBackupEligibleKey = KdbxKey(flagBackupEligible);
  static final KdbxKey _flagBackupStateKey = KdbxKey(flagBackupState);

  static const String _flagSet = '1';

  /// True if the entry has any string whose name starts with `KPEX_PASSKEY` (KeePassXC's rule, case-sensitive).
  static bool hasPasskey(KdbxEntry entry) {
    return entry.stringEntries.any((kv) => kv.key.key.startsWith(prefix));
  }

  /// `KPEX_PASSKEY_GENERATED_USER_ID` when present (Strongbox compatibility, and it wins even if it cannot be decoded),
  /// otherwise `KPEX_PASSKEY_CREDENTIAL_ID`. Null if absent or undecodable.
  static Uint8List? readCredentialId(KdbxEntry entry) {
    final value = entry.getString(_generatedUserIdKey) ?? entry.getString(_credentialIdKey);
    return value == null ? null : Base64Url.decodeLenient(value.getText());
  }

  /// The RP ID with only A-Z lower-cased. Null if absent.
  static String? readRelyingParty(KdbxEntry entry) {
    final value = entry.getString(_relyingPartyKey);
    return value == null ? null : asciiLower(value.getText());
  }

  /// `KPXC_PASSKEY_USERNAME`, then `KPEX_PASSKEY_USERNAME`, then the entry's standard UserName. Empty if none.
  static String readUserName(KdbxEntry entry) {
    final value =
        entry.getString(_kpxcUserNameKey) ?? entry.getString(_userNameKey) ?? entry.getString(KdbxKeyCommon.USER_NAME);
    return value?.getText() ?? '';
  }

  /// The user handle bytes, or null if absent or undecodable.
  static Uint8List? readUserHandle(KdbxEntry entry) {
    final value = entry.getString(_userHandleKey);
    return value == null ? null : Base64Url.decodeLenient(value.getText());
  }

  /// Backup-eligible flag. Absent means set (the KeePassXC default). `"1"` and `"true"` are set.
  static bool readBackupEligible(KdbxEntry entry) => _readFlag(entry, _flagBackupEligibleKey);

  /// Backup-state flag. Absent means set (the KeePassXC default). `"1"` and `"true"` are set.
  static bool readBackupState(KdbxEntry entry) => _readFlag(entry, _flagBackupStateKey);

  /// The stored private key PEM, or null if absent.
  ///
  /// Only signing code may call this. DTO, mapper and RPC response code must never call it (SI-15), and nothing it
  /// returns may be copied into a message, a log line or a search index.
  static String? readPrivateKeyPemForSigning(KdbxEntry entry) {
    final value = entry.getString(_privateKeyPemKey);
    return value?.getText();
  }

  /// Writes a complete passkey into [entry], using the canonical forms of section 14.6. Other `KPEX_*` and `KPXC_*`
  /// strings, the title, the password and the URL are left alone. Throws [ArgumentError] for an empty [rpId].
  static void writeCredential(
    KdbxEntry entry, {
    required Uint8List credentialId,
    required String rpId,
    String? userName,
    required Uint8List userHandle,
    required String privateKeyPem,
  }) {
    if (rpId.isEmpty) {
      throw ArgumentError.value(rpId, 'rpId', 'The RP ID must not be empty.');
    }

    entry.setString(_credentialIdKey, ProtectedValue.fromString(Base64Url.encode(credentialId)));
    entry.setString(_relyingPartyKey, PlainValue(asciiLower(rpId)));
    entry.setString(_userNameKey, PlainValue(userName ?? ''));
    entry.setString(_userHandleKey, ProtectedValue.fromString(Base64Url.encode(userHandle)));
    entry.setString(_flagBackupEligibleKey, PlainValue(_flagSet));
    entry.setString(_flagBackupStateKey, PlainValue(_flagSet));
    entry.setString(_privateKeyPemKey, ProtectedValue.fromString(privateKeyPem));
  }

  /// Lower-cases A-Z only, as the C# code does. Other characters, including non-ASCII letters, are unchanged.
  static String asciiLower(String value) {
    return String.fromCharCodes([for (final unit in value.codeUnits) unit >= 0x41 && unit <= 0x5a ? unit + 32 : unit]);
  }

  static bool _readFlag(KdbxEntry entry, KdbxKey key) {
    final value = entry.getString(key);
    if (value == null) return true;

    final text = value.getText();
    return text == '1' || text == 'true';
  }
}
