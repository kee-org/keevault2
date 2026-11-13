import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:web/web.dart' as web;

import '../logging/logger.dart';

Argon2 createArgon2() => WebArgon2();

/// What web/flutter_bootstrap.js adds to the window
extension type _KeeVaultWindow(JSObject _) implements JSObject {
  external JSString? get kvBuildBase;
}

/// What the worker (`web/argon2/argon2_worker.js`) expects. Argon2 type numbers are those used by KDBX.
extension type _Request._(JSObject _) implements JSObject {
  external factory _Request({
    int id,
    JSArrayBuffer password,
    JSArrayBuffer salt,
    int memKiB,
    int iterations,
    int parallelism,
    int hashLen,
    int type,
    int version,
  });
}

extension type _Response._(JSObject _) implements JSObject {
  external int get id;
  external JSArrayBuffer? get hash;
  external String? get error;
}

/// Runs Argon2 in a Web Worker so the UI thread is never blocked. The worker script is resolved against the directory of the
/// running build (`kvBuildBase`, set by web/flutter_bootstrap.js: every build lives in its own directory) or, without that, the
/// page's `<base href>`, so it works wherever the app is hosted, and is precached by the service worker so it works offline.
class WebArgon2 extends Argon2 {
  WebArgon2({this.workerScript = 'argon2/argon2_worker.js'});

  final String workerScript;
  web.Worker? _worker;
  int _nextId = 0;
  final Map<int, Completer<Uint8List>> _pending = {};

  @override
  bool get isFfi => false;

  @override
  bool get isImplemented => true;

  @override
  Uint8List argon2(Argon2Arguments args) => throw StateError('Use [argon2Async]');

  web.Worker _ensureWorker() {
    final existing = _worker;
    if (existing != null) return existing;
    final base = _KeeVaultWindow(web.window).kvBuildBase?.toDart ?? web.document.baseURI;
    final url = Uri.parse(base).resolve(workerScript).toString();
    final worker = web.Worker(url.toJS);
    worker.onmessage = ((web.MessageEvent event) => _onMessage(event.data as _Response)).toJS;
    worker.onerror = ((web.Event event) {
      event.preventDefault();
      _failAllAndReset(worker, 'Argon2 worker failed to run');
    }).toJS;
    worker.onmessageerror = ((web.Event event) {
      _failAllAndReset(worker, 'Argon2 worker sent an unreadable message');
    }).toJS;
    _worker = worker;
    return worker;
  }

  void _onMessage(_Response response) {
    final completer = _pending.remove(response.id);
    if (completer == null) return;
    final hash = response.hash;
    if (hash != null) {
      completer.complete(Uint8List.view(hash.toDart));
    } else {
      completer.completeError(StateError('Argon2 failed: ${response.error}'));
    }
  }

  /// A worker that failed to load or crashed cannot be trusted any more, so the next request starts a new one.
  void _failAllAndReset(web.Worker worker, String message) {
    l.e(message);
    worker.terminate();
    if (identical(_worker, worker)) _worker = null;
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      completer.completeError(StateError(message));
    }
  }

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) {
    final started = Stopwatch()..start();
    final id = _nextId++;
    final completer = Completer<Uint8List>();
    _pending[id] = completer;
    try {
      // Copies, so the caller's buffers stay usable after the transfer detaches ours.
      final password = Uint8List.fromList(args.key).buffer.toJS;
      final salt = Uint8List.fromList(args.salt).buffer.toJS;
      final request = _Request(
        id: id,
        password: password,
        salt: salt,
        memKiB: args.memory,
        iterations: args.iterations,
        parallelism: args.parallelism,
        hashLen: args.length,
        type: args.type,
        version: args.version,
      );
      _ensureWorker().postMessage(request, [password, salt].toJS);
    } catch (e) {
      _pending.remove(id);
      completer.completeError(e);
    }
    return completer.future.whenComplete(() => l.d('Finished argon2 in ${started.elapsedMilliseconds}ms'));
  }
}
