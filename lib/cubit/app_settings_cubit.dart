import 'package:bloc/bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';

import '../model/in_app_message.dart';
import '../web/free_vault_backup.dart';

part 'app_settings_state.dart';

class AppSettingsCubit extends Cubit<AppSettingsState> {
  AppSettingsCubit()
    : super(
        AppSettingsBasic(
          getThemeMode(Settings.getValue<String>('theme') ?? 'sys'),
          Settings.getValue<bool>('introShownVaultSummary') ?? false,
          InAppMessage.fromAppSetting('iamEmailSignup'),
          InAppMessage.fromAppSetting('iamMakeMoreChangesOrSave'),
          InAppMessage.fromAppSetting('iamSavingVault'),
          InAppMessage.fromAppSetting('iamAutofillDisabled'),
          freeVaultLastExportedAt: _readTime('freeVaultLastExportedAt'),
          freeVaultModifiedSinceExport: Settings.getValue<bool>('freeVaultModifiedSinceExport') ?? false,
          freeVaultFirstUnexportedChangeAt: _readTime('freeVaultFirstUnexportedChangeAt'),
          freeVaultRemindAfter: _readTime('freeVaultRemindAfter'),
          webStoragePersistent: Settings.getValue<bool>('webStoragePersistent'),
        ),
      );

  static DateTime? _readTime(String key) {
    final text = Settings.getValue<String>(key);
    return text == null ? null : DateTime.tryParse(text);
  }

  Future<void> _writeTime(String key, DateTime? value) async {
    // An empty string stands for "not set": the settings store has no way to remove a key
    await Settings.setValue(key, value == null ? '' : value.toUtc().toIso8601String());
  }

  static ThemeMode getThemeMode(String brightness) {
    if (brightness == 'lt') return ThemeMode.light;
    if (brightness == 'dk') return ThemeMode.dark;
    return ThemeMode.system;
  }

  void changeTheme(String brightness) {
    emit((state as AppSettingsBasic).copyWith(themeMode: getThemeMode(brightness)));
  }

  Future<void> completeIntroShownVaultSummary() async {
    await Settings.setValue('introShownVaultSummary', true);
    emit((state as AppSettingsBasic).copyWith(introShownVaultSummary: true));
  }

  Future<void> iamEmailSignupSuppressUntil(DateTime suppressUntil) async {
    final asbState = state as AppSettingsBasic;
    final newMessageState = asbState.iamEmailSignup.copyWith(suppressUntilTime: suppressUntil);
    await Settings.setValue('iamEmailSignup', newMessageState.toJson());
    emit((state as AppSettingsBasic).copyWith(iamEmailSignup: newMessageState));
  }

  Future<void> iamMakeMoreChangesOrSaveSuppressUntil(DateTime suppressUntil) async {
    final asbState = state as AppSettingsBasic;
    final newMessageState = asbState.iamMakeMoreChangesOrSave.copyWith(suppressUntilTime: suppressUntil);
    await Settings.setValue('iamMakeMoreChangesOrSave', newMessageState.toJson());
    emit((state as AppSettingsBasic).copyWith(iamMakeMoreChangesOrSave: newMessageState));
  }

  Future<void> iamSavingVaultSuppressUntil(DateTime suppressUntil) async {
    final asbState = state as AppSettingsBasic;
    final newMessageState = asbState.iamSavingVault.copyWith(suppressUntilTime: suppressUntil);
    await Settings.setValue('iamSavingVault', newMessageState.toJson());
    emit((state as AppSettingsBasic).copyWith(iamSavingVault: newMessageState));
  }

  Future<void> iamAutofillDisabledSuppressUntil(DateTime suppressUntil) async {
    final asbState = state as AppSettingsBasic;
    final newMessageState = asbState.iamAutofillDisabled.copyWith(suppressUntilTime: suppressUntil);
    await Settings.setValue('iamAutofillDisabled', newMessageState.toJson());
    emit((state as AppSettingsBasic).copyWith(iamAutofillDisabled: newMessageState));
  }

