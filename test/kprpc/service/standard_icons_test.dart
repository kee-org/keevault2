import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/service/kprpc_entry_configuration.dart';
import 'package:keevault/kprpc/service/standard_icons.dart';

// The parser of the standard icon asset, and the random field uuid. The asset itself is checked when it is generated
// (tool/kprpc_icons/generate.dart), because a test would need rootBundle or dart:io to read it. Run with:
// flutter test test/kprpc/service/standard_icons_test.dart

void main() {
  test('the standard icon list must hold exactly 69 non-empty base64 strings', () {
    final good = jsonEncode([for (var i = 0; i < kprpcStandardIconCount; i++) 'STD$i']);
    expect(parseKprpcStandardIcons(good), hasLength(69));
    expect(parseKprpcStandardIcons(good).first, 'STD0');

    expect(() => parseKprpcStandardIcons(jsonEncode(['STD0'])), throwsFormatException);
    expect(
      () => parseKprpcStandardIcons(jsonEncode([for (var i = 0; i < 68; i++) 'STD$i'])),
      throwsFormatException,
      reason: 'one icon short',
    );
    expect(
      () => parseKprpcStandardIcons(jsonEncode([for (var i = 0; i < 68; i++) 'STD$i'] + [''])),
      throwsFormatException,
      reason: 'an empty icon',
    );
    expect(() => parseKprpcStandardIcons(jsonEncode({'a': 1})), throwsFormatException);
  });

  test('a random field uuid is 16 bytes in base64, and differs each time', () {
    final first = kprpcRandomUuid();
    expect(base64.decode(first), hasLength(16));
    expect(kprpcRandomUuid(), isNot(first));
  });
}
