// Helpers for the entry editor's SSH section: reading the key of an entry for display, and copying the KeeAgent settings
// and Kee Vault policy with one value changed. Nothing here writes to an entry.
import 'dart:convert';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';

/// Why the key of an entry cannot be shown or used, when it cannot.
enum SshEntryKeyProblem {
  none,

  /// The key is encrypted and the entry's Password field is empty.
  needsPassphrase,

  /// The key is encrypted and the entry's Password field does not open it.
  wrongPassphrase,

  /// The key is of a type Kee Vault does not support (see [SshEntryKeyInspection.unsupportedTypeName]).
  unsupportedType,

  /// The file is a format Kee Vault does not read.
  unsupportedFormat,

  /// The file is not a usable private key.
  invalid,
}

/// What the entry editor shows about a key attachment. Holds no secret material.
class SshEntryKeyInspection {
  const SshEntryKeyInspection({
    this.problem = SshEntryKeyProblem.none,
    this.typeName,
    this.fingerprint,
    this.comment = '',
    this.authorizedKeysLine,
    this.usesEntryPassword = false,
    this.unsupportedTypeName,
  });

  final SshEntryKeyProblem problem;

  /// The OpenSSH key type name (for example `ssh-ed25519`), when known.
  final String? typeName;

  /// `SHA256:` fingerprint of the plain public key, when known.
  final String? fingerprint;

  /// The comment from the `.pub` file or the private key. Empty when there is none.
  final String comment;

  /// One `authorized_keys` line for the public key, when known. Not secret.
  final String? authorizedKeysLine;

  /// True when the key was opened with the entry's Password field as its passphrase.
  final bool usesEntryPassword;

  final String? unsupportedTypeName;
}

/// Whether [bytes] look like a private key that could be used, or one that is encrypted (and so needs a passphrase).
/// Used to choose which attachments to offer as the key. Never throws.
bool looksLikePrivateKeyFile(Uint8List bytes) {
  final result = parseSshKeyFile(bytes);
  if (result is SshKeyParsed) {
    result.key.wipe();
    return true;
  }
  return result is SshKeyNeedsPassphrase || result is SshKeyNeedsAsync;
}

/// Reads the key for display. [publicKeyBytes] is the `-cert.pub` or `.pub` sibling when there is one: it is used
/// without decrypting anything. Otherwise the private key is read, and an encrypted one is opened with [password] (the
/// entry's Password field) only if there is no sibling. Never throws for bad input.
Future<SshEntryKeyInspection> inspectSshEntryKey({
  required Uint8List keyBytes,
  Uint8List? publicKeyBytes,
  String? password,
}) async {
  if (publicKeyBytes != null) {
    final fromFile = _fromPublicKeyFile(publicKeyBytes);
    if (fromFile != null) {
      return fromFile;
    }
  }

  var result = await parseSshKeyFileAsync(keyBytes);
  var usesPassword = false;
  if (result is SshKeyNeedsPassphrase && password != null && password.isNotEmpty) {
    result = await parseSshKeyFileAsync(keyBytes, passphrase: password);
    usesPassword = true;
  }

  switch (result) {
    case SshKeyParsed(:final key):
      try {
        final plain = key.publicKey;
        return SshEntryKeyInspection(
          typeName: key.type.wireName,
          fingerprint: plain.fingerprintSha256(),
          comment: key.comment,
          authorizedKeysLine: _authorizedLine(plain.blob, key.comment),
          usesEntryPassword: usesPassword,
        );
      } finally {
        key.wipe();
      }
    case SshKeyNeedsPassphrase():
      return const SshEntryKeyInspection(problem: SshEntryKeyProblem.needsPassphrase);
    case SshKeyWrongPassphrase():
      return const SshEntryKeyInspection(problem: SshEntryKeyProblem.wrongPassphrase);
    case SshKeyUnsupportedType(:final wireName):
      return SshEntryKeyInspection(problem: SshEntryKeyProblem.unsupportedType, unsupportedTypeName: wireName);
    case SshKeyUnsupportedFormat():
      return const SshEntryKeyInspection(problem: SshEntryKeyProblem.unsupportedFormat);
    case SshKeyInvalid():
    case SshKeyNeedsAsync():
      return const SshEntryKeyInspection(problem: SshEntryKeyProblem.invalid);
  }
}

