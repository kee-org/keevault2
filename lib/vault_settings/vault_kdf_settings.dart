import 'package:keevault/argon2_params.dart';

/// Which key derivation function a vault file uses, as far as the vault settings are concerned
enum VaultKdfType {
  /// Argon2d, which Kee Vault creates by default and which the password security boost presets and custom values apply to
  argon2,

  /// The older AES-KDF of KDBX 3 files (and optionally KDBX 4). Shown read-only; the only change offered is switching
  /// to Argon2.
  aes,

  /// Anything else: Argon2id (KeePassXC's default), which Kee Vault opens and saves normally, keeping Argon2id (the
  /// settings screen only says that it cannot be changed there); or a header that could not be understood. Never
  /// changed by the settings screen.
  other,
}

/// What is wrong with a custom Argon2 value, see [CustomKdfLimits.validate]
enum CustomKdfIssue { iterations, memory, parallelism }

/// The limits of custom Argon2 parameters. They must stay within what every client can derive: the iOS credential
/// provider extension runs under a tight memory limit and the web Argon2 worker must be able to allocate the memory, so
/// the memory cap is the 75 MiB of the strongest preset (which existing vaults already use).
class CustomKdfLimits {
  CustomKdfLimits._();

  static const int mebibyte = 1024 * 1024;
  static const int minMemoryMiB = 1;
  static const int maxMemoryMiB = 75;
  static const int minMemoryBytes = minMemoryMiB * mebibyte;
  static const int maxMemoryBytes = maxMemoryMiB * mebibyte;
  static const int minIterations = 1;
  static const int maxIterations = 100;
  static const int minParallelism = 1;
  static const int maxParallelism = 8;

  /// The values that are outside the limits (inclusive at both ends). Empty means the combination is acceptable.
  /// [memoryBytes] is in bytes (the unit stored in the file); the UI edits MiB.
  static Set<CustomKdfIssue> validate({required int iterations, required int memoryBytes, required int parallelism}) =>
      {
        if (iterations < minIterations || iterations > maxIterations) CustomKdfIssue.iterations,
        if (memoryBytes < minMemoryBytes || memoryBytes > maxMemoryBytes) CustomKdfIssue.memory,
        if (parallelism < minParallelism || parallelism > maxParallelism) CustomKdfIssue.parallelism,
      };
}

/// The key derivation settings of a vault ("password security boost"). An immutable value; compare with ==.
///
/// For [VaultKdfType.argon2] it holds [iterations], [memoryBytes] and [parallelism], and [boostLevel] says which preset
/// those exactly match (null means a custom combination, see [isCustom]). For [VaultKdfType.aes] only [aesRounds] is
/// known. The derivation's salt and version are not part of the settings: a fresh salt is generated whenever the
/// settings are written.
class VaultKdfSettings {
  const VaultKdfSettings._({
    required this.type,
    this.iterations,
    this.memoryBytes,
    this.parallelism,
    this.aesRounds,
    this.boostLevel,
  });

  /// Argon2 with the given values. [boostLevel] is set if they exactly match a preset (as Kee Vault 1 detects it).
  factory VaultKdfSettings.argon2({required int iterations, required int memoryBytes, required int parallelism}) =>
      VaultKdfSettings._(
        type: VaultKdfType.argon2,
        iterations: iterations,
        memoryBytes: memoryBytes,
        parallelism: parallelism,
        boostLevel: Argon2BoostLevel.detect(iterations: iterations, memoryBytes: memoryBytes, parallelism: parallelism),
      );

  /// Argon2 with the parameters of a preset
  factory VaultKdfSettings.preset(Argon2BoostLevel level) {
    final params = level.params;
    return VaultKdfSettings._(
      type: VaultKdfType.argon2,
      iterations: params.iterations,
      memoryBytes: params.memory,
      parallelism: params.parallelism,
      boostLevel: level,
    );
  }

  /// Custom Argon2 values with the memory in MiB, as the UI edits it. Equivalent to [VaultKdfSettings.argon2] (so it
  /// reports a preset if the values happen to match one).
  factory VaultKdfSettings.customMiB({required int iterations, required int memoryMiB, required int parallelism}) =>
      VaultKdfSettings.argon2(
        iterations: iterations,
        memoryBytes: memoryMiB * CustomKdfLimits.mebibyte,
        parallelism: parallelism,
      );

  /// The AES-KDF with the given number of transform rounds (null if unknown)
  const VaultKdfSettings.aes({int? rounds}) : this._(type: VaultKdfType.aes, aesRounds: rounds);

  /// A key derivation function that is neither Argon2d nor AES-KDF
  const VaultKdfSettings.other() : this._(type: VaultKdfType.other);

  final VaultKdfType type;

  /// Argon2 only
  final int? iterations;

  /// Argon2 only, in bytes (the unit stored in the file)
  final int? memoryBytes;

  /// Argon2 only
  final int? parallelism;

  /// AES-KDF only
  final int? aesRounds;

  /// The preset these Argon2 values exactly match, or null (custom, or not Argon2)
  final Argon2BoostLevel? boostLevel;

  bool get isArgon2 => type == VaultKdfType.argon2;

  /// Argon2 values that match none of the presets
  bool get isCustom => isArgon2 && boostLevel == null;

  /// The memory in whole MiB (rounded down), for the custom editor. Null unless Argon2.
  int? get memoryMiB => memoryBytes == null ? null : memoryBytes! ~/ CustomKdfLimits.mebibyte;

  /// The problems with these values if they were chosen as a custom combination: empty for any preset and for values
  /// within the [CustomKdfLimits], and always empty for a non-Argon2 KDF (there is nothing to edit; it can only be
  /// replaced by Argon2, and is rejected by [VaultSettings.apply] if it differs from the file).
  Set<CustomKdfIssue> get customIssues => isArgon2
      ? CustomKdfLimits.validate(iterations: iterations!, memoryBytes: memoryBytes!, parallelism: parallelism!)
      : const {};

  /// Whether the UI should offer "Custom" as a choice. Pass whether the file's CURRENT key derivation is custom
  /// ([VaultKdfSettings.isCustom] of the initial settings) so that it can still be shown and kept, and the stage
  /// (`EnvironmentConfig.stage`): custom values are otherwise only offered on the dev and beta stages. It is a UI
  /// policy, not a validation rule: [CustomKdfLimits] always applies to custom values.
  static bool customBoostOffered({required bool currentIsCustom, required String stage}) =>
      currentIsCustom || stage == 'dev' || stage == 'beta';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VaultKdfSettings &&
          other.type == type &&
          other.iterations == iterations &&
          other.memoryBytes == memoryBytes &&
          other.parallelism == parallelism &&
          other.aesRounds == aesRounds;

  @override
  int get hashCode => Object.hash(type, iterations, memoryBytes, parallelism, aesRounds);

  @override
  String toString() =>
      'VaultKdfSettings($type, iterations: $iterations, memoryBytes: $memoryBytes, '
      'parallelism: $parallelism, aesRounds: $aesRounds, boostLevel: $boostLevel)';
}
