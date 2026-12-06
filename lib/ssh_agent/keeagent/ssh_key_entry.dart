// Reads one KDBX entry as an SSH key entry, and writes the three pieces that Kee Vault changes (the settings attachment,
// the key attachment and the policy custom data).
//
// Nothing here parses a key or a .pub file. The raw attachment bytes are returned, and parsing happens in the key
// parsers. Reading never writes. The writer functions change the entry only when the value really differs, and KDBX
// then bumps the entry's modification time, so the whole entry (strings, binaries and custom data) merges as one.
//
// Lookup order for the public key follows KeeAgent's ExtensionMethods.cs: `<name>-cert.pub`, then `<name>.pub`, then the
// public key embedded in the private key (reported as `embeddedInPrivateKey` with no bytes).
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:kdbx/kdbx.dart';

import 'keeagent_database_settings.dart';
import 'keeagent_settings.dart';
import 'keevault_ssh_policy.dart';

/// Why an entry is or is not offered by the agent.
enum SshKeyEntryStatus {
  /// Offered: the settings allow it, the location is an attachment, and the key attachment exists.
  eligible,

  /// The entry has no `KeeAgent.settings` attachment, so it is not an SSH key entry.
  noKeeAgentSettings,

  /// The settings attachment cannot be read.
  invalidSettings,

  /// The entry is in the recycle bin.
  inRecycleBin,

  /// `AllowUseOfSshKey` is false.
  notAllowed,

  /// The entry has expired and `AllowAutoLoadExpiredEntryKey` is off.
  expired,

  /// `SelectedType` is not set.
  noLocation,

  /// The key is in a file on disk. Not supported yet, reported so that the user can be told.
  fileLocation,

  /// The location is an attachment that is missing, or has no name.
  noKeyAttachment,
}

/// Where the public key of an entry came from, in KeeAgent's lookup order.
enum SshPublicKeySource {
  /// The `<name>-cert.pub` attachment.
  certificateFile,

  /// The `<name>.pub` attachment.
  publicKeyFile,

  /// Neither exists: the public key must be derived from the private key.
  embeddedInPrivateKey,
}

/// The SSH-relevant state of one entry. Holds the raw attachment bytes, so keep it only as long as it is needed.
class SshKeyEntryInfo {
  SshKeyEntryInfo._({
    required this.status,
    required this.settings,
    required this.policy,
    required this.policyMalformed,
    required this._entry,
    required this.keyAttachmentName,
    required this.keyBytes,
    required this.publicKeySource,
    required this.publicKeyBytes,
  });

  final SshKeyEntryStatus status;

  /// Null when the settings are missing or invalid.
  final KeeAgentSettings? settings;

  /// The Kee Vault policy of the entry (the defaults when none is stored).
  final KeeVaultSshPolicy policy;

  /// True when a stored policy could not be read and the defaults were used.
  final bool policyMalformed;

  /// The attachment name from the location, when the location is an attachment.
  final String? keyAttachmentName;

  /// The raw bytes of the key attachment (the private key file as stored). Null when there is no such attachment.
  final Uint8List? keyBytes;

  /// Which public key source was found. Null when there is no key attachment.
  final SshPublicKeySource? publicKeySource;

  /// The raw bytes of the `-cert.pub` or `.pub` sibling, or null for [SshPublicKeySource.embeddedInPrivateKey].
  final Uint8List? publicKeyBytes;

  final KdbxEntry _entry;

  bool get isEligible => status == SshKeyEntryStatus.eligible;

  /// The passphrase, from the entry's Password field, as a [ProtectedValue]. Null when the field is empty. Read on each
  /// call, so that the value is not held while it is not needed.
  ProtectedValue? readPassphrase() {
    final text = _entry.getString(KdbxKeyCommon.PASSWORD)?.getText();
    if (text == null || text.isEmpty) {
      return null;
    }
    return ProtectedValue.fromString(text);
  }

