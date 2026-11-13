import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/session/client_display_text.dart';

void main() {
  group('kprpcSanitiseClientName', () {
    test('keeps letters of several scripts, digits, spaces and hyphens', () {
      expect(kprpcSanitiseClientName('Kee'), 'Kee');
      expect(kprpcSanitiseClientName('Kee in Chrome 126-beta'), 'Kee in Chrome 126-beta');
      expect(kprpcSanitiseClientName('Café Zürich'), 'Café Zürich');
      expect(kprpcSanitiseClientName('Привет мир'), 'Привет мир');
      expect(kprpcSanitiseClientName('パスワード管理'), 'パスワード管理');
      expect(kprpcSanitiseClientName('مرحبا'), 'مرحبا');
      expect(kprpcSanitiseClientName('ελληνικά'), 'ελληνικά');
      // Decimal digits of other scripts (Arabic-Indic), as C# char.IsDigit accepts.
      expect(kprpcSanitiseClientName('v\u0661\u0662'), 'v\u0661\u0662');
    });

    test('removes punctuation, markup characters and symbols', () {
      expect(kprpcSanitiseClientName('Kee <b>bold</b>'), 'Kee bboldb');
      expect(kprpcSanitiseClientName('Kee: "the" real_one (v2)!'), 'Kee the realone v2');
      expect(kprpcSanitiseClientName(r'a.b,c;d@e#f$g%h&i*j+k=l/m\n'), 'abcdefghijklmn');
      expect(kprpcSanitiseClientName('a\u2013b'), 'ab', reason: 'an en dash is not a hyphen-minus');
    });

    test('removes line breaks, tabs and other controls without turning them into spaces', () {
      expect(kprpcSanitiseClientName('Line one\nLine two'), 'Line oneLine two');
      expect(kprpcSanitiseClientName('a\r\nb\tc\u0000d\u2028e\u2029f'), 'abcdef');
    });

    test('removes emoji', () {
      expect(kprpcSanitiseClientName('Kee \u{1F600}\u{1F512} vault'), 'Kee  vault');
      expect(kprpcSanitiseClientName('\u{1F600}'), '');
    });

    test('removes bidirectional overrides and zero-width characters', () {
      expect(kprpcSanitiseClientName('\u202EeeK\u202C'), 'eeK');
      expect(kprpcSanitiseClientName('Ke\u200Be\u2066x\u2069\uFEFF'), 'Keex');
    });

    test('removes an unpaired surrogate', () {
      expect(kprpcSanitiseClientName('a\uD800b\uDC00c'), 'abc');
    });

    test('trims, and an empty or all-invalid name gives an empty string', () {
      expect(kprpcSanitiseClientName('   Kee   '), 'Kee');
      expect(kprpcSanitiseClientName('\n\t Kee \n'), 'Kee');
      expect(kprpcSanitiseClientName(''), '');
      expect(kprpcSanitiseClientName('   '), '');
      expect(kprpcSanitiseClientName('<>!?'), '');
    });

    test('caps the length by code points', () {
      final long = 'a' * 100;
      expect(kprpcSanitiseClientName(long), 'a' * kprpcClientNameMaxLength);
      expect(kprpcSanitiseClientName('a' * kprpcClientNameMaxLength), 'a' * kprpcClientNameMaxLength);
      expect(kprpcClientNameMaxLength, 64);
    });

    test('does not leave a trailing space when the cap falls after one', () {
      final text = '${'a' * (kprpcClientNameMaxLength - 1)} bbb';
      expect(kprpcSanitiseClientName(text), 'a' * (kprpcClientNameMaxLength - 1));
    });

    test('never splits a surrogate pair when capping astral-plane letters', () {
      // U+10400 DESERET CAPITAL LETTER LONG I is a letter outside the Basic Multilingual Plane (two UTF-16 units).
      const letter = '\u{10400}';
      final input = letter * 100;
      expect(input.length, 200);
      final result = kprpcSanitiseClientName(input);
      expect(result.runes.length, kprpcClientNameMaxLength);
      expect(result.length, kprpcClientNameMaxLength * 2);
      expect(result, letter * kprpcClientNameMaxLength);
      // Every unit is half of a valid pair: no lone surrogate is left.
      expect(result.runes.every((rune) => rune == 0x10400), isTrue);
    });

    test('a mix of astral and BMP letters is capped at the same number of code points', () {
      final result = kprpcSanitiseClientName('a\u{10400}' * 50);
      expect(result.runes.length, kprpcClientNameMaxLength);
      expect(result.runes.last, 0x10400);
    });

    test('a value that is not a string gives an empty string', () {
      expect(kprpcSanitiseClientName(null), '');
      expect(kprpcSanitiseClientName(42), '');
      expect(kprpcSanitiseClientName(true), '');
      expect(kprpcSanitiseClientName(['Kee']), '');
      expect(kprpcSanitiseClientName({'name': 'Kee'}), '');
    });
  });

  group('kprpcSanitiseClientDescription', () {
    test('leaves clean text unchanged, punctuation included', () {
      const text =
          'A browser addon that securely enables automatic login to most websites. Previously known as KeeFox.';
      expect(kprpcSanitiseClientDescription(text), text);
      expect(kprpcSanitiseClientDescription('Zürich: パスワード (v2) \u2013 ok!'), 'Zürich: パスワード (v2) \u2013 ok!');
      expect(kprpcSanitiseClientDescription('Emoji \u{1F512} stay'), 'Emoji \u{1F512} stay');
    });

    test('turns line breaks, tabs and line or paragraph separators into one space', () {
      expect(kprpcSanitiseClientDescription('one\ntwo'), 'one two');
      expect(kprpcSanitiseClientDescription('one\r\ntwo'), 'one two');
      expect(kprpcSanitiseClientDescription('one\ttwo'), 'one two');
      expect(kprpcSanitiseClientDescription('one\u2028two\u2029three'), 'one two three');
      expect(kprpcSanitiseClientDescription('one\u0085two\u000Bthree\u000Cfour'), 'one two three four');
      expect(kprpcSanitiseClientDescription('Press OK\n\n\nEnter the code\n'), 'Press OK Enter the code');
    });

    test('collapses runs of whitespace and trims', () {
      expect(kprpcSanitiseClientDescription('  a   b \t\t c  '), 'a b c');
      expect(kprpcSanitiseClientDescription('a\u00A0\u00A0b\u2003c'), 'a b c');
    });

    test('removes control, format, bidirectional, zero-width, private use and unassigned characters', () {
      expect(kprpcSanitiseClientDescription('a\u0000b\u0007c\u001Bd\u007Fe'), 'abcde');
      expect(kprpcSanitiseClientDescription('\u202Eevil\u202C text'), 'evil text');
      expect(kprpcSanitiseClientDescription('zero\u200Bwidth\u200C\u200D\u2060join\uFEFF'), 'zerowidthjoin');
      expect(kprpcSanitiseClientDescription('a\uE000b'), 'ab', reason: 'private use');
      expect(kprpcSanitiseClientDescription('a\u0378b'), 'ab', reason: 'unassigned');
      expect(kprpcSanitiseClientDescription('a\uD800b\uDC00c'), 'abc', reason: 'unpaired surrogates');
    });

    test('an empty or all-removed description gives an empty string', () {
      expect(kprpcSanitiseClientDescription(''), '');
      expect(kprpcSanitiseClientDescription(' \n\t '), '');
      expect(kprpcSanitiseClientDescription('\u202E\u200B\u0000'), '');
    });

    test('caps the length by code points', () {
      expect(kprpcSanitiseClientDescription('a' * 500), 'a' * kprpcClientDescriptionMaxLength);
      expect(kprpcSanitiseClientDescription('a' * kprpcClientDescriptionMaxLength), 'a' * 200);
      expect(kprpcClientDescriptionMaxLength, 200);
    });

    test('does not leave a trailing space when the cap falls after one', () {
      final text = '${'a' * (kprpcClientDescriptionMaxLength - 1)} bbb';
      expect(kprpcSanitiseClientDescription(text), 'a' * (kprpcClientDescriptionMaxLength - 1));
    });

    test('never splits a surrogate pair when capping', () {
      const emoji = '\u{1F512}';
      final result = kprpcSanitiseClientDescription(emoji * 300);
      expect(result.runes.length, kprpcClientDescriptionMaxLength);
      expect(result, emoji * kprpcClientDescriptionMaxLength);
    });

    test('a value that is not a string gives an empty string', () {
      expect(kprpcSanitiseClientDescription(null), '');
      expect(kprpcSanitiseClientDescription(7), '');
      expect(kprpcSanitiseClientDescription(false), '');
      expect(kprpcSanitiseClientDescription(['x']), '');
      expect(kprpcSanitiseClientDescription({'x': 'y'}), '');
    });
  });
}
