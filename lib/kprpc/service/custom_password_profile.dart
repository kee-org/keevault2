/// Validation and rule checks for the password profile that the Kee extension sends to `GeneratePasswordFromProfile`
/// or `GeneratePasswordFromProfileWithoutBackup` (the port of KeePassRPC's `CustomPasswordProfile.cs` and
/// `CustomPasswordProfileDto.cs`).
///
/// Plain Dart with no `dart:io` and no Flutter, so it also runs on the web. Like the C# it works on UTF-16 code units
/// (C# `char`), not on runes: "Basic Multilingual Plane only" means that no surrogate code unit (0xD800 to 0xDFFF) is
/// accepted, and a control character is a code unit below 0x20. The generator is in `custom_password_generator.dart`.
///
/// Error messages never contain a password. Validation errors are thrown as [KprpcMethodException] with the type name
/// `ArgumentException`, as Jayrock reports the .NET exception type.
library;

import 'package:keevault/kprpc/dto/json_support.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';

/// The profile as the client sends it (C# `CustomPasswordProfileDto`). A JSON object with these members, in any case:
/// `{"length": 16, "allowedChars": "...", "requiredCharSets": ["...", "..."], "maxConsecutiveRepeats": 2,
/// "excludeLookAlike": false, "noRepeatingCharacters": false}`.
///
/// A member that is missing (or JSON null) takes the value that Jayrock leaves in the C# field: 0, null or false.
class CustomPasswordProfileDto {
  const CustomPasswordProfileDto({
    this.length = 0,
    this.allowedChars,
    this.requiredCharSets,
    this.maxConsecutiveRepeats = 0,
    this.excludeLookAlike = false,
    this.noRepeatingCharacters = false,
  });

  /// Reads the profile from a JSON object. Throws [FormatException] for a member of the wrong type. The message names
  /// the member and never the value.
  factory CustomPasswordProfileDto.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader(_typeName, json);
    return CustomPasswordProfileDto(
      length: _int32(reader, 'length') ?? 0,
      allowedChars: reader.string('allowedChars'),
      requiredCharSets: _requiredCharSets(json),
      maxConsecutiveRepeats: _int32(reader, 'maxConsecutiveRepeats') ?? 0,
      excludeLookAlike: reader.boolean('excludeLookAlike') ?? false,
      noRepeatingCharacters: reader.boolean('noRepeatingCharacters') ?? false,
    );
  }

  static const String _typeName = 'CustomPasswordProfileDto';

  /// The exact number of characters of the password. Must be between 1 and 256 inclusive.
  final int length;

  /// The characters the password may contain. Mandatory and non-empty, with no surrogate code unit and no control
  /// character.
  final String? allowedChars;

  /// Each entry is a set of characters of which at least one must appear in the password. Characters that are not in
  /// [allowedChars] are ignored. An entry may be null (a JSON null in the array), which is an error, as in C#.
  final List<String?>? requiredCharSets;

  /// The longest run of identical consecutive characters. 0 means no limit.
  final int maxConsecutiveRepeats;

  /// Whether the look-alike characters (`O0Il1|`) must not be used.
  final bool excludeLookAlike;

  /// Whether no character may appear more than once.
  final bool noRepeatingCharacters;

  /// An integer that fits a C# `int`, which is what Jayrock imports into the field.
  static int? _int32(KprpcJsonReader reader, String name) {
    final value = reader.integer(name);
    if (value != null && (value < -2147483648 || value > 2147483647)) {
      throw FormatException('$_typeName.$name must be a 32-bit integer');
    }
    return value;
  }

  /// The array of sets. `KprpcJsonReader.stringList` rejects a null entry, but Jayrock keeps it as a null string and
  /// `CustomPasswordProfile.Prepare` reports it, so the entries are read here. Member names match case-insensitively
  /// and the first non-null one wins, as in the reader.
  static List<String?>? _requiredCharSets(Map<String, dynamic> json) {
    for (final entry in json.entries) {
      if (entry.key.toLowerCase() != 'requiredcharsets' || entry.value == null) continue;
      final value = entry.value;
      if (value is! List) throw const FormatException('$_typeName.requiredCharSets must be an array of strings');
      final sets = <String?>[];
      for (final item in value) {
        if (item != null && item is! String) {
          throw const FormatException('$_typeName.requiredCharSets must be an array of strings');
        }
        sets.add(item as String?);
      }
      return sets;
    }
    return null;
  }
}

/// A validated profile (C# `CustomPasswordProfile.Prepared`). The allowed characters and the required sets are
/// normalised: duplicates removed, look-alike characters removed when requested, and every required set intersected
/// with the allowed characters.
class PreparedPasswordProfile {
  const PreparedPasswordProfile({
    required this.length,
    required this.allowedChars,
    this.requiredCharSets = const [],
    this.maxConsecutiveRepeats = 0,
    this.excludeLookAlike = false,
    this.noRepeatingCharacters = false,
  });