  /// Reads [entry]. [recycleBin] is the vault's recycle bin (null when there is none). [now] is for the expiry check.
  static SshKeyEntryInfo read(
    KdbxEntry entry, {
    KdbxGroup? recycleBin,
    KeeAgentDatabaseSettings dbSettings = const KeeAgentDatabaseSettings(),
    DateTime? now,
  }) {
    final policyRead = KeeVaultSshPolicy.parse(entry.getCustomData(KeeVaultSshPolicy.customDataKey));
    final settingsBinary = entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName));

    KeeAgentSettings? settings;
    var status = SshKeyEntryStatus.eligible;
    if (settingsBinary == null) {
      status = SshKeyEntryStatus.noKeeAgentSettings;
    } else {
      try {
        settings = KeeAgentSettings.fromBytes(settingsBinary.value);
      } on KeeAgentFormatException {
        status = SshKeyEntryStatus.invalidSettings;
      }
    }

    String? keyName;
    Uint8List? keyBytes;
    SshPublicKeySource? publicKeySource;
    Uint8List? publicKeyBytes;

    if (settings != null) {
      status = _statusFor(entry, settings, recycleBin, dbSettings, now ?? clock.now());
      final location = settings.location;
      if (location.selectedType == KeeAgentLocationType.attachment && location.attachmentName.trim().isNotEmpty) {
        keyName = location.attachmentName;
        keyBytes = entry.getBinary(KdbxKey(keyName))?.value;
        final certificate = entry.getBinary(KdbxKey('$keyName-cert.pub'))?.value;
        final publicKey = entry.getBinary(KdbxKey('$keyName.pub'))?.value;
        if (certificate != null) {
          publicKeySource = SshPublicKeySource.certificateFile;
          publicKeyBytes = certificate;
        } else if (publicKey != null) {
          publicKeySource = SshPublicKeySource.publicKeyFile;
          publicKeyBytes = publicKey;
        } else if (keyBytes != null) {
          publicKeySource = SshPublicKeySource.embeddedInPrivateKey;
        }
      }
      if (keyBytes == null && status == SshKeyEntryStatus.eligible) {
        status = SshKeyEntryStatus.noKeyAttachment;
      }
    }

    return SshKeyEntryInfo._(
      status: status,
      settings: settings,
      policy: policyRead.policy,
      policyMalformed: policyRead.malformed,
      entry: entry,
      keyAttachmentName: keyName,
      keyBytes: keyBytes,
      publicKeySource: keyBytes == null ? null : publicKeySource,
      publicKeyBytes: keyBytes == null ? null : publicKeyBytes,
    );
  }

  /// The first reason the entry is not offered, or eligible. The key attachment is checked by the caller.
  static SshKeyEntryStatus _statusFor(
    KdbxEntry entry,
    KeeAgentSettings settings,
    KdbxGroup? recycleBin,
    KeeAgentDatabaseSettings dbSettings,
    DateTime now,
  ) {
    if (recycleBin != null && entry.isInGroup(recycleBin)) {
      return SshKeyEntryStatus.inRecycleBin;
    }
    if (!settings.allowUseOfSshKey) {
      return SshKeyEntryStatus.notAllowed;
    }
    final expiry = entry.times.expiryTime.get();
    final expires = entry.times.expires.get() == true;
    if (expires && expiry != null && !expiry.isAfter(now) && !dbSettings.allowAutoLoadExpiredEntryKey) {
      return SshKeyEntryStatus.expired;
    }
    switch (settings.location.selectedType) {
      case null:
        return SshKeyEntryStatus.noLocation;
      case KeeAgentLocationType.file:
        return SshKeyEntryStatus.fileLocation;
      case KeeAgentLocationType.attachment:
        if (settings.location.attachmentName.trim().isEmpty) {
          return SshKeyEntryStatus.noKeyAttachment;
        }
        return SshKeyEntryStatus.eligible;
    }
  }
}

/// Writes the Kee Vault and KeeAgent parts of an entry. Each function returns whether it changed anything.
class SshKeyEntryWriter {
  SshKeyEntryWriter._();

  /// Makes [settings] the entry's `KeeAgent.settings` attachment. Nothing is written when the semantic content is the
  /// same. An existing attachment keeps its protection flag. A new one is not protected, as KeeAgent makes it.
  static bool setSettings(KdbxEntry entry, KeeAgentSettings settings) {
    final existing = entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName));
    final bytes = settings.encodeIfChanged(existing?.value);
    if (bytes == null) {
      return false;
    }
    _replaceBinary(entry, keeAgentSettingsAttachmentName, bytes, isProtected: existing?.isProtected ?? false);
    return true;
  }

  /// Stores the private key [bytes] under [name]. A new attachment is protected. An existing one keeps its flag. Nothing
  /// is written when the bytes are the same.
  static bool setKeyAttachment(KdbxEntry entry, String name, Uint8List bytes) {
    final existing = entry.getBinary(KdbxKey(name));
    if (existing != null && _bytesEqual(existing.value, bytes)) {
      return false;
    }
    _replaceBinary(entry, name, bytes, isProtected: existing?.isProtected ?? true);
    return true;
  }

  /// Stores [policy] in the entry's `KeeVault.SshAgent` custom data, unless it is already stored.
  static bool setPolicy(KdbxEntry entry, KeeVaultSshPolicy policy) {
    final json = policy.encodeIfChanged(entry.getCustomData(KeeVaultSshPolicy.customDataKey));
    if (json == null) {
      return false;
    }
    entry.setCustomData(KeeVaultSshPolicy.customDataKey, json);
    return true;
  }

  static void _replaceBinary(KdbxEntry entry, String name, Uint8List bytes, {required bool isProtected}) {
    if (entry.getBinary(KdbxKey(name)) != null) {
      entry.removeBinary(KdbxKey(name));
    }
    entry.createBinary(isProtected: isProtected, name: name, bytes: bytes);
  }

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }
}
