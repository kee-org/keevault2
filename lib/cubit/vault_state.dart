part of 'vault_cubit.dart';

@immutable
abstract class VaultState {
  const VaultState();
}

class VaultInitial extends VaultState {
  const VaultInitial();
}

class VaultDownloading extends VaultState {
  const VaultDownloading();
}

class VaultDownloadCredentialsRequired extends VaultState {
  final String reason;
  final bool causedByInteraction;
  const VaultDownloadCredentialsRequired(this.reason, this.causedByInteraction);
}

// Refresh can only be started when state is Loaded
class VaultRefreshing extends VaultLoaded {
  const VaultRefreshing(super.vault);
}

class VaultUpdatingLocalFromRemote extends VaultRefreshing {
  const VaultUpdatingLocalFromRemote(super.vault);
}

class VaultUpdatingLocalFromAutofill extends VaultRefreshing {
  const VaultUpdatingLocalFromAutofill(super.vault);
}

/// Synchronising with the Kee Vault service needs the user's password again: the session expired, or the password was
/// changed on another device. The vault stays open and can be used and changed as usual: changes are saved on this
/// device and marked for upload. A banner offers to enter the password (SyncCredentialsBanner), and the vault locks
/// when it is idle as at any other time.
sealed class VaultSyncCredentialsRequired extends VaultLoaded {
  final bool causedByInteraction;
  final PasswordMismatchRecoverySituation recovery;
  const VaultSyncCredentialsRequired(super.vault, this.causedByInteraction, this.recovery);
}

/// A refresh (fetching changes from the server) needs the password
class VaultRefreshCredentialsRequired extends VaultSyncCredentialsRequired {
  final String reason;
  const VaultRefreshCredentialsRequired(LocalVaultFile vault, this.reason, bool causedByInteraction, PasswordMismatchRecoverySituation recovery)
    : super(vault, causedByInteraction, recovery);
}

class VaultCreating extends VaultState {
  const VaultCreating();
}

class VaultOpening extends VaultState {
  const VaultOpening();
}

class VaultImporting extends VaultOpening {
  const VaultImporting();
}

class VaultLocalFileCredentialsRequired extends VaultState {
  final String reason;
  final bool causedByInteraction;
  final QUStatus quStatus;
  const VaultLocalFileCredentialsRequired(this.reason, this.causedByInteraction, {this.quStatus = QUStatus.unknown});
}

class VaultRemoteFileCredentialsRequired extends VaultState {
  final LocalVaultFile vaultLocal;
  final bool causedByInteraction;
  const VaultRemoteFileCredentialsRequired(this.vaultLocal, this.causedByInteraction);
}

class VaultImportingCredentialsRequired extends VaultState {
  final LocalVaultFile destination;
  final LockedVaultFile source;
  final bool causedByInteraction;
  final bool manual;
  const VaultImportingCredentialsRequired(this.destination, this.source, this.causedByInteraction, this.manual);
}

class VaultImported extends VaultState {
  final LocalVaultFile vault;
  final bool manual;

  /// True when the data came from an unprotected export file of another app, so the
  /// completion screen reminds the user to delete that file.
  final bool fromPlaintext;

  const VaultImported(this.vault, this.manual, {this.fromPlaintext = false});
}

class VaultLoaded extends VaultState {
  final LocalVaultFile vault;
  const VaultLoaded(this.vault);
}

class VaultError extends VaultState {
  final String message;
  const VaultError(this.message);
}

class VaultBackgroundError extends VaultLoaded {
  final String message;
  final bool toast;

  /// Whether the user can try again ([VaultCubit.retrySync]), which the message then offers
  final bool retryable;
  const VaultBackgroundError(super.vault, this.message, this.toast, {this.retryable = false});
}

class VaultSaving extends VaultLoaded {
  final bool locally;
  final bool remotely;
  const VaultSaving(super.vault, this.locally, this.remotely);
}

class VaultReconcilingUpload extends VaultSaving {
  const VaultReconcilingUpload(super.vault, super.locally, super.remotely);
}

/// An upload needs the password. What is to be uploaded has been saved on this device and marked for upload.
class VaultUploadCredentialsRequired extends VaultSyncCredentialsRequired {
  const VaultUploadCredentialsRequired(super.vault, super.causedByInteraction, super.recovery);
}

class VaultChangingPassword extends VaultLoaded {
  final String? error;
  const VaultChangingPassword(super.vault, this.error);
}
