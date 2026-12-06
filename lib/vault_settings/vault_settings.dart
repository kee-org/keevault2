import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/generated_password_backups.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_vault_settings.dart';

import 'vault_display_name.dart';
import 'vault_kdf_settings.dart';

export 'vault_display_name.dart' show defaultVaultName, vaultDisplayName;
export 'vault_kdf_settings.dart';

/// The settings that are edited on the per-vault settings screen. Plain Dart (no Flutter, no `dart:io`), so it works on
/// every platform including the web.
///
/// Use [VaultSettings.read] to get the settings of an open vault, edit a copy with [copyWith], and write it back with
/// [VaultSettings.apply]. See [VaultSettings] for how "has changes" and "write" differ.

/// The settings fields, to report what [VaultSettings.apply] changed and which draft values are invalid
enum VaultSettingsField {
  name,
  defaultUserName,
  recycleBinEnabled,
  historyMaxItems,
  historyMaxSize,
  defaultMatchAccuracy,
  matchedUrlAccuracyOverrides,
  placeholdersEnabled,
  backupGeneratedPasswords,
  kdf,
  sshAlwaysConfirm,
  sshDefaultApproval,
}

/// The limits and defaults of the history settings, and the normalisation of stored values
class VaultSettingsLimits {
  VaultSettingsLimits._();

  /// The number of history items kept per entry can never be switched off
  static const int historyMaxItemsMin = 1;
  static const int historyMaxItemsMax = 999;

  /// Shown instead of a stored value that is outside the range (0, negative or missing meaning "unlimited" in other
  /// software, or too large)
  static const int historyMaxItemsDefault = 999;

  /// The history size limit applies to each entry and is edited in KB (1 KB = 1024 bytes)
  static const int historyMaxSizeKbMin = 1;
  static const int historyMaxSizeKbMax = 2048;
  static const int historyMaxSizeKbDefault = 1024;
  static const int bytesPerKb = 1024;

  /// Whether [items] is acceptable as a value to save
  static bool historyMaxItemsInRange(int items) => items >= historyMaxItemsMin && items <= historyMaxItemsMax;

  /// Whether [kb] is acceptable as a value to save
  static bool historyMaxSizeKbInRange(int kb) => kb >= historyMaxSizeKbMin && kb <= historyMaxSizeKbMax;

  /// The stored `Meta/HistoryMaxItems` as it is shown: itself if in range, else [historyMaxItemsDefault]
  static int normaliseHistoryMaxItems(int? stored) =>
      stored != null && historyMaxItemsInRange(stored) ? stored : historyMaxItemsDefault;

  /// The stored `Meta/HistoryMaxSize` (bytes) rounded to the nearest whole KB (halves round up), if that is within
  /// 1..2048 KB, else null. So 1500 bytes is 1 KB and 1023 bytes is 1 KB, but 511 bytes (0 KB) is out of range.
  static int? historyMaxSizeKbOrNull(int? storedBytes) {
    if (storedBytes == null || storedBytes < 0) return null;
    // Compare before rounding so that a huge value cannot overflow
    if (storedBytes > historyMaxSizeKbMax * bytesPerKb + bytesPerKb ~/ 2) return null;
    final kb = (storedBytes + bytesPerKb ~/ 2) ~/ bytesPerKb;
    return historyMaxSizeKbInRange(kb) ? kb : null;
  }

  /// The stored `Meta/HistoryMaxSize` (bytes) as it is shown in KB: rounded to the nearest KB if that is within range,
  /// else [historyMaxSizeKbDefault] (which includes a missing value, a negative one and the KDBX default of 10 MiB)
  static int normaliseHistoryMaxSizeKb(int? storedBytes) =>
      historyMaxSizeKbOrNull(storedBytes) ?? historyMaxSizeKbDefault;
}

/// What [VaultSettings.apply] changed in the file
class VaultSettingsChanges {
  const VaultSettingsChanges(this.fields);

  /// The fields that were written
  final Set<VaultSettingsField> fields;

  bool get isEmpty => fields.isEmpty;
  bool get isNotEmpty => fields.isNotEmpty;
  bool contains(VaultSettingsField field) => fields.contains(field);

  /// The key derivation parameters (and salt) changed, so the vault must be saved through the path that re-derives the
  /// key and refreshes quick unlock, and `MasterKeyChanged` was bumped
  bool get kdfChanged => fields.contains(VaultSettingsField.kdf);

