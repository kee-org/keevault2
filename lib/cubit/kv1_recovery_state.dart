part of 'kv1_recovery_cubit.dart';

@immutable
abstract class Kv1RecoveryState {
  const Kv1RecoveryState();
}

/// Nothing to recover, or nothing needs the user right now.
class Kv1RecoveryIdle extends Kv1RecoveryState {
  const Kv1RecoveryIdle();
}

/// A file with changes from Kee Vault 1 is being merged into the vault.
class Kv1RecoveryInProgress extends Kv1RecoveryState {
  const Kv1RecoveryInProgress();
}

/// Changes were recovered and merged into the vault. [fileCount] is how many Kee Vault 1 files were merged.
class Kv1RecoveryCompleted extends Kv1RecoveryState {
  const Kv1RecoveryCompleted(this.fileCount);
  final int fileCount;
}

/// The vault password does not open the file (it has been changed since), so the old one is needed.
class Kv1RecoveryPasswordRequired extends Kv1RecoveryState {
  const Kv1RecoveryPasswordRequired({this.lastAttemptFailed = false});

  /// The user has already entered a password that did not work.
  final bool lastAttemptFailed;
}

/// The file cannot be merged (it is damaged, is not a copy of this vault, or merging failed unexpectedly), so the last
/// resort is to download it.
class Kv1RecoveryUnmergeable extends Kv1RecoveryState {
  const Kv1RecoveryUnmergeable();
}