  final int length;
  final String allowedChars;
  final List<String> requiredCharSets;
  final int maxConsecutiveRepeats;
  final bool excludeLookAlike;
  final bool noRepeatingCharacters;
}

/// A function that returns a uniformly distributed index in `[0, count)`.
typedef KprpcRandomIndex = int Function(int count);

/// The rules of a client-supplied password profile (C# `CustomPasswordProfile`).
abstract final class CustomPasswordProfile {
  /// The shortest password a profile may ask for.
  static const int minLength = 1;

  /// The longest password a profile may ask for.
  static const int maxLength = 256;

  /// KeePassLib's `PwCharSet.LookAlike`: the characters KeePass removes when ExcludeLookAlike is set.
  static const String lookAlikeChars = 'O0Il1|';

  /// Validates a client profile and returns its normalised form. Throws [KprpcMethodException] (type name
  /// `ArgumentException`) with a message describing the first rule that is broken. The messages never include the
  /// characters of a password.
  static PreparedPasswordProfile prepare(CustomPasswordProfileDto? dto) {
    if (dto == null) throw _argument('A password profile is required.');

    if (dto.length < minLength || dto.length > maxLength) {
      throw _argument(
        'Password profile length must be between $minLength and $maxLength characters, not ${dto.length}.',
      );
    }

    if (dto.maxConsecutiveRepeats < 0) {
      throw _argument(
        'Password profile maxConsecutiveRepeats must be 0 (no limit) or greater, not ${dto.maxConsecutiveRepeats}.',
      );
    }

    final allowed = _normaliseAllowedChars(dto.allowedChars, dto.excludeLookAlike);

    final requested = dto.requiredCharSets ?? const <String?>[];
    if (requested.length > dto.length) {
      throw _argument(
        'Password profile has ${requested.length} requiredCharSets but a length of ${dto.length}. '
        'Each required set needs its own character, so the length must be at least the number of sets.',
      );
    }

    final sets = <String>[];
    for (var i = 0; i < requested.length; i++) {
      final set = requested[i];
      if (set == null || set.isEmpty) throw _argument('Password profile requiredCharSets[$i] must not be empty.');

      final intersected = _intersect(set, allowed);
      if (intersected.isEmpty) {
        throw _argument(
          'Password profile requiredCharSets[$i] has no characters that are allowed by allowedChars'
          '${dto.excludeLookAlike ? ' after look-alike characters are excluded' : ''}.',
        );
      }
      sets.add(intersected);
    }

    if (dto.noRepeatingCharacters) {
      if (dto.length > allowed.length) {
        throw _argument(
          'Password profile length ${dto.length} is greater than the ${allowed.length} distinct allowed characters, '
          'but noRepeatingCharacters is set.',
        );
      }

      if (!hasDistinctRepresentatives(sets)) {
        throw _argument(
          'Password profile requiredCharSets cannot all be satisfied when noRepeatingCharacters is set, '
          'because some sets need the same character.',
        );
      }
    }

    if (dto.maxConsecutiveRepeats > 0 && allowed.length == 1 && dto.length > dto.maxConsecutiveRepeats) {
      throw _argument(
        'Password profile allows only one character, so maxConsecutiveRepeats ${dto.maxConsecutiveRepeats} '
        'cannot be satisfied for a length of ${dto.length}.',
      );
    }

    return PreparedPasswordProfile(
      length: dto.length,
      allowedChars: allowed,
      requiredCharSets: List<String>.unmodifiable(sets),
      maxConsecutiveRepeats: dto.maxConsecutiveRepeats,
      excludeLookAlike: dto.excludeLookAlike,
      noRepeatingCharacters: dto.noRepeatingCharacters,
    );
  }

  static KprpcMethodException _argument(String message) {
    return KprpcMethodException(message, typeName: 'ArgumentException');
  }

  /// The allowed characters without duplicates (first occurrence kept, in order) and without look-alikes when asked.
  static String _normaliseAllowedChars(String? allowedChars, bool excludeLookAlike) {
    if (allowedChars == null || allowedChars.isEmpty) {
      throw _argument('Password profile allowedChars must contain at least one character.');
    }

    final seen = <int>{};
    final distinct = <int>[];
    for (final c in allowedChars.codeUnits) {
      if (_isSurrogate(c)) {
        throw _argument('Password profile allowedChars must contain only Basic Multilingual Plane characters.');
      }
      if (c < 0x20) throw _argument('Password profile allowedChars must not contain control characters.');
      if (excludeLookAlike && lookAlikeChars.codeUnits.contains(c)) continue;
      if (seen.add(c)) distinct.add(c);
    }

    if (distinct.isEmpty) {
      throw _argument(
        'Password profile allowedChars has no characters left'
        '${excludeLookAlike ? ' after look-alike characters are excluded' : ''}.',
      );
    }

    return String.fromCharCodes(distinct);
  }

  /// C# `char.IsSurrogate`: any UTF-16 surrogate code unit, high or low.
  static bool _isSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDFFF;

