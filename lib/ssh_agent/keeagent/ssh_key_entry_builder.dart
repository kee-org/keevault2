// Builds the attachments, KeeAgent settings and Kee Vault policy of a new SSH key entry, from a private key that already
// exists in memory (a generated key now, an imported one in stage 5B and 5D). Pure Dart and web-safe.
//
// The private key is written as OpenSSH text (unencrypted, or bcrypt with aes256-ctr and the given passphrase, 16 rounds
// as `ssh-keygen` writes it by default), named `id_<type>` and stored protected. The public key goes beside it as
// `id_<type>.pub`, an authorized_keys line that is not protected. KeeAgent settings allow the agent to use the key, load
// it when the database opens, and point at the attachment. The Kee Vault policy is the default, which stores nothing.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/kdf_limits.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

/// Everything a new SSH key entry needs, ready to store. Nothing here has been written to an entry yet.
class NewSshKeyEntry {
  const NewSshKeyEntry({
    required this.privateName,
    required this.privateBytes,
    required this.publicName,
    required this.publicBytes,
    required this.settings,
    required this.policy,
  });

  /// The protected attachment holding the OpenSSH private key, for example `id_ed25519`.
  final String privateName;

  /// The OpenSSH private key text, encrypted with the passphrase when one was given.
  final Uint8List privateBytes;

  /// The public key attachment, for example `id_ed25519.pub`.
  final String publicName;

  /// One authorized_keys line and a newline, carrying the key comment when there is one.
  final Uint8List publicBytes;

  /// The KeeAgent settings: the key is allowed, loaded at database open, and located at [privateName].
  final KeeAgentSettings settings;

  /// The Kee Vault policy (the defaults).
  final KeeVaultSshPolicy policy;
}

/// The base attachment name for a key of [type], as `ssh-keygen` names its default files: `id_ed25519`, `id_rsa` or
/// `id_ecdsa` (all three NIST curves). Certificate types are not generated, so they are rejected.
String defaultSshKeyBaseName(SshKeyType type) => switch (type) {
  SshKeyType.ed25519 => 'id_ed25519',
  SshKeyType.rsa => 'id_rsa',
  SshKeyType.ecdsaP256 || SshKeyType.ecdsaP384 || SshKeyType.ecdsaP521 => 'id_ecdsa',
  _ => throw ArgumentError.value(type, 'type', 'no default file name for this key type'),
};

/// A free attachment name based on [baseName]. [existingNames] are the entry's attachment names. A name is taken when it
/// is an attachment, or when its `.pub` or `-cert.pub` sibling is one (so the public key file never collides). When
/// [baseName] is taken the first free `<baseName>_<n>` with n from 2 is used.
String resolveSshKeyAttachmentName(String baseName, Iterable<String> existingNames) {
  final taken = existingNames.toSet();
  bool isFree(String name) =>
      !taken.contains(name) && !taken.contains('$name.pub') && !taken.contains('$name-cert.pub');
  if (isFree(baseName)) return baseName;
  for (var n = 2; ; n++) {
    final candidate = '${baseName}_$n';
    if (isFree(candidate)) return candidate;
  }
}

/// Builds the new entry contents for [key].
///
/// [passphrase] encrypts the private key with bcrypt and aes256-ctr; null or an empty string stores it unencrypted.
/// [baseName] defaults to [defaultSshKeyBaseName] of the key type; it is renamed when [existingAttachmentNames] already
/// use it. [rounds] and [random] are passed to [writeOpenSshPrivateKey] (tests pass fewer rounds or a fixed source).
///
/// Does not wipe [key]; the caller owns it.
NewSshKeyEntry buildNewSshKeyEntry(
  SshPrivateKey key, {
  String? passphrase,
  String? baseName,
  Iterable<String> existingAttachmentNames = const [],
  int rounds = sshBcryptDefaultRounds,
  Random? random,
}) {
  final privateName = resolveSshKeyAttachmentName(baseName ?? defaultSshKeyBaseName(key.type), existingAttachmentNames);
  final publicName = '$privateName.pub';
  final privateBytes = writeOpenSshPrivateKey(key, passphrase: passphrase, rounds: rounds, random: random);
  return NewSshKeyEntry(
    privateName: privateName,
    privateBytes: privateBytes,
    publicName: publicName,
    publicBytes: _authorizedKeysFile(key),
    settings: KeeAgentSettings(
      allowUseOfSshKey: true,
      addAtDatabaseOpen: true,
      location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: privateName),
    ),
    policy: KeeVaultSshPolicy.defaults,
  );
}

/// Adds a new SSH key to [entry] as one modification of the entry: the protected private key attachment, the unprotected
/// `.pub` attachment, the KeeAgent settings (through [SshKeyEntryWriter.setSettings]) and the policy (through
/// [SshKeyEntryWriter.setPolicy]). The names are chosen so they do not collide with the entry's existing attachments; an
/// existing `KeeAgent.settings` is replaced.
///
/// Parameters are as for [buildNewSshKeyEntry]. Code with an editor should go through the editor's draft instead.
void applyNewSshKeyToEntry(
  KdbxEntry entry,
  SshPrivateKey key, {
  String? passphrase,
  String? baseName,
  int rounds = sshBcryptDefaultRounds,
  Random? random,
}) {
  final existing = [for (final attachment in entry.binaryEntries) attachment.key.key];
  final built = buildNewSshKeyEntry(
    key,
    passphrase: passphrase,
    baseName: baseName,
    existingAttachmentNames: existing,
    rounds: rounds,
    random: random,
  );
  entry.modify(() {
    entry.createBinary(isProtected: true, name: built.privateName, bytes: built.privateBytes);
    entry.createBinary(isProtected: false, name: built.publicName, bytes: built.publicBytes);
    SshKeyEntryWriter.setSettings(entry, built.settings);
    SshKeyEntryWriter.setPolicy(entry, built.policy);
  });
}

/// One authorized_keys line for [key] and a newline. The comment is taken from the key with line breaks replaced, so it
/// cannot start a second line.
Uint8List _authorizedKeysFile(SshPrivateKey key) {
  final comment = key.comment.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  final line = '${key.type.wireName} ${base64.encode(key.publicKey.blob)}';
  return Uint8List.fromList(utf8.encode(comment.isEmpty ? '$line\n' : '$line $comment\n'));
}