  @override
  String toString() => 'VaultSettingsChanges(${fields.map((f) => f.name).join(', ')})';
}

/// The settings stored inside a vault file that are edited on the vault settings screen. Immutable; [==] compares the
/// values (overrides by content) but not [showPlaceholderOption].
///
/// Reading, normalising, "has changes" and writing
/// -------------------------------------------------
/// [read] shows stored values that the screen cannot represent in a normalised form: history items outside 1..999
/// become 999 and a history size outside 1..2048 KB (after rounding to the nearest KB) becomes 1024 KB. The UI's
/// "has changes" check compares the draft with the NORMALISED initial settings returned by [read], so an untouched
/// out-of-range stored value never enables Save.
///
/// [apply] compares each draft field with the RAW value in the file and writes every field whose raw value differs
/// from the draft. So once the user saves anything, normalised values become real in the file (the stored 0 becomes
/// 999). The exceptions that keep an untouched value as it is: a stored history size that is not a whole number of KB
/// but rounds to the draft value, a missing username/bin flag that reads as the draft's default, and a placeholder
/// handling or backup generated passwords value other than 'Enabled' or 'true' that reads as off.
class VaultSettings {
  VaultSettings({
    required this.name,
    required this.defaultUserName,
    required this.recycleBinEnabled,
    required this.historyMaxItems,
    required this.historyMaxSizeKb,
    required this.defaultMatchAccuracy,
    required Map<String, MatchAccuracy> matchedUrlAccuracyOverrides,
    required this.placeholdersEnabled,
    required this.showPlaceholderOption,
    required this.backupGeneratedPasswords,
    required this.kdf,
    this.sshAlwaysConfirm = false,
    this.sshDefaultApproval = SshVaultApprovalDefault.eachDevice,
  }) : matchedUrlAccuracyOverrides = Map.unmodifiable(matchedUrlAccuracyOverrides);

  /// The vault's display name ([vaultDisplayName]). Written to both the database name and the root group's name.
  final String name;

  /// Pre-filled into the username of new entries. Empty for none.
  final String defaultUserName;

  /// Deleted items are moved to the recycle bin (true) or removed permanently. A file that does not say is true.
  final bool recycleBinEnabled;

  /// History items kept per entry, 1..999 ([VaultSettingsLimits])
  final int historyMaxItems;

  /// The size limit of each entry's history in KB (1 KB = 1024 bytes), 1..2048 ([VaultSettingsLimits]). Stored in the
  /// file in bytes.
  final int historyMaxSizeKb;

  /// The URL match accuracy given to new entries
  final MatchAccuracy defaultMatchAccuracy;

  /// Registrable domain (see `registrableDomainOf` in `urls.dart`) to the match accuracy for pages on that domain.
  /// Unmodifiable. Stored values that are not a known accuracy are dropped by [read].
  final Map<String, MatchAccuracy> matchedUrlAccuracyOverrides;

  /// Placeholder resolution for all fields of all entries. Anything other than 'Enabled' in the file is off.
  final bool placeholdersEnabled;

  /// Whether the placeholder switch should be shown: the file asks for it (`displayGlobalPlaceholderOption`) or it is
  /// already enabled (so it can always be turned off). Read-only: not compared and never written.
  final bool showPlaceholderOption;

  /// Passwords from the password generator and the Kee extension are backed up in the vault once they are used
  /// ([GeneratedPasswordBackups]). Off unless the vault says otherwise.
  final bool backupGeneratedPasswords;

  /// The key derivation ("password security boost")
  final VaultKdfSettings kdf;

  /// The SSH agent's "require confirmation for every key" vault setting ([sshAgentAlwaysConfirmSetting]). Off by default.
  final bool sshAlwaysConfirm;

  /// The SSH agent's vault-wide default approval ([sshAgentDefaultApprovalSetting]). Each device decides by default.
  final SshVaultApprovalDefault sshDefaultApproval;

