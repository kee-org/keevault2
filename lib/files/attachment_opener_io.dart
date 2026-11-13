import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/platform.dart';
import '../config/platform_capabilities.dart';
import '../logging/logger.dart';
import 'attachment_opener.dart';
import 'file_exporter.dart';

AttachmentOpener createAttachmentOpener() => IoAttachmentOpener();

class IoAttachmentOpener implements AttachmentOpener {
  static const _openDirectoryName = 'keevault_open';

  @override
  bool get usesShareSheet => PlatformCapabilities.current.supportsNativeShareSheet;

  @override
  Future<bool> share({
    required String fileName,
    required Uint8List bytes,
    String? mimeType,
    String? subject,
    Rect? origin,
  }) async {
    if (KeeVaultPlatform.isMobile) {
      // Unchanged behaviour: the share sheet needs a real file
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/$fileName');
      await file.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      try {
        final result = await Share.shareXFiles(
          [XFile(file.path, mimeType: mimeType)],
          subject: subject,
          sharePositionOrigin: origin,
        );
        return result.status == ShareResultStatus.success;
      } finally {
        await file.delete();
      }
    }
    if (PlatformCapabilities.current.supportsNativeShareSheet) {
      try {
        final result = await Share.shareXFiles(
          [XFile.fromData(bytes, name: fileName, mimeType: mimeType)],
          subject: subject,
          sharePositionOrigin: origin,
        );
        return result.status == ShareResultStatus.success;
      } on Exception catch (e, st) {
        // share_plus on Windows is not trusted to work everywhere so the user can still get their file out
        l.w('Share failed so falling back to save-as', error: e, stackTrace: st);
      }
    }
    return await FileExporter.instance.saveFile(
          fileName: fileName,
          data: bytes,
          mimeType: mimeType ?? 'application/octet-stream',
        ) !=
        null;
  }

  @override
  bool get canOpenWithDefaultApp => KeeVaultPlatform.isDesktop;

  Future<Directory> _openDirectory() async {
    final tempDir = await getTemporaryDirectory();
    return Directory('${tempDir.path}/$_openDirectoryName');
  }

  @override
  Future<bool> openWithDefaultApp({required String fileName, required Uint8List bytes}) async {
    if (!canOpenWithDefaultApp) return false;
    final directory = await _openDirectory();
    // A fresh sub-directory so two attachments with the same name cannot overwrite each other
    final unique = await directory.createTemp('copy');
    final file = File('${unique.path}/${safeTemporaryFileName(fileName)}');
    await file.writeAsBytes(bytes, flush: true);
    return await launchUrl(file.uri);
  }

  @override
  Future<void> deleteTemporaryCopies() async {
    try {
      final directory = await _openDirectory();
      if (await directory.exists()) await directory.delete(recursive: true);
    } on Exception catch (e) {
      l.w('Failed to delete temporary attachment copies', error: e);
    }
  }
}
