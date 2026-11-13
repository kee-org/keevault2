import 'dart:typed_data';

import 'file_exporter_io.dart' if (dart.library.js_interop) 'file_exporter_web.dart' as impl;

/// "Save as": lets the user keep a copy of some bytes outside the app.
abstract class FileExporter {
  /// Replace to test code that exports.
  static FileExporter instance = impl.createFileExporter();

  /// The file is handed to the browser's download manager rather than the user choosing where it goes. Callers show
  /// "Download started" instead of "Exported" because the browser decides where it ends up and can still refuse.
  bool get isDownload;

  /// Returns where the file was saved (a path, URI or just the name for a download), or null if the user cancelled.
  /// Throws if saving failed.
  Future<String?> saveFile({
    required String fileName,
    required Uint8List data,
    String mimeType = 'application/octet-stream',
  });
}
