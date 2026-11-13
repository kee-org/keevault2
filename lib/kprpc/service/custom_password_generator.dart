/// Generates a password for a validated client profile (the port of KeePassRPC's `CustomPasswordGenerator.cs`).
///
/// KeePass's pattern generator is not available here, so this does the equivalent directly. KeePassRPC builds one
/// pattern element for each required set and one for the remaining characters, then lets KeePass permute the result.
/// The distribution is the same in kind: one uniform choice per element, then a uniform permutation of the whole
/// password. The output is not byte-identical to KeePass's, and could not be, since the random sources differ.
///
/// Plain Dart with no `dart:io` and no Flutter. The only randomness is [Random.secure] unless a test injects its own
/// index function. No exception message contains the password, the pattern or the allowed characters.
library;

import 'dart:math';

import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/custom_password_profile.dart';

/// Generates passwords that satisfy a [PreparedPasswordProfile] (C# `CustomPasswordGenerator`).
abstract final class CustomPasswordGenerator {
  /// How many times a candidate is generated before the last one is repaired.
  static const int maxAttempts = 200;

  /// How many times the repair is attempted, each time from the same candidate with new random choices.
  static const int maxRepairRounds = 20;

  static final Random _secure = Random.secure();

  /// A uniformly distributed index in `[0, count)` from the platform's cryptographically secure random source.
  /// [Random.nextInt] is uniform for any bound up to 2^32, so there is no rejection loop here.
  static int secureRandomIndex(int count) {
    if (count < 1) throw RangeError.value(count, 'count', 'must be at least 1');
    return _secure.nextInt(count);
  }

  /// Generates a password satisfying [profile]. Throws [KprpcMethodException] (type name `InvalidOperationException`)
  /// if no valid password was produced within the bounded number of attempts. The message never contains the password.
  ///
  /// [randomIndex] defaults to [secureRandomIndex]. Tests pass a deterministic function.
  static String generate(PreparedPasswordProfile profile, {KprpcRandomIndex? randomIndex}) {
    final random = randomIndex ?? secureRandomIndex;
    String? candidate;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final generated = _candidate(_shuffledCopy(profile.requiredCharSets, random), profile, random);
      if (generated == null) continue; // only possible with noRepeatingCharacters: the choices ran into each other

      candidate = generated;
      if (CustomPasswordProfile.satisfiesMaxConsecutive(generated, profile.maxConsecutiveRepeats)) {
        return _verified(generated, profile);
      }
    }

    // The candidate met every rule except possibly the run limit. Repair the last one. The message for no candidate at
    // all is C#'s with this app's name in place of KeePass, which is not what generated the password here.
    if (candidate == null) {
      throw _invalidOperation('Kee Vault could not generate a password for the requested profile.');
    }

    for (var round = 0; round < maxRepairRounds; round++) {
      final units = candidate.codeUnits.toList();
      if (CustomPasswordProfile.repairRuns(units, profile, random)) {
        return _verified(String.fromCharCodes(units), profile);
      }
    }

    throw _invalidOperation('Could not generate a password that satisfies the requested profile.');
  }

  static KprpcMethodException _invalidOperation(String message) {
    return KprpcMethodException(message, typeName: 'InvalidOperationException');
  }

  /// A copy of [items] in a uniformly random order (Fisher-Yates).
  static List<T> _shuffledCopy<T>(List<T> items, KprpcRandomIndex random) {
    final copy = List<T>.of(items);
    _shuffle(copy, random);
    return copy;
  }

  static void _shuffle<T>(List<T> items, KprpcRandomIndex random) {
    for (var i = items.length - 1; i > 0; i--) {
      final j = random(i + 1);
      final tmp = items[i];
      items[i] = items[j];
      items[j] = tmp;
    }
  }

  /// One candidate: one character from each required set (in the order given), then the remaining characters from the
  /// allowed ones, then a uniform permutation, so the required characters are not at fixed positions. With
  /// noRepeatingCharacters every choice is made without replacement across the whole candidate. Returns null if a
  /// required set has no unused character left for this ordering, as KeePass reports `TooFewCharacters`.
  static String? _candidate(
    List<String> orderedRequiredSets,
    PreparedPasswordProfile profile,
    KprpcRandomIndex random,
  ) {
    final noRepeats = profile.noRepeatingCharacters;
    final used = <int>{};
    final chosen = <int>[];

    for (final set in orderedRequiredSets) {
      final units = set.codeUnits;
      final choices = noRepeats
          ? [
              for (final unit in units)
                if (!used.contains(unit)) unit,
            ]
          : units;
      if (choices.isEmpty) return null;

      final pick = choices[random(choices.length)];
      chosen.add(pick);
      if (noRepeats) used.add(pick);
    }

    final remaining = profile.length - chosen.length;
    if (remaining > 0) {
      if (noRepeats) {
        // Draw without replacement: swap each pick to the end of the pool and drop it.
        final pool = [
          for (final unit in profile.allowedChars.codeUnits)
            if (!used.contains(unit)) unit,
        ];
        if (pool.length < remaining) return null;
        for (var i = 0; i < remaining; i++) {
          final index = random(pool.length);
          chosen.add(pool[index]);
          pool[index] = pool.last;
          pool.removeLast();
        }
      } else {
        final allowed = profile.allowedChars.codeUnits;
        for (var i = 0; i < remaining; i++) {
          chosen.add(allowed[random(allowed.length)]);
        }
      }
    }

    _shuffle(chosen, random);
    return String.fromCharCodes(chosen);
  }

  static String _verified(String password, PreparedPasswordProfile profile) {
    if (!CustomPasswordProfile.isValidResult(password, profile)) {
      throw _invalidOperation('Generated password did not satisfy the requested profile.');
    }
    return password;
  }
}