  Future<void> iamDisplayed(String iamName) async {
    switch (iamName) {
      case 'iamEmailSignup':
        await _iamEmailSignupDisplayed();
        break;
      case 'iamMakeMoreChangesOrSave':
        await _iamMakeMoreChangesOrSaveDisplayed();
        break;
      case 'iamSavingVault':
        await _iamSavingVaultDisplayed();
        break;
      case 'iamAutofillDisabled':
        await _iamAutofillDisabledDisplayed();
        break;
    }
  }

  Future<void> _iamEmailSignupDisplayed() async {
    final asbState = state as AppSettingsBasic;
    final newMessageState = asbState.iamEmailSignup.copyWith(lastDisplayed: DateTime.now().toUtc());
    await Settings.setValue('iamEmailSignup', newMessageState.toJson());
    emit((state as AppSettingsBasic).copyWith(iamEmailSignup: newMessageState));
  }

  Future<void> _iamMakeMoreChangesOrSaveDisplayed() async {
    final asbState = state as AppSettingsBasic;
    final newMessageState = asbState.iamMakeMoreChangesOrSave.copyWith(lastDisplayed: DateTime.now().toUtc());
    await Settings.setValue('iamMakeMoreChangesOrSave', newMessageState.toJson());
    emit((state as AppSettingsBasic).copyWith(iamMakeMoreChangesOrSave: newMessageState));
  }

  Future<void> _iamSavingVaultDisplayed() async {
    final asbState = state as AppSettingsBasic;
    final newMessageState = asbState.iamSavingVault.copyWith(lastDisplayed: DateTime.now().toUtc());
    await Settings.setValue('iamSavingVault', newMessageState.toJson());
    emit((state as AppSettingsBasic).copyWith(iamSavingVault: newMessageState));
  }

  Future<void> _iamAutofillDisabledDisplayed() async {
    final asbState = state as AppSettingsBasic;
    final newMessageState = asbState.iamAutofillDisabled.copyWith(lastDisplayed: DateTime.now().toUtc());
    await Settings.setValue('iamAutofillDisabled', newMessageState.toJson());
    emit((state as AppSettingsBasic).copyWith(iamAutofillDisabled: newMessageState));
  }

  // ---- Free vault backups on the web (spec 8.4). See FreeVaultBackupPolicy for when a reminder is due. ----

  /// The free vault was saved: from now on it differs from the last export
  Future<void> freeVaultModified({DateTime? now}) async {
    final asbState = state as AppSettingsBasic;
    if (asbState.freeVaultModifiedSinceExport) return;
    final time = (now ?? DateTime.now()).toUtc();
    await Settings.setValue('freeVaultModifiedSinceExport', true);
    await _writeTime('freeVaultFirstUnexportedChangeAt', time);
    emit(asbState.copyWith(freeVaultModifiedSinceExport: true, freeVaultFirstUnexportedChangeAt: () => time));
  }

  /// The user exported the free vault
  Future<void> freeVaultExported({DateTime? now}) async {
    final asbState = state as AppSettingsBasic;
    final time = (now ?? DateTime.now()).toUtc();
    await _writeTime('freeVaultLastExportedAt', time);
    await Settings.setValue('freeVaultModifiedSinceExport', false);
    await _writeTime('freeVaultFirstUnexportedChangeAt', null);
    await _writeTime('freeVaultRemindAfter', null);
    emit(
      asbState.copyWith(
        freeVaultLastExportedAt: () => time,
        freeVaultModifiedSinceExport: false,
        freeVaultFirstUnexportedChangeAt: () => null,
        freeVaultRemindAfter: () => null,
      ),
    );
  }

  Future<void> freeVaultRemindTomorrow({DateTime? now}) async {
    final asbState = state as AppSettingsBasic;
    final until = (now ?? DateTime.now()).toUtc().add(FreeVaultBackupPolicy.snooze);
    await _writeTime('freeVaultRemindAfter', until);
    emit(asbState.copyWith(freeVaultRemindAfter: () => until));
  }

  Future<void> recordWebStoragePersistence(bool persistent) async {
    final asbState = state as AppSettingsBasic;
    if (asbState.webStoragePersistent == persistent) return;
    await Settings.setValue('webStoragePersistent', persistent);
    emit(asbState.copyWith(webStoragePersistent: persistent));
  }
}
