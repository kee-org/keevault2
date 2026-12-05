import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';
import 'package:web/web.dart' as web;

import '../logging/logger.dart';

KdbxBodyTransformer createVaultBodyTransformer() => WebWorkerBodyTransformer();

/// What web/flutter_bootstrap.js adds to the window
extension type _KeeVaultWindow(JSObject _) implements JSObject {
  external JSString? get kvBuildBase;
}

/// What the worker (`web/kdbx_body/kdbx_body_worker.js`) expects
extension type _Request._(JSObject _) implements JSObject {
  external factory _Request({
    int id,
    String op,
    JSArrayBuffer data,
    JSArrayBuffer cipherKey,
    JSArrayBuffer iv,
    JSArrayBuffer hmacKey,
    bool compressed,
  });
}

extension type _Response._(JSObject _) implements JSObject {
  external int get id;
  external JSArrayBuffer? get data;
  external String? get error;
  external bool? get corrupted;
}

extension type _TypedArray(JSObject _) implements JSObject {
  external int get byteOffset;
  external int get byteLength;
  external JSArrayBuffer get buffer;
  external _TypedArray slice();
}

extension on JSArrayBuffer {
  @JS('byteLength')
  external int get byteLength;
}

class _WorkerFailed implements Exception {
  _WorkerFailed(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Compresses, encrypts and authenticates vaults in a Web Worker with the browser's own gzip and WebCrypto, so that the
/// UI thread keeps drawing. Everything the worker cannot do (ChaCha20 vaults; any failure, such as a browser without
/// the APIs it needs) is done here in Dart instead, so it is never a new way to fail. An HMAC that does not match is
/// [KdbxCorruptedFileException], as in Dart.
///
/// The worker script is resolved against the directory of the running build (`kvBuildBase`, set by
/// web/flutter_bootstrap.js) or, without that, the page's `<base href>`, as for the Argon2 worker.
class WebWorkerBodyTransformer extends KdbxBodyTransformer {
  WebWorkerBodyTransformer({this.workerScript = 'kdbx_body/kdbx_body_worker.js'});

  final String workerScript;
  static const _dart = DartKdbxBodyTransformer();

  web.Worker? _worker;
  int _nextId = 0;
  final Map<int, Completer<Uint8List>> _pending = {};

  /// How many operations the worker has done, for tests
  int completedInWorker = 0;

  @override
  Future<Uint8List> encode(Uint8List content, KdbxBodyParams params) async {
    if (params.cipher != Cipher.aes) {
      return _dart.encode(content, params);
    }
    try {
      return await _run('encode', content, params);
    } on _WorkerFailed catch (e) {
      l.w('Saving without the vault worker: $e');
      return _dart.encode(content, params);
    }
  }

  @override
  Future<Uint8List> decode(Uint8List blocks, KdbxBodyParams params) async {
    if (params.cipher != Cipher.aes) {
      return _dart.decode(blocks, params);
    }
    try {
      return await _run('decode', blocks, params);
    } on _WorkerFailed catch (e) {
      l.w('Opening without the vault worker: $e');
      return _dart.decode(blocks, params);
    }
  }

  /// A copy that belongs to the worker once sent: dart2wasm's `toJS` copies into a new JavaScript array anyway, and
  /// dart2js shares the Dart array, which must not be handed over (it would become empty)
  static JSArrayBuffer _ownBuffer(Uint8List bytes) {
    const isWasm = bool.fromEnvironment('dart.tool.dart2wasm');
    final array = _TypedArray((isWasm ? bytes : Uint8List.fromList(bytes)).toJS);
    if (array.byteOffset == 0 && array.byteLength == array.buffer.byteLength) {
      return array.buffer;
    }
    return array.slice().buffer;
  }

  Future<Uint8List> _run(String op, Uint8List data, KdbxBodyParams params) {
    final id = _nextId++;
    final completer = Completer<Uint8List>();
    _pending[id] = completer;
    try {
      final dataBuffer = _ownBuffer(data);
      final cipherKey = _ownBuffer(params.cipherKey);
      final iv = _ownBuffer(params.iv);
      final hmacKey = _ownBuffer(params.hmacKey);
      final request = _Request(
        id: id,
        op: op,
        data: dataBuffer,
        cipherKey: cipherKey,
        iv: iv,
        hmacKey: hmacKey,
        compressed: params.compressed,
      );
      _ensureWorker().postMessage(request, [dataBuffer, cipherKey, iv, hmacKey].toJS);
    } catch (e) {
      _pending.remove(id);
      completer.completeError(_WorkerFailed('Could not send to the vault worker: ${e.runtimeType}'));
    }
    return completer.future;
  }

  web.Worker _ensureWorker() {
    final existing = _worker;
    if (existing != null) return existing;
    final base = _KeeVaultWindow(web.window).kvBuildBase?.toDart ?? web.document.baseURI;
    final url = Uri.parse(base).resolve(workerScript).toString();
    final worker = web.Worker(url.toJS);
    worker.onmessage = ((web.MessageEvent event) => _onMessage(event.data as _Response)).toJS;
    worker.onerror = ((web.Event event) {
      event.preventDefault();
      _failAllAndReset(worker, 'The vault worker failed to run');
    }).toJS;
    worker.onmessageerror = ((web.Event event) {
      _failAllAndReset(worker, 'The vault worker sent an unreadable message');
    }).toJS;
    _worker = worker;
    return worker;
  }

  void _onMessage(_Response response) {
    final completer = _pending.remove(response.id);
    if (completer == null) return;
    final data = response.data;
    if (data != null) {
      completedInWorker++;
      // Stays in JavaScript memory with dart2wasm, where decoding its UTF-8 is fastest (the browser's TextDecoder)
      completer.complete(data.toDart.asUint8List());
    } else if (response.corrupted == true) {
      completer.completeError(KdbxCorruptedFileException('Invalid hash block.'));
    } else {
      completer.completeError(_WorkerFailed('The vault worker failed: ${response.error}'));
    }
  }

  /// A worker that failed to load or crashed cannot be trusted any more, so the next request starts a new one
  void _failAllAndReset(web.Worker worker, String message) {
    l.e(message);
    worker.terminate();
    if (identical(_worker, worker)) _worker = null;
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      completer.completeError(_WorkerFailed(message));
    }
  }
}
