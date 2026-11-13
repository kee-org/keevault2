import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/import_fixtures/generate_fixtures_dart.dart';

// test/fixtures/import/fixtures.g.dart is what the browser tests read. This fails when a fixture was added, removed or edited without
// regenerating it, so the browser tests cannot quietly test old data.

void main() {
  test('fixtures.g.dart matches the files in test/fixtures/import', () {
    final expected = generateFixturesSource(Directory(fixturesDirPath));
    final actual = File(generatedFilePath).readAsStringSync();
    expect(
      actual == expected,
      isTrue,
      reason: '$generatedFilePath is out of date. Run: dart run tool/import_fixtures/generate_fixtures_dart.dart',
    );
  });
}