  /// The characters of [set] that also appear in [allowed], without duplicates.
  static String _intersect(String set, String allowed) {
    final allowedSet = allowed.codeUnits.toSet();
    final seen = <int>{};
    final result = <int>[];
    for (final c in set.codeUnits) {
      if (allowedSet.contains(c) && seen.add(c)) result.add(c);
    }
    return String.fromCharCodes(result);
  }

  /// True if one character can be chosen from every set with no character chosen twice (a system of distinct
  /// representatives, found by augmenting paths).
  static bool hasDistinctRepresentatives(List<String> sets) {
    final owner = <int, int>{};
    for (var i = 0; i < sets.length; i++) {
      if (!_tryAssign(i, sets, owner, <int>{})) return false;
    }
    return true;
  }

  static bool _tryAssign(int set, List<String> sets, Map<int, int> owner, Set<int> visited) {
    for (final c in sets[set].codeUnits) {
      if (!visited.add(c)) continue;

      final other = owner[c];
      if (other == null || _tryAssign(other, sets, owner, visited)) {
        owner[c] = set;
        return true;
      }
    }
    return false;
  }

  /// True if no character is repeated more than [maxConsecutiveRepeats] times in a row. 0 (or less) means no limit.
  /// A null password never satisfies it.
  static bool satisfiesMaxConsecutive(String? password, int maxConsecutiveRepeats) {
    if (password == null) return false;
    if (maxConsecutiveRepeats <= 0) return true;

    final units = password.codeUnits;
    var run = 0;
    for (var i = 0; i < units.length; i++) {
      run = (i > 0 && units[i] == units[i - 1]) ? run + 1 : 1;
      if (run > maxConsecutiveRepeats) return false;
    }
    return true;
  }

  /// True if the password contains at least one character from every set. An empty set is never represented.
  static bool containsOneFromEachSet(String? password, List<String>? sets) {
    if (password == null || sets == null) return false;

    final present = password.codeUnits.toSet();
    for (final set in sets) {
      if (!set.codeUnits.any(present.contains)) return false;
    }
    return true;
  }

  /// True if the password meets every rule of the prepared profile. Used to check generated output.
  static bool isValidResult(String? password, PreparedPasswordProfile profile) {
    if (password == null || password.length != profile.length) return false;

    final allowed = profile.allowedChars.codeUnits.toSet();
    if (!password.codeUnits.every(allowed.contains)) return false;

    if (!containsOneFromEachSet(password, profile.requiredCharSets)) return false;

    if (!satisfiesMaxConsecutive(password, profile.maxConsecutiveRepeats)) return false;

    if (profile.noRepeatingCharacters && password.codeUnits.toSet().length != password.length) return false;

    return true;
  }

  /// Repairs runs longer than the profile allows. [password] (UTF-16 code units) is scanned left to right, and each
  /// character that completes an over-long run is replaced by a random allowed character chosen with [randomIndex]
  /// (which returns a uniform value in `[0, n)`). A replacement is only made if it keeps the run limit, keeps every
  /// required set covered and, when requested, keeps all characters distinct. Returns false if no valid replacement
  /// exists at some point. The list may then be partly changed.
  static bool repairRuns(List<int> password, PreparedPasswordProfile profile, KprpcRandomIndex randomIndex) {
    final max = profile.maxConsecutiveRepeats;
    if (max <= 0) return true;

    final requiredSets = [for (final set in profile.requiredCharSets) set.codeUnits.toSet()];
    for (var i = 0; i < password.length; i++) {
      if (_runEndingAt(password, i) <= max) continue;

      final candidates = <int>[];
      for (final c in profile.allowedChars.codeUnits) {
        if (c == password[i]) continue;
        if (profile.noRepeatingCharacters && password.contains(c)) continue;
        if (!_keepsRunLimit(password, i, c, max)) continue;
        if (!_keepsRequiredSetCoverage(password, i, c, requiredSets)) continue;
        candidates.add(c);
      }

      if (candidates.isEmpty) return false;

      password[i] = candidates[randomIndex(candidates.length)];
    }

    return true;
  }

  static int _runEndingAt(List<int> password, int index) {
    var run = 0;
    for (var j = index; j >= 0 && password[j] == password[index]; j--) {
      run++;
    }
    return run;
  }

  static bool _keepsRunLimit(List<int> password, int index, int c, int max) {
    var left = 0;
    for (var j = index - 1; j >= 0 && password[j] == c && left < max; j--) {
      left++;
    }
    return left + 1 <= max;
  }

  static bool _keepsRequiredSetCoverage(List<int> password, int index, int c, List<Set<int>> sets) {
    for (final set in sets) {
      if (!set.contains(password[index])) continue; // the character being replaced is not what covers this set

      var coveredElsewhere = false;
      for (var j = 0; j < password.length && !coveredElsewhere; j++) {
        coveredElsewhere = j != index && set.contains(password[j]);
      }

      if (!coveredElsewhere && !set.contains(c)) return false;
    }
    return true;
  }
}
