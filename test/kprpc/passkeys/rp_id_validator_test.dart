import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/rp_id_validator.dart';

import 'passkey_test_support.dart';

// Port of KeePassRPCTest/RpIdValidatorTests.cs. Test names match the C# names. Like the C# tests, the cases use the
// fixture suffix list (`testSuffixFixture`), not the app's list.
//
// Not ported: none of the C# cases is dropped. Null origins and RP IDs are kept, because they arrive from JSON.
void main() {
  bool accepts(String? origin, String? rpId) =>
      RpIdValidator.validate(origin, rpId, suffixRules: testSuffixFixture).isValid;

  group('RpIdValidatorTests', () {
    // The table of plan section 16.1 (rpId.test.ts), in the server's rules.
    const planTable = <(String, String, bool)>[
      ('https://login.example.com', 'example.com', true),
      ('https://login.example.com', 'login.example.com', true),
      ('https://login.example.com', 'com', false),
      ('https://shop.example.co.uk', 'example.co.uk', true),
      ('https://shop.example.co.uk', 'co.uk', false),
      ('https://foo.github.io', 'github.io', false),
      ('https://foo.github.io', 'foo.github.io', true),
      ('https://evilexample.com', 'example.com', false),
      ('https://example.com', 'EXAMPLE.com', false),
      ('https://example.com:8443', 'example.com:8443', false),
      ('https://example.com', 'example.com.', false),
      ('https://example.de', 'münchen.de', false),
      ('http://localhost:3000', 'localhost', true),
      ('http://app.localhost:3000', 'localhost', true),
      ('https://localhost', 'localhost', true),
      ('http://127.0.0.1', 'example.com', false),
      ('http://example.com', 'example.com', false),
      ('https://[::1]', '[::1]', false),
      ('https://example.com', '', false),
      ('https://intranet', 'intranet', false),
      ('https://example.com', 'sub.example.com', false),
    ];
    for (final (origin, rpId, expected) in planTable) {
      test('PlanTableRows: $origin / $rpId -> $expected', () {
        expect(accepts(origin, rpId), expected, reason: '$origin / $rpId');
      });
    }

    for (final (origin, rpId) in const <(String, String)>[
      ('data:text/html,hi', 'example.com'),
      ('about:blank', 'example.com'),
      ('blob:https://example.com/0000', 'example.com'),
      ('file:///tmp/x', 'localhost'),
      ('chrome-extension://abcdef/page.html', 'localhost'),
    ]) {
      test('NonWebSchemesAreRejected: $origin', () {
        expect(accepts(origin, rpId), isFalse);
      });
    }

    for (final origin in const <String?>[
      'https://user:pass@example.com',
      'https://user@example.com',
      'https://example.com/path',
      'https://example.com/',
      'https://example.com?q=1',
      'https://example.com#frag',
      'https://EXAMPLE.com',
      'https://example.com:443',
      'https://example.com:0443',
      'http://example.com:80',
      null,
      '',
    ]) {
      test('OriginsMustBeExactlySerialised: $origin', () {
        expect(accepts(origin, 'example.com'), isFalse);
      });
    }

    test('HttpOnlyAllowedForLocalhostFamily', () {
      expect(accepts('http://example.com', 'example.com'), isFalse);
      expect(accepts('http://localhost', 'localhost'), isTrue);
      expect(accepts('http://app.localhost', 'localhost'), isTrue);
    });

    test('NameLongerThan253CharactersIsRejected', () {
      // 63 + 63 + 63 + 62 characters with three dots: 254 in total.
      final name = '${'a' * 63}.${'a' * 63}.${'a' * 63}.${'a' * 62}';
      expect(name, hasLength(254));

      expect(accepts('https://x.$name', name), isFalse);
    });

    test('NameOf253CharactersIsNotRejectedForLength', () {
      // The TLD is not in the fixture list, so the library's default rule makes the name registrable, which is what
      // browsers do as well. The length rule itself must not reject it.
      final name = '${'a' * 63}.${'a' * 63}.${'a' * 63}.${'a' * 61}';
      expect(name, hasLength(253));

      final check = RpIdValidator.validate('https://x.$name', name, suffixRules: testSuffixFixture);
      expect(check.isValid, isTrue);
      expect(check.reason, isNull);
    });

    test('EmptyAndNullRpIdsAreRejected', () {
      expect(accepts('https://example.com', null), isFalse);
      expect(accepts('https://example.com', ''), isFalse);
    });

    test('ParentDomainOfRegistrableDomainIsAccepted', () {
      expect(accepts('https://a.b.example.co.uk', 'example.co.uk'), isTrue);
    });

    test('ReasonIsReportedForRejection', () {
      final publicSuffix = RpIdValidator.validate(
        'https://shop.example.co.uk',
        'co.uk',
        suffixRules: testSuffixFixture,
      );
      expect(publicSuffix.isValid, isFalse);
      expect(publicSuffix.reason, 'public-suffix');

      final singleLabel = RpIdValidator.validate('https://login.example.com', 'com', suffixRules: testSuffixFixture);
      expect(singleLabel.isValid, isFalse);
      expect(singleLabel.reason, 'single-label');
    });

    test('Dart only: the reason names are the C# ones for each rule', () {
      String? reasonOf(String? origin, String? rpId) =>
          RpIdValidator.validate(origin, rpId, suffixRules: testSuffixFixture).reason;

      expect(reasonOf('https://example.com:443', 'example.com'), 'origin');
      expect(reasonOf('http://example.com', 'example.com'), 'insecure');
      expect(reasonOf('https://example.com', ''), 'length');
      expect(reasonOf('https://example.com', 'Example.com'), 'syntax');
      expect(reasonOf('https://example.com', 'other.com'), 'not-a-suffix');
    });
  });

  group('RpIdValidator without a loaded suffix list (Dart only)', () {
    // This test file never initialises DefaultSuffixRules, so the app's list is absent here, as it is when the app has
    // not started. The check must fail closed.
    test('a registrable name is rejected when the list is not loaded', () {
      final check = RpIdValidator.validate('https://example.com', 'example.com');
      expect(check.isValid, isFalse);
      expect(check.reason, 'public-suffix-list-unavailable');
    });

    test('localhost is accepted without the list, as in the C# order of checks', () {
      expect(RpIdValidator.validate('http://localhost:3000', 'localhost').isValid, isTrue);
    });

    test('a single label is rejected before the list is needed', () {
      expect(RpIdValidator.validate('https://intranet', 'intranet').reason, 'single-label');
    });

    test('an explicit list is used when one is given', () {
      expect(
        RpIdValidator.validate('https://login.example.com', 'example.com', suffixRules: testSuffixFixture).isValid,
        isTrue,
      );
    });
  });
}
