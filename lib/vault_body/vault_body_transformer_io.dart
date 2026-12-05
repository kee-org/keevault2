import 'dart:isolate';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';

KdbxBodyTransformer createVaultBodyTransformer() => const IsolateBodyTransformer();

/// Compresses, encrypts and authenticates large vaults in another isolate, so that the UI isolate keeps drawing.
/// Small ones are done here: starting an isolate would take longer than the work.
class IsolateBodyTransformer extends KdbxBodyTransformer {
  const IsolateBodyTransformer({this.minimumBytes = 256 * 1024});

  final int minimumBytes;

  @override
  Future<Uint8List> encode(Uint8List content, KdbxBodyParams params) {
    if (content.length < minimumBytes) {
      return const DartKdbxBodyTransformer().encode(content, params);
    }
    return Isolate.run(() => DartKdbxBodyTransformer.encodeSync(content, params), debugName: 'vault encode');
  }

  @override
  Future<Uint8List> decode(Uint8List blocks, KdbxBodyParams params) {
    if (blocks.length < minimumBytes) {
      return const DartKdbxBodyTransformer().decode(blocks, params);
    }
    return Isolate.run(() => DartKdbxBodyTransformer.decodeSync(blocks, params), debugName: 'vault decode');
  }
}
