import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:web/web.dart' as web;

import '../logging/logger.dart';
import 'attachment_opener.dart';
import 'file_exporter.dart';

AttachmentOpener createAttachmentOpener() => WebAttachmentOpener();

class WebAttachmentOpener implements AttachmentOpener {
  @override
  bool get usesShareSheet => _canShare(web.ShareData(files: [_probeFile].toJS));

  /// Browsers without the Web Share API (Firefox and Chromium on desktop, among others) have no `canShare` at all, and
  /// calling the missing method throws, so check that both are functions first. Some that have it throw for data they refuse.
  static bool _canShare(web.ShareData data) {
    final navigator = web.window.navigator as JSObject;
    if (!navigator.getProperty('canShare'.toJS).isA<JSFunction>() ||
        !navigator.getProperty('share'.toJS).isA<JSFunction>()) {
      return false;
    }
    try {
      return web.window.navigator.canShare(data);
    } on Object catch (e) {
      l.d('Web share check failed: $e');
      return false;
    }
  }

  // canShare needs a file to say whether files can be shared
  static final _probeFile = web.File(<web.BlobPart>[].toJS, 'probe.txt', web.FilePropertyBag(type: 'text/plain'));

  @override
  Future<bool> share({
    required String fileName,
    required Uint8List bytes,
    String? mimeType,
    String? subject,
    Rect? origin,
  }) async {
    final type = mimeType ?? 'application/octet-stream';
    final file = web.File([bytes.toJS].toJS, fileName, web.FilePropertyBag(type: type));
    final data = web.ShareData(files: [file].toJS, title: subject ?? fileName);
    if (_canShare(data)) {
      try {
        await web.window.navigator.share(data).toDart;
        return true;
      } on Object catch (e) {
        // The user dismissing the share UI is reported as an AbortError, which is not a failure
        l.d('Web share did not complete: $e');
        return false;
      }
    }
    return await FileExporter.instance.saveFile(fileName: fileName, data: bytes, mimeType: type) != null;
  }

  // Browsers cannot open an arbitrary file with the default app
  @override
  bool get canOpenWithDefaultApp => false;

  @override
  Future<bool> openWithDefaultApp({required String fileName, required Uint8List bytes}) async => false;

  @override
  Future<void> deleteTemporaryCopies() async {}
}
