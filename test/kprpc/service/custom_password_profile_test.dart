import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/custom_password_profile.dart';

// A port of KeePassRPC's CustomPasswordProfileTests.cs, except for the tests of BuildPattern and EscapePatternSet,
// which exist in C# only to drive KeePass's pattern generator and are not ported.
// Run with: flutter test test/kprpc/service/custom_password_profile_test.dart

const _alnum = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

CustomPasswordProfileDto _validDto({
  int length = 12,
  String? allowedChars = _alnum,
  List<String?>? requiredCharSets = const ['0123456789', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'],
  int maxConsecutiveRepeats = 0,
  bool excludeLookAlike = false,
  bool noRepeatingCharacters = false,
}) {
  return CustomPasswordProfileDto(
    length: length,
    allowedChars: allowedChars,
    requiredCharSets: requiredCharSets,
    maxConsecutiveRepeats: maxConsecutiveRepeats,
    excludeLookAlike: excludeLookAlike,
    noRepeatingCharacters: noRepeatingCharacters,
  );
}

void _assertRejected(CustomPasswordProfileDto? dto, String messageFragment) {
  try {
    CustomPasswordProfile.prepare(dto);
  } on KprpcMethodException catch (e) {
    expect(e.typeName, 'ArgumentException');
    expect(e.message, contains(messageFragment));
    return;
  }
  fail('prepare accepted a profile that should be rejected with "$messageFragment"');
}

/// Deterministic stand-in for the random source. These tests check the repair logic only.
KprpcRandomIndex _counter() {
  var k = 0;
  return (n) => (k++ * 7) % n;
}

List<int> _units(String text) => text.codeUnits.toList();

void main() {
  group('prepare', () {
    test('a valid profile is accepted', () {
      final p = CustomPasswordProfile.prepare(_validDto());
      expect(p.length, 12);
      expect(p.allowedChars, _alnum);
      expect(p.requiredCharSets.length, 2);
    });

    test('a null profile is rejected', () {
      _assertRejected(null, 'A password profile is required.');
    });

    test('length bounds are inclusive, 1 to 256', () {
      expect(CustomPasswordProfile.prepare(_validDto(length: 1, requiredCharSets: null)).length, 1);
      expect(CustomPasswordProfile.prepare(_validDto(length: 256, requiredCharSets: null)).length, 256);
      expect(CustomPasswordProfile.minLength, 1);
      expect(CustomPasswordProfile.maxLength, 256);
    });

    test('length 0, 257 and negative are rejected with the exact message', () {
      _assertRejected(_validDto(length: 0), 'length must be between 1 and 256');
      _assertRejected(_validDto(length: 257), 'length must be between 1 and 256');
      _assertRejected(_validDto(length: -5), 'length must be between 1 and 256');
      expect(
        () => CustomPasswordProfile.prepare(_validDto(length: -5)),
        throwsA(
          isA<KprpcMethodException>().having(
            (e) => e.message,
            'message',
            'Password profile length must be between 1 and 256 characters, not -5.',
          ),
        ),
      );
    });

    test('a missing length is 0 and is rejected', () {
      _assertRejected(const CustomPasswordProfileDto(allowedChars: 'abc'), 'length must be between 1 and 256');
    });

    test('null or empty allowedChars is rejected', () {
      _assertRejected(_validDto(allowedChars: null), 'allowedChars must contain at least one character');
      _assertRejected(_validDto(allowedChars: ''), 'allowedChars must contain at least one character');
    });

    test('allowedChars of only look-alikes is rejected when they are excluded', () {
      _assertRejected(
        _validDto(allowedChars: 'O0Il1|', requiredCharSets: null, excludeLookAlike: true),
        'after look-alike characters are excluded',
      );
      expect(
        () => CustomPasswordProfile.prepare(
          _validDto(allowedChars: 'O0Il1|', requiredCharSets: null, excludeLookAlike: true),
        ),
        throwsA(
          isA<KprpcMethodException>().having(
            (e) => e.message,
            'message',
            'Password profile allowedChars has no characters left after look-alike characters are excluded.',
          ),
        ),
      );
    });

    test('allowedChars of only look-alikes is accepted when they are not excluded', () {
      expect(
        CustomPasswordProfile.prepare(_validDto(allowedChars: 'O0Il1|', requiredCharSets: null)).allowedChars,
        'O0Il1|',
      );
    });

    test('a control character in allowedChars is rejected', () {
      _assertRejected(_validDto(allowedChars: 'abc\tdef'), 'control characters');
      _assertRejected(_validDto(allowedChars: 'abc\u0000def'), 'control characters');
      expect(CustomPasswordProfile.prepare(_validDto(allowedChars: 'abc def', requiredCharSets: null)).length, 12);
    });

    test('a surrogate pair in allowedChars is rejected', () {
      _assertRejected(_validDto(allowedChars: 'abc\u{1F600}'), 'Basic Multilingual Plane');
    });

    test('a lone surrogate code unit is rejected, high or low', () {
      _assertRejected(_validDto(allowedChars: 'abc\ud83d'), 'Basic Multilingual Plane');
      _assertRejected(_validDto(allowedChars: 'abc\ude00'), 'Basic Multilingual Plane');
    });

    test('characters just outside the surrogate range are accepted', () {
      final p = CustomPasswordProfile.prepare(_validDto(allowedChars: '퟿￿', requiredCharSets: null));
      expect(p.allowedChars.codeUnits, [0xD7FF, 0xE000, 0xFFFF]);
    });

    test('a negative maxConsecutiveRepeats is rejected', () {
      _assertRejected(_validDto(maxConsecutiveRepeats: -1), 'maxConsecutiveRepeats must be 0 (no limit) or greater');
    });

    test('an empty required set is rejected', () {
      _assertRejected(_validDto(requiredCharSets: ['0123', '']), 'requiredCharSets[1] must not be empty');
    });

    test('a null required set entry is rejected', () {
      _assertRejected(_validDto(requiredCharSets: [null]), 'requiredCharSets[0] must not be empty');
    });

    test('a required set with no allowed characters is rejected', () {
      _assertRejected(
        _validDto(allowedChars: 'abc', requiredCharSets: ['xyz']),
        'requiredCharSets[0] has no characters that are allowed',
      );
    });

    test('a required set is intersected with the allowed characters', () {
      final p = CustomPasswordProfile.prepare(_validDto(allowedChars: 'abc', requiredCharSets: ['xbyb']));
      expect(p.requiredCharSets[0], 'b');
    });

    test('a required set of only look-alikes is rejected when they are excluded', () {
      _assertRejected(
        _validDto(requiredCharSets: ['O0'], excludeLookAlike: true),
        'requiredCharSets[0] has no characters that are allowed',
      );
      expect(
        () => CustomPasswordProfile.prepare(_validDto(requiredCharSets: ['O0'], excludeLookAlike: true)),
        throwsA(
          isA<KprpcMethodException>().having(
            (e) => e.message,
            'message',
            'Password profile requiredCharSets[0] has no characters that are allowed by allowedChars after look-alike '
                'characters are excluded.',
          ),
        ),
      );
    });

    test('look-alikes are removed from required sets and allowed characters when excluded', () {
      final p = CustomPasswordProfile.prepare(_validDto(requiredCharSets: ['O0a'], excludeLookAlike: true));
      expect(p.requiredCharSets[0], 'a');
      for (final c in CustomPasswordProfile.lookAlikeChars.split('')) {
        expect(p.allowedChars.contains(c), isFalse, reason: "look-alike '$c' should be excluded");
      }
    });

    test('the look-alike list is the one KeePass uses', () {
      // KeePassLib PwCharSet.LookAlike. The C# test compares with KeePass itself, which is not available here.
      expect(CustomPasswordProfile.lookAlikeChars, 'O0Il1|');
    });

    test('more required sets than the length is rejected', () {
      _assertRejected(
        _validDto(length: 2, requiredCharSets: ['0', '1', '2']),
        'Each required set needs its own character',
      );
    });

    test('as many required sets as the length is accepted', () {
      expect(CustomPasswordProfile.prepare(_validDto(length: 3, requiredCharSets: ['0', '1', '2'])).requiredCharSets, [
        '0',
        '1',
        '2',
      ]);
    });

    test('duplicate allowed characters are removed, keeping the first occurrence', () {
      expect(
        CustomPasswordProfile.prepare(_validDto(allowedChars: 'aabbcca', requiredCharSets: null)).allowedChars,
        'abc',
      );
    });

    test('a length above the distinct character count is rejected with noRepeatingCharacters', () {
      _assertRejected(
        _validDto(allowedChars: 'abc', requiredCharSets: null, length: 4, noRepeatingCharacters: true),
        'distinct allowed characters, but noRepeatingCharacters is set',
      );
      expect(
        () => CustomPasswordProfile.prepare(
          _validDto(allowedChars: 'aabbcc', requiredCharSets: null, length: 4, noRepeatingCharacters: true),
        ),
        throwsA(
          isA<KprpcMethodException>().having(
            (e) => e.message,
            'message',
            'Password profile length 4 is greater than the 3 distinct allowed characters, but noRepeatingCharacters '
                'is set.',
          ),
        ),
      );
    });

    test('a length equal to the distinct character count is accepted with noRepeatingCharacters', () {
      expect(
        CustomPasswordProfile.prepare(
          _validDto(allowedChars: 'abc', requiredCharSets: null, length: 3, noRepeatingCharacters: true),
        ).length,
        3,
      );
    });

    test('sets that need the same character are rejected with noRepeatingCharacters', () {
      _assertRejected(
        _validDto(length: 4, requiredCharSets: ['a', 'a'], allowedChars: 'abcd', noRepeatingCharacters: true),
        'cannot all be satisfied when noRepeatingCharacters is set',
      );
    });

    test('overlapping sets with distinct representatives are accepted with noRepeatingCharacters', () {
      expect(
        CustomPasswordProfile.prepare(
          _validDto(length: 2, allowedChars: 'ab', requiredCharSets: ['ab', 'a'], noRepeatingCharacters: true),
        ).length,
        2,
      );
    });

    test('a single allowed character cannot meet the run limit for a longer length', () {
      _assertRejected(
        _validDto(allowedChars: 'a', requiredCharSets: null, length: 2, maxConsecutiveRepeats: 1),
        'allows only one character',
      );
      expect(
        () => CustomPasswordProfile.prepare(
          _validDto(allowedChars: 'a', requiredCharSets: null, length: 2, maxConsecutiveRepeats: 1),
        ),
        throwsA(
          isA<KprpcMethodException>().having(
            (e) => e.message,
            'message',
            'Password profile allows only one character, so maxConsecutiveRepeats 1 cannot be satisfied for a length '
                'of 2.',
          ),
        ),
      );
    });

    test('a single allowed character is accepted when the length fits the run limit', () {
      expect(
        CustomPasswordProfile.prepare(
          _validDto(allowedChars: 'a', requiredCharSets: null, length: 2, maxConsecutiveRepeats: 2),
        ).length,
        2,
      );
    });

    test('null required sets are accepted', () {
      expect(CustomPasswordProfile.prepare(_validDto(requiredCharSets: null)).requiredCharSets, isEmpty);
    });

    test('the checks run in the order of CustomPasswordProfile.Prepare', () {
      // The length is checked before the allowed characters, which are checked before the required sets.
      _assertRejected(_validDto(length: 0, allowedChars: null), 'length must be between');
      _assertRejected(_validDto(length: 0, maxConsecutiveRepeats: -1), 'length must be between');
      _assertRejected(_validDto(maxConsecutiveRepeats: -1, allowedChars: null), 'maxConsecutiveRepeats');
      _assertRejected(_validDto(allowedChars: '', requiredCharSets: ['']), 'allowedChars must contain');
      _assertRejected(_validDto(length: 1, requiredCharSets: ['', ''], allowedChars: 'a'), 'Each required set needs');
    });

    test('messages never contain the allowed characters', () {
      try {
        CustomPasswordProfile.prepare(_validDto(allowedChars: 'sEcReT', requiredCharSets: ['xyz']));
        fail('should be rejected');
      } on KprpcMethodException catch (e) {
        expect(e.message, isNot(contains('sEcReT')));
      }
    });
  });

  group('CustomPasswordProfileDto.fromJson', () {
    test('reads every member, in any case', () {
      final dto = CustomPasswordProfileDto.fromJson({
        'LENGTH': 16,
        'AllowedChars': 'abc',
        'requiredcharsets': ['a', 'b'],
        'maxConsecutiveRepeats': 2,
        'EXCLUDELOOKALIKE': true,
        'noRepeatingCharacters': true,
      });
      expect(dto.length, 16);
      expect(dto.allowedChars, 'abc');
      expect(dto.requiredCharSets, ['a', 'b']);
      expect(dto.maxConsecutiveRepeats, 2);
      expect(dto.excludeLookAlike, isTrue);
      expect(dto.noRepeatingCharacters, isTrue);
    });

    test('missing and null members take the C# defaults', () {
      final dto = CustomPasswordProfileDto.fromJson({'length': null, 'allowedChars': null, 'requiredCharSets': null});
      expect(dto.length, 0);
      expect(dto.allowedChars, isNull);
      expect(dto.requiredCharSets, isNull);
      expect(dto.maxConsecutiveRepeats, 0);
      expect(dto.excludeLookAlike, isFalse);
      expect(dto.noRepeatingCharacters, isFalse);
    });

    test('unknown members are ignored and a null entry in requiredCharSets is kept', () {
      final dto = CustomPasswordProfileDto.fromJson({
        'length': 4,
        'colour': 'red',
        'requiredCharSets': ['a', null],
      });
      expect(dto.requiredCharSets, ['a', null]);
    });

    test('a member of the wrong type is a FormatException that does not name the value', () {
      for (final json in <Map<String, dynamic>>[
        {'length': 'SECRET'},
        {'length': 1.5},
        {'length': 4294967296},
        {'allowedChars': 5},
        {'requiredCharSets': 'SECRET'},
        {
          'requiredCharSets': ['a', 5],
        },
        {'excludeLookAlike': 'SECRET'},
        {'maxConsecutiveRepeats': true},
      ]) {
        expect(
          () => CustomPasswordProfileDto.fromJson(json),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', isNot(contains('SECRET')))),
          reason: '$json',
        );
      }
    });
  });

  group('rule checks', () {
    test('satisfiesMaxConsecutive table', () {
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('aabb', 2), isTrue);
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('aaab', 2), isFalse);
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('aaab', 3), isTrue);
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('abc', 1), isTrue);
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('aa', 1), isFalse);
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('', 1), isTrue);
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('aaaaaa', 0), isTrue, reason: '0 = no limit');
      expect(CustomPasswordProfile.satisfiesMaxConsecutive(null, 1), isFalse);
    });

    test('satisfiesMaxConsecutive only counts adjacent runs', () {
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('abab', 1), isTrue);
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('aabbaa', 2), isTrue);
      expect(CustomPasswordProfile.satisfiesMaxConsecutive('aabbaaa', 2), isFalse);
    });

    test('containsOneFromEachSet table', () {
      expect(CustomPasswordProfile.containsOneFromEachSet('abc', ['xb', 'c']), isTrue);
      expect(CustomPasswordProfile.containsOneFromEachSet('abc', ['x']), isFalse);
      expect(CustomPasswordProfile.containsOneFromEachSet('abc', ['a', 'xyz']), isFalse);
      expect(CustomPasswordProfile.containsOneFromEachSet('abc', []), isTrue);
      expect(CustomPasswordProfile.containsOneFromEachSet(null, ['a']), isFalse);
      expect(CustomPasswordProfile.containsOneFromEachSet('abc', null), isFalse);
      expect(CustomPasswordProfile.containsOneFromEachSet('abc', ['']), isFalse, reason: 'an empty set has no member');
    });

    test('hasDistinctRepresentatives table', () {
      expect(CustomPasswordProfile.hasDistinctRepresentatives(['ab', 'a']), isTrue);
      expect(CustomPasswordProfile.hasDistinctRepresentatives(['a', 'a']), isFalse);
      expect(CustomPasswordProfile.hasDistinctRepresentatives(['ab', 'ab']), isTrue);
      expect(CustomPasswordProfile.hasDistinctRepresentatives(['ab', 'ab', 'ab']), isFalse);
      expect(CustomPasswordProfile.hasDistinctRepresentatives(['ab', 'a', 'b']), isFalse);
      // The first set must give up 'a' to the second set (augmenting path)
      expect(CustomPasswordProfile.hasDistinctRepresentatives(['abc', 'a', 'b']), isTrue);
      expect(CustomPasswordProfile.hasDistinctRepresentatives([]), isTrue);
    });

    test('isValidResult checks every rule, with noRepeatingCharacters', () {
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(
          length: 4,
          allowedChars: 'abcd',
          requiredCharSets: ['c'],
          maxConsecutiveRepeats: 1,
          noRepeatingCharacters: true,
        ),
      );

      expect(CustomPasswordProfile.isValidResult('cabd', profile), isTrue);
      expect(CustomPasswordProfile.isValidResult('cab', profile), isFalse, reason: 'wrong length');
      expect(CustomPasswordProfile.isValidResult('cabe', profile), isFalse, reason: 'character not allowed');
      expect(CustomPasswordProfile.isValidResult('abdb', profile), isFalse, reason: "required 'c' missing");
      expect(CustomPasswordProfile.isValidResult('cbcd', profile), isFalse, reason: "repeated 'c' (no repeats)");
      expect(CustomPasswordProfile.isValidResult(null, profile), isFalse);
    });

    test('isValidResult checks the run limit without noRepeatingCharacters', () {
      final profile = CustomPasswordProfile.prepare(
        const CustomPasswordProfileDto(
          length: 4,
          allowedChars: 'abc',
          requiredCharSets: ['c'],
          maxConsecutiveRepeats: 1,
        ),
      );

      expect(CustomPasswordProfile.isValidResult('cacb', profile), isTrue);
      expect(CustomPasswordProfile.isValidResult('ccab', profile), isFalse, reason: 'run of two');
    });
  });

  group('repairRuns', () {
    test('replaces the only valid character', () {
      const profile = PreparedPasswordProfile(
        length: 3,
        allowedChars: 'ab',
        requiredCharSets: ['a', 'b'],
        maxConsecutiveRepeats: 1,
      );
      final chars = _units('aaa');
      expect(CustomPasswordProfile.repairRuns(chars, profile, _counter()), isTrue);
      expect(String.fromCharCodes(chars), 'aba');
    });

    test('fixes long runs and keeps the other rules', () {
      const profile = PreparedPasswordProfile(
        length: 12,
        allowedChars: 'abc',
        requiredCharSets: ['a', 'b'],
        maxConsecutiveRepeats: 2,
      );
      // The 'b' is needed for the required set, so it must survive the repair
      final chars = _units('aaaaaaaaaaab');
      expect(CustomPasswordProfile.repairRuns(chars, profile, _counter()), isTrue);
      expect(CustomPasswordProfile.isValidResult(String.fromCharCodes(chars), profile), isTrue);
    });

    test('reports failure when no replacement exists', () {
      // Only one character is allowed, so the second 'a' cannot be replaced without breaking the run limit
      const profile = PreparedPasswordProfile(length: 2, allowedChars: 'a', maxConsecutiveRepeats: 1);
      expect(CustomPasswordProfile.repairRuns(_units('aa'), profile, _counter()), isFalse);
    });

    test('does nothing without a run limit, and never asks the random source', () {
      const profile = PreparedPasswordProfile(length: 3, allowedChars: 'ab');
      final chars = _units('aaa');
      expect(CustomPasswordProfile.repairRuns(chars, profile, (_) => fail('no random value is needed')), isTrue);
      expect(String.fromCharCodes(chars), 'aaa');
    });

    test('does not change a password that already meets the limit', () {
      const profile = PreparedPasswordProfile(length: 4, allowedChars: 'ab', maxConsecutiveRepeats: 2);
      final chars = _units('aabb');
      expect(CustomPasswordProfile.repairRuns(chars, profile, (_) => fail('no random value is needed')), isTrue);
      expect(String.fromCharCodes(chars), 'aabb');
    });

    test('with noRepeatingCharacters it never reuses a character that is already present', () {
      // 'aa' can only be fixed with a character that is not in the password: 'c' (not 'b', which is present).
      const profile = PreparedPasswordProfile(
        length: 3,
        allowedChars: 'abc',
        maxConsecutiveRepeats: 1,
        noRepeatingCharacters: true,
      );
      final chars = _units('aab');
      expect(
        CustomPasswordProfile.repairRuns(chars, profile, (n) {
          expect(n, 1);
          return 0;
        }),
        isTrue,
      );
      expect(String.fromCharCodes(chars), 'acb');
    });

    test('the random function chooses among the candidates in allowed order', () {
      const profile = PreparedPasswordProfile(length: 2, allowedChars: 'abc', maxConsecutiveRepeats: 1);
      final first = _units('aa');
      CustomPasswordProfile.repairRuns(first, profile, (n) {
        expect(n, 2);
        return 0;
      });
      final last = _units('aa');
      CustomPasswordProfile.repairRuns(last, profile, (n) => n - 1);
      expect(String.fromCharCodes(first), 'ab');
      expect(String.fromCharCodes(last), 'ac');
    });
  });
}