SshEntryKeyInspection? _fromPublicKeyFile(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  final line = text.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
  if (line.isEmpty) {
    return null;
  }
  try {
    final key = SshPublicKey.parseAuthorizedKeysLine(line);
    return SshEntryKeyInspection(
      typeName: key.type.wireName,
      fingerprint: key.fingerprintSha256(),
      comment: key.comment,
      authorizedKeysLine: key.authorizedKeysLine(),
    );
  } catch (_) {
    // A sibling that cannot be read is ignored, as KeeAgent does; the private key is read instead.
    return null;
  }
}

String? _authorizedLine(Uint8List blob, String comment) {
  try {
    return SshPublicKey.parseBlob(blob, comment: comment).authorizedKeysLine();
  } catch (_) {
    return null;
  }
}

/// [settings] with the given values changed. The unknown elements and the source encoding are kept.
KeeAgentSettings keeAgentSettingsWith(
  KeeAgentSettings settings, {
  bool? allowUseOfSshKey,
  bool? addAtDatabaseOpen,
  bool? useConfirmConstraintWhenAdding,
  KeeAgentLocation? location,
}) => KeeAgentSettings(
  allowUseOfSshKey: allowUseOfSshKey ?? settings.allowUseOfSshKey,
  addAtDatabaseOpen: addAtDatabaseOpen ?? settings.addAtDatabaseOpen,
  removeAtDatabaseClose: settings.removeAtDatabaseClose,
  useConfirmConstraintWhenAdding: useConfirmConstraintWhenAdding ?? settings.useConfirmConstraintWhenAdding,
  useLifetimeConstraintWhenAdding: settings.useLifetimeConstraintWhenAdding,
  lifetimeConstraintDuration: settings.lifetimeConstraintDuration,
  useDestinationConstraintWhenAdding: settings.useDestinationConstraintWhenAdding,
  destinationConstraints: settings.destinationConstraints,
  location: location ?? settings.location,
  unknownElements: settings.unknownElements,
  sourceEncoding: settings.sourceEncoding,
);

/// The settings for a key that is stored as attachment [attachmentName] and is allowed to be used by the agent. Other
/// values take KeeAgent's defaults.
KeeAgentSettings keeAgentSettingsForAttachment(String attachmentName) => KeeAgentSettings(
  allowUseOfSshKey: true,
  location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: attachmentName),
);

/// [policy] with the given values changed.
KeeVaultSshPolicy keeVaultPolicyWith(
  KeeVaultSshPolicy policy, {
  SshKeyUse? use,
  bool? allowForwarded,
  bool? allowOther,
  List<String>? hosts,
}) => KeeVaultSshPolicy(
  approval: policy.approval,
  use: use ?? policy.use,
  allowForwarded: allowForwarded ?? policy.allowForwarded,
  allowOther: allowOther ?? policy.allowOther,
  order: policy.order,
  hosts: hosts ?? policy.hosts,
  unknownKeys: policy.unknownKeys,
);

/// The attachments the section offers as the key: every attachment other than the KeeAgent settings and the `.pub`
/// siblings, that looks like a private key (see [looksLikePrivateKeyFile]).
List<KdbxKey> candidateKeyAttachments(Iterable<MapEntry<KdbxKey, KdbxBinary>> attachments) => [
  for (final attachment in attachments)
    if (attachment.key.key != keeAgentSettingsAttachmentName &&
        !attachment.key.key.endsWith('.pub') &&
        looksLikePrivateKeyFile(attachment.value.value))
      attachment.key,
];

/// The SHA-256 fingerprint of a KeeAgent host key, for display. A `SHA256:` text is shown as it is; a public key line gives
/// its fingerprint. Null when the text is neither (the constraint then never matches, as in destination_constraints.dart).
String? hostKeyFingerprintForDisplay(String hostKey) {
  final text = hostKey.trim();
  if (text.isEmpty) return null;
  if (text.startsWith('SHA256:')) return text;
  try {
    return SshPublicKey.parseAuthorizedKeysLine(text).fingerprintSha256();
  } catch (_) {
    return null;
  }
}
