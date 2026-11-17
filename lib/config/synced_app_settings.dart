import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/model/password_generator_profile.dart';
import 'package:keevault/vault_settings/vault_generator_presets.dart';

/// The app settings that are stored in the vault so that they are the same on every device. See
/// [VaultGeneratorPresets] for where and how.
///
/// The password generator presets are kept in the vault, which is the source of truth. The device's own copy (the
/// `generatorPresets` setting) is a cache of them, so that the generator also works while no vault is open. Nothing
/// here is run by saving a vault.
class SyncedAppSettings {
  /// Makes the device's presets (the cache, and [cubit]) match what the open [file] holds. Call it whenever the
  /// vault's content may have changed: after opening it, and after merging changes from the remote vault or from the
  /// autofill service.
  ///
  /// Two situations need the other direction, and write the device's presets into [file] (in memory, not saved: the
  /// next save, which the caller may trigger, stores them) when [mayWrite] is true:
  ///
  /// * the vault has no presets in either place and the device has changed ones, so that they start to sync (done once:
  ///   after that the vault has presets);
  /// * the user changed the presets (see [GeneratorProfilesCubit.localEditKey]) after the time of the vault's presets
  ///   and the change did not reach a vault, because none was open or it was busy. The record of the change is kept
  ///   until a later call finds the vault's presets are at least as new, so that a change that is not saved before the
  ///   app closes is stored again.
  ///
  /// Returns whether [file] was changed.
  static Future<bool> adoptGeneratorPresets(GeneratorProfilesCubit cubit, KdbxFile file, {bool mayWrite = true}) async {
    final vaultPresets = VaultGeneratorPresets.effective(file);
    final localEditAt = Settings.getValue<int>(GeneratorProfilesCubit.localEditKey) ?? 0;
    final local = PasswordGeneratorProfileSettings.fromStorage();

    if (vaultPresets == null) {
      if (!mayWrite || local == _defaultSettings) return false;
      l.i('The vault has no password generator presets so the ones on this device are stored in it.');
      return VaultGeneratorPresets.write(file, local);
    }
    if (localEditAt > vaultPresets.updatedAt.millisecondsSinceEpoch && local != vaultPresets.settings) {
      if (!mayWrite) return false;
      l.i('Storing a change to the password generator presets that was made before it could reach the vault.');
      return VaultGeneratorPresets.write(file, local);
    }

    PasswordGeneratorProfileSettings settings;
    try {
      settings = repairIfRequired(cubit, vaultPresets.settings);
    } on Exception {
      l.w('The password generator presets of the vault could not be used and will be ignored.');
      return false;
    }
    if (settings != local) {
      await _cache(settings);
      cubit.reloadFromSettings(settings);
    } else if (localEditAt > 0) {
      await Settings.setValue(GeneratorProfilesCubit.localEditKey, 0);
    }
    return false;
  }

  static Future<void> _cache(PasswordGeneratorProfileSettings settings) async {
    await Settings.setValue('generatorPresets', settings.toJson());
    await Settings.setValue(GeneratorProfilesCubit.localEditKey, 0);
  }

  static final _defaultSettings = PasswordGeneratorProfileSettings([], [], 'High');

  // We generally expect the persisted data to be correct but if we find bugs in future, or
  // for the known situation where a user of the PWA can set a disabled profile to be
  // the default, we can make rare fixups to the incoming data here.
  static PasswordGeneratorProfileSettings repairIfRequired(
    GeneratorProfilesCubit cubit,
    PasswordGeneratorProfileSettings settings,
  ) {
    if (settings.disabled.contains(settings.defaultProfileName)) {
      final newDefaultName = cubit.determineNewDefaultProfileName(
        settings.defaultProfileName,
        settings.disabled,
        settings.user,
      );
      return settings.copyWith(defaultProfileName: newDefaultName);
    }
    return settings;
  }
}
