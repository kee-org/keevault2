@TestOn('browser')
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kdf/argon2_web.dart';
import 'package:web/web.dart' as web;

// Runs under both dart2js and dart2wasm: `flutter test --platform chrome [--wasm] test/argon2_web_test.dart`.
// The test server serves test/ as the web root, where argon2_web is a link to web/argon2 (the production worker).
//
// The wasm test pages are cross-origin isolated (COEP) and the test server does not send COEP headers for the worker
// script itself, which browsers then refuse to run. A blob URL inherits the creating page's policy so the production
// worker script is loaded through one, with only its relative importScripts target made absolute.

Uint8List _bytes(String hex) =>
    Uint8List.fromList([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);

String _hex(List<int> b) => b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

Future<List<Map<String, dynamic>>> _loadVectors() async {
  final response = await web.window.fetch('/argon2_vectors.json'.toJS).toDart;
  final text = (await response.text().toDart).toDart;
  return (jsonDecode(text) as List).cast<Map<String, dynamic>>();
}

Argon2Arguments _args(Map<String, dynamic> v) => Argon2Arguments(
  _bytes(v['passwordHex'] as String),
  _bytes(v['saltHex'] as String),
  v['memKiB'] as int,
  v['iterations'] as int,
  32,
  v['parallelism'] as int,
  v['type'] as int,
  v['version'] as int,
);

Future<String> _workerBlobUrl() async {
  final response = await web.window.fetch('/argon2_web/argon2_worker.js'.toJS).toDart;
  var script = (await response.text().toDart).toDart;
  final library = Uri.parse(web.document.baseURI).resolve('/argon2_web/hash-wasm-argon2.umd.min.js');
  expect(script, contains("importScripts('hash-wasm-argon2.umd.min.js')"));
  script = script.replaceFirst("importScripts('hash-wasm-argon2.umd.min.js')", "importScripts('$library')");
  final blob = web.Blob([script.toJS].toJS, web.BlobPropertyBag(type: 'text/javascript'));
  return web.URL.createObjectURL(blob);
}

void main() {
  late List<Map<String, dynamic>> vectors;
  late String workerUrl;
  setUpAll(() async {
    vectors = await _loadVectors();
    workerUrl = await _workerBlobUrl();
  });

  WebArgon2 create() => WebArgon2(workerScript: workerUrl);

  test('matches the native implementation for every vector', () async {
    expect(vectors, isNotEmpty);
    final argon2 = create();
    for (final v in vectors) {
      final started = DateTime.now();
      final hash = await argon2.argon2Async(_args(v));
      expect(_hex(hash), v['hashHex'], reason: v['name'] as String);
      // ignore: avoid_print
      print('${v['name']}: ${DateTime.now().difference(started).inMilliseconds}ms');
    }
  });

  test('argon2id matches the reference implementation', () async {
    // The native wrapper (argon2_ffi hp_argon2_hash) does not implement Argon2id so this value comes from the reference
    // C sources' argon2id_hash_raw(t=3, m=1024 KiB, p=4, password and salt as in the vectors file, 32 bytes).
    final v = vectors.firstWhere((v) => v['name'] == 'argon2d tiny');
    final hash = await create().argon2Async(
      Argon2Arguments(_bytes(v['passwordHex']), _bytes(v['saltHex']), 1024, 3, 32, 4, 2, 0x13),
    );
    expect(_hex(hash), '0a3adf66a97ea8e1a6a531dc769cc9747609b864868ca967b4f1fed8d2113829');
  });

  test('concurrent requests are answered individually', () async {
    final argon2 = create();
    final small = vectors.where((v) => (v['memKiB'] as int) <= 1024).toList();
    final results = await Future.wait(small.map((v) => argon2.argon2Async(_args(v))));
    for (var i = 0; i < small.length; i++) {
      expect(_hex(results[i]), small[i]['hashHex'], reason: small[i]['name'] as String);
    }
  });

  test('the callers buffers are not detached by the transfer', () async {
    final argon2 = create();
    final v = vectors.firstWhere((v) => (v['memKiB'] as int) <= 1024);
    final args = _args(v);
    await argon2.argon2Async(args);
    expect(_hex(args.key), v['passwordHex']);
    expect(_hex(args.salt), v['saltHex']);
    // and the same arguments can be used again
    expect(_hex(await argon2.argon2Async(args)), v['hashHex']);
  });

  test('an unsupported version is reported as an error and the worker keeps working', () async {
    final argon2 = create();
    final v = vectors.firstWhere((v) => (v['memKiB'] as int) <= 1024);
    final bad = Argon2Arguments(_bytes(v['passwordHex']), _bytes(v['saltHex']), 256, 1, 32, 1, 0, 0x10);
    await expectLater(argon2.argon2Async(bad), throwsA(isA<StateError>()));
    expect(_hex(await argon2.argon2Async(_args(v))), v['hashHex']);
  });

  test('a worker that cannot be loaded fails requests and is recreated for the next one', () async {
    final argon2 = WebArgon2(workerScript: '/argon2_web/does_not_exist.js');
    final v = vectors.firstWhere((v) => (v['memKiB'] as int) <= 1024);
    await expectLater(argon2.argon2Async(_args(v)), throwsA(isA<StateError>()));
    await expectLater(argon2.argon2Async(_args(v)), throwsA(isA<StateError>()));
  });
}