  /// The settings of an open vault, normalised as described on the class.
  ///
  /// The rest of the Kee browser extension settings (`rootUUID` and `displayPriorityField`) are not part of the model
  /// and are untouched by [apply].
  factory VaultSettings.read(KdbxFile file) {
    final meta = file.body.meta;
    final browser = meta.browserSettings;
    final placeholdersEnabled = browser.defaultPlaceholderHandling == _placeholdersEnabledValue;
    return VaultSettings(
      name: vaultDisplayName(file),
      defaultUserName: meta.defaultUserName.get() ?? '',
      recycleBinEnabled: meta.recycleBinEnabled.get() != false,
      historyMaxItems: VaultSettingsLimits.normaliseHistoryMaxItems(meta.historyMaxItems.get()),
      historyMaxSizeKb: VaultSettingsLimits.normaliseHistoryMaxSizeKb(meta.historyMaxSize.get()),
      defaultMatchAccuracy: browser.defaultMatchAccuracy,
      matchedUrlAccuracyOverrides: _parseOverrides(browser.matchedURLAccuracyOverrides),
      placeholdersEnabled: placeholdersEnabled,
      showPlaceholderOption: browser.displayGlobalPlaceholderOption || placeholdersEnabled,
      backupGeneratedPasswords: GeneratedPasswordBackups.isEnabled(file),
      kdf: _readKdf(file),
      sshAlwaysConfirm: sshAgentAlwaysConfirmSetting.read(file),
      sshDefaultApproval: sshAgentDefaultApprovalSetting.read(file),
    );
  }

  VaultSettings copyWith({
    String? name,
    String? defaultUserName,
    bool? recycleBinEnabled,
    int? historyMaxItems,
    int? historyMaxSizeKb,
    MatchAccuracy? defaultMatchAccuracy,
    Map<String, MatchAccuracy>? matchedUrlAccuracyOverrides,
    bool? placeholdersEnabled,
    bool? backupGeneratedPasswords,
    VaultKdfSettings? kdf,
    bool? sshAlwaysConfirm,
    SshVaultApprovalDefault? sshDefaultApproval,
  }) => VaultSettings(
    name: name ?? this.name,
    defaultUserName: defaultUserName ?? this.defaultUserName,
    recycleBinEnabled: recycleBinEnabled ?? this.recycleBinEnabled,
    historyMaxItems: historyMaxItems ?? this.historyMaxItems,
    historyMaxSizeKb: historyMaxSizeKb ?? this.historyMaxSizeKb,
    defaultMatchAccuracy: defaultMatchAccuracy ?? this.defaultMatchAccuracy,
    matchedUrlAccuracyOverrides: matchedUrlAccuracyOverrides ?? this.matchedUrlAccuracyOverrides,
    placeholdersEnabled: placeholdersEnabled ?? this.placeholdersEnabled,
    showPlaceholderOption: showPlaceholderOption,
    backupGeneratedPasswords: backupGeneratedPasswords ?? this.backupGeneratedPasswords,
    kdf: kdf ?? this.kdf,
    sshAlwaysConfirm: sshAlwaysConfirm ?? this.sshAlwaysConfirm,
    sshDefaultApproval: sshDefaultApproval ?? this.sshDefaultApproval,
  );

  /// [latest] with the fields that the user edited in this draft: every field of this draft that differs from [initial]
  /// (the settings the draft was started from). Fields that the user did not touch keep their [latest] value, so
  /// saving does not undo a change that reached the file since the screen was opened, for example from a merge with
  /// another device.
  VaultSettings editsAppliedTo({required VaultSettings initial, required VaultSettings latest}) => VaultSettings(
    name: name != initial.name ? name : latest.name,
    defaultUserName: defaultUserName != initial.defaultUserName ? defaultUserName : latest.defaultUserName,
    recycleBinEnabled: recycleBinEnabled != initial.recycleBinEnabled ? recycleBinEnabled : latest.recycleBinEnabled,
    historyMaxItems: historyMaxItems != initial.historyMaxItems ? historyMaxItems : latest.historyMaxItems,
    historyMaxSizeKb: historyMaxSizeKb != initial.historyMaxSizeKb ? historyMaxSizeKb : latest.historyMaxSizeKb,
    defaultMatchAccuracy: defaultMatchAccuracy != initial.defaultMatchAccuracy
        ? defaultMatchAccuracy
        : latest.defaultMatchAccuracy,
    matchedUrlAccuracyOverrides:
        !const MapEquality<String, MatchAccuracy>().equals(
          matchedUrlAccuracyOverrides,
          initial.matchedUrlAccuracyOverrides,
        )
        ? matchedUrlAccuracyOverrides
        : latest.matchedUrlAccuracyOverrides,
    placeholdersEnabled: placeholdersEnabled != initial.placeholdersEnabled
        ? placeholdersEnabled
        : latest.placeholdersEnabled,
    showPlaceholderOption: latest.showPlaceholderOption,
    backupGeneratedPasswords: backupGeneratedPasswords != initial.backupGeneratedPasswords
        ? backupGeneratedPasswords
        : latest.backupGeneratedPasswords,
    kdf: kdf != initial.kdf ? kdf : latest.kdf,
    sshAlwaysConfirm: sshAlwaysConfirm != initial.sshAlwaysConfirm ? sshAlwaysConfirm : latest.sshAlwaysConfirm,
    sshDefaultApproval: sshDefaultApproval != initial.sshDefaultApproval
        ? sshDefaultApproval
        : latest.sshDefaultApproval,
  );

