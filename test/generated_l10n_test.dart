import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // intl_utils writes `import 'package:flutter/material.dart'` into lib/generated/l10n.dart, which Flutter has deprecated
  // (and will remove). tool/generate_l10n.sh puts the widgets import in its place; this fails when a regeneration was run
  // without it.
  test('the generated localisation class does not import the deprecated material library', () {
    final source = File('lib/generated/l10n.dart').readAsStringSync();
    expect(source, isNot(contains('package:flutter/material.dart')));
    expect(source, isNot(contains('package:flutter/cupertino.dart')));
    expect(source, contains('package:flutter/widgets.dart'));
  });
}
