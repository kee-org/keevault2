/// The password generator presets as they are stored in a vault, so that they are the same on every device.
///
/// The vault is the source of truth. The presets are stored under a Meta custom data key of their own
/// ([key], a [SyncedSetting] that merges on its own), and are also kept in the older place that Kee Vault 1 reads and
/// writes: `vault.prefs.generatorPresets` of `KeeVault.Config`, with the time of the last change in
/// `vault.updatedAt.generatorPresets` (milliseconds since the epoch). Reading takes whichever of the two was changed
/// last, so a change made in Kee Vault 1 is seen here, and writing updates both, so Kee Vault 1 sees changes made here.
///
/// Nothing here is done by saving: only [write], which the app calls when the user edits the presets, changes the
/// vault.
library;

import 'package:clock/clock.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/model/password_generator_profile.dart';

import 'synced_setting.dart';

/// The presets that a vault holds, and when they were last changed
typedef EffectiveGeneratorPresets = ({PasswordGeneratorProfileSettings settings, DateTime updatedAt});

class VaultGeneratorPresets {
  VaultGeneratorPresets._();

  /// The Meta custom data key of the presets. The value is the JSON of [PasswordGeneratorProfileSettings.toMap], which
  /// is also the shape that `KeeVault.Config` holds in `vault.prefs.generatorPresets`.
  static const key = 'KeeVault.GeneratorPresets';

  static const _legacyKey = 'KeeVault.Config';

  /// Null when the vault has no (valid) presets of this kind
  static final setting = SyncedSetting<PasswordGeneratorProfileSettings?>(
    key: key,
    defaultValue: null,
    encode: (settings) => settings == null ? '' : settings.toJson(),
    decode: PasswordGeneratorProfileSettings.fromJson,
  );

  /// The presets that apply, or null when the vault has none in either place. Of the two places the one that was
  /// changed last wins: the new key by its custom data modification time and the `KeeVault.Config` copy by its own
  /// `updatedAt`. When the new key has no modification time (a KDBX version that does not keep one) the older place
  /// wins if it has one, as this app always writes both together. Reading never writes anything.
  static EffectiveGeneratorPresets? effective(KdbxFile file) {
    final own = setting.read(file);
    final legacy = _readLegacy(file);
    if (own == null) return legacy;
    final ownResult = (settings: own, updatedAt: setting.lastModified(file) ?? _epoch);
    if (legacy == null) return ownResult;
    return legacy.updatedAt.isAfter(ownResult.updatedAt) ? legacy : ownResult;
  }

  static final _epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  /// Makes [settings] the vault's presets, in both places, unless they already are (what [effective] returns equals
  /// [settings]), in which case nothing is changed. The change is stamped with the current time, or when that is not
  /// after the time of the presets that are replaced (a clock that is behind another device's) one second after that
  /// time, so that the edit is never ignored. The other members of `KeeVault.Config` are kept. Returns whether it wrote
  /// anything. Does not save.
  static bool write(KdbxFile file, PasswordGeneratorProfileSettings settings) {
    final current = effective(file);
    if (current?.settings == settings) return false;
    var stamp = clock.now().toUtc();
    if (current != null && !stamp.isAfter(current.updatedAt)) {
      stamp = current.updatedAt.add(const Duration(seconds: 1));
    }
    setting.write(file, settings, at: stamp);
    _writeLegacy(file, settings, stamp);
    return true;
  }

  static EffectiveGeneratorPresets? _readLegacy(KdbxFile file) {
    final meta = file.body.meta;
    // Not through keeVaultSettings when there is nothing stored: that would make up a new random id for nothing
    if (meta.customData[_legacyKey] == null) return null;
    final vault = meta.keeVaultSettings.vault;
    final prefs = vault?['prefs'];
    final updatedAt = vault?['updatedAt'];
    final presets = prefs is Map ? prefs['generatorPresets'] : null;
    final millis = updatedAt is Map ? updatedAt['generatorPresets'] : null;
    if (presets is! Map || millis is! num) return null;
    try {
      return (
        settings: PasswordGeneratorProfileSettings.fromMap(Map<String, dynamic>.from(presets)),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(millis.toInt(), isUtc: true),
      );
    } on Object {
      // Corrupt: ignored, so that a corrupt copy never hides the other place. The value is not logged.
      return null;
    }
  }

  static void _writeLegacy(KdbxFile file, PasswordGeneratorProfileSettings settings, DateTime stamp) {
    final meta = file.body.meta;
    final config = meta.keeVaultSettings;
    // Copies, so that the maps of the config that is being replaced are not changed
    final vault = <String, dynamic>{...?config.vault};
    final prefs = <String, dynamic>{if (vault['prefs'] is Map) ...Map<String, dynamic>.from(vault['prefs'] as Map)};
    final updatedAt = <String, dynamic>{
      if (vault['updatedAt'] is Map) ...Map<String, dynamic>.from(vault['updatedAt'] as Map),
    };
    prefs['generatorPresets'] = settings.toMap();
    updatedAt['generatorPresets'] = stamp.millisecondsSinceEpoch;
    vault['prefs'] = prefs;
    vault['updatedAt'] = updatedAt;
    meta.keeVaultSettings = config.copyWith(vault: vault);
  }
}
