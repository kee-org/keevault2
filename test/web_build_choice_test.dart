// Guards the two predictions of which program and renderer Flutter's web loader will choose (web/flutter_bootstrap.js for
// the loading page's progress bar, web/sw.template.js for what the service worker stores when it has no record).
// They copy the loader's rules and so can be silently wrong after a Flutter upgrade: this test fails when the loader's
// source changes. tool/e2e_web compares the predictions with what a real browser fetches.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The files of Flutter's loader (bin/cache/flutter_web_sdk/flutter_js/src) that decide which build is used
const _loaderFiles = [
  'browser_environment.js',
  'canvaskit_loader.js',
  'loader.js',
  'skwasm_loader.js',
  'supports_dart2wasm.js',
  'utils.js',
];

/// SHA-256 of [_loaderFiles] (name and content of each, in this order) in the Flutter version the predictions were last
/// checked against. When it differs, read the loader's changes, update chosenGroups() in web/flutter_bootstrap.js and
/// predictedGroups() in web/sw.template.js, add a case to tool/e2e_web if the rules changed, and then update the version and
/// hash here.
const _checkedAgainstFlutter = '3.50.0';
const _loaderHash = '373b4cf947f3de75e11d149150534e134383d59b28419646556872be29343c20';

Directory? _flutterRoot() {
  final fromEnvironment = Platform.environment['FLUTTER_ROOT'];
  if (fromEnvironment != null && Directory('$fromEnvironment/bin/cache/flutter_web_sdk').existsSync()) {
    return Directory(fromEnvironment);
  }
  // flutter_tester lives in <root>/bin/cache/artifacts/engine/<platform>/
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    if (Directory('${dir.path}/bin/cache/flutter_web_sdk').existsSync()) return dir;
    dir = dir.parent;
  }
  return null;
}

String _allowList(String script, String file) {
  final match = RegExp(r'/\*__KV_WASM_ALLOW_LIST__\*/(\{[^}]*\})').firstMatch(script);
  expect(match, isNotNull, reason: '$file has no WASM_ALLOW_LIST marker');
  return match!.group(1)!.replaceAll(RegExp(r'\s+'), ' ');
}

void main() {
  test('the page and the service worker use the same list of browsers that may run the Wasm build', () {
    final page = _allowList(File('web/flutter_bootstrap.js').readAsStringSync(), 'web/flutter_bootstrap.js');
    final worker = _allowList(File('web/sw.template.js').readAsStringSync(), 'web/sw.template.js');
    expect(worker, page);
  });

  test('the loader rules the predictions copy are those of Flutter $_checkedAgainstFlutter', () {
    final root = _flutterRoot();
    if (root == null) {
      markTestSkipped('The Flutter SDK was not found (FLUTTER_ROOT)');
      return;
    }
    final src = '${root.path}/bin/cache/flutter_web_sdk/flutter_js/src';
    final digest = sha256.convert([
      for (final name in _loaderFiles) ...[...utf8.encode('$name\n'), ...File('$src/$name').readAsBytesSync()],
    ]);
    expect(
      digest.toString(),
      _loaderHash,
      reason:
          "Flutter's web loader changed since the build choice was last checked against $_checkedAgainstFlutter. Read the "
          'differences (the files are in $src), update chosenGroups() in web/flutter_bootstrap.js and predictedGroups() in '
          'web/sw.template.js, run tool/e2e_web, then update _checkedAgainstFlutter and _loaderHash in this test.',
    );
  });
}
