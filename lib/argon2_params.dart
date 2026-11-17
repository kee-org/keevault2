class Argon2Params {
  final int iterations;
  final int memory;
  final int version;
  final int parallelism;
  final int saltLength;
  final Argon2StrengthCategory strength;
  Argon2Params({
    required this.iterations,
    required this.memory,
    required this.version,
    required this.parallelism,
    required this.saltLength,
    required this.strength,
  });

  factory Argon2Params.forStrength(Argon2StrengthCategory strength) {
    const saltLength = 32;
    const version = 0x13;
    const parallelism = 4;
    if (strength == Argon2StrengthCategory.veryHigh) {
      return Argon2Params(
        iterations: 1,
        memory: 3 * 1024 * 1024,
        version: version,
        parallelism: parallelism,
        saltLength: saltLength,
        strength: Argon2StrengthCategory.veryHigh,
      );
    }
    if (strength == Argon2StrengthCategory.high) {
      return Argon2Params(
        iterations: 1,
        memory: 10 * 1024 * 1024,
        version: version,
        parallelism: parallelism,
        saltLength: saltLength,
        strength: Argon2StrengthCategory.high,
      );
    }
    if (strength == Argon2StrengthCategory.medium) {
      return Argon2Params(
        iterations: 1,
        memory: 25 * 1024 * 1024,
        version: version,
        parallelism: parallelism,
        saltLength: saltLength,
        strength: Argon2StrengthCategory.medium,
      );
    }
    if (strength == Argon2StrengthCategory.low) {
      return Argon2Params(
        iterations: 1,
        memory: 50 * 1024 * 1024,
        version: version,
        parallelism: parallelism,
        saltLength: saltLength,
        strength: Argon2StrengthCategory.low,
      );
    }
    return Argon2Params(
      iterations: 2,
      memory: 75 * 1024 * 1024,
      version: version,
      parallelism: parallelism,
      saltLength: saltLength,
      strength: Argon2StrengthCategory.veryLow,
    );
  }

  Argon2Params copyWith({
    int? iterations,
    int? memory,
    int? version,
    int? parallelism,
    int? saltLength,
    Argon2StrengthCategory? strength,
  }) {
    return Argon2Params(
      iterations: iterations ?? this.iterations,
      memory: memory ?? this.memory,
      version: version ?? this.version,
      parallelism: parallelism ?? this.parallelism,
      saltLength: saltLength ?? this.saltLength,
      strength: strength ?? this.strength,
    );
  }

  @override
  String toString() {
    return 'Argon2Params(iterations: $iterations, memory: $memory, version: $version, parallelism: $parallelism, saltLength: $saltLength, strength: $strength)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is Argon2Params &&
        other.iterations == iterations &&
        other.memory == memory &&
        other.version == version &&
        other.parallelism == parallelism &&
        other.saltLength == saltLength &&
        other.strength == strength;
  }

  @override
  int get hashCode {
    return iterations.hashCode ^
        memory.hashCode ^
        version.hashCode ^
        parallelism.hashCode ^
        saltLength.hashCode ^
        strength.hashCode;
  }
}

enum Argon2StrengthCategory { veryLow, low, medium, high, veryHigh }

/// How much extra protection the Argon2 key derivation gives the vault's master password, as the user sees it on the
/// vault settings screen (Kee Vault 1's "Password Security Boost").
///
/// This is the INVERSE of [Argon2StrengthCategory], which describes how strong the *password* is: a strong password
/// needs little boost, so [Argon2StrengthCategory.veryHigh] password strength gets [veryLow] boost (cheap derivation)
/// and [Argon2StrengthCategory.veryLow] password strength gets [veryHigh] boost (2 iterations, 75 MiB). Convert only
/// through [strength] / [fromStrength] so the inversion lives in one place.
///
/// | boost    | iterations | memory | parallelism | password strength it was made for |
/// |----------|-----------:|-------:|------------:|-----------------------------------|
/// | veryHigh |          2 | 75 MiB |           4 | veryLow                           |
/// | high     |          1 | 50 MiB |           4 | low                               |
/// | medium   |          1 | 25 MiB |           4 | medium                            |
/// | low      |          1 | 10 MiB |           4 | high                              |
/// | veryLow  |          1 |  3 MiB |           4 | veryHigh                          |
enum Argon2BoostLevel {
  veryHigh(Argon2StrengthCategory.veryLow),
  high(Argon2StrengthCategory.low),
  medium(Argon2StrengthCategory.medium),
  low(Argon2StrengthCategory.high),
  veryLow(Argon2StrengthCategory.veryHigh);

  const Argon2BoostLevel(this.strength);

  /// The password strength category whose parameters this boost level uses
  final Argon2StrengthCategory strength;

  /// The boost level that uses the parameters made for a password of the given [strength]
  static Argon2BoostLevel fromStrength(Argon2StrengthCategory strength) =>
      values.singleWhere((level) => level.strength == strength);

  /// The Argon2 parameters (including the fixed version and salt length) of this level
  Argon2Params get params => Argon2Params.forStrength(strength);

  /// The level whose iterations, memory (bytes) and parallelism all match exactly (as Kee Vault 1's
  /// `getArgon2StrengthMode` does), or null if the values are a custom combination.
  static Argon2BoostLevel? detect({required int iterations, required int memoryBytes, required int parallelism}) {
    for (final level in values) {
      final p = level.params;
      if (p.iterations == iterations && p.memory == memoryBytes && p.parallelism == parallelism) return level;
    }
    return null;
  }
}
