part of 'app_settings_cubit.dart';

@immutable
abstract class AppSettingsState {}

class AppSettingsBasic extends AppSettingsState {
  final ThemeMode themeMode;
  final bool introShownVaultSummary;
  final InAppMessage iamEmailSignup;
  final InAppMessage iamMakeMoreChangesOrSave;
  final InAppMessage iamSavingVault;
  final InAppMessage iamAutofillDisabled;

  /// Web only (spec 8.4): when a free vault was last exported, whether it has changed since, when it first changed after
  /// that, and when a "remind me tomorrow" snooze ends.
  final DateTime? freeVaultLastExportedAt;
  final bool freeVaultModifiedSinceExport;
  final DateTime? freeVaultFirstUnexportedChangeAt;
  final DateTime? freeVaultRemindAfter;

  /// Web only: whether the browser agreed to keep this site's storage (null until known, or where not applicable)
  final bool? webStoragePersistent;

  AppSettingsBasic(
    this.themeMode,
    this.introShownVaultSummary,
    this.iamEmailSignup,
    this.iamMakeMoreChangesOrSave,
    this.iamSavingVault,
    this.iamAutofillDisabled, {
    this.freeVaultLastExportedAt,
    this.freeVaultModifiedSinceExport = false,
    this.freeVaultFirstUnexportedChangeAt,
    this.freeVaultRemindAfter,
    this.webStoragePersistent,
  });

  AppSettingsBasic copyWith({
    ThemeMode? themeMode,
    bool? introShownVaultSummary,
    InAppMessage? iamEmailSignup,
    InAppMessage? iamMakeMoreChangesOrSave,
    InAppMessage? iamSavingVault,
    InAppMessage? iamAutofillDisabled,
    DateTime? Function()? freeVaultLastExportedAt,
    bool? freeVaultModifiedSinceExport,
    DateTime? Function()? freeVaultFirstUnexportedChangeAt,
    DateTime? Function()? freeVaultRemindAfter,
    bool? webStoragePersistent,
  }) {
    return AppSettingsBasic(
      themeMode ?? this.themeMode,
      introShownVaultSummary ?? this.introShownVaultSummary,
      iamEmailSignup ?? this.iamEmailSignup,
      iamMakeMoreChangesOrSave ?? this.iamMakeMoreChangesOrSave,
      iamSavingVault ?? this.iamSavingVault,
      iamAutofillDisabled ?? this.iamAutofillDisabled,
      // The date fields take a function so that null can be set explicitly
      freeVaultLastExportedAt: freeVaultLastExportedAt != null
          ? freeVaultLastExportedAt()
          : this.freeVaultLastExportedAt,
      freeVaultModifiedSinceExport: freeVaultModifiedSinceExport ?? this.freeVaultModifiedSinceExport,
      freeVaultFirstUnexportedChangeAt: freeVaultFirstUnexportedChangeAt != null
          ? freeVaultFirstUnexportedChangeAt()
          : this.freeVaultFirstUnexportedChangeAt,
      freeVaultRemindAfter: freeVaultRemindAfter != null ? freeVaultRemindAfter() : this.freeVaultRemindAfter,
      webStoragePersistent: webStoragePersistent ?? this.webStoragePersistent,
    );
  }

  InAppMessage iamFromName(String iamName) {
    switch (iamName) {
      case 'iamEmailSignup':
        {
          return iamEmailSignup;
        }
      case 'iamMakeMoreChangesOrSave':
        {
          return iamMakeMoreChangesOrSave;
        }
      case 'iamSavingVault':
        {
          return iamSavingVault;
        }
      case 'iamAutofillDisabled':
        {
          return iamAutofillDisabled;
        }
    }
    throw Exception('Unknown iam name: $iamName');
  }
}
