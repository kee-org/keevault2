import 'package:flutter_test/flutter_test.dart';

import '../tool/ci/check_pubspec_overrides.dart';

void main() {
  test('accepts hosted, sdk and remote git dependencies', () {
    const pubspec = '''
name: x
dependencies:
  flutter:
    sdk: flutter
  foo: ^1.0.0
  bar:
    git:
      url: https://github.com/kee-org/bar.git
      ref: main
  baz:
    git:
      url: git@github.com:kee-org/baz.git
dependency_overrides:
  qux: 1.2.3
''';
    expect(findLocalReferences(pubspec), isEmpty);
  });

  test('finds path dependencies and local git urls, with line numbers', () {
    const pubspec = '''
name: x
dependencies:
  foo:
    path: ../foo
dependency_overrides:
  kdbx:
    path: ../kdbx.dart/
  argon2_ffi:
    git:
      url: ../argon2_ffi
      ref: feature/platforms
  other:
    git:
      url: file:///home/me/other
''';
    final found = findLocalReferences(pubspec);
    expect(found.map((f) => f.line), [4, 7, 10, 14]);
  });

  test('ignores commented out entries and other sections that happen to have path or url keys', () {
    const pubspec = '''
dependency_overrides:
  # flutter_autofill_service:
  #   path: ../flutter_autofill_service/
flutter_launcher_icons:
  path: whatever
msix_config:
  logo_path: assets/x.png
''';
    expect(findLocalReferences(pubspec), isEmpty);
  });
}
