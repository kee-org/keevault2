import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/custom_password_generator.dart';
import 'package:keevault/kprpc/service/custom_password_profile.dart';

// A port of KeePassRPC's CustomPasswordGeneratorTests.cs for the generator that replaces KeePass's pattern generator.
// Skipped, because they test KeePass itself or the escaping of KeePass patterns, which this port does not have:
// LookAlikeListMatchesKeePass (PwCharSet.LookAlike), KeePassRandomIndexStaysInRangeAndIsNotConstant (replaced by the
// secureRandomIndex test below), EscapedSpecialCharactersGenerateOnlyThemselves,
// EscapedSetOfSpecialCharactersGeneratesOnlyThoseCharacters, EscapedAsciiAndNonAsciiSetGeneratesOnlyThoseCharacters
// and PatternWithRequiredSetsAndRemainderHasTheRightShape (the last four use KeePass's PwGenerator).
// Ported: ProfileCases / GeneratedPasswordsMeetEveryRule and GeneratePasswordFromProfileRejectsInvalidProfile...
// Run with: flutter test test/kprpc/service/custom_password_generator_test.dart

const _samplesPerProfile = 300;
const _alnum = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

/// The cases of CustomPasswordGeneratorTests.ProfileCases, with their C# names.
final Map<String, CustomPasswordProfileDto> _profileCases = {
  'Mixed classes with symbols, no run limit': const CustomPasswordProfileDto(
    length: 16,
    allowedChars: '$_alnum!@#\$%^&*()-_=+[]{};:,.<>/?~\\|',
    requiredCharSets: ['0123456789', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ', '!@#\$%'],
  ),
  'Three letters, no two identical neighbours': const CustomPasswordProfileDto(
    length: 20,
    allowedChars: 'abc',
    requiredCharSets: ['a', 'b'],
    maxConsecutiveRepeats: 1,
  ),
  'Two letters over 40 characters, which needs the repair step': const CustomPasswordProfileDto(
    length: 40,
    allowedChars: 'ab',
    requiredCharSets: ['a', 'b'],
    maxConsecutiveRepeats: 1,
  ),
  'Digits only, no two identical neighbours': const CustomPasswordProfileDto(
    length: 12,
    allowedChars: '0123456789',
    maxConsecutiveRepeats: 1,
  ),
  'Two letters, at most two in a row': const CustomPasswordProfileDto(
    length: 24,
    allowedChars: 'ab',
    maxConsecutiveRepeats: 2,
  ),
  'No repeated characters': const CustomPasswordProfileDto(
    length: 10,
    allowedChars: _alnum,
    requiredCharSets: ['0123456789', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'],
    noRepeatingCharacters: true,
  ),
  'Overlapping required sets with no repeats': const CustomPasswordProfileDto(
    length: 3,
    allowedChars: 'xyz',
    requiredCharSets: ['xy', 'yz'],
    maxConsecutiveRepeats: 1,
    noRepeatingCharacters: true,
  ),
  'Tiny overlapping sets with no repeats (retry path)': const CustomPasswordProfileDto(
    length: 2,
    allowedChars: 'ab',
    requiredCharSets: ['ab', 'a'],
    noRepeatingCharacters: true,
  ),
  'Look-alike characters excluded': const CustomPasswordProfileDto(
    length: 8,
    allowedChars: 'abO0',
    requiredCharSets: ['O0a', 'b'],
    excludeLookAlike: true,
  ),
  'One required character per position': const CustomPasswordProfileDto(
    length: 4,
    allowedChars: 'wxyz',
    requiredCharSets: ['w', 'x', 'y', 'z'],
    maxConsecutiveRepeats: 1,
    noRepeatingCharacters: true,
  ),
  'Single character': const CustomPasswordProfileDto(length: 1, allowedChars: 'q', requiredCharSets: ['q']),
};

/// Checks a generated password against the rules of the DTO, written independently of the production checks: exact
/// length, only allowed characters, one from each set, the run limit, no repeats, and no look-alikes when requested.
void _expectMeetsRules(String password, CustomPasswordProfileDto dto) {
  final allowed = dto.allowedChars!;
  expect(password.length, dto.length, reason: 'length');

  for (final c in password.split('')) {
    expect(allowed.contains(c), isTrue, reason: 'character outside allowedChars');
    if (dto.excludeLookAlike) {
      expect(CustomPasswordProfile.lookAlikeChars.contains(c), isFalse, reason: 'look-alike character used');
    }
  }

  for (final requested in dto.requiredCharSets ?? const <String?>[]) {
    var found = false;
    for (final c in requested!.split('')) {
      if (!allowed.contains(c)) continue;
      if (dto.excludeLookAlike && CustomPasswordProfile.lookAlikeChars.contains(c)) continue;
      if (password.contains(c)) found = true;
    }
    expect(found, isTrue, reason: 'required set not represented: $requested');
  }

  if (dto.maxConsecutiveRepeats > 0) {
    var run = 1;
    for (var i = 1; i < password.length; i++) {
      run = password[i] == password[i - 1] ? run + 1 : 1;
      expect(run <= dto.maxConsecutiveRepeats, isTrue, reason: 'run longer than maxConsecutiveRepeats');
    }
  }

  if (dto.noRepeatingCharacters) {
    expect(password.split('').toSet().length, password.length, reason: 'repeated character');
  }
}

/// A seeded, repeatable source for tests that need different values but the same result on every run.
KprpcRandomIndex _scripted(List<int> values) {
  var k = 0;
  return (n) {
    final value = values[k % values.length] % n;
    k++;
    return value;
  };
}

void _expectInvalidOperation(void Function() action, String message, {List<String> notContaining = const []}) {
  try {
    action();
  } on KprpcMethodException catch (e) {
    expect(e.typeName, 'InvalidOperationException');
    expect(e.message, message);
    for (final secret in notContaining) {
      expect(e.message, isNot(contains(secret)));
    }
    return;
  }
  fail('generate did not throw');
}

void main() {
  group('generated passwords meet every rule', () {
    _profileCases.forEach((name, dto) {
      test(name, () {
        final profile = CustomPasswordProfile.prepare(dto);
        final seen = <String>{};
        for (var i = 0; i < _samplesPerProfile; i++) {
          final password = CustomPasswordGenerator.generate(profile);
          _expectMeetsRules(password, dto);
          expect(CustomPasswordProfile.isValidResult(password, profile), isTrue);
          seen.add(password);
        }

        // Sanity check that the output is not constant. Only profiles with far more possible passwords than samples
        // are checked, so that repeats are very unlikely.
        if (dto.allowedChars!.length >= 10 && dto.length >= 12) {
          expect(seen.length, greaterThan(_samplesPerProfile * 9 ~/ 10), reason: 'output has too little variety');
        }
      });
    });

    test('500 generations of several profiles all pass isValidResult', () {
      for (final dto in _profileCases.values) {
        final profile = CustomPasswordProfile.prepare(dto);
        for (var i = 0; i < 500; i++) {
          expect(CustomPasswordProfile.isValidResult(CustomPasswordGenerator.generate(profile), profile), isTrue);
        }
      }
    });
  });

  test('an invalid profile is rejected before generating', () {
    // C# GeneratePasswordFromProfileRejectsInvalidProfileBeforeGenerating
    const dto = CustomPasswordProfileDto(length: 30, allowedChars: 'O0Il1|', excludeLookAlike: true);
    expect(
      () => CustomPasswordProfile.prepare(dto),
      throwsA(isA<KprpcMethodException>().having((e) => e.typeName, 'typeName', 'ArgumentException')),
    );
  });

  group('structure', () {
    test('the bounds are the C# ones', () {
      expect(CustomPasswordGenerator.maxAttempts, 200);
      expect(CustomPasswordGenerator.maxRepairRounds, 20);
    });

    test('with noRepeatingCharacters and length equal to the alphabet the result is a permutation', () {
      const alphabet = 'abcdefghij';
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(length: 10, allowedChars: alphabet, noRepeatingCharacters: true),
      );
      final results = <String>{};
      for (var i = 0; i < 100; i++) {
        final password = CustomPasswordGenerator.generate(profile);
        expect(password.split('')..sort(), alphabet.split(''));
        results.add(password);
      }
      expect(results.length, greaterThan(50), reason: 'the order is shuffled');
    });

    test('the largest alphabet and length, with no repeats, is a permutation of the first 256 characters', () {
      final alphabet = String.fromCharCodes([for (var i = 0x20; i < 0x120; i++) i]);
      final profile = CustomPasswordProfile.prepare(
        CustomPasswordProfileDto(
          length: 256,
          allowedChars: alphabet,
          requiredCharSets: const ['a', 'b'],
          noRepeatingCharacters: true,
        ),
      );
      final password = CustomPasswordGenerator.generate(profile);
      expect(password.codeUnits.toList()..sort(), alphabet.codeUnits);
    });

    test('a single-character alphabet with a run limit that prepare accepts', () {
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(length: 3, allowedChars: 'z', maxConsecutiveRepeats: 3),
      );
      expect(CustomPasswordGenerator.generate(profile), 'zzz');
    });

    test('required sets that overlap are each represented', () {
      const dto = CustomPasswordProfileDto(length: 4, allowedChars: 'abcdef', requiredCharSets: ['abc', 'abc', 'cd']);
      final profile = CustomPasswordProfile.prepare(dto);
      for (var i = 0; i < 500; i++) {
        _expectMeetsRules(CustomPasswordGenerator.generate(profile), dto);
      }
    });

    test('required characters are not at fixed positions', () {
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(length: 6, allowedChars: 'abcdefgh0', requiredCharSets: ['0']),
      );
      final positions = <int>{};
      for (var i = 0; i < 300; i++) {
        positions.add(CustomPasswordGenerator.generate(profile).indexOf('0'));
      }
      expect(positions, containsAll([0, 5]), reason: 'the digit is seen at the first and the last position');
    });

    test('every character of the alphabet is eventually chosen', () {
      final profile = CustomPasswordProfile.prepare(const CustomPasswordProfileDto(length: 20, allowedChars: 'abcd'));
      final seen = <String>{};
      for (var i = 0; i < 50; i++) {
        seen.addAll(CustomPasswordGenerator.generate(profile).split(''));
      }
      expect(seen, {'a', 'b', 'c', 'd'});
    });

    test('characters of the Basic Multilingual Plane above ASCII are generated as single code units', () {
      const dto = CustomPasswordProfileDto(length: 12, allowedChars: 'éü€Ωab', requiredCharSets: ['€']);
      final profile = CustomPasswordProfile.prepare(dto);
      for (var i = 0; i < 100; i++) {
        _expectMeetsRules(CustomPasswordGenerator.generate(profile), dto);
      }
    });
  });

  group('deterministic with an injected random function', () {
    test('an always-zero source gives a predictable password', () {
      // Sets shuffled: [b, c] -> [c, b]. Picks c, b, then allowed[0] = a. The Fisher-Yates shuffle with j = 0 at each
      // step turns [c, b, a] into [a, b, c] and then [b, a, c].
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(length: 3, allowedChars: 'abc', requiredCharSets: ['b', 'c']),
      );
      expect(CustomPasswordGenerator.generate(profile, randomIndex: (_) => 0), 'bac');
    });

    test('the same script gives the same password and a different script a different one', () {
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(length: 12, allowedChars: _alnum, requiredCharSets: ['0123456789', 'AB']),
      );
      final a = CustomPasswordGenerator.generate(profile, randomIndex: _scripted([3, 14, 15, 9, 26, 5, 35]));
      final b = CustomPasswordGenerator.generate(profile, randomIndex: _scripted([3, 14, 15, 9, 26, 5, 35]));
      final c = CustomPasswordGenerator.generate(profile, randomIndex: _scripted([2, 7, 1, 8, 28, 18, 28]));
      expect(a, b);
      expect(a, isNot(c));
      expect(CustomPasswordProfile.isValidResult(a, profile), isTrue);
      expect(CustomPasswordProfile.isValidResult(c, profile), isTrue);
    });

    test('the random function is only asked for indexes in range', () {
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(
          length: 10,
          allowedChars: _alnum,
          requiredCharSets: ['0123456789', 'AB'],
          maxConsecutiveRepeats: 1,
          noRepeatingCharacters: true,
        ),
      );
      var calls = 0;
      final password = CustomPasswordGenerator.generate(
        profile,
        randomIndex: (n) {
          calls++;
          expect(n, greaterThanOrEqualTo(1));
          return calls * 31 % n;
        },
      );
      expect(calls, greaterThan(0));
      expect(CustomPasswordProfile.isValidResult(password, profile), isTrue);
    });

    test('a candidate with a long run is retried, and the first good candidate is returned', () {
      // A source that cycles through the indexes gives candidates that may or may not have runs.
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(length: 6, allowedChars: 'ab', maxConsecutiveRepeats: 1),
      );
      var calls = 0;
      final password = CustomPasswordGenerator.generate(profile, randomIndex: (n) => calls++ % n);
      expect(CustomPasswordProfile.isValidResult(password, profile), isTrue);
    });
  });

  group('the repair path', () {
    test('a profile that cannot be met by chance is repaired', () {
      // Always choosing allowed[0] gives 'aaaa' in every one of the 200 attempts, so the repair does the work.
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(length: 4, allowedChars: 'ab', maxConsecutiveRepeats: 1),
      );
      expect(CustomPasswordGenerator.generate(profile, randomIndex: (_) => 0), 'abab');
    });

    test('a random profile of 256 characters over two letters, at most two in a row, is repaired', () {
      const dto = CustomPasswordProfileDto(
        length: 256,
        allowedChars: 'ab',
        requiredCharSets: ['a', 'b'],
        maxConsecutiveRepeats: 2,
      );
      final profile = CustomPasswordProfile.prepare(dto);
      for (var i = 0; i < 20; i++) {
        _expectMeetsRules(CustomPasswordGenerator.generate(profile), dto);
      }
    });

    test('a repair that keeps a required character in place', () {
      // 'aaaaab' style candidates: the only 'b' must survive. With always-zero choices: sets [b, ...].
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(
          length: 5,
          allowedChars: 'ab',
          requiredCharSets: ['b'],
          maxConsecutiveRepeats: 2,
        ),
      );
      final password = CustomPasswordGenerator.generate(profile, randomIndex: (_) => 0);
      expect(CustomPasswordProfile.isValidResult(password, profile), isTrue);
      expect(password.contains('b'), isTrue);
    });
  });

  group('failures', () {
    test('a repair that finds no replacement ends in InvalidOperationException', () {
      // Built by hand, as prepare would reject it: one allowed character cannot meet the run limit.
      const profile = PreparedPasswordProfile(length: 2, allowedChars: 'Z', maxConsecutiveRepeats: 1);
      _expectInvalidOperation(
        () => CustomPasswordGenerator.generate(profile),
        'Could not generate a password that satisfies the requested profile.',
        notContaining: ['Z'],
      );
    });

    test('makes maxAttempts attempts before it repairs', () {
      const profile = PreparedPasswordProfile(length: 2, allowedChars: 'Z', maxConsecutiveRepeats: 1);
      var calls = 0;
      try {
        CustomPasswordGenerator.generate(
          profile,
          randomIndex: (n) {
            calls++;
            return 0;
          },
        );
      } on KprpcMethodException {
        // expected
      }
      // 200 attempts of two choices and one shuffle step each. The repair asks for nothing, as it has no candidates.
      expect(calls, CustomPasswordGenerator.maxAttempts * 3);
    });

    test('with no candidate at all the message is the first C# one', () {
      // Two sets that need the same single character cannot both be met without repeats. prepare would reject this.
      const profile = PreparedPasswordProfile(
        length: 2,
        allowedChars: 'ZY',
        requiredCharSets: ['Z', 'Z'],
        noRepeatingCharacters: true,
      );
      _expectInvalidOperation(
        () => CustomPasswordGenerator.generate(profile),
        'Kee Vault could not generate a password for the requested profile.',
        notContaining: ['Z', 'Y'],
      );
    });

    test('a result that breaks a rule is never returned', () {
      // Built by hand: three required sets cannot fit in a length of two, so every candidate has the wrong length.
      const profile = PreparedPasswordProfile(length: 2, allowedChars: 'ab', requiredCharSets: ['a', 'a', 'a']);
      _expectInvalidOperation(
        () => CustomPasswordGenerator.generate(profile),
        'Generated password did not satisfy the requested profile.',
      );
    });
  });

  group('secureRandomIndex', () {
    test('stays in range and is not constant or badly biased', () {
      expect(CustomPasswordGenerator.secureRandomIndex(1), 0);

      final counts = List<int>.filled(3, 0);
      for (var i = 0; i < 3000; i++) {
        counts[CustomPasswordGenerator.secureRandomIndex(3)]++;
      }
      for (final count in counts) {
        expect(count, inInclusiveRange(800, 1200), reason: 'secureRandomIndex is badly biased');
      }
    });

    test('rejects a count below 1', () {
      expect(() => CustomPasswordGenerator.secureRandomIndex(0), throwsRangeError);
    });
  });
}
