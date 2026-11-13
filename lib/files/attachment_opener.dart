import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'attachment_opener_io.dart' if (dart.library.js_interop) 'attachment_opener_web.dart' as impl;

/// Gets attachments (and other generated files such as the log bundle) out of the app to somewhere the user can use
/// them: the OS share sheet where there is one, otherwise a save-as or a download.
abstract class AttachmentOpener {
  /// Replace to test code that shares.
  static AttachmentOpener instance = impl.createAttachmentOpener();

  /// Whether [share] hands the file to a share UI. When false it saves or downloads, which the export action already
  /// does, so a separate "share" action is pointless.
  bool get usesShareSheet;

  /// Offer [bytes] to the user as [fileName]. Returns true if it was shared or saved, false if the user dismissed the
  /// share UI or cancelled the save.
  Future<bool> share({
    required String fileName,
    required Uint8List bytes,
    String? mimeType,
    String? subject,
    Rect? origin,
  });

  /// Whether [openWithDefaultApp] can work on this platform (desktop, where no share sheet may exist).
  bool get canOpenWithDefaultApp;

  /// Writes a temporary copy and asks the OS to open it with the default app. The copy is removed by
  /// [deleteTemporaryCopies], which runs at the next startup and when the app quits.
  Future<bool> openWithDefaultApp({required String fileName, required Uint8List bytes});

  /// Removes every temporary copy that this opener made, now or in a previous run.
  Future<void> deleteTemporaryCopies();
}

/// A file name that is safe to use as a single path segment in a temporary directory. Attachment names are chosen by
/// whoever created the entry, so they must never be allowed to select a directory or an unexpected file.
String safeTemporaryFileName(String name) {
  var safe = name.split(RegExp(r'[\\/]')).last;
  safe = safe.replaceAll(RegExp(r'[\u0000-\u001f<>:"|?*]'), '_');
  // Windows ignores trailing dots and spaces and treats leading dots specially on every platform
  safe = safe.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
  if (safe.isEmpty || RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)(\..*)?$', caseSensitive: false).hasMatch(safe)) {
    safe = 'attachment${safe.isEmpty ? '' : '_$safe'}';
  }
  return safe.length > 120 ? safe.substring(safe.length - 120) : safe;
}