  /// The fields of this draft that cannot be saved. [initial] (the settings as [read]) lets a key derivation that is
  /// unchanged from the file be accepted even if it is outside the custom limits, e.g. a file made by other software.
  /// The name is invalid if blank. A key derivation that is not Argon2 is invalid unless it equals [initial]'s.
  Set<VaultSettingsField> invalidFields({VaultSettings? initial}) => _invalidFields(kdfUnchanged: initial?.kdf == kdf);

  Set<VaultSettingsField> _invalidFields({required bool kdfUnchanged}) => {
    if (name.trim().isEmpty) VaultSettingsField.name,
    if (!VaultSettingsLimits.historyMaxItemsInRange(historyMaxItems)) VaultSettingsField.historyMaxItems,
    if (!VaultSettingsLimits.historyMaxSizeKbInRange(historyMaxSizeKb)) VaultSettingsField.historyMaxSize,
    if (!kdfUnchanged && (!kdf.isArgon2 || kdf.customIssues.isNotEmpty)) VaultSettingsField.kdf,
  };

  /// Writes [next] into [file] and returns what it changed. Only fields whose raw value in the file differs from
  /// [next] are written (see the class documentation), so nothing else (including other `Meta` fields, `*Changed`
  /// timestamps of untouched fields, and the browser settings' `rootUUID`, `displayPriorityField` and
  /// `displayGlobalPlaceholderOption`) is touched. Does not save.
  ///
  /// Throws [ArgumentError] before writing anything if [next] has [invalidFields].
  ///
  /// - Name: writes `Meta/DatabaseName` and the root group's name (as Kee Vault 1 does), trimmed.
  /// - Bin: only the `Meta/RecycleBinEnabled` flag; the bin group is created by kdbx on the first deletion.
  /// - Browser settings (match accuracy, overrides, placeholders): one write through `meta.browserSettings` using
  ///   `BrowserDbSettings.copyWith`, which also bumps `SettingsChanged`. Placeholders are only written as
  ///   'Enabled' or 'Disabled'.
  /// - Backup generated passwords: its own Meta custom data value ([GeneratedPasswordBackups.setEnabled]), which also
  ///   bumps `SettingsChanged`. A missing or unknown value reads as off and is only written when the draft turns it on.
  /// - History: bumps `SettingsChanged` (needed for them to merge to other devices).
  /// - Key derivation: writes the Argon2 iterations, memory and parallelism and ALWAYS a new random salt (kdbx.dart
  ///   does not renew the KDF salt on save), upgrades a KDBX 3 file to 4.1 if needed, and bumps `MasterKeyChanged` so
  ///   other devices adopt the parameters when they merge. The caller must then save through a path that re-derives
  ///   the key and refreshes quick unlock ([VaultSettingsChanges.kdfChanged]).
  static VaultSettingsChanges apply(KdbxFile file, VaultSettings next) {
    final meta = file.body.meta;
    final rawBrowser = meta.browserSettings;
    final rawKdf = _readKdf(file);

    final invalid = next._invalidFields(kdfUnchanged: next.kdf == rawKdf);
    if (invalid.isNotEmpty) {
      throw ArgumentError('Invalid vault settings: ${invalid.map((f) => f.name).join(', ')}');
    }
    // An Argon2id (other) key derivation is never replaced: writing Argon2d would silently change the file's KDF
    if (rawKdf.type == VaultKdfType.other && next.kdf != rawKdf) {
      throw ArgumentError('Invalid vault settings: ${VaultSettingsField.kdf.name} (read-only)');
    }

    final nextName = next.name.trim();
    final rawHistorySizeKb = VaultSettingsLimits.historyMaxSizeKbOrNull(meta.historyMaxSize.get());
    final nextOverrides = {for (final e in next.matchedUrlAccuracyOverrides.entries) e.key: e.value.name};

    final changed = <VaultSettingsField>{
      if (meta.databaseName.get() != nextName) VaultSettingsField.name,
      if ((meta.defaultUserName.get() ?? '') != next.defaultUserName) VaultSettingsField.defaultUserName,
      if ((meta.recycleBinEnabled.get() != false) != next.recycleBinEnabled) VaultSettingsField.recycleBinEnabled,
      if (meta.historyMaxItems.get() != next.historyMaxItems) VaultSettingsField.historyMaxItems,
      if (rawHistorySizeKb != next.historyMaxSizeKb) VaultSettingsField.historyMaxSize,
      if (rawBrowser.defaultMatchAccuracy != next.defaultMatchAccuracy) VaultSettingsField.defaultMatchAccuracy,
      if (!const MapEquality<String, String>().equals(rawBrowser.matchedURLAccuracyOverrides, nextOverrides))
        VaultSettingsField.matchedUrlAccuracyOverrides,
      if ((rawBrowser.defaultPlaceholderHandling == _placeholdersEnabledValue) != next.placeholdersEnabled)
        VaultSettingsField.placeholdersEnabled,
      if (GeneratedPasswordBackups.isEnabled(file) != next.backupGeneratedPasswords)
        VaultSettingsField.backupGeneratedPasswords,
      if (rawKdf != next.kdf) VaultSettingsField.kdf,
      if (sshAgentAlwaysConfirmSetting.read(file) != next.sshAlwaysConfirm) VaultSettingsField.sshAlwaysConfirm,
      if (sshAgentDefaultApprovalSetting.read(file) != next.sshDefaultApproval) VaultSettingsField.sshDefaultApproval,
    };

    if (changed.contains(VaultSettingsField.name)) {
      meta.databaseName.set(nextName);
      final root = file.body.rootGroup;
      if (root.name.get() != nextName) root.name.set(nextName);
    }
    if (changed.contains(VaultSettingsField.defaultUserName)) {
      meta.defaultUserName.set(next.defaultUserName);
    }
    if (changed.contains(VaultSettingsField.recycleBinEnabled)) {
      meta.recycleBinEnabled.set(next.recycleBinEnabled);
      // Also done by a modify listener in newer kdbx.dart; setting it here too is harmless
      meta.recycleBinChanged.setToNow();
    }
    if (changed.contains(VaultSettingsField.historyMaxItems)) {
      meta.historyMaxItems.set(next.historyMaxItems);
    }
    if (changed.contains(VaultSettingsField.historyMaxSize)) {
      meta.historyMaxSize.set(next.historyMaxSizeKb * VaultSettingsLimits.bytesPerKb);
    }
    if (changed.contains(VaultSettingsField.historyMaxItems) || changed.contains(VaultSettingsField.historyMaxSize)) {
      // Also done by modify listeners in newer kdbx.dart; without it the history settings would not merge
      meta.settingsChanged.setToNow();
    }
    final browserFields = {
      VaultSettingsField.defaultMatchAccuracy,
      VaultSettingsField.matchedUrlAccuracyOverrides,
      VaultSettingsField.placeholdersEnabled,
    };
    if (changed.any(browserFields.contains)) {
      meta.browserSettings = rawBrowser.copyWith(
        defaultMatchAccuracy: next.defaultMatchAccuracy,
        matchedURLAccuracyOverrides: nextOverrides,
        defaultPlaceholderHandling: next.placeholdersEnabled ? _placeholdersEnabledValue : _placeholdersDisabledValue,
      );
    }
    if (changed.contains(VaultSettingsField.backupGeneratedPasswords)) {
      GeneratedPasswordBackups.setEnabled(file, next.backupGeneratedPasswords);
    }
    if (changed.contains(VaultSettingsField.kdf)) {
      _writeArgon2(file, next.kdf);
      meta.masterKeyChanged.setToNow();
    }
    // Each SSH setting is a SyncedSetting, which writes only a real change (see SshAgentVaultSettings)
    if (changed.contains(VaultSettingsField.sshAlwaysConfirm)) {
      SshAgentVaultSettings.applyAlwaysConfirm(file, next.sshAlwaysConfirm);
    }
    if (changed.contains(VaultSettingsField.sshDefaultApproval)) {
      SshAgentVaultSettings.applyDefaultApproval(file, next.sshDefaultApproval);
    }
    return VaultSettingsChanges(changed);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VaultSettings &&
          other.name == name &&
          other.defaultUserName == defaultUserName &&
          other.recycleBinEnabled == recycleBinEnabled &&
          other.historyMaxItems == historyMaxItems &&
          other.historyMaxSizeKb == historyMaxSizeKb &&
          other.defaultMatchAccuracy == defaultMatchAccuracy &&
          const MapEquality<String, MatchAccuracy>().equals(
            other.matchedUrlAccuracyOverrides,
            matchedUrlAccuracyOverrides,
          ) &&
          other.placeholdersEnabled == placeholdersEnabled &&
          other.backupGeneratedPasswords == backupGeneratedPasswords &&
          other.kdf == kdf &&
          other.sshAlwaysConfirm == sshAlwaysConfirm &&
          other.sshDefaultApproval == sshDefaultApproval;

  @override
  int get hashCode => Object.hash(
    name,
    defaultUserName,
    recycleBinEnabled,
    historyMaxItems,
    historyMaxSizeKb,
    defaultMatchAccuracy,
    const MapEquality<String, MatchAccuracy>().hash(matchedUrlAccuracyOverrides),
    placeholdersEnabled,
    backupGeneratedPasswords,
    kdf,
    sshAlwaysConfirm,
    sshDefaultApproval,
  );

  // Values are deliberately left out: a name and default username are personal data
  @override
  String toString() => 'VaultSettings(kdf: $kdf)';
}

const _placeholdersEnabledValue = 'Enabled';
const _placeholdersDisabledValue = 'Disabled';

Map<String, MatchAccuracy> _parseOverrides(Map<String, String> stored) => {
  for (final e in stored.entries) e.key: ?MatchAccuracy.values.singleWhereOrNull((a) => a.name == e.value),
};

VaultKdfSettings _readKdf(KdbxFile file) {
  try {
    final header = file.header;
    if (header.version.major < KdbxVersion.V4.major) {
      return VaultKdfSettings.aes(rounds: header.v3KdfTransformRounds);
    }
    final params = header.readKdfParameters;
    switch (KeyEncrypterKdf.kdfTypeFor(params)) {
      case KdfType.Argon2d:
        final iterations = KdfField.iterations.read(params);
        final memory = KdfField.memory.read(params);
        final parallelism = KdfField.parallelism.read(params);
        if (iterations == null || memory == null || parallelism == null) return const VaultKdfSettings.other();
        return VaultKdfSettings.argon2(iterations: iterations, memoryBytes: memory, parallelism: parallelism);
      case KdfType.Aes:
        return VaultKdfSettings.aes(rounds: KdfField.rounds.read(params));
      case KdfType.Argon2id:
        return const VaultKdfSettings.other();
    }
  } on Object {
    // Not logged or rethrown: the settings screen only needs to know that it is not something it can edit
    return const VaultKdfSettings.other();
  }
}

/// Writes Argon2d parameters with a new random salt. kdbx.dart's save generates a new master seed and IV but leaves
/// the KDF salt alone (only `changeCredentials` renews it), so a salt has to be written here.
void _writeArgon2(KdbxFile file, VaultKdfSettings kdf) {
  if (file.header.version.major < KdbxVersion.V4.major) {
    // Argon2 needs a KDBX 4 header (this also creates default KDF parameters, replaced below)
    file.upgrade(4, 1);
  }
  final params = Argon2Defaults.dictionaryFor(file.header, kdf);
  file.header.writeKdfParameters(params);
}

/// The Argon2d-specific part of [_writeArgon2], separate so that its choices are documented in one place
class Argon2Defaults {
  Argon2Defaults._();

  static const saltLength = 32;
  static const version = 0x13;

  /// The existing Argon2d parameters of [header] with the new values and a new salt, or if it is not Argon2d (AES-KDF)
  /// a complete new set.
  static VarDictionary dictionaryFor(KdbxHeader header, VaultKdfSettings kdf) {
    VarDictionary? existing;
    try {
      final params = header.readKdfParameters;
      if (KeyEncrypterKdf.kdfTypeFor(params) == KdfType.Argon2d) existing = params;
    } on Object {
      existing = null;
    }
    final params =
        existing ??
        VarDictionary([
          KdfField.uuid.item(KeyEncrypterKdf.kdfUuidForType(KdfType.Argon2d).toBytes()),
          KdfField.version.item(version),
        ]);
    KdfField.salt.write(params, ByteUtils.randomBytes(saltLength));
    KdfField.parallelism.write(params, kdf.parallelism!);
    KdfField.iterations.write(params, kdf.iterations!);
    KdfField.memory.write(params, kdf.memoryBytes!);
    return params;
  }
}
