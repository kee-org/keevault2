import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../logging/logger.dart';

bool get canReadClipboardImage => true;

/// The first image on the system clipboard, or null if there is none or the user (or browser) refused access. The
/// browser asks for permission the first time.
Future<Uint8List?> readClipboardImage() async {
  try {
    final items = (await web.window.navigator.clipboard.read().toDart).toDart;
    for (final item in items) {
      for (final type in item.types.toDart) {
        if (type.toDart.startsWith('image/')) {
          final blob = await item.getType(type.toDart).toDart;
          final buffer = await blob.arrayBuffer().toDart;
          return buffer.toDart.asUint8List();
        }
      }
    }
  } on Object catch (e) {
    l.i('Could not read an image from the clipboard: $e');
  }
  return null;
}
